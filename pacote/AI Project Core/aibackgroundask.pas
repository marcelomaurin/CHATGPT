unit aibackgroundask;

{ Pedido demorado (uma pergunta a IA, por exemplo) fora da linha principal.

  Uso: descenda TAIBackgroundWork, guarde nela copia de tudo que o trabalho usa
  e chame Start. Run roda na outra linha; OnProgress e OnDone chegam sempre na
  linha principal, pela fila da RTL. Sem LCL: num programa de console chame
  CheckSynchronize de vez em quando.

  Garantias:
  - um trabalho por vez; o segundo e recusado, com motivo;
  - Cancel volta na hora: o trabalho recebe Abort e, se ainda assim demorar, e
    abandonado e o resultado e descartado. A linha nunca e morta a forca;
  - depois de Cancel nao chega mais nada daquele pedido;
  - excecao em Run chega em OnDone como falha;
  - destruir o componente cancela e espera no maximo ShutdownWaitMs. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs;

type
  TAIAskJob = class;

  TAIBackgroundWork = class
  private
    FJob: TAIAskJob;
    FCancelled: LongInt;
  protected
    { linha de fundo: avisa o andamento }
    procedure Report(const AText: string);
  public
    { linha de fundo: nao toque em tela nem em dado que a linha principal muda }
    function Run(out AAnswer, AReason: string; out ATries: Integer): Boolean; virtual; abstract;
    { linha principal, com Run em andamento: peca para parar e volte logo }
    procedure Abort; virtual;
    function Cancelled: Boolean;
  end;

  TAIAskDone = procedure(Sender: TObject; AOk: Boolean; const AAnswer, AReason: string; ATries: Integer) of object;
  TAIAskProgress = procedure(Sender: TObject; const AText: string) of object;

  TAIBackgroundAsk = class(TComponent)
  private
    FJob: TAIAskJob;
    FCount: Integer;
    FStarted: QWord;
    FShutdownWaitMs: Integer;
    FWork: TAIBackgroundWork;
    FOnDone: TAIAskDone;
    FOnProgress: TAIAskProgress;
    procedure Deliver(AJob: TAIAskJob);
    procedure Drop;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    { fica dono de AWork, mesmo quando recusa }
    function Start(AWork: TAIBackgroundWork; out AWhy: string): Boolean;
    { sem OnDone: quem cancelou ja sabe }
    procedure Cancel;
    function Busy: Boolean;
    function ElapsedMs: Int64;
    { pedidos feitos ate agora: serve de numero do pedido }
    property Count: Integer read FCount;
    { o trabalho em andamento; em OnDone, o que terminou }
    property Work: TAIBackgroundWork read FWork;
    property ShutdownWaitMs: Integer read FShutdownWaitMs write FShutdownWaitMs;
    property OnDone: TAIAskDone read FOnDone write FOnDone;
    property OnProgress: TAIAskProgress read FOnProgress write FOnProgress;
  end;

  { interno: liga o componente, a linha e a fila; morre com o ultimo dos tres }
  TAIAskJob = class
  private
    FRefs: LongInt;
    FLock: TCriticalSection;
    FOwner: TAIBackgroundAsk;      // so a linha principal muda e le
    FWork: TAIBackgroundWork;
    FThread: TThread;
    FFinished: TEvent;
    FOk: Boolean;
    FAnswer, FReason: string;
    FTries: Integer;
    FProgress: TStringList;
    procedure AddRef;
    procedure Release;
    procedure Post(ALast: Boolean);
    { linha principal }
    procedure Pump;
    procedure Finish;
  public
    constructor Create(AOwner: TAIBackgroundAsk; AWork: TAIBackgroundWork);
    destructor Destroy; override;
  end;

implementation

type
  TAIAskThread = class(TThread)
  private
    FJob: TAIAskJob;
  protected
    procedure Execute; override;
  public
    constructor Create(AJob: TAIAskJob);
  end;

{ TAIBackgroundWork }

procedure TAIBackgroundWork.Report(const AText: string);
begin
  if (FJob = nil) or Cancelled then Exit;
  FJob.FLock.Acquire;
  try
    FJob.FProgress.Add(AText);
  finally
    FJob.FLock.Release;
  end;
  FJob.Post(False);
end;

procedure TAIBackgroundWork.Abort;
begin
end;

function TAIBackgroundWork.Cancelled: Boolean;
begin
  Result := InterlockedCompareExchange(FCancelled, 0, 0) <> 0;
end;

{ TAIAskJob }

constructor TAIAskJob.Create(AOwner: TAIBackgroundAsk; AWork: TAIBackgroundWork);
begin
  inherited Create;
  FRefs := 1;
  FLock := TCriticalSection.Create;
  FFinished := TEvent.Create(nil, True, False, '');
  FProgress := TStringList.Create;
  FOwner := AOwner;
  FWork := AWork;
  FWork.FJob := Self;
end;

destructor TAIAskJob.Destroy;
begin
  FWork.Free;
  FProgress.Free;
  FFinished.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TAIAskJob.AddRef;
begin
  InterlockedIncrement(FRefs);
end;

procedure TAIAskJob.Release;
begin
  if InterlockedDecrement(FRefs) = 0 then Free;
end;

procedure TAIAskJob.Post(ALast: Boolean);
begin
  AddRef;                          // a fila tambem segura o pedido
  if ALast then TThread.Queue(nil, @Finish) else TThread.Queue(nil, @Pump);
end;

procedure TAIAskJob.Pump;
var
  Texts: TStringList; I: Integer;
begin
  Texts := TStringList.Create;
  try
    FLock.Acquire;
    try
      Texts.Assign(FProgress);
      FProgress.Clear;
    finally
      FLock.Release;
    end;
    for I := 0 to Texts.Count - 1 do
      if (FOwner <> nil) and Assigned(FOwner.FOnProgress) then FOwner.FOnProgress(FOwner, Texts[I]);
  finally
    Texts.Free;
    Release;
  end;
end;

procedure TAIAskJob.Finish;
var T: TThread;
begin
  try
    { a RTL tira da fila os avisos de uma linha destruida: ela so morre aqui, no
      ultimo aviso dela, quando Execute ja esta saindo }
    T := FThread; FThread := nil;
    T.WaitFor;
    T.Free;
    if FOwner <> nil then FOwner.Deliver(Self);
  finally
    Release;
  end;
end;

{ TAIAskThread }

constructor TAIAskThread.Create(AJob: TAIAskJob);
begin
  FJob := AJob;
  FJob.AddRef;
  FreeOnTerminate := False;
  inherited Create(False);
end;

procedure TAIAskThread.Execute;
var Ok: Boolean; Answer, Reason: string; Tries: Integer;
begin
  Ok := False; Answer := ''; Reason := ''; Tries := 0;
  try
    Ok := FJob.FWork.Run(Answer, Reason, Tries);
  except
    on E: Exception do begin Ok := False; Reason := E.Message; if Reason = '' then Reason := E.ClassName; end;
  end;
  FJob.FLock.Acquire;
  try
    FJob.FOk := Ok; FJob.FAnswer := Answer; FJob.FReason := Reason; FJob.FTries := Tries;
    UniqueString(FJob.FAnswer); UniqueString(FJob.FReason);
  finally
    FJob.FLock.Release;
  end;
  Answer := ''; Reason := '';
  FJob.Post(True);
  FJob.FFinished.SetEvent;
  FJob.Release;
end;

{ TAIBackgroundAsk }

constructor TAIBackgroundAsk.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FShutdownWaitMs := 2000;
end;

destructor TAIBackgroundAsk.Destroy;
var J: TAIAskJob;
begin
  if FJob <> nil then
  begin
    J := FJob;
    J.AddRef;
    try
      Cancel;
      J.FFinished.WaitFor(FShutdownWaitMs);
    finally
      J.Release;
    end;
  end;
  inherited Destroy;
end;

function TAIBackgroundAsk.Start(AWork: TAIBackgroundWork; out AWhy: string): Boolean;
begin
  AWhy := '';
  Result := False;
  if AWork = nil then begin AWhy := 'pedido vazio'; Exit; end;
  if Busy then
  begin
    AWork.Free;
    AWhy := 'ja existe um pedido em andamento';
    Exit;
  end;
  Inc(FCount);
  FStarted := GetTickCount64;
  FJob := TAIAskJob.Create(Self, AWork);
  FWork := AWork;
  FJob.FThread := TAIAskThread.Create(FJob);
  Result := True;
end;

procedure TAIBackgroundAsk.Drop;
var J: TAIAskJob;
begin
  J := FJob;
  FJob := nil; FWork := nil;
  if J = nil then Exit;
  J.FOwner := nil;
  J.Release;
end;

procedure TAIBackgroundAsk.Cancel;
begin
  if FJob = nil then Exit;
  InterlockedExchange(FJob.FWork.FCancelled, 1);
  try
    FJob.FWork.Abort;
  finally
    Drop;
  end;
end;

procedure TAIBackgroundAsk.Deliver(AJob: TAIAskJob);
begin
  if AJob <> FJob then Exit;
  { livre antes do aviso: OnDone pode comecar outro pedido. FWork continua
    valido ate o fim do aviso, porque Finish ainda segura o pedido }
  FJob := nil;
  AJob.FOwner := nil;
  try
    if Assigned(FOnDone) then FOnDone(Self, AJob.FOk, AJob.FAnswer, AJob.FReason, AJob.FTries);
  finally
    if FWork = AJob.FWork then FWork := nil;
    AJob.Release;
  end;
end;

function TAIBackgroundAsk.Busy: Boolean;
begin
  Result := FJob <> nil;
end;

function TAIBackgroundAsk.ElapsedMs: Int64;
begin
  if Busy then Result := GetTickCount64 - FStarted else Result := 0;
end;

end.

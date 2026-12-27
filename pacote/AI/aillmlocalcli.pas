unit aillmlocalcli;

{ Base dos providers que usam a CONTA da pessoa, e nao uma chave paga por uso:
  executam o programa oficial da empresa, ja instalado e com login feito pela
  propria pessoa (agy do Google Antigravity, codex da OpenAI).

  Esta unidade nunca le nem guarda senha ou credencial: quem cuida do login e o
  programa oficial. }

{$mode ObjFPC}{$H+}

interface

uses
  Classes, SysUtils, process, pipes, aillmproviders;

type

  { TAILLMLocalCLIProvider }

  TAILLMLocalCLIProvider = class(TAILLMProviderBase)
  private
    FCancelFlag: Boolean;
    FCancelLock: TRTLCriticalSection;
    FProcess: TProcess;
  protected
    function CancelRequested: Boolean;
    procedure ResetCancel;
    { Nomes de variaveis de ambiente que o programa NAO deve receber. }
    procedure HiddenEnvironment(ANames: TStrings); virtual;
    { AInput vai na entrada padrao do programa; vazio fecha a entrada. }
    function RunCLI(const ACLIPath, AWorkDir: string; AArgs: TStrings;
      const AInput: string; ATimeoutMs: Integer; out AStdOut, AStdErr: string;
      out AExitCode: Integer; out ATimedOut: Boolean): Boolean;
  public
    constructor Create; override;
    destructor Destroy; override;
    function SupportsStreaming: Boolean; override;
    function SupportsTemperature: Boolean; override;
    procedure BuildHeaders(const AConfig: TAILLMProviderConfig;
      AHeaders: TStrings); override;
    procedure Cancel; override;
  end;

{ Le o que ja esta disponivel, sem esperar o fim: processos filhos podem herdar
  os canos. }
procedure DrainCLIPipe(AStream: TInputPipeStream; var AText: string);
{ Acrescenta o argumento com as aspas certas em cada sistema. }
procedure AddCLIArg(AProc: TProcess; const AArg: string);
{$IFDEF WINDOWS}
{ Coloca aspas num argumento seguindo as regras de CommandLineToArgvW. }
function QuoteCLIArg(const AArg: string): string;
{$ENDIF}

implementation

{$IFDEF UNIX}
uses
  BaseUnix;
{$ENDIF}

{$IFDEF WINDOWS}
function QuoteCLIArg(const AArg: string): string;
var
  I, J, LSlashes: Integer;
begin
  Result := '"';
  I := 1;
  while I <= Length(AArg) do
  begin
    LSlashes := 0;
    while (I <= Length(AArg)) and (AArg[I] = '\') do
    begin
      Inc(LSlashes);
      Inc(I);
    end;
    if I > Length(AArg) then
    begin
      // Barras no fim: dobrar para nao escaparem a aspa de fechamento.
      for J := 1 to LSlashes * 2 do
        Result := Result + '\';
      Break;
    end;
    if AArg[I] = '"' then
    begin
      for J := 1 to LSlashes * 2 + 1 do
        Result := Result + '\';
      Result := Result + '"';
    end
    else
    begin
      for J := 1 to LSlashes do
        Result := Result + '\';
      Result := Result + AArg[I];
    end;
    Inc(I);
  end;
  Result := Result + '"';
end;
{$ENDIF}

procedure DrainCLIPipe(AStream: TInputPipeStream; var AText: string);
var
  LBuf: array[0..8191] of Char;
  LAvail, LRead: LongInt;
begin
  if AStream = nil then
    Exit;
  LAvail := AStream.NumBytesAvailable;
  while LAvail > 0 do
  begin
    if LAvail > SizeOf(LBuf) then
      LAvail := SizeOf(LBuf);
    LRead := AStream.Read(LBuf, LAvail);
    if LRead <= 0 then
      Break;
    SetLength(AText, Length(AText) + LRead);
    Move(LBuf[0], AText[Length(AText) - LRead + 1], LRead);
    LAvail := AStream.NumBytesAvailable;
  end;
end;

procedure AddCLIArg(AProc: TProcess; const AArg: string);
begin
  {$IFDEF WINDOWS}
  // TProcess do FPC 3.2 so poe aspas quando ha espaco e nao ha aspas;
  // com o argumento ja citado ele e repassado sem alteracao.
  AProc.Parameters.Add(QuoteCLIArg(AArg));
  {$ELSE}
  AProc.Parameters.Add(AArg);
  {$ENDIF}
end;

type
  { Escreve a entrada em segundo plano: um texto maior que o cano travaria os
    dois lados se o programa responder antes de ler tudo. }
  TInputWriter = class(TThread)
  private
    FStream: TOutputPipeStream;
    FText: string;
  protected
    procedure Execute; override;
  public
    constructor Create(AStream: TOutputPipeStream; const AText: string);
  end;

constructor TInputWriter.Create(AStream: TOutputPipeStream; const AText: string);
begin
  FStream := AStream;
  FText := AText;
  FreeOnTerminate := False;
  inherited Create(False);
end;

procedure TInputWriter.Execute;
var
  LPos, LPart, LWritten: Integer;
  {$IFDEF UNIX}
  LSet: TSigSet;
  {$ENDIF}
begin
  {$IFDEF UNIX}
  // Programa que fecha a entrada antes da hora: sem isto o sinal SIGPIPE
  // encerraria o aplicativo inteiro. Vale so para esta linha de execucao.
  fpSigEmptySet(LSet);
  fpSigAddSet(LSet, SIGPIPE);
  fpSigProcMask(SIG_BLOCK, @LSet, nil);
  {$ENDIF}
  LPos := 1;
  try
    while (LPos <= Length(FText)) and not Terminated do
    begin
      LPart := Length(FText) - LPos + 1;
      if LPart > 4096 then
        LPart := 4096;
      LWritten := FStream.Write(FText[LPos], LPart);
      if LWritten <= 0 then
        Break;
      Inc(LPos, LWritten);
    end;
  except
    // o programa fechou a entrada: o motivo vem na saida dele
  end;
end;

{ TAILLMLocalCLIProvider }

constructor TAILLMLocalCLIProvider.Create;
begin
  inherited Create;
  InitCriticalSection(FCancelLock);
end;

destructor TAILLMLocalCLIProvider.Destroy;
begin
  inherited Destroy;
  DoneCriticalSection(FCancelLock);
end;

function TAILLMLocalCLIProvider.CancelRequested: Boolean;
begin
  EnterCriticalSection(FCancelLock);
  try
    Result := FCancelFlag;
  finally
    LeaveCriticalSection(FCancelLock);
  end;
end;

procedure TAILLMLocalCLIProvider.ResetCancel;
begin
  EnterCriticalSection(FCancelLock);
  try
    FCancelFlag := False;
  finally
    LeaveCriticalSection(FCancelLock);
  end;
end;

procedure TAILLMLocalCLIProvider.Cancel;
begin
  EnterCriticalSection(FCancelLock);
  try
    FCancelFlag := True;
    if (FProcess <> nil) and FProcess.Running then
      FProcess.Terminate(1);
  finally
    LeaveCriticalSection(FCancelLock);
  end;
  inherited Cancel;
end;

function TAILLMLocalCLIProvider.SupportsStreaming: Boolean;
begin
  Result := False;
end;

function TAILLMLocalCLIProvider.SupportsTemperature: Boolean;
begin
  Result := False;
end;

procedure TAILLMLocalCLIProvider.BuildHeaders(
  const AConfig: TAILLMProviderConfig; AHeaders: TStrings);
begin
  if AHeaders <> nil then
    AHeaders.Clear;
end;

procedure TAILLMLocalCLIProvider.HiddenEnvironment(ANames: TStrings);
begin
  // nada a esconder por padrao
end;

function TAILLMLocalCLIProvider.RunCLI(const ACLIPath, AWorkDir: string;
  AArgs: TStrings; const AInput: string; ATimeoutMs: Integer; out AStdOut,
  AStdErr: string; out AExitCode: Integer; out ATimedOut: Boolean): Boolean;
var
  LProc: TProcess;
  LHidden: TStringList;
  LWriter: TInputWriter;
  LStart: QWord;
  LLine: string;
  I: Integer;
begin
  Result := False;
  AStdOut := '';
  AStdErr := '';
  AExitCode := -1;
  ATimedOut := False;
  LWriter := nil;
  LHidden := TStringList.Create;
  LProc := TProcess.Create(nil);
  try
    LProc.Executable := ACLIPath;
    LProc.CurrentDirectory := AWorkDir;
    for I := 0 to AArgs.Count - 1 do
      AddCLIArg(LProc, AArgs[I]);
    LHidden.CaseSensitive := False;
    HiddenEnvironment(LHidden);
    if LHidden.Count > 0 then
      for I := 1 to GetEnvironmentVariableCount do
      begin
        LLine := GetEnvironmentString(I);
        // no Windows ha entradas que comecam com "=" (pasta atual de cada unidade)
        if LHidden.IndexOf(Copy(LLine, 1, Pos('=', LLine + '=') - 1)) < 0 then
          LProc.Environment.Add(LLine);
      end;
    LProc.Options := [poUsePipes, poNoConsole];
    EnterCriticalSection(FCancelLock);
    try
      if FCancelFlag then
        Exit;
      FProcess := LProc;
    finally
      LeaveCriticalSection(FCancelLock);
    end;
    try
      LProc.Execute;
    except
      on E: Exception do
      begin
        AStdErr := E.Message;
        Exit;
      end;
    end;
    if AInput = '' then
      LProc.CloseInput
    else
      LWriter := TInputWriter.Create(LProc.Input, AInput);
    LStart := GetTickCount64;
    while LProc.Running do
    begin
      if (LWriter <> nil) and LWriter.Finished then
      begin
        FreeAndNil(LWriter);
        LProc.CloseInput;
      end;
      DrainCLIPipe(LProc.Output, AStdOut);
      DrainCLIPipe(LProc.Stderr, AStdErr);
      if CancelRequested then
        Break;
      if GetTickCount64 - LStart >= QWord(ATimeoutMs) then
      begin
        ATimedOut := True;
        Break;
      end;
      Sleep(50);
    end;
    if LProc.Running then
      LProc.Terminate(1);
    DrainCLIPipe(LProc.Output, AStdOut);
    DrainCLIPipe(LProc.Stderr, AStdErr);
    AExitCode := LProc.ExitCode;
    Result := not ATimedOut and not CancelRequested;
  finally
    EnterCriticalSection(FCancelLock);
    try
      FProcess := nil;
    finally
      LeaveCriticalSection(FCancelLock);
    end;
    if LWriter <> nil then
    begin
      // com o programa encerrado, a escrita pendente falha e a linha termina
      LWriter.Terminate;
      LWriter.WaitFor;
      LWriter.Free;
    end;
    LProc.Free;
    LHidden.Free;
  end;
end;

end.

unit airobot_fakedriver;
{ TAIRobotFakeDriver
  ------------------
  Driver de teste do contrato TAIRobotDriver: nao abre porta nenhuma. Uma
  linha de trabalho leva cada junta ate o alvo na velocidade maxima do perfil
  (ou 90 graus/s e 100 mm/s quando o perfil nao informa) vezes a fracao
  pedida. Permite simular atraso de confirmacao, perda de comunicacao e
  falha do equipamento.

  A posicao informada e a COMANDADA (rpsCommanded): nao ha sensor aqui.
  Registrado como 'fake'. }
{$mode objfpc}{$H+}
interface
uses Classes, SysUtils, SyncObjs, Math, airobot_model, airobot_driver;

type
  TAIRobotFakeDriver = class;

  TAIRobotFakeWorker = class(TThread)
  private
    FOwner: TAIRobotFakeDriver;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TAIRobotFakeDriver);
  end;

  TAIRobotFakeDriver = class(TAIRobotDriver)
  private
    FFakeLock: TCriticalSection;
    FWorker: TAIRobotFakeWorker;
    FCurrent: TAIRobotJointValues;
    FTarget: TAIRobotJointValues;
    FSpeed: Double;
    FMoveId: Int64;
    FGripperTarget: Double;
    FGripperId: Int64;
    FMoveStart: QWord;
    FAcked: Boolean;
    FPaused: Boolean;
    FLinkLost: Boolean;
    FTransmissions: Integer;
    FAckDelayMs: Integer;
    FTimeScale: Double;
    procedure Tick(ADeltaSec: Double);
  protected
    function DriverCapabilities: TAIRobotCapabilities; override;
    function IsSimulated: Boolean; override;
    function DoConnect(out AError: string): Boolean; override;
    procedure DoDisconnect; override;
    function DoSendMoveJoints(const ACommand: TAIRobotCommandInfo; out AError: string): Boolean; override;
    function DoSendGripper(const ACommand: TAIRobotCommandInfo; out AError: string): Boolean; override;
    procedure DoStop; override;
    function DoPause(out AError: string): Boolean; override;
    function DoResume(out AError: string): Boolean; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    { simula o cabo solto: o comando ativo falha e o robo entra em falha }
    procedure SimulateLinkLoss;
    { simula alarme do controlador }
    procedure SimulateFault(const AMessage: string);
    { quantos comandos chegaram ao "equipamento" (rejeitados nao contam) }
    property Transmissions: Integer read FTransmissions;
    property AckDelayMs: Integer read FAckDelayMs write FAckDelayMs;
    { multiplica o tempo simulado (testes rapidos) }
    property TimeScale: Double read FTimeScale write FTimeScale;
  end;

implementation

const
  DEFAULT_REVOLUTE_SPEED = 90;   // graus/s
  DEFAULT_PRISMATIC_SPEED = 100; // mm/s

{ TAIRobotFakeWorker }

constructor TAIRobotFakeWorker.Create(AOwner: TAIRobotFakeDriver);
begin
  FOwner := AOwner;
  FreeOnTerminate := False;
  inherited Create(False);
end;

procedure TAIRobotFakeWorker.Execute;
var Last, Now: QWord;
begin
  Last := GetTickCount64;
  while not Terminated do
  begin
    Sleep(5);
    Now := GetTickCount64;
    FOwner.Tick((Now - Last) / 1000);
    Last := Now;
  end;
end;

{ TAIRobotFakeDriver }

constructor TAIRobotFakeDriver.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FFakeLock := TCriticalSection.Create;
  FAckDelayMs := 0;
  FTimeScale := 1;
end;

destructor TAIRobotFakeDriver.Destroy;
begin
  if State <> rdsDisconnected then Disconnect;
  FFakeLock.Free;
  inherited Destroy;
end;

function TAIRobotFakeDriver.DriverCapabilities: TAIRobotCapabilities;
begin
  Result := [rcJointMove, rcGripper, rcSpeedControl, rcPause, rcStop, rcTelemetry];
end;

function TAIRobotFakeDriver.IsSimulated: Boolean;
begin
  Result := True;
end;

function TAIRobotFakeDriver.DoConnect(out AError: string): Boolean;
begin
  AError := '';
  FFakeLock.Enter;
  try
    FCurrent := Model.HomePosition; FTarget := Copy(FCurrent);
    FMoveId := 0; FGripperId := 0; FPaused := False; FLinkLost := False;
  finally FFakeLock.Leave; end;
  ReportPositions(FCurrent, rpsCommanded);
  FWorker := TAIRobotFakeWorker.Create(Self);
  Result := True;
end;

procedure TAIRobotFakeDriver.DoDisconnect;
begin
  if FWorker <> nil then
  begin
    FWorker.Terminate; FWorker.WaitFor; FreeAndNil(FWorker);
  end;
end;

function TAIRobotFakeDriver.DoSendMoveJoints(const ACommand: TAIRobotCommandInfo; out AError: string): Boolean;
begin
  AError := '';
  FFakeLock.Enter;
  try
    if FLinkLost then begin AError := 'Sem comunicacao com o robo'; Exit(False); end;
    FTarget := Copy(ACommand.Target); FSpeed := ACommand.SpeedFraction;
    FMoveId := ACommand.Id; FMoveStart := GetTickCount64; FAcked := False; FPaused := False;
    Inc(FTransmissions);
  finally FFakeLock.Leave; end;
  Result := True;
end;

function TAIRobotFakeDriver.DoSendGripper(const ACommand: TAIRobotCommandInfo; out AError: string): Boolean;
begin
  AError := '';
  FFakeLock.Enter;
  try
    if FLinkLost then begin AError := 'Sem comunicacao com o robo'; Exit(False); end;
    FGripperTarget := ACommand.GripperValue; FGripperId := ACommand.Id;
    FMoveStart := GetTickCount64; FAcked := False;
    Inc(FTransmissions);
  finally FFakeLock.Leave; end;
  Result := True;
end;

procedure TAIRobotFakeDriver.DoStop;
begin
  FFakeLock.Enter;
  try
    FTarget := Copy(FCurrent); FMoveId := 0; FGripperId := 0; FPaused := False;
  finally FFakeLock.Leave; end;
end;

function TAIRobotFakeDriver.DoPause(out AError: string): Boolean;
begin
  AError := '';
  FFakeLock.Enter;
  try FPaused := True; finally FFakeLock.Leave; end;
  Result := True;
end;

function TAIRobotFakeDriver.DoResume(out AError: string): Boolean;
begin
  AError := '';
  FFakeLock.Enter;
  try FPaused := False; finally FFakeLock.Leave; end;
  Result := True;
end;

procedure TAIRobotFakeDriver.SimulateLinkLoss;
begin
  FFakeLock.Enter;
  try FLinkLost := True; FMoveId := 0; FGripperId := 0; finally FFakeLock.Leave; end;
  ReportFault('Perda de comunicacao com o robo');
end;

procedure TAIRobotFakeDriver.SimulateFault(const AMessage: string);
begin
  FFakeLock.Enter;
  try FMoveId := 0; FGripperId := 0; finally FFakeLock.Leave; end;
  ReportFault(AMessage);
end;

procedure TAIRobotFakeDriver.Tick(ADeltaSec: Double);
var I: Integer; Step, V, D: Double; Done, AckNow: Boolean; Id, GId: Int64; Snapshot: TAIRobotJointValues;
  Moved, GDone: Boolean;
begin
  AckNow := False; Done := False; Id := 0; GId := 0; Moved := False; GDone := False;
  FFakeLock.Enter;
  try
    if FLinkLost then Exit;
    if (FMoveId <> 0) or (FGripperId <> 0) then
    begin
      if not FAcked and (GetTickCount64 - FMoveStart >= QWord(FAckDelayMs)) then
      begin FAcked := True; AckNow := True; end;
    end;
    Id := FMoveId; GId := FGripperId;
    if (Id <> 0) and FAcked and not FPaused then
    begin
      Done := True;
      for I := 0 to High(FCurrent) do
      begin
        V := Model.Joints[I].MaxVelocity;
        if V <= 0 then
          if Model.Joints[I].Kind = jkRevolute then V := DEFAULT_REVOLUTE_SPEED else V := DEFAULT_PRISMATIC_SPEED;
        Step := V * FSpeed * ADeltaSec * FTimeScale;
        D := FTarget[I] - FCurrent[I];
        if Abs(D) <= Step then FCurrent[I] := FTarget[I]
        else begin FCurrent[I] := FCurrent[I] + Sign(D) * Step; Done := False; end;
        Moved := True;
      end;
      if Done then FMoveId := 0;
    end;
    GDone := (GId <> 0) and FAcked;
    if GDone then FGripperId := 0;
    Snapshot := Copy(FCurrent);
  finally FFakeLock.Leave; end;
  if AckNow then
  begin
    if Id <> 0 then ReportAccepted(Id);
    if GId <> 0 then ReportAccepted(GId);
  end;
  if Moved then ReportPositions(Snapshot, rpsCommanded);
  if Done and (Id <> 0) then ReportCompleted(Id);
  if GDone then
  begin
    ReportGripper(FGripperTarget);
    ReportCompleted(GId);
  end;
end;

initialization
  RegisterRobotDriver('fake', 'Robo de teste sem equipamento (posicao comandada)', TAIRobotFakeDriver);
end.

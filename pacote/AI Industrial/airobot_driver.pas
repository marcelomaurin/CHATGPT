unit airobot_driver;
{ TAIRobotDriver
  --------------
  Contrato comum dos controladores de robo (sem interface grafica). Cada
  fabricante/controlador e uma subclasse registrada por identificador
  (RegisterRobotDriver), no mesmo padrao dos componentes de drone: trocar o
  equipamento nao exige reescrever a automacao.

  Regras do contrato
  - Comandos so saem com o robo conectado e HABILITADO; habilitar um driver
    fisico exige AuthorizePhysicalMotion e perfil com modo fisico permitido.
  - Todo comando passa por TAIRobotSafety antes da transmissao; rejeitado
    nunca chega ao equipamento.
  - Cada comando tem identificador. Confirmacao de recebimento (Accepted) e
    distinta de conclusao (Completed).
  - A posicao informa a origem: comandada, estimada ou medida.
  - Capacidades = as do perfil E as do driver; o que falta e recusado com
    mensagem, nunca simulado em silencio.
  - Stop e sempre aceito e cancela o comando ativo.

  Eventos: com EventMode = remQueued (padrao) sao entregues na linha
  principal via TThread.Queue; com remDirect sao chamados na linha que os
  gerou (servicos e testes de console). }
{$mode objfpc}{$H+}
interface
uses Classes, SysUtils, SyncObjs, aibase, airobot_model, airobot_safety;

type
  TAIRobotDriverState = (rdsDisconnected, rdsConnected, rdsEnabled, rdsMoving, rdsPaused, rdsFault);
  TAIRobotPositionSource = (rpsUnknown, rpsCommanded, rpsEstimated, rpsMeasured);
  TAIRobotCommandKind = (rckMoveJoints, rckGripper);
  TAIRobotCommandStatus = (rcsQueued, rcsAccepted, rcsCompleted, rcsRejected, rcsFailed, rcsCancelled);
  TAIRobotEventMode = (remQueued, remDirect);

  TAIRobotCommandInfo = record
    Id: Int64;
    Kind: TAIRobotCommandKind;
    Status: TAIRobotCommandStatus;
    Message: string;
    Target: TAIRobotJointValues;
    SpeedFraction: Double;
    GripperValue: Double;
  end;

  TAIRobotCommandEvent = procedure(Sender: TObject; const ACommand: TAIRobotCommandInfo) of object;
  TAIRobotMessageEvent = procedure(Sender: TObject; const AMessage: string) of object;

  TAIRobotDriver = class;
  TAIRobotDriverClass = class of TAIRobotDriver;

  TAIRobotDriver = class(TAIBaseComponent)
  private type
    TPendingKind = (pkState, pkCommand, pkFault, pkTelemetry);
    TPending = record
      Kind: TPendingKind;
      Command: TAIRobotCommandInfo;
      Message: string;
    end;
  private
    FLock: TCriticalSection;
    FModel: TAIRobotModel;
    FState: TAIRobotDriverState;
    FPositions: TAIRobotJointValues;
    FPositionSource: TAIRobotPositionSource;
    FGripperValue: Double;
    FCommands: array of TAIRobotCommandInfo;
    FActiveId: Int64;
    FNextId: Int64;
    FAuthorized: Boolean;
    FAuthorizedBy: string;
    FFaultMessage: string;
    FEventMode: TAIRobotEventMode;
    FPending: array of TPending;
    FDeliverQueued: Boolean;
    FOnStateChange: TNotifyEvent;
    FOnCommand: TAIRobotCommandEvent;
    FOnFault: TAIRobotMessageEvent;
    FOnTelemetry: TNotifyEvent;
    procedure Post(AKind: TPendingKind; const ACommand: TAIRobotCommandInfo; const AMessage: string);
    procedure Deliver(const P: TPending);
    procedure DeliverQueued;
    function IndexOfCommand(AId: Int64): Integer;
    function AddCommand(const C: TAIRobotCommandInfo): Int64;
    procedure FinishCommand(AId: Int64; AStatus: TAIRobotCommandStatus; const AMessage: string);
    function Reject(AKind: TAIRobotCommandKind; const AMessage: string): Int64;
  protected
    { ---- implementado por cada driver (chamado sem trava) ---- }
    function DriverCapabilities: TAIRobotCapabilities; virtual; abstract;
    { True quando nao ha equipamento fisico do outro lado }
    function IsSimulated: Boolean; virtual; abstract;
    function DoConnect(out AError: string): Boolean; virtual; abstract;
    procedure DoDisconnect; virtual; abstract;
    function DoEnable(out AError: string): Boolean; virtual;
    procedure DoDisable; virtual;
    { transmite; a conclusao chega depois por ReportCompleted/ReportFailed }
    function DoSendMoveJoints(const ACommand: TAIRobotCommandInfo; out AError: string): Boolean; virtual; abstract;
    function DoSendGripper(const ACommand: TAIRobotCommandInfo; out AError: string): Boolean; virtual;
    procedure DoStop; virtual; abstract;
    function DoPause(out AError: string): Boolean; virtual;
    function DoResume(out AError: string): Boolean; virtual;
    { ---- usado pelos drivers, de qualquer linha ---- }
    procedure ReportAccepted(AId: Int64);
    procedure ReportCompleted(AId: Int64);
    procedure ReportFailed(AId: Int64; const AMessage: string);
    procedure ReportPositions(const AValues: TAIRobotJointValues; ASource: TAIRobotPositionSource);
    procedure ReportGripper(AValue: Double);
    { falha do equipamento ou da comunicacao: cancela o comando ativo }
    procedure ReportFault(const AMessage: string);
    procedure SetState(AState: TAIRobotDriverState);
    function ActiveCommandId: Int64;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    { copia o perfil; so com o driver desconectado }
    function SetModel(AModel: TAIRobotModel): Boolean;
    function Connect: Boolean;
    procedure Disconnect;
    procedure AuthorizePhysicalMotion(const AOperator: string);
    procedure RevokeAuthorization;
    function Enable: Boolean;
    procedure Disable;
    { devolvem o identificador do comando (rejeitado tambem tem identificador) }
    function MoveJoints(const ATarget: TAIRobotJointValues; ASpeedFraction: Double = 0.5): Int64;
    function SetGripper(AValue: Double): Int64;
    procedure Stop;
    function Pause: Boolean;
    function Resume: Boolean;
    function ResetFault: Boolean;
    function CommandInfo(AId: Int64; out AInfo: TAIRobotCommandInfo): Boolean;
    function CommandStatus(AId: Int64): TAIRobotCommandStatus;
    { espera o fim do comando; processa a fila da linha principal enquanto espera }
    function WaitCommand(AId: Int64; ATimeoutMs: Integer): TAIRobotCommandStatus;
    function Capabilities: TAIRobotCapabilities;
    function Supports(ACapability: TAIRobotCapability): Boolean;
    function JointPositions: TAIRobotJointValues;
    function PositionSource: TAIRobotPositionSource;
    function GripperValue: Double;
    function State: TAIRobotDriverState;
    function FaultMessage: string;
    function Simulated: Boolean;
    property Model: TAIRobotModel read FModel;
    property AuthorizedBy: string read FAuthorizedBy;
    property EventMode: TAIRobotEventMode read FEventMode write FEventMode;
    property OnStateChange: TNotifyEvent read FOnStateChange write FOnStateChange;
    property OnCommand: TAIRobotCommandEvent read FOnCommand write FOnCommand;
    property OnFault: TAIRobotMessageEvent read FOnFault write FOnFault;
    property OnTelemetry: TNotifyEvent read FOnTelemetry write FOnTelemetry;
  end;

procedure RegisterRobotDriver(const AId, ADescription: string; AClass: TAIRobotDriverClass);
function CreateRobotDriver(const AId: string; AOwner: TComponent): TAIRobotDriver;
procedure ListRobotDrivers(AList: TStrings);
function RobotDriverDescription(const AId: string): string;

function RobotDriverStateToStr(S: TAIRobotDriverState): string;
function RobotCommandStatusToStr(S: TAIRobotCommandStatus): string;

implementation

const
  MAX_COMMAND_HISTORY = 256;
  STATE_NAMES: array[TAIRobotDriverState] of string =
    ('desconectado', 'conectado', 'habilitado', 'em movimento', 'pausado', 'falha');
  STATUS_NAMES: array[TAIRobotCommandStatus] of string =
    ('na fila', 'recebido', 'concluido', 'rejeitado', 'falhou', 'cancelado');

type
  TDriverEntry = record
    Id, Description: string;
    Cls: TAIRobotDriverClass;
  end;

var
  GDrivers: array of TDriverEntry;

function RobotDriverStateToStr(S: TAIRobotDriverState): string;
begin
  Result := STATE_NAMES[S];
end;

function RobotCommandStatusToStr(S: TAIRobotCommandStatus): string;
begin
  Result := STATUS_NAMES[S];
end;

procedure RegisterRobotDriver(const AId, ADescription: string; AClass: TAIRobotDriverClass);
var I: Integer;
begin
  for I := 0 to High(GDrivers) do
    if SameText(GDrivers[I].Id, AId) then
    begin
      GDrivers[I].Description := ADescription; GDrivers[I].Cls := AClass;
      Exit;
    end;
  SetLength(GDrivers, Length(GDrivers) + 1);
  GDrivers[High(GDrivers)].Id := AId;
  GDrivers[High(GDrivers)].Description := ADescription;
  GDrivers[High(GDrivers)].Cls := AClass;
end;

function CreateRobotDriver(const AId: string; AOwner: TComponent): TAIRobotDriver;
var I: Integer;
begin
  Result := nil;
  for I := 0 to High(GDrivers) do
    if SameText(GDrivers[I].Id, AId) then Exit(GDrivers[I].Cls.Create(AOwner));
end;

procedure ListRobotDrivers(AList: TStrings);
var I: Integer;
begin
  AList.Clear;
  for I := 0 to High(GDrivers) do AList.Add(GDrivers[I].Id);
end;

function RobotDriverDescription(const AId: string): string;
var I: Integer;
begin
  Result := '';
  for I := 0 to High(GDrivers) do
    if SameText(GDrivers[I].Id, AId) then Exit(GDrivers[I].Description);
end;

{ TAIRobotDriver }

constructor TAIRobotDriver.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FLock := TCriticalSection.Create;
  FModel := TAIRobotModel.Create;
  FState := rdsDisconnected;
  FPositionSource := rpsUnknown;
  FNextId := 1;
end;

destructor TAIRobotDriver.Destroy;
begin
  if FState <> rdsDisconnected then
  try Disconnect; except end;
  FLock.Enter;
  try SetLength(FPending, 0); finally FLock.Leave; end;
  FModel.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TAIRobotDriver.Post(AKind: TPendingKind; const ACommand: TAIRobotCommandInfo; const AMessage: string);
var P: TPending; NeedQueue: Boolean;
begin
  P.Kind := AKind; P.Command := ACommand; P.Message := AMessage;
  if FEventMode = remDirect then begin Deliver(P); Exit; end;
  FLock.Enter;
  try
    SetLength(FPending, Length(FPending) + 1);
    FPending[High(FPending)] := P;
    NeedQueue := not FDeliverQueued;
    FDeliverQueued := True;
  finally FLock.Leave; end;
  if NeedQueue then TThread.Queue(nil, @DeliverQueued);
end;

procedure TAIRobotDriver.Deliver(const P: TPending);
begin
  case P.Kind of
    pkState: if Assigned(FOnStateChange) then FOnStateChange(Self);
    pkCommand: if Assigned(FOnCommand) then FOnCommand(Self, P.Command);
    pkFault: if Assigned(FOnFault) then FOnFault(Self, P.Message);
    pkTelemetry: if Assigned(FOnTelemetry) then FOnTelemetry(Self);
  end;
end;

procedure TAIRobotDriver.DeliverQueued;
var Items: array of TPending; I: Integer;
begin
  FLock.Enter;
  try
    Items := FPending; SetLength(FPending, 0); FDeliverQueued := False;
  finally FLock.Leave; end;
  for I := 0 to High(Items) do Deliver(Items[I]);
end;

function TAIRobotDriver.IndexOfCommand(AId: Int64): Integer;
var I: Integer;
begin
  for I := High(FCommands) downto 0 do
    if FCommands[I].Id = AId then Exit(I);
  Result := -1;
end;

function TAIRobotDriver.AddCommand(const C: TAIRobotCommandInfo): Int64;
var N: Integer;
begin
  { chamado com a trava }
  Result := FNextId; Inc(FNextId);
  if Length(FCommands) >= MAX_COMMAND_HISTORY then
    Delete(FCommands, 0, 1);
  N := Length(FCommands);
  SetLength(FCommands, N + 1);
  FCommands[N] := C;
  FCommands[N].Id := Result;
end;

function TAIRobotDriver.Reject(AKind: TAIRobotCommandKind; const AMessage: string): Int64;
var C: TAIRobotCommandInfo;
begin
  C := Default(TAIRobotCommandInfo);
  C.Kind := AKind; C.Status := rcsRejected; C.Message := AMessage;
  FLock.Enter;
  try
    Result := AddCommand(C);
    C.Id := Result;
  finally FLock.Leave; end;
  SetError(AMessage);
  Post(pkCommand, C, AMessage);
end;

procedure TAIRobotDriver.FinishCommand(AId: Int64; AStatus: TAIRobotCommandStatus; const AMessage: string);
var I: Integer; C: TAIRobotCommandInfo; Changed: Boolean; NewState: TAIRobotDriverState;
begin
  Changed := False; NewState := rdsEnabled;
  FLock.Enter;
  try
    I := IndexOfCommand(AId);
    if I < 0 then Exit;
    if FCommands[I].Status in [rcsCompleted, rcsRejected, rcsFailed, rcsCancelled] then Exit;
    FCommands[I].Status := AStatus;
    if AMessage <> '' then FCommands[I].Message := AMessage;
    C := FCommands[I];
    if FActiveId = AId then
    begin
      FActiveId := 0;
      if FState in [rdsMoving, rdsPaused] then begin Changed := True; NewState := rdsEnabled; end;
    end;
  finally FLock.Leave; end;
  if Changed then SetState(NewState);
  Post(pkCommand, C, AMessage);
end;

function TAIRobotDriver.DoEnable(out AError: string): Boolean;
begin
  AError := ''; Result := True;
end;

procedure TAIRobotDriver.DoDisable;
begin
end;

function TAIRobotDriver.DoSendGripper(const ACommand: TAIRobotCommandInfo; out AError: string): Boolean;
begin
  AError := 'Driver sem comando de garra'; Result := False;
end;

function TAIRobotDriver.DoPause(out AError: string): Boolean;
begin
  AError := 'Driver sem pausa'; Result := False;
end;

function TAIRobotDriver.DoResume(out AError: string): Boolean;
begin
  AError := 'Driver sem retomada'; Result := False;
end;

procedure TAIRobotDriver.ReportAccepted(AId: Int64);
var I: Integer; C: TAIRobotCommandInfo; Found: Boolean;
begin
  Found := False;
  FLock.Enter;
  try
    I := IndexOfCommand(AId);
    if (I >= 0) and (FCommands[I].Status = rcsQueued) then
    begin
      FCommands[I].Status := rcsAccepted; C := FCommands[I]; Found := True;
    end;
  finally FLock.Leave; end;
  if Found then Post(pkCommand, C, '');
end;

procedure TAIRobotDriver.ReportCompleted(AId: Int64);
begin
  FinishCommand(AId, rcsCompleted, '');
end;

procedure TAIRobotDriver.ReportFailed(AId: Int64; const AMessage: string);
begin
  FinishCommand(AId, rcsFailed, AMessage);
end;

procedure TAIRobotDriver.ReportPositions(const AValues: TAIRobotJointValues; ASource: TAIRobotPositionSource);
var Dummy: TAIRobotCommandInfo;
begin
  FLock.Enter;
  try
    FPositions := Copy(AValues); FPositionSource := ASource;
  finally FLock.Leave; end;
  Dummy := Default(TAIRobotCommandInfo);
  Post(pkTelemetry, Dummy, '');
end;

procedure TAIRobotDriver.ReportGripper(AValue: Double);
begin
  FLock.Enter;
  try FGripperValue := AValue; finally FLock.Leave; end;
end;

procedure TAIRobotDriver.ReportFault(const AMessage: string);
var Active: Int64; Dummy: TAIRobotCommandInfo;
begin
  FLock.Enter;
  try
    Active := FActiveId; FFaultMessage := AMessage;
  finally FLock.Leave; end;
  if Active <> 0 then FinishCommand(Active, rcsFailed, AMessage);
  SetState(rdsFault);
  Dummy := Default(TAIRobotCommandInfo);
  Post(pkFault, Dummy, AMessage);
end;

procedure TAIRobotDriver.SetState(AState: TAIRobotDriverState);
var Changed: Boolean; Dummy: TAIRobotCommandInfo;
begin
  FLock.Enter;
  try
    Changed := FState <> AState;
    FState := AState;
  finally FLock.Leave; end;
  if Changed then
  begin
    Dummy := Default(TAIRobotCommandInfo);
    Post(pkState, Dummy, '');
  end;
end;

function TAIRobotDriver.ActiveCommandId: Int64;
begin
  FLock.Enter;
  try Result := FActiveId; finally FLock.Leave; end;
end;

function TAIRobotDriver.SetModel(AModel: TAIRobotModel): Boolean;
begin
  Result := State = rdsDisconnected;
  if not Result then begin SetError('Troque o perfil com o robo desconectado'); Exit; end;
  FModel.Assign(AModel);
  FLock.Enter;
  try
    FPositions := FModel.HomePosition; FPositionSource := rpsUnknown;
  finally FLock.Leave; end;
end;

function TAIRobotDriver.Connect: Boolean;
var Err: string; L: TStringList;
begin
  Result := False;
  ClearError;
  if State <> rdsDisconnected then begin Result := True; Exit; end;
  L := TStringList.Create;
  try
    if not FModel.Validate(L) then begin SetError('Perfil invalido: ' + L[0]); Exit; end;
  finally L.Free; end;
  if not DoConnect(Err) then begin SetError(Err); Exit; end;
  SetState(rdsConnected);
  Result := True;
end;

procedure TAIRobotDriver.Disconnect;
begin
  if State = rdsDisconnected then Exit;
  Stop;
  if State in [rdsEnabled, rdsMoving, rdsPaused] then DoDisable;
  DoDisconnect;
  FLock.Enter;
  try FAuthorized := False; FAuthorizedBy := ''; finally FLock.Leave; end;
  SetState(rdsDisconnected);
end;

procedure TAIRobotDriver.AuthorizePhysicalMotion(const AOperator: string);
begin
  FLock.Enter;
  try
    FAuthorized := Trim(AOperator) <> '';
    if FAuthorized then FAuthorizedBy := Trim(AOperator) else FAuthorizedBy := '';
  finally FLock.Leave; end;
end;

procedure TAIRobotDriver.RevokeAuthorization;
begin
  FLock.Enter;
  try FAuthorized := False; FAuthorizedBy := ''; finally FLock.Leave; end;
  if not Simulated and (State in [rdsEnabled, rdsMoving, rdsPaused]) then Disable;
end;

function TAIRobotDriver.Enable: Boolean;
var Err: string; Auth: Boolean;
begin
  Result := False;
  ClearError;
  case State of
    rdsEnabled, rdsMoving, rdsPaused: Exit(True);
    rdsDisconnected: begin SetError('Robo desconectado'); Exit; end;
    rdsFault: begin SetError('Robo em falha: ' + FaultMessage + ' (use ResetFault)'); Exit; end;
  end;
  if not Simulated then
  begin
    FLock.Enter;
    try Auth := FAuthorized; finally FLock.Leave; end;
    if FModel.AllowedMode <> ramPhysicalAllowed then
    begin SetError('Perfil permite apenas simulacao; movimento fisico bloqueado'); Exit; end;
    if not Auth then
    begin SetError('Movimento fisico sem autorizacao do operador'); Exit; end;
  end;
  if not DoEnable(Err) then begin SetError(Err); Exit; end;
  SetState(rdsEnabled);
  Result := True;
end;

procedure TAIRobotDriver.Disable;
begin
  if not (State in [rdsEnabled, rdsMoving, rdsPaused]) then Exit;
  Stop;
  DoDisable;
  SetState(rdsConnected);
end;

function TAIRobotDriver.MoveJoints(const ATarget: TAIRobotJointValues; ASpeedFraction: Double): Int64;
var Msg, Err: string; C: TAIRobotCommandInfo;
begin
  ClearError;
  if not Supports(rcJointMove) then Exit(Reject(rckMoveJoints, 'Movimento de juntas nao suportado por este robo/driver'));
  case State of
    rdsDisconnected: Exit(Reject(rckMoveJoints, 'Robo desconectado'));
    rdsConnected: Exit(Reject(rckMoveJoints, 'Robo nao habilitado'));
    rdsMoving, rdsPaused: Exit(Reject(rckMoveJoints, 'Ja existe um movimento em andamento'));
    rdsFault: Exit(Reject(rckMoveJoints, 'Robo em falha: ' + FaultMessage));
  end;
  if not Supports(rcSpeedControl) and (ASpeedFraction <> 1) then ASpeedFraction := 1;
  if not TAIRobotSafety.CheckMoveJoints(FModel, ATarget, ASpeedFraction, Msg) then
    Exit(Reject(rckMoveJoints, Msg));
  C := Default(TAIRobotCommandInfo);
  C.Kind := rckMoveJoints; C.Status := rcsQueued; C.Target := Copy(ATarget); C.SpeedFraction := ASpeedFraction;
  FLock.Enter;
  try
    Result := AddCommand(C); C.Id := Result; FActiveId := Result;
  finally FLock.Leave; end;
  SetState(rdsMoving);
  Post(pkCommand, C, '');
  if not DoSendMoveJoints(C, Err) then
  begin
    SetError(Err);
    FinishCommand(Result, rcsFailed, Err);
  end;
end;

function TAIRobotDriver.SetGripper(AValue: Double): Int64;
var Msg, Err: string; C: TAIRobotCommandInfo;
begin
  ClearError;
  if not Supports(rcGripper) then Exit(Reject(rckGripper, 'Garra nao suportada por este robo/driver'));
  if State <> rdsEnabled then Exit(Reject(rckGripper, 'Garra so com o robo habilitado e parado'));
  if not TAIRobotSafety.CheckGripper(FModel, AValue, Msg) then Exit(Reject(rckGripper, Msg));
  C := Default(TAIRobotCommandInfo);
  C.Kind := rckGripper; C.Status := rcsQueued; C.GripperValue := AValue; C.SpeedFraction := 1;
  FLock.Enter;
  try Result := AddCommand(C); C.Id := Result; FActiveId := Result; finally FLock.Leave; end;
  SetState(rdsMoving);
  Post(pkCommand, C, '');
  if not DoSendGripper(C, Err) then
  begin
    SetError(Err);
    FinishCommand(Result, rcsFailed, Err);
  end;
end;

procedure TAIRobotDriver.Stop;
var Active: Int64;
begin
  if State = rdsDisconnected then Exit;
  DoStop;
  Active := ActiveCommandId;
  if Active <> 0 then FinishCommand(Active, rcsCancelled, 'Parado pelo operador');
  if State in [rdsMoving, rdsPaused] then SetState(rdsEnabled);
end;

function TAIRobotDriver.Pause: Boolean;
var Err: string;
begin
  Result := False;
  if not Supports(rcPause) then begin SetError('Pausa nao suportada'); Exit; end;
  if State <> rdsMoving then begin SetError('Nada em movimento para pausar'); Exit; end;
  Result := DoPause(Err);
  if Result then SetState(rdsPaused) else SetError(Err);
end;

function TAIRobotDriver.Resume: Boolean;
var Err: string;
begin
  Result := False;
  if State <> rdsPaused then begin SetError('Robo nao esta pausado'); Exit; end;
  Result := DoResume(Err);
  if Result then SetState(rdsMoving) else SetError(Err);
end;

function TAIRobotDriver.ResetFault: Boolean;
begin
  Result := State = rdsFault;
  if not Result then Exit;
  FLock.Enter;
  try FFaultMessage := ''; finally FLock.Leave; end;
  { volta desabilitado: o operador habilita de novo }
  DoDisable;
  SetState(rdsConnected);
end;

function TAIRobotDriver.CommandInfo(AId: Int64; out AInfo: TAIRobotCommandInfo): Boolean;
var I: Integer;
begin
  FLock.Enter;
  try
    I := IndexOfCommand(AId);
    Result := I >= 0;
    if Result then AInfo := FCommands[I] else AInfo := Default(TAIRobotCommandInfo);
  finally FLock.Leave; end;
end;

function TAIRobotDriver.CommandStatus(AId: Int64): TAIRobotCommandStatus;
var C: TAIRobotCommandInfo;
begin
  if CommandInfo(AId, C) then Result := C.Status else Result := rcsRejected;
end;

function TAIRobotDriver.WaitCommand(AId: Int64; ATimeoutMs: Integer): TAIRobotCommandStatus;
var T0: QWord;
begin
  T0 := GetTickCount64;
  repeat
    if GetCurrentThreadId = MainThreadID then CheckSynchronize(0);
    Result := CommandStatus(AId);
    if Result in [rcsCompleted, rcsRejected, rcsFailed, rcsCancelled] then Exit;
    Sleep(2);
  until GetTickCount64 - T0 >= QWord(ATimeoutMs);
end;

function TAIRobotDriver.Capabilities: TAIRobotCapabilities;
begin
  Result := FModel.Capabilities * DriverCapabilities;
end;

function TAIRobotDriver.Supports(ACapability: TAIRobotCapability): Boolean;
begin
  Result := ACapability in Capabilities;
end;

function TAIRobotDriver.JointPositions: TAIRobotJointValues;
begin
  FLock.Enter;
  try Result := Copy(FPositions); finally FLock.Leave; end;
end;

function TAIRobotDriver.PositionSource: TAIRobotPositionSource;
begin
  FLock.Enter;
  try Result := FPositionSource; finally FLock.Leave; end;
end;

function TAIRobotDriver.GripperValue: Double;
begin
  FLock.Enter;
  try Result := FGripperValue; finally FLock.Leave; end;
end;

function TAIRobotDriver.State: TAIRobotDriverState;
begin
  FLock.Enter;
  try Result := FState; finally FLock.Leave; end;
end;

function TAIRobotDriver.FaultMessage: string;
begin
  FLock.Enter;
  try Result := FFaultMessage; finally FLock.Leave; end;
end;

function TAIRobotDriver.Simulated: Boolean;
begin
  Result := IsSimulated;
end;

end.

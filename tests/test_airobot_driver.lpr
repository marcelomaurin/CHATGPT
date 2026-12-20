program test_airobot_driver;
{ Contrato TAIRobotDriver com o driver de teste: registro, habilitacao,
  rejeicao antes da transmissao, confirmacao x conclusao, pausa, parada,
  perda de comunicacao, garra e autorizacao para movimento fisico. }
{$mode objfpc}{$H+}
uses {$IFDEF UNIX}cthreads,{$ENDIF} Classes, SysUtils, Math, airobot_model, airobot_driver, airobot_fakedriver;

type
  { driver "fisico" de mentira: so para testar a autorizacao }
  TPhysicalProbe = class(TAIRobotDriver)
  protected
    function DriverCapabilities: TAIRobotCapabilities; override;
    function IsSimulated: Boolean; override;
    function DoConnect(out AError: string): Boolean; override;
    procedure DoDisconnect; override;
    function DoSendMoveJoints(const ACommand: TAIRobotCommandInfo; out AError: string): Boolean; override;
    procedure DoStop; override;
  end;

  TRecorder = class
    Events: TStringList;
    Lock: TRTLCriticalSection;
    constructor Create;
    destructor Destroy; override;
    procedure OnCommand(Sender: TObject; const C: TAIRobotCommandInfo);
    procedure OnFault(Sender: TObject; const AMessage: string);
  end;

var Passed: Integer;

function TPhysicalProbe.DriverCapabilities: TAIRobotCapabilities; begin Result := [rcJointMove, rcStop]; end;
function TPhysicalProbe.IsSimulated: Boolean; begin Result := False; end;
function TPhysicalProbe.DoConnect(out AError: string): Boolean; begin AError := ''; Result := True; end;
procedure TPhysicalProbe.DoDisconnect; begin end;
function TPhysicalProbe.DoSendMoveJoints(const ACommand: TAIRobotCommandInfo; out AError: string): Boolean;
begin AError := 'nao usado'; Result := False; end;
procedure TPhysicalProbe.DoStop; begin end;

constructor TRecorder.Create; begin Events := TStringList.Create; InitCriticalSection(Lock); end;
destructor TRecorder.Destroy; begin Events.Free; DoneCriticalSection(Lock); inherited; end;
procedure TRecorder.OnCommand(Sender: TObject; const C: TAIRobotCommandInfo);
begin
  EnterCriticalSection(Lock);
  try Events.Add(Format('%d:%s', [C.Id, RobotCommandStatusToStr(C.Status)])); finally LeaveCriticalSection(Lock); end;
end;
procedure TRecorder.OnFault(Sender: TObject; const AMessage: string);
begin
  EnterCriticalSection(Lock);
  try Events.Add('falha:' + AMessage); finally LeaveCriticalSection(Lock); end;
end;

procedure Check(B: Boolean; const Msg: string);
begin
  if not B then begin Writeln('FAIL: ', Msg); Halt(1); end;
  Inc(Passed);
end;

function Q(const V: array of Double): TAIRobotJointValues;
var I: Integer;
begin
  SetLength(Result, Length(V));
  for I := 0 to High(V) do Result[I] := V[I];
end;

function MakeModel: TAIRobotModel;
begin
  Result := TAIRobotModel.Create;
  Result.Id := 'teste.braco3'; Result.ModelName := 'Braco de teste';
  Result.AddJoint('Base', jkRevolute, Vec3(0, 0, 1), Vec3(0, 0, 50), -90, 90, 0, 180);
  Result.AddJoint('Ombro', jkRevolute, Vec3(0, 1, 0), Vec3(0, 0, 0), 0, 120, 0, 180);
  Result.AddJoint('Elevador', jkPrismatic, Vec3(0, 0, 1), Vec3(100, 0, 0), 0, 50, 0, 200);
  Result.Gripper.Present := True; Result.Gripper.Kind := 'pinca';
  Result.Gripper.MinValue := 0; Result.Gripper.MaxValue := 30;
  Result.Capabilities := [rcJointMove, rcGripper, rcSpeedControl, rcPause, rcStop, rcTelemetry];
end;

procedure TestRegistry;
var L: TStringList; D: TAIRobotDriver;
begin
  L := TStringList.Create;
  try
    ListRobotDrivers(L);
    Check(L.IndexOf('fake') >= 0, 'registro: driver de teste registrado');
    Check(RobotDriverDescription('fake') <> '', 'registro: descricao');
    Check(CreateRobotDriver('nao_existe', nil) = nil, 'registro: desconhecido devolve nil');
    D := CreateRobotDriver('FAKE', nil);
    Check(D is TAIRobotFakeDriver, 'registro: cria pelo identificador');
    D.Free;
  finally L.Free; end;
end;

procedure TestFlow;
var D: TAIRobotFakeDriver; M: TAIRobotModel; R: TRecorder; Id, Id2: Int64; C: TAIRobotCommandInfo;
  P: TAIRobotJointValues; IAcc, IDone: Integer;
begin
  M := MakeModel; R := TRecorder.Create;
  D := TAIRobotFakeDriver.Create(nil);
  try
    D.EventMode := remDirect;
    D.OnCommand := @R.OnCommand; D.OnFault := @R.OnFault;
    Check(D.SetModel(M), 'fluxo: perfil');
    Check(D.Simulated, 'fluxo: driver de teste e simulado');
    Id := D.MoveJoints(Q([10, 10, 10]));
    Check(D.CommandStatus(Id) = rcsRejected, 'fluxo: desconectado rejeita');
    Check(D.Connect and (D.State = rdsConnected), 'fluxo: conecta');
    Id := D.MoveJoints(Q([10, 10, 10]));
    Check((D.CommandStatus(Id) = rcsRejected) and (Pos('habilitado', D.LastError) > 0), 'fluxo: sem habilitar rejeita');
    Check(D.Enable and (D.State = rdsEnabled), 'fluxo: habilita');
    Id := D.MoveJoints(Q([10, 130, 10]));
    Check(D.CommandStatus(Id) = rcsRejected, 'fluxo: fora do limite rejeita');
    Check(D.CommandInfo(Id, C) and (Pos('Ombro', C.Message) > 0), 'fluxo: mensagem cita a junta');
    Id := D.MoveJoints(Q([10, 10, 10]), 1.5);
    Check(D.CommandStatus(Id) = rcsRejected, 'fluxo: velocidade acima de 100% rejeita');
    Check(D.Transmissions = 0, 'fluxo: nada rejeitado chegou ao equipamento');
    D.AckDelayMs := 30;
    Id := D.MoveJoints(Q([45, 60, 25]), 1);
    Check(D.State = rdsMoving, 'fluxo: em movimento');
    Id2 := D.MoveJoints(Q([0, 0, 0]));
    Check(D.CommandStatus(Id2) = rcsRejected, 'fluxo: um movimento por vez');
    Check(D.WaitCommand(Id, 3000) = rcsCompleted, 'fluxo: conclui');
    P := D.JointPositions;
    Check((Abs(P[0] - 45) < 1e-9) and (Abs(P[1] - 60) < 1e-9) and (Abs(P[2] - 25) < 1e-9), 'fluxo: chegou ao alvo');
    Check(D.PositionSource = rpsCommanded, 'fluxo: posicao declarada como comandada');
    Check(D.State = rdsEnabled, 'fluxo: volta a habilitado');
    IAcc := R.Events.IndexOf(Format('%d:recebido', [Id]));
    IDone := R.Events.IndexOf(Format('%d:concluido', [Id]));
    Check((IAcc >= 0) and (IDone > IAcc), 'fluxo: confirmacao antes da conclusao: ' + R.Events.CommaText);
    Check(D.Transmissions = 1, 'fluxo: uma transmissao');
    { pausa e retomada }
    Id := D.MoveJoints(Q([-45, 0, 0]), 0.2);
    Sleep(150);
    Check(D.Pause and (D.State = rdsPaused), 'pausa: pausa');
    P := D.JointPositions; Sleep(120);
    Check(Abs(D.JointPositions[0] - P[0]) < 1e-9, 'pausa: posicao parada');
    Check(D.Resume, 'pausa: retoma');
    Check(D.WaitCommand(Id, 5000) = rcsCompleted, 'pausa: conclui depois de retomar');
    { parada no meio }
    Id := D.MoveJoints(Q([45, 0, 0]), 0.1);
    Sleep(100);
    D.Stop;
    Check(D.CommandStatus(Id) = rcsCancelled, 'parada: comando cancelado');
    P := D.JointPositions;
    Check((P[0] > -45) and (P[0] < 45), 'parada: ficou no meio do caminho');
    Sleep(80);
    Check(Abs(D.JointPositions[0] - P[0]) < 1e-9, 'parada: nao continua andando');
    Check(D.State = rdsEnabled, 'parada: continua habilitado');
    { garra }
    Id := D.SetGripper(40);
    Check(D.CommandStatus(Id) = rcsRejected, 'garra: fora do curso rejeita');
    Id := D.SetGripper(12);
    Check((D.WaitCommand(Id, 2000) = rcsCompleted) and (Abs(D.GripperValue - 12) < 1e-9), 'garra: abre 12');
    { perda de comunicacao }
    Id := D.MoveJoints(Q([0, 0, 0]), 0.05);
    Sleep(50);
    D.SimulateLinkLoss;
    Check(D.CommandStatus(Id) = rcsFailed, 'link: comando ativo falha');
    Check(D.State = rdsFault, 'link: robo em falha');
    Check(R.Events.IndexOf('falha:Perda de comunicacao com o robo') >= 0, 'link: evento de falha');
    Id := D.MoveJoints(Q([0, 0, 0]));
    Check(D.CommandStatus(Id) = rcsRejected, 'link: em falha rejeita');
    Check(not D.Enable, 'link: nao habilita em falha');
    Check(D.ResetFault and (D.State = rdsConnected), 'link: reconhecer falha volta desabilitado');
    D.Disconnect;
    Check(D.State = rdsDisconnected, 'fluxo: desconecta');
    { capacidade ausente no perfil }
    M.Capabilities := M.Capabilities - [rcGripper];
    Check(D.SetModel(M) and D.Connect and D.Enable, 'capacidade: reconecta');
    Id := D.SetGripper(5);
    Check((D.CommandStatus(Id) = rcsRejected) and (Pos('nao suportada', D.LastError) > 0), 'capacidade: garra recusada');
    Check(not D.Supports(rcGripper) and D.Supports(rcJointMove), 'capacidade: intersecao perfil x driver');
    Check(not D.Supports(rcCartesianMove), 'capacidade: cartesiano nao e fingido');
    D.Disconnect;
  finally D.Free; R.Free; M.Free; end;
end;

procedure TestPhysicalAuthorization;
var D: TPhysicalProbe; M: TAIRobotModel;
begin
  M := MakeModel; D := TPhysicalProbe.Create(nil);
  try
    D.EventMode := remDirect;
    D.SetModel(M);
    Check(D.Connect, 'fisico: conecta');
    Check(not D.Enable and (Pos('simulacao', D.LastError) > 0), 'fisico: perfil so de simulacao bloqueia');
    D.Disconnect;
    M.AllowedMode := ramPhysicalAllowed;
    D.SetModel(M); D.Connect;
    Check(not D.Enable and (Pos('autorizacao', D.LastError) > 0), 'fisico: sem autorizacao bloqueia');
    D.AuthorizePhysicalMotion('Marcelo');
    Check(D.Enable and (D.AuthorizedBy = 'Marcelo'), 'fisico: autorizado habilita');
    D.RevokeAuthorization;
    Check(D.State = rdsConnected, 'fisico: revogar desabilita');
    D.AuthorizePhysicalMotion('Marcelo');
    D.Disconnect;
    D.Connect;
    Check(not D.Enable, 'fisico: autorizacao nao sobrevive a reconexao');
    D.Disconnect;
  finally D.Free; M.Free; end;
end;

procedure TestQueuedEvents;
var D: TAIRobotFakeDriver; M: TAIRobotModel; R: TRecorder; Id: Int64;
begin
  M := MakeModel; R := TRecorder.Create; D := TAIRobotFakeDriver.Create(nil);
  try
    D.OnCommand := @R.OnCommand;
    D.SetModel(M); D.Connect; D.Enable;
    Id := D.MoveJoints(Q([5, 5, 5]), 1);
    Check(D.WaitCommand(Id, 3000) = rcsCompleted, 'fila: conclui');
    CheckSynchronize(0);
    Check(R.Events.IndexOf(Format('%d:concluido', [Id])) >= 0, 'fila: evento entregue na linha principal');
    D.Disconnect;
  finally D.Free; R.Free; M.Free; end;
end;

begin
  TestRegistry;
  TestFlow;
  TestPhysicalAuthorization;
  TestQueuedEvents;
  Writeln('PASS: ', Passed, ' contrato de driver de robo');
end.

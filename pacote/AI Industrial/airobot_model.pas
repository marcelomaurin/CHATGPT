unit airobot_model;
{ TAIRobotModel
  -------------
  Modelo de robo sem interface grafica (pode ser usado em servicos, testes e
  no MultiArm): cadeia de juntas rotativas ou prismaticas, limites de posicao,
  velocidade e aceleracao, ferramenta (TCP), comunicacao, capacidades e
  cinematica direta. Perfil JSON versionado ("CHATGPT.RobotProfile").

  Convencoes
  - Unidades na interface: milimetros e graus (velocidade em mm/s ou graus/s).
  - Cada junta tem um referencial. O referencial da junta i nasce no da junta
    anterior deslocado por Offset (no referencial anterior) e, em seguida,
    gira em torno de Axis pelo valor da junta (rotativa) ou anda ao longo de
    Axis pelo valor da junta (prismatica). O TCP fica em TcpOffset no
    referencial da ultima junta.
  - A base do robo fica em BaseOffset no referencial do mundo, com BaseYawDeg
    de giro em torno de Z.

  O componente grafico TAI_Arm_robot continua igual; ImportArmRobotJSON le os
  nomes, tipos, limites e posicoes iniciais do formato dele (a geometria do
  formato antigo nao e convertida: ver Warnings). }
{$mode objfpc}{$H+}
interface
uses Classes, SysUtils, Math, fpjson, jsonparser;

const
  AI_ROBOT_PROFILE_FORMAT = 'CHATGPT.RobotProfile';
  AI_ROBOT_PROFILE_VERSION = 1;

type
  TAIRobotVec3 = record
    X, Y, Z: Double;
  end;

  { pose rigida: posicao (mm) + matriz de rotacao (colunas = eixos X, Y, Z) }
  TAIRobotPose = record
    P: TAIRobotVec3;
    R: array[0..2, 0..2] of Double;
  end;
  TAIRobotPoses = array of TAIRobotPose;
  TAIRobotJointValues = array of Double;

  TAIRobotKind = (rkArticulated, rkSCARA, rkCartesian, rkCylindrical, rkPolar, rkDelta);
  TAIRobotJointKind = (jkRevolute, jkPrismatic);

  TAIRobotCapability = (rcJointMove, rcCartesianMove, rcGripper, rcDigitalIO, rcPositionFeedback,
    rcSpeedControl, rcPause, rcStop, rcTelemetry, rcTeachMode);
  TAIRobotCapabilities = set of TAIRobotCapability;

  { onde a ligacao fisica pode chegar: so simulacao ou tambem o equipamento }
  TAIRobotAllowedMode = (ramSimulationOnly, ramPhysicalAllowed);

  TAIRobotJointDef = record
    Name: string;
    Kind: TAIRobotJointKind;
    Axis: TAIRobotVec3;          // no referencial da junta anterior
    Offset: TAIRobotVec3;        // mm, no referencial da junta anterior
    MinValue, MaxValue: Double;  // graus ou mm
    HomeValue: Double;
    MaxVelocity: Double;         // graus/s ou mm/s (0 = nao informado)
    MaxAcceleration: Double;     // graus/s2 ou mm/s2 (0 = nao informado)
  end;
  TAIRobotJointDefs = array of TAIRobotJointDef;

  TAIRobotGripperDef = record
    Present: Boolean;
    Kind: string;                // pinca, garra, ventosa, ...
    MinValue, MaxValue: Double;  // curso (mm ou graus) fechada..aberta
  end;

  TAIRobotCommunication = record
    Protocol: string;            // ex.: doctor-moveservo, urscript, rws, fake
    Transport: string;           // serial, tcp, udp, http, none
    Host: string;
    Port: Integer;
    SerialPort: string;
    BaudRate: Integer;
    ControllerFirmware: string;
    ProtocolVersion: string;
  end;

  TAIRobotModel = class
  private
    FJoints: TAIRobotJointDefs;
    FWarnings: TStringList;
    function GetJoint(Index: Integer): TAIRobotJointDef;
    procedure SetJoint(Index: Integer; const AValue: TAIRobotJointDef);
  public
    Id: string;                  // estavel, ex.: doctor.robo01
    Manufacturer, ModelName, Description: string;
    Kind: TAIRobotKind;
    Collaborative: Boolean;      // cobot: categoria de aplicacao, nao de cinematica
    BaseOffset: TAIRobotVec3;
    BaseYawDeg: Double;
    TcpOffset: TAIRobotVec3;
    Gripper: TAIRobotGripperDef;
    Communication: TAIRobotCommunication;
    Capabilities: TAIRobotCapabilities;
    AllowedMode: TAIRobotAllowedMode;
    constructor Create;
    destructor Destroy; override;
    procedure Clear;
    function AddJoint(const AName: string; AKind: TAIRobotJointKind; const AAxis, AOffset: TAIRobotVec3;
      AMin, AMax: Double; AHome: Double = 0; AMaxVelocity: Double = 0; AMaxAcceleration: Double = 0): Integer;
    function JointCount: Integer;
    function IndexOfJoint(const AName: string): Integer;
    function HomePosition: TAIRobotJointValues;
    { referencial de cada junta (ja com o valor aplicado) e do TCP no ultimo item }
    function JointFrames(const Q: TAIRobotJointValues): TAIRobotPoses;
    function ForwardKinematics(const Q: TAIRobotJointValues): TAIRobotPose;
    function WithinLimits(const Q: TAIRobotJointValues; out AMessage: string): Boolean;
    { erros de configuracao (lista vazia = modelo valido) }
    function Validate(AErrors: TStrings): Boolean;
    function ToJSON: string;
    procedure SaveToFile(const AFileName: string);
    { False com AError se o formato ou a versao nao forem reconhecidos }
    function LoadFromJSON(const AJSON: string; out AError: string): Boolean;
    function LoadFromFile(const AFileName: string; out AError: string): Boolean;
    function ImportArmRobotJSON(const AJSON: string; out AError: string): Boolean;
    procedure Assign(ASource: TAIRobotModel);
    property Joints[Index: Integer]: TAIRobotJointDef read GetJoint write SetJoint;
    { avisos da ultima importacao/carga (nao impedem o uso) }
    property Warnings: TStringList read FWarnings;
  end;

function Vec3(X, Y, Z: Double): TAIRobotVec3;
function IdentityPose: TAIRobotPose;
function PoseMultiply(const A, B: TAIRobotPose): TAIRobotPose;
function PoseTransformPoint(const A: TAIRobotPose; const V: TAIRobotVec3): TAIRobotVec3;
function PoseInverse(const A: TAIRobotPose): TAIRobotPose;
function PoseTranslation(const V: TAIRobotVec3): TAIRobotPose;
function PoseRotation(const Axis: TAIRobotVec3; AngleDeg: Double): TAIRobotPose;

function RobotKindToStr(K: TAIRobotKind): string;
function StrToRobotKind(const S: string; out K: TAIRobotKind): Boolean;
function RobotCapabilityToStr(C: TAIRobotCapability): string;
function StrToRobotCapability(const S: string; out C: TAIRobotCapability): Boolean;

const
  AI_ROBOT_KIND_NAMES: array[TAIRobotKind] of string =
    ('articulated', 'scara', 'cartesian', 'cylindrical', 'polar', 'delta');
  AI_ROBOT_CAPABILITY_NAMES: array[TAIRobotCapability] of string =
    ('joint_move', 'cartesian_move', 'gripper', 'digital_io', 'position_feedback',
     'speed_control', 'pause', 'stop', 'telemetry', 'teach_mode');

implementation

function Vec3(X, Y, Z: Double): TAIRobotVec3;
begin
  Result.X := X; Result.Y := Y; Result.Z := Z;
end;

function IdentityPose: TAIRobotPose;
var I, J: Integer;
begin
  Result.P := Vec3(0, 0, 0);
  for I := 0 to 2 do for J := 0 to 2 do Result.R[I, J] := Ord(I = J);
end;

function PoseMultiply(const A, B: TAIRobotPose): TAIRobotPose;
var I, J, K: Integer; S: Double;
begin
  for I := 0 to 2 do
    for J := 0 to 2 do
    begin
      S := 0;
      for K := 0 to 2 do S := S + A.R[I, K] * B.R[K, J];
      Result.R[I, J] := S;
    end;
  Result.P := PoseTransformPoint(A, B.P);
end;

function PoseTransformPoint(const A: TAIRobotPose; const V: TAIRobotVec3): TAIRobotVec3;
begin
  Result.X := A.R[0, 0] * V.X + A.R[0, 1] * V.Y + A.R[0, 2] * V.Z + A.P.X;
  Result.Y := A.R[1, 0] * V.X + A.R[1, 1] * V.Y + A.R[1, 2] * V.Z + A.P.Y;
  Result.Z := A.R[2, 0] * V.X + A.R[2, 1] * V.Y + A.R[2, 2] * V.Z + A.P.Z;
end;

function PoseInverse(const A: TAIRobotPose): TAIRobotPose;
var I, J: Integer;
begin
  for I := 0 to 2 do for J := 0 to 2 do Result.R[I, J] := A.R[J, I];
  Result.P.X := -(Result.R[0, 0] * A.P.X + Result.R[0, 1] * A.P.Y + Result.R[0, 2] * A.P.Z);
  Result.P.Y := -(Result.R[1, 0] * A.P.X + Result.R[1, 1] * A.P.Y + Result.R[1, 2] * A.P.Z);
  Result.P.Z := -(Result.R[2, 0] * A.P.X + Result.R[2, 1] * A.P.Y + Result.R[2, 2] * A.P.Z);
end;

function PoseTranslation(const V: TAIRobotVec3): TAIRobotPose;
begin
  Result := IdentityPose; Result.P := V;
end;

function Normalized(const V: TAIRobotVec3; out Len: Double): TAIRobotVec3;
begin
  Len := Sqrt(V.X * V.X + V.Y * V.Y + V.Z * V.Z);
  if Len > 0 then Result := Vec3(V.X / Len, V.Y / Len, V.Z / Len) else Result := V;
end;

function PoseRotation(const Axis: TAIRobotVec3; AngleDeg: Double): TAIRobotPose;
var U: TAIRobotVec3; L, C, S, T: Double;
begin
  Result := IdentityPose;
  U := Normalized(Axis, L);
  if L <= 0 then Exit;
  C := Cos(DegToRad(AngleDeg)); S := Sin(DegToRad(AngleDeg)); T := 1 - C;
  Result.R[0, 0] := T * U.X * U.X + C;       Result.R[0, 1] := T * U.X * U.Y - S * U.Z; Result.R[0, 2] := T * U.X * U.Z + S * U.Y;
  Result.R[1, 0] := T * U.X * U.Y + S * U.Z; Result.R[1, 1] := T * U.Y * U.Y + C;       Result.R[1, 2] := T * U.Y * U.Z - S * U.X;
  Result.R[2, 0] := T * U.X * U.Z - S * U.Y; Result.R[2, 1] := T * U.Y * U.Z + S * U.X; Result.R[2, 2] := T * U.Z * U.Z + C;
end;

function RobotKindToStr(K: TAIRobotKind): string;
begin
  Result := AI_ROBOT_KIND_NAMES[K];
end;

function StrToRobotKind(const S: string; out K: TAIRobotKind): Boolean;
var I: TAIRobotKind;
begin
  for I := Low(I) to High(I) do
    if SameText(S, AI_ROBOT_KIND_NAMES[I]) then begin K := I; Exit(True); end;
  K := rkArticulated; Result := False;
end;

function RobotCapabilityToStr(C: TAIRobotCapability): string;
begin
  Result := AI_ROBOT_CAPABILITY_NAMES[C];
end;

function StrToRobotCapability(const S: string; out C: TAIRobotCapability): Boolean;
var I: TAIRobotCapability;
begin
  for I := Low(I) to High(I) do
    if SameText(S, AI_ROBOT_CAPABILITY_NAMES[I]) then begin C := I; Exit(True); end;
  C := rcJointMove; Result := False;
end;

{ TAIRobotModel }

constructor TAIRobotModel.Create;
begin
  inherited Create;
  FWarnings := TStringList.Create;
  Clear;
end;

destructor TAIRobotModel.Destroy;
begin
  FWarnings.Free;
  inherited Destroy;
end;

procedure TAIRobotModel.Clear;
begin
  SetLength(FJoints, 0);
  FWarnings.Clear;
  Id := ''; Manufacturer := ''; ModelName := ''; Description := '';
  Kind := rkArticulated; Collaborative := False;
  BaseOffset := Vec3(0, 0, 0); BaseYawDeg := 0; TcpOffset := Vec3(0, 0, 0);
  Gripper := Default(TAIRobotGripperDef);
  Communication := Default(TAIRobotCommunication);
  Capabilities := [rcJointMove, rcStop];
  AllowedMode := ramSimulationOnly;
end;

function TAIRobotModel.GetJoint(Index: Integer): TAIRobotJointDef;
begin
  Result := FJoints[Index];
end;

procedure TAIRobotModel.SetJoint(Index: Integer; const AValue: TAIRobotJointDef);
begin
  FJoints[Index] := AValue;
end;

function TAIRobotModel.AddJoint(const AName: string; AKind: TAIRobotJointKind; const AAxis,
  AOffset: TAIRobotVec3; AMin, AMax: Double; AHome: Double; AMaxVelocity: Double; AMaxAcceleration: Double): Integer;
begin
  Result := Length(FJoints);
  SetLength(FJoints, Result + 1);
  FJoints[Result].Name := AName; FJoints[Result].Kind := AKind;
  FJoints[Result].Axis := AAxis; FJoints[Result].Offset := AOffset;
  FJoints[Result].MinValue := AMin; FJoints[Result].MaxValue := AMax;
  FJoints[Result].HomeValue := AHome;
  FJoints[Result].MaxVelocity := AMaxVelocity; FJoints[Result].MaxAcceleration := AMaxAcceleration;
end;

function TAIRobotModel.JointCount: Integer;
begin
  Result := Length(FJoints);
end;

function TAIRobotModel.IndexOfJoint(const AName: string): Integer;
var I: Integer;
begin
  for I := 0 to High(FJoints) do
    if SameText(FJoints[I].Name, AName) then Exit(I);
  Result := -1;
end;

function TAIRobotModel.HomePosition: TAIRobotJointValues;
var I: Integer;
begin
  SetLength(Result, Length(FJoints));
  for I := 0 to High(FJoints) do Result[I] := FJoints[I].HomeValue;
end;

function TAIRobotModel.JointFrames(const Q: TAIRobotJointValues): TAIRobotPoses;
var I: Integer; T: TAIRobotPose; U: TAIRobotVec3; L: Double;
begin
  if Length(Q) <> Length(FJoints) then
    raise Exception.CreateFmt('Esperados %d valores de junta, recebidos %d', [Length(FJoints), Length(Q)]);
  SetLength(Result, Length(FJoints) + 1);
  T := PoseMultiply(PoseTranslation(BaseOffset), PoseRotation(Vec3(0, 0, 1), BaseYawDeg));
  for I := 0 to High(FJoints) do
  begin
    T := PoseMultiply(T, PoseTranslation(FJoints[I].Offset));
    if FJoints[I].Kind = jkRevolute then
      T := PoseMultiply(T, PoseRotation(FJoints[I].Axis, Q[I]))
    else
    begin
      U := Normalized(FJoints[I].Axis, L);
      T := PoseMultiply(T, PoseTranslation(Vec3(U.X * Q[I], U.Y * Q[I], U.Z * Q[I])));
    end;
    Result[I] := T;
  end;
  Result[High(Result)] := PoseMultiply(T, PoseTranslation(TcpOffset));
end;

function TAIRobotModel.ForwardKinematics(const Q: TAIRobotJointValues): TAIRobotPose;
var F: TAIRobotPoses;
begin
  F := JointFrames(Q);
  Result := F[High(F)];
end;

function TAIRobotModel.WithinLimits(const Q: TAIRobotJointValues; out AMessage: string): Boolean;
var I: Integer;
begin
  AMessage := '';
  if Length(Q) <> Length(FJoints) then
  begin
    AMessage := Format('Esperados %d valores de junta, recebidos %d', [Length(FJoints), Length(Q)]);
    Exit(False);
  end;
  for I := 0 to High(Q) do
  begin
    if IsNan(Q[I]) or IsInfinite(Q[I]) then
    begin
      AMessage := Format('Junta %s: valor invalido', [FJoints[I].Name]);
      Exit(False);
    end;
    if (Q[I] < FJoints[I].MinValue - 1e-9) or (Q[I] > FJoints[I].MaxValue + 1e-9) then
    begin
      AMessage := Format('Junta %s: %.3f fora do limite %.3f..%.3f',
        [FJoints[I].Name, Q[I], FJoints[I].MinValue, FJoints[I].MaxValue]);
      Exit(False);
    end;
  end;
  Result := True;
end;

function TAIRobotModel.Validate(AErrors: TStrings): Boolean;
var I, K: Integer; L: Double;
begin
  AErrors.Clear;
  if Trim(Id) = '' then AErrors.Add('Perfil sem identificador (id)');
  if Length(FJoints) = 0 then AErrors.Add('Robo sem juntas');
  for I := 0 to High(FJoints) do
  begin
    if Trim(FJoints[I].Name) = '' then AErrors.Add(Format('Junta %d sem nome', [I]));
    for K := 0 to I - 1 do
      if SameText(FJoints[K].Name, FJoints[I].Name) then AErrors.Add('Nome de junta repetido: ' + FJoints[I].Name);
    Normalized(FJoints[I].Axis, L);
    if L <= 1e-12 then AErrors.Add('Junta ' + FJoints[I].Name + ' sem eixo');
    if FJoints[I].MinValue > FJoints[I].MaxValue then AErrors.Add('Junta ' + FJoints[I].Name + ': limite minimo maior que o maximo');
    if (FJoints[I].HomeValue < FJoints[I].MinValue) or (FJoints[I].HomeValue > FJoints[I].MaxValue) then
      AErrors.Add('Junta ' + FJoints[I].Name + ': posicao inicial fora dos limites');
    if (FJoints[I].MaxVelocity < 0) or (FJoints[I].MaxAcceleration < 0) then
      AErrors.Add('Junta ' + FJoints[I].Name + ': velocidade ou aceleracao negativa');
  end;
  if Gripper.Present and (Gripper.MinValue > Gripper.MaxValue) then AErrors.Add('Garra: curso minimo maior que o maximo');
  if (rcGripper in Capabilities) and not Gripper.Present then AErrors.Add('Capacidade de garra sem garra descrita');
  Result := AErrors.Count = 0;
end;

function VecJSON(const V: TAIRobotVec3): TJSONArray;
begin
  Result := TJSONArray.Create([V.X, V.Y, V.Z]);
end;

function JSONVec(O: TJSONObject; const Key: string; const Default: TAIRobotVec3): TAIRobotVec3;
var A: TJSONArray;
begin
  Result := Default;
  A := O.Get(Key, TJSONArray(nil));
  if (A <> nil) and (A.Count = 3) then
    Result := Vec3(A.Floats[0], A.Floats[1], A.Floats[2]);
end;

function TAIRobotModel.ToJSON: string;
var Root, J, Comm, G: TJSONObject; A, Caps: TJSONArray; I: Integer; C: TAIRobotCapability;
begin
  Root := TJSONObject.Create;
  try
    Root.Add('format', AI_ROBOT_PROFILE_FORMAT);
    Root.Add('schema_version', AI_ROBOT_PROFILE_VERSION);
    Root.Add('units', TJSONObject.Create(['length', 'mm', 'angle', 'deg']));
    Root.Add('id', Id);
    Root.Add('manufacturer', Manufacturer);
    Root.Add('model', ModelName);
    Root.Add('description', Description);
    Root.Add('kind', RobotKindToStr(Kind));
    Root.Add('collaborative', Collaborative);
    Root.Add('base_offset', VecJSON(BaseOffset));
    Root.Add('base_yaw_deg', BaseYawDeg);
    Root.Add('tcp_offset', VecJSON(TcpOffset));
    if AllowedMode = ramPhysicalAllowed then Root.Add('allowed_mode', 'physical')
    else Root.Add('allowed_mode', 'simulation');
    Caps := TJSONArray.Create;
    for C := Low(C) to High(C) do if C in Capabilities then Caps.Add(RobotCapabilityToStr(C));
    Root.Add('capabilities', Caps);
    Comm := TJSONObject.Create;
    Comm.Add('protocol', Communication.Protocol); Comm.Add('transport', Communication.Transport);
    Comm.Add('host', Communication.Host); Comm.Add('port', Communication.Port);
    Comm.Add('serial_port', Communication.SerialPort); Comm.Add('baud_rate', Communication.BaudRate);
    Comm.Add('controller_firmware', Communication.ControllerFirmware);
    Comm.Add('protocol_version', Communication.ProtocolVersion);
    Root.Add('communication', Comm);
    G := TJSONObject.Create;
    G.Add('present', Gripper.Present); G.Add('kind', Gripper.Kind);
    G.Add('min', Gripper.MinValue); G.Add('max', Gripper.MaxValue);
    Root.Add('gripper', G);
    A := TJSONArray.Create;
    for I := 0 to High(FJoints) do
    begin
      J := TJSONObject.Create;
      J.Add('name', FJoints[I].Name);
      if FJoints[I].Kind = jkRevolute then J.Add('type', 'revolute') else J.Add('type', 'prismatic');
      J.Add('axis', VecJSON(FJoints[I].Axis));
      J.Add('offset', VecJSON(FJoints[I].Offset));
      J.Add('min', FJoints[I].MinValue); J.Add('max', FJoints[I].MaxValue);
      J.Add('home', FJoints[I].HomeValue);
      J.Add('max_velocity', FJoints[I].MaxVelocity);
      J.Add('max_acceleration', FJoints[I].MaxAcceleration);
      A.Add(J);
    end;
    Root.Add('joints', A);
    Result := Root.FormatJSON;
  finally
    Root.Free;
  end;
end;

procedure TAIRobotModel.SaveToFile(const AFileName: string);
var L: TStringList;
begin
  L := TStringList.Create;
  try L.Text := ToJSON; L.SaveToFile(AFileName); finally L.Free; end;
end;

function TAIRobotModel.LoadFromJSON(const AJSON: string; out AError: string): Boolean;
var D: TJSONData; Root, J, Comm, G: TJSONObject; A: TJSONArray; I, V: Integer; T, S: string;
  C: TAIRobotCapability; NewModel: TAIRobotModel;
begin
  Result := False; AError := '';
  try
    D := GetJSON(AJSON);
  except on E: Exception do begin AError := 'JSON invalido: ' + E.Message; Exit; end; end;
  NewModel := TAIRobotModel.Create;
  try
    try
      if not (D is TJSONObject) then begin AError := 'Perfil deve ser um objeto JSON'; Exit; end;
      Root := TJSONObject(D);
      if Root.Get('format', '') <> AI_ROBOT_PROFILE_FORMAT then
      begin AError := 'Formato desconhecido (esperado ' + AI_ROBOT_PROFILE_FORMAT + ')'; Exit; end;
      V := Root.Get('schema_version', 0);
      if (V < 1) or (V > AI_ROBOT_PROFILE_VERSION) then
      begin AError := Format('Versao de perfil %d nao suportada (maxima %d)', [V, AI_ROBOT_PROFILE_VERSION]); Exit; end;
      NewModel.Id := Root.Get('id', '');
      NewModel.Manufacturer := Root.Get('manufacturer', '');
      NewModel.ModelName := Root.Get('model', '');
      NewModel.Description := Root.Get('description', '');
      if not StrToRobotKind(Root.Get('kind', 'articulated'), NewModel.Kind) then
      begin AError := 'Tipo de robo desconhecido: ' + Root.Get('kind', ''); Exit; end;
      NewModel.Collaborative := Root.Get('collaborative', False);
      NewModel.BaseOffset := JSONVec(Root, 'base_offset', Vec3(0, 0, 0));
      NewModel.BaseYawDeg := Root.Get('base_yaw_deg', 0.0);
      NewModel.TcpOffset := JSONVec(Root, 'tcp_offset', Vec3(0, 0, 0));
      if SameText(Root.Get('allowed_mode', 'simulation'), 'physical') then NewModel.AllowedMode := ramPhysicalAllowed
      else NewModel.AllowedMode := ramSimulationOnly;
      NewModel.Capabilities := [];
      A := Root.Get('capabilities', TJSONArray(nil));
      if A <> nil then
        for I := 0 to A.Count - 1 do
        begin
          S := A.Strings[I];
          if StrToRobotCapability(S, C) then Include(NewModel.Capabilities, C)
          else NewModel.FWarnings.Add('Capacidade desconhecida ignorada: ' + S);
        end;
      Comm := Root.Get('communication', TJSONObject(nil));
      if Comm <> nil then
      begin
        NewModel.Communication.Protocol := Comm.Get('protocol', '');
        NewModel.Communication.Transport := Comm.Get('transport', '');
        NewModel.Communication.Host := Comm.Get('host', '');
        NewModel.Communication.Port := Comm.Get('port', 0);
        NewModel.Communication.SerialPort := Comm.Get('serial_port', '');
        NewModel.Communication.BaudRate := Comm.Get('baud_rate', 0);
        NewModel.Communication.ControllerFirmware := Comm.Get('controller_firmware', '');
        NewModel.Communication.ProtocolVersion := Comm.Get('protocol_version', '');
      end;
      G := Root.Get('gripper', TJSONObject(nil));
      if G <> nil then
      begin
        NewModel.Gripper.Present := G.Get('present', False);
        NewModel.Gripper.Kind := G.Get('kind', '');
        NewModel.Gripper.MinValue := G.Get('min', 0.0);
        NewModel.Gripper.MaxValue := G.Get('max', 0.0);
      end;
      A := Root.Get('joints', TJSONArray(nil));
      if A = nil then begin AError := 'Perfil sem a lista de juntas'; Exit; end;
      for I := 0 to A.Count - 1 do
      begin
        if not (A.Items[I] is TJSONObject) then begin AError := Format('Junta %d invalida', [I]); Exit; end;
        J := A.Objects[I];
        T := J.Get('type', 'revolute');
        if not (SameText(T, 'revolute') or SameText(T, 'prismatic')) then
        begin AError := 'Tipo de junta desconhecido: ' + T; Exit; end;
        if SameText(T, 'revolute') then
          NewModel.AddJoint(J.Get('name', ''), jkRevolute, JSONVec(J, 'axis', Vec3(0, 0, 1)), JSONVec(J, 'offset', Vec3(0, 0, 0)),
            J.Get('min', -180.0), J.Get('max', 180.0), J.Get('home', 0.0), J.Get('max_velocity', 0.0), J.Get('max_acceleration', 0.0))
        else
          NewModel.AddJoint(J.Get('name', ''), jkPrismatic, JSONVec(J, 'axis', Vec3(0, 0, 1)), JSONVec(J, 'offset', Vec3(0, 0, 0)),
            J.Get('min', 0.0), J.Get('max', 0.0), J.Get('home', 0.0), J.Get('max_velocity', 0.0), J.Get('max_acceleration', 0.0));
      end;
      Assign(NewModel);
      Result := True;
    except
      on E: Exception do AError := 'Perfil invalido: ' + E.Message;
    end;
  finally
    NewModel.Free;
    D.Free;
  end;
end;

function TAIRobotModel.LoadFromFile(const AFileName: string; out AError: string): Boolean;
var L: TStringList;
begin
  L := TStringList.Create;
  try
    try L.LoadFromFile(AFileName); except on E: Exception do begin AError := E.Message; Exit(False); end; end;
    Result := LoadFromJSON(L.Text, AError);
  finally L.Free; end;
end;

function TAIRobotModel.ImportArmRobotJSON(const AJSON: string; out AError: string): Boolean;
var D: TJSONData; Root, J: TJSONObject; A: TJSONArray; I: Integer; Name, JT, Part, Mov: string;
  Lo, Hi, Home: Double; NewModel: TAIRobotModel;
begin
  Result := False; AError := '';
  try D := GetJSON(AJSON); except on E: Exception do begin AError := 'JSON invalido: ' + E.Message; Exit; end; end;
  NewModel := TAIRobotModel.Create;
  try
    if not (D is TJSONObject) then begin AError := 'Modelo do braco deve ser um objeto JSON'; Exit; end;
    Root := TJSONObject(D);
    A := Root.Get('joints', TJSONArray(nil));
    if (A = nil) or (A.Count = 0) then begin AError := 'Modelo do braco sem juntas'; Exit; end;
    NewModel.Id := 'imported.arm_robot';
    NewModel.Description := 'Importado do formato TAI_Arm_robot';
    NewModel.Kind := rkArticulated;
    NewModel.Capabilities := [rcJointMove, rcStop];
    for I := 0 to A.Count - 1 do
    begin
      if not (A.Items[I] is TJSONObject) then Continue;
      J := A.Objects[I];
      Name := J.Get('name', Format('Junta%d', [I]));
      JT := LowerCase(J.Get('joint_type', 'angular'));
      Part := LowerCase(J.Get('part_type', ''));
      Mov := UpperCase(J.Get('movimento', ''));
      Lo := J.Get('min_value', J.Get('min_angle_deg', -180.0));
      Hi := J.Get('max_value', J.Get('max_angle_deg', 180.0));
      Home := J.Get('default_value', J.Get('default_angle_deg', 0.0));
      if (Part = 'pinca') or (Part = 'garra') or (Part = 'aptpinca') or (Part = 'aptgarra') or (Pos('GARRA', Mov) = 1) then
      begin
        { pinca/garra: vira a ferramenta do robo, nao uma junta da cadeia }
        NewModel.Gripper.Present := True; NewModel.Gripper.Kind := 'garra';
        NewModel.Gripper.MinValue := Lo; NewModel.Gripper.MaxValue := Hi;
        Include(NewModel.Capabilities, rcGripper);
        Continue;
      end;
      if (JT = 'linear') or (JT = 'prismatic') or (JT = 'linear_mm') then
        NewModel.AddJoint(Name, jkPrismatic, Vec3(0, 0, 1), Vec3(0, 0, 0), Lo, Hi, Home)
      else
        NewModel.AddJoint(Name, jkRevolute, Vec3(0, 0, 1), Vec3(0, 0, 0), Lo, Hi, Home);
    end;
    NewModel.FWarnings.Add('Geometria (eixos e comprimentos) do formato TAI_Arm_robot nao foi convertida: ' +
      'revise eixos e deslocamentos de cada junta antes de usar a cinematica.');
    Assign(NewModel);
    Result := True;
  finally
    NewModel.Free;
    D.Free;
  end;
end;

procedure TAIRobotModel.Assign(ASource: TAIRobotModel);
begin
  FJoints := Copy(ASource.FJoints);
  FWarnings.Assign(ASource.FWarnings);
  Id := ASource.Id; Manufacturer := ASource.Manufacturer; ModelName := ASource.ModelName;
  Description := ASource.Description; Kind := ASource.Kind; Collaborative := ASource.Collaborative;
  BaseOffset := ASource.BaseOffset; BaseYawDeg := ASource.BaseYawDeg; TcpOffset := ASource.TcpOffset;
  Gripper := ASource.Gripper; Communication := ASource.Communication;
  Capabilities := ASource.Capabilities; AllowedMode := ASource.AllowedMode;
end;

end.

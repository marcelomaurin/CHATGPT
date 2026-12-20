program test_airobot_model;
{ Modelo de robo sem interface: cinematica direta, limites, validacao,
  perfil JSON versionado e importacao do formato TAI_Arm_robot. }
{$mode objfpc}{$H+}
uses Classes, SysUtils, Math, airobot_model;

var Passed: Integer;

procedure Check(B: Boolean; const Msg: string);
begin
  if not B then begin Writeln('FAIL: ', Msg); Halt(1); end;
  Inc(Passed);
end;

function Near(A, B: Double; Tol: Double = 1e-6): Boolean;
begin
  Result := Abs(A - B) <= Tol;
end;

function NearP(const P: TAIRobotVec3; X, Y, Z: Double): Boolean;
begin
  Result := Near(P.X, X) and Near(P.Y, Y) and Near(P.Z, Z);
end;

function Q(const V: array of Double): TAIRobotJointValues;
var I: Integer;
begin
  SetLength(Result, Length(V));
  for I := 0 to High(V) do Result[I] := V[I];
end;

{ braco plano de 2 juntas (100 + 50 mm) girando em Z }
function Planar: TAIRobotModel;
begin
  Result := TAIRobotModel.Create;
  Result.Id := 'teste.planar2r'; Result.Manufacturer := 'Teste'; Result.ModelName := 'Planar 2R';
  Result.AddJoint('J1', jkRevolute, Vec3(0, 0, 1), Vec3(0, 0, 0), -180, 180, 0, 90);
  Result.AddJoint('J2', jkRevolute, Vec3(0, 0, 1), Vec3(100, 0, 0), -150, 150, 0, 90);
  Result.TcpOffset := Vec3(50, 0, 0);
end;

procedure TestKinematics;
var M: TAIRobotModel; P: TAIRobotPose; F: TAIRobotPoses; Msg: string;
begin
  M := Planar;
  try
    P := M.ForwardKinematics(Q([0, 0]));
    Check(NearP(P.P, 150, 0, 0), 'planar: esticado em X');
    P := M.ForwardKinematics(Q([90, 0]));
    Check(NearP(P.P, 0, 150, 0), 'planar: 90 graus aponta para Y');
    P := M.ForwardKinematics(Q([90, -90]));
    Check(NearP(P.P, 50, 100, 0), 'planar: cotovelo dobrado');
    Check(Near(P.R[0, 0], 1) and Near(P.R[1, 1], 1), 'planar: orientacao final volta a X');
    F := M.JointFrames(Q([90, -90]));
    Check((Length(F) = 3) and NearP(F[1].P, 0, 100, 0), 'planar: referencial da segunda junta');
    Check(not M.WithinLimits(Q([0, 170]), Msg) and (Pos('J2', Msg) > 0), 'planar: limite da J2: ' + Msg);
    Check(not M.WithinLimits(Q([0]), Msg), 'planar: quantidade errada de juntas');
    Check(not M.WithinLimits(Q([NaN, 0]), Msg), 'planar: valor invalido');
    M.BaseOffset := Vec3(10, 20, 30); M.BaseYawDeg := 90;
    P := M.ForwardKinematics(Q([0, 0]));
    Check(NearP(P.P, 10, 170, 30), 'planar: base deslocada e girada');
  finally M.Free; end;
end;

procedure TestCartesianAndScara;
var M: TAIRobotModel; P: TAIRobotPose;
begin
  M := TAIRobotModel.Create;
  try
    M.Id := 'teste.cartesiano'; M.Kind := rkCartesian;
    M.AddJoint('X', jkPrismatic, Vec3(1, 0, 0), Vec3(0, 0, 0), 0, 300);
    M.AddJoint('Y', jkPrismatic, Vec3(0, 1, 0), Vec3(0, 0, 0), 0, 200);
    M.AddJoint('Z', jkPrismatic, Vec3(0, 0, -1), Vec3(0, 0, 100), 0, 80);
    P := M.ForwardKinematics(Q([120, 45, 30]));
    Check(NearP(P.P, 120, 45, 70), 'cartesiano: XYZ direto (Z desce)');
  finally M.Free; end;
  M := TAIRobotModel.Create;
  try
    M.Id := 'teste.scara'; M.Kind := rkSCARA;
    M.AddJoint('J1', jkRevolute, Vec3(0, 0, 1), Vec3(0, 0, 200), -170, 170);
    M.AddJoint('J2', jkRevolute, Vec3(0, 0, 1), Vec3(250, 0, 0), -145, 145);
    M.AddJoint('J3', jkPrismatic, Vec3(0, 0, -1), Vec3(150, 0, 0), 0, 150);
    M.AddJoint('J4', jkRevolute, Vec3(0, 0, 1), Vec3(0, 0, 0), -360, 360);
    P := M.ForwardKinematics(Q([90, 0, 50, 45]));
    Check(NearP(P.P, 0, 400, 150), 'scara: alcance e descida');
  finally M.Free; end;
end;

procedure TestValidateAndJSON;
var M, N: TAIRobotModel; Err: string; L: TStringList; S: string; P1, P2: TAIRobotPose;
begin
  M := Planar; N := TAIRobotModel.Create; L := TStringList.Create;
  try
    Check(M.Validate(L), 'valido: ' + L.Text);
    M.Collaborative := True; M.AllowedMode := ramPhysicalAllowed;
    M.Capabilities := [rcJointMove, rcStop, rcGripper, rcPositionFeedback];
    M.Gripper.Present := True; M.Gripper.Kind := 'pinca'; M.Gripper.MinValue := 0; M.Gripper.MaxValue := 40;
    M.Communication.Protocol := 'fake'; M.Communication.Transport := 'tcp';
    M.Communication.Host := '192.168.0.10'; M.Communication.Port := 30002;
    S := M.ToJSON;
    Check(Pos('"format" : "CHATGPT.RobotProfile"', S) > 0, 'json: formato');
    Check(Pos('"schema_version" : 1', S) > 0, 'json: versao');
    Check(N.LoadFromJSON(S, Err), 'json: carrega: ' + Err);
    Check((N.Id = 'teste.planar2r') and (N.JointCount = 2) and N.Collaborative and (N.AllowedMode = ramPhysicalAllowed), 'json: campos');
    Check((N.Capabilities = M.Capabilities) and N.Gripper.Present and Near(N.Gripper.MaxValue, 40), 'json: capacidades e garra');
    Check((N.Communication.Host = '192.168.0.10') and (N.Communication.Port = 30002), 'json: comunicacao');
    P1 := M.ForwardKinematics(Q([30, -40])); P2 := N.ForwardKinematics(Q([30, -40]));
    Check(NearP(P2.P, P1.P.X, P1.P.Y, P1.P.Z), 'json: mesma cinematica depois de recarregar');
    Check(N.ToJSON = S, 'json: ida e volta identica');
    Check(not N.LoadFromJSON(StringReplace(S, '"schema_version" : 1', '"schema_version" : 99', []), Err) and (Pos('99', Err) > 0), 'json: versao futura recusada');
    Check(N.JointCount = 2, 'json: falha nao apaga o modelo atual');
    Check(not N.LoadFromJSON('{"format":"outro"}', Err), 'json: formato estranho recusado');
    Check(not N.LoadFromJSON('nao e json', Err), 'json: texto invalido recusado');
    Check(not N.LoadFromJSON(StringReplace(S, '"revolute"', '"helicoidal"', []), Err), 'json: tipo de junta desconhecido');
    M.Joints[1] := M.Joints[0];
    Check(not M.Validate(L) and (Pos('repetido', L.Text) > 0), 'valida: nome repetido');
    M.Clear;
    Check(not M.Validate(L) and (L.Count >= 2), 'valida: sem id e sem juntas');
  finally L.Free; N.Free; M.Free; end;
end;

procedure TestImportArmRobot;
var M: TAIRobotModel; Err, Dir, FN: string; L: TStringList;
begin
  M := TAIRobotModel.Create; L := TStringList.Create;
  try
    Dir := ExtractFilePath(ParamStr(0));
    FN := '';
    if FileExists(Dir + '../pacote/samples/AI Industrial/AI_Arm_robot/AI_Arm_robot.model.4eixos.json') then
      FN := Dir + '../pacote/samples/AI Industrial/AI_Arm_robot/AI_Arm_robot.model.4eixos.json'
    else if FileExists('pacote/samples/AI Industrial/AI_Arm_robot/AI_Arm_robot.model.4eixos.json') then
      FN := 'pacote/samples/AI Industrial/AI_Arm_robot/AI_Arm_robot.model.4eixos.json';
    if FN <> '' then L.LoadFromFile(FN)
    else
      L.Text := '{"joints":[{"name":"0 - Base (giro)","joint_type":"angular","min_value":-90,"max_value":90},' +
        '{"name":"1 - Ombro (dobra)","joint_type":"angular","min_value":0,"max_value":120,"default_value":25},' +
        '{"name":"2 - Cotovelo (dobra)","joint_type":"angular","min_value":0,"max_value":135,"default_value":50},' +
        '{"name":"3 - Garra (abre/fecha)","movimento":"GARRA. abre","joint_type":"angular","min_value":0,"max_value":60}]}';
    Check(M.ImportArmRobotJSON(L.Text, Err), 'importa braco: ' + Err);
    Check(M.JointCount = 3, 'importa braco: garra sai da cadeia, ficam 3 juntas: ' + IntToStr(M.JointCount));
    Check(M.Gripper.Present and Near(M.Gripper.MaxValue, 60) and (rcGripper in M.Capabilities), 'importa braco: garra 0..60');
    Check(Near(M.Joints[1].MaxValue, 120) and Near(M.Joints[1].HomeValue, 25), 'importa braco: limites e posicao inicial');
    Check(M.Warnings.Count = 1, 'importa braco: avisa que a geometria nao foi convertida');
    Check(M.Validate(L), 'importa braco: modelo valido: ' + L.Text);
    Check(not M.ImportArmRobotJSON('{"joints":[]}', Err), 'importa braco: sem juntas recusado');
  finally L.Free; M.Free; end;
end;

begin
  TestKinematics;
  TestCartesianAndScara;
  TestValidateAndJSON;
  TestImportArmRobot;
  Writeln('PASS: ', Passed, ' modelo de robo');
end.

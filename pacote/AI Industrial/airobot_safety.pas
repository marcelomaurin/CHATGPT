unit airobot_safety;
{ Validacao deterministica dos comandos de robo ANTES da transmissao.
  Nao substitui o controlador de seguranca do fabricante nem a parada de
  emergencia fisica: rejeita apenas o que o software pode saber que esta
  errado (quantidade de juntas, valores invalidos, limites, velocidade). }
{$mode objfpc}{$H+}
interface
uses SysUtils, Math, airobot_model;

type
  TAIRobotSafety = class
  public
    { ASpeedFraction: 0 < v <= 1 da velocidade maxima de cada junta }
    class function CheckMoveJoints(AModel: TAIRobotModel; const ATarget: TAIRobotJointValues;
      ASpeedFraction: Double; out AMessage: string): Boolean;
    class function CheckGripper(AModel: TAIRobotModel; AValue: Double; out AMessage: string): Boolean;
  end;

implementation

class function TAIRobotSafety.CheckMoveJoints(AModel: TAIRobotModel; const ATarget: TAIRobotJointValues;
  ASpeedFraction: Double; out AMessage: string): Boolean;
begin
  Result := False; AMessage := '';
  if AModel = nil then begin AMessage := 'Sem modelo de robo'; Exit; end;
  if IsNan(ASpeedFraction) or (ASpeedFraction <= 0) or (ASpeedFraction > 1) then
  begin
    AMessage := 'Velocidade deve estar entre 0 (exclusive) e 1 (100%)';
    Exit;
  end;
  Result := AModel.WithinLimits(ATarget, AMessage);
end;

class function TAIRobotSafety.CheckGripper(AModel: TAIRobotModel; AValue: Double; out AMessage: string): Boolean;
begin
  Result := False; AMessage := '';
  if (AModel = nil) or not AModel.Gripper.Present then begin AMessage := 'Robo sem garra descrita'; Exit; end;
  if IsNan(AValue) or IsInfinite(AValue) then begin AMessage := 'Valor de garra invalido'; Exit; end;
  if (AValue < AModel.Gripper.MinValue - 1e-9) or (AValue > AModel.Gripper.MaxValue + 1e-9) then
  begin
    AMessage := Format('Garra: %.3f fora do curso %.3f..%.3f', [AValue, AModel.Gripper.MinValue, AModel.Gripper.MaxValue]);
    Exit;
  end;
  Result := True;
end;

end.

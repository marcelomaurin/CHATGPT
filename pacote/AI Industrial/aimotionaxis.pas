unit aimotionaxis;

{ Eixo de passo virtual em malha aberta. SI: m, kg, s, rad, N e N.m.
  Nenhum I/O fisico. O perfil e ideal; o rotor acompanha pulsos ate estolar.
  Depois do estol, a posicao comandada continua, a real fica congelada.
  Nao simula ressonancia, corrente de driver, elasticidade ou temperatura. }
{$mode objfpc}{$H+}

interface

uses SysUtils, Math;

type
  TAIAxisTransmission = (atScrew, atBelt);
  TAIAxisTorquePoint = record
    SpeedRadS, TorqueNm: Double;
  end;
  TAIAxisTorqueCurve = array of TAIAxisTorquePoint;
  TAIAxisConfig = record
    Transmission: TAIAxisTransmission;
    ScrewLeadM, BeltPitchM: Double;
    BeltTeeth: Integer;
    Efficiency, MassKg, FrictionN, CutForceN, InclineRad: Double;
    MotorInertiaKgM2, TransmissionInertiaKgM2: Double;
    StepsPerTurn, Microsteps: Integer;
    HoldingTorqueNm, NoLoadSpeedRadS: Double;
    Curve: TAIAxisTorqueCurve;
    MinM, MaxM: Double;
    Locked: Boolean;
  end;
  TAIAxisCommand = record
    StartM, TargetM, SpeedMS, AccelMS2, DtS: Double;
  end;
  TAIAxisSample = record
    TimeS, IdealM, CommandedM, ActualM, CommandSpeedMS: Double;
    ActualSpeedMS: Double; { diferenca de pulsos / dt; filtrar por janela no grafico }
    RequiredNm, AvailableNm: Double;
    CommandedSteps, ActualSteps, LostSteps: Int64;
  end;
  TAIAxisSamples = array of TAIAxisSample;
  { Callback opcional do chamador, consultado no inicio e por intervalo. }
  TAIAxisCancelCheck = function: Boolean of object;
  TAIAxisResult = record
    Valid, UsesEstimatedCurve, Stalled, LimitReached, LoadMayFall, Cancelled: Boolean;
    ErrorText: string;
    DurationS, PeakSpeedMS, StallTimeS, LimitTimeS: Double;
    StepsPerM, MinMovingMarginNm, HoldingRequiredNm, HoldingAvailableNm: Double;
    CommandedSteps, ActualSteps, LostSteps: Int64;
    Samples: TAIAxisSamples;
  end;
  TAIMotionAxis = class
  private
    FResult: TAIAxisResult;
  public
    procedure Reset;
    function Run(const Config: TAIAxisConfig; const Command: TAIAxisCommand): TAIAxisResult;
    property LastResult: TAIAxisResult read FResult;
  end;

function AxisAdvancePerTurn(const C: TAIAxisConfig): Double;
function AxisStepsPerM(const C: TAIAxisConfig): Double;
function AxisHoldingTorque(const C: TAIAxisConfig): Double;
function AxisRequiredTorque(const C: TAIAxisConfig; AccelMS2, Direction: Double): Double;
function AxisAvailableTorque(const C: TAIAxisConfig; SpeedMS: Double): Double;
function RunMotionAxis(const C: TAIAxisConfig; const Cmd: TAIAxisCommand;
  CancelCheck: TAIAxisCancelCheck = nil): TAIAxisResult;

implementation

const
  Gravity = 9.80665; { m/s2 }
  MAX_SAMPLES = 1000000;

function Finite(V: Double): Boolean;
begin
  Result := not IsNan(V) and not IsInfinite(V);
end;

function AxisAdvancePerTurn(const C: TAIAxisConfig): Double;
begin
  if C.Transmission = atScrew then Result := C.ScrewLeadM
  else Result := C.BeltPitchM * C.BeltTeeth;
end;

function AxisStepsPerM(const C: TAIAxisConfig): Double;
var Advance: Double;
begin
  Advance := AxisAdvancePerTurn(C);
  if (not Finite(Advance)) or (Advance <= 0) or
    (C.StepsPerTurn <= 0) or (C.Microsteps <= 0) then
    raise EArgumentException.Create('Avanco, passos por volta e micropasso devem ser positivos');
  Result := (1.0 * C.StepsPerTurn * C.Microsteps) / Advance;
  if not Finite(Result) then raise EArgumentException.Create('Resolucao invalida');
end;

function AxisHoldingTorque(const C: TAIAxisConfig): Double;
begin
  { Sem movimento, conservador: nao credita atrito estatico.
    T = m*g*sin(inclinacao)*avanco/(2*pi*eta), em N.m. }
  Result := Abs(C.MassKg * Gravity * Sin(C.InclineRad) * AxisAdvancePerTurn(C) /
    (2 * Pi * C.Efficiency));
end;

function AxisRequiredTorque(const C: TAIAxisConfig; AccelMS2, Direction: Double): Double;
var F, R: Double;
begin
  { F no sentido positivo do eixo, atrito e corte contra o movimento.
    R = avanco/2pi (m/rad); torque transmitido = F*R/eta;
    alpha = a/R; J exclusivamente rotativo, sem contar a massa duas vezes. }
  R := AxisAdvancePerTurn(C) / (2 * Pi);
  F := C.MassKg * AccelMS2 + Direction * (C.FrictionN + C.CutForceN) +
    C.MassKg * Gravity * Sin(C.InclineRad);
  Result := Abs(F * R / C.Efficiency +
    (C.MotorInertiaKgM2 + C.TransmissionInertiaKgM2) * AccelMS2 / R);
end;

function AxisAvailableTorque(const C: TAIAxisConfig; SpeedMS: Double): Double;
var W, F: Double; I: Integer;
begin
  W := Abs(SpeedMS) * 2 * Pi / AxisAdvancePerTurn(C);
  if Length(C.Curve) = 0 then
    Exit(C.HoldingTorqueNm * Max(0.0, 1.0 - W / C.NoLoadSpeedRadS));
  if W <= C.Curve[0].SpeedRadS then Exit(C.Curve[0].TorqueNm);
  for I := 1 to High(C.Curve) do
    if W <= C.Curve[I].SpeedRadS then
    begin
      F := (W - C.Curve[I-1].SpeedRadS) /
        (C.Curve[I].SpeedRadS - C.Curve[I-1].SpeedRadS);
      Exit(C.Curve[I-1].TorqueNm + F * (C.Curve[I].TorqueNm - C.Curve[I-1].TorqueNm));
    end;
  Result := 0; { nao extrapolar curva para alem dos dados }
end;

function Validate(const C: TAIAxisConfig; const Cmd: TAIAxisCommand): string;
var I: Integer;
begin
  Result := 'Parametros nao finitos';
  if not (Finite(C.ScrewLeadM) and Finite(C.BeltPitchM) and Finite(C.Efficiency) and
    Finite(C.MassKg) and Finite(C.FrictionN) and Finite(C.CutForceN) and
    Finite(C.InclineRad) and Finite(C.MotorInertiaKgM2) and
    Finite(C.TransmissionInertiaKgM2) and Finite(C.HoldingTorqueNm) and
    Finite(C.NoLoadSpeedRadS) and Finite(C.MinM) and Finite(C.MaxM) and
    Finite(Cmd.StartM) and Finite(Cmd.TargetM) and Finite(Cmd.SpeedMS) and
    Finite(Cmd.AccelMS2) and Finite(Cmd.DtS)) then Exit;
  Result := 'Transmissao, rendimento ou resolucao invalida';
  if (AxisAdvancePerTurn(C) <= 0) or (not Finite(AxisAdvancePerTurn(C))) or
    ((C.Transmission = atBelt) and (C.BeltTeeth <= 0)) or
    (C.Efficiency <= 0) or (C.Efficiency > 1) or
    (C.StepsPerTurn <= 0) or (C.Microsteps <= 0) then Exit;
  Result := 'Massa, atrito, corte, inclinacao ou inercia invalida';
  if (C.MassKg < 0) or (C.FrictionN < 0) or (C.CutForceN < 0) or
    (Abs(C.InclineRad) > Pi/2) or (C.MotorInertiaKgM2 < 0) or
    (C.TransmissionInertiaKgM2 < 0) then Exit;
  Result := 'Torque de estacionamento ou curva invalida';
  if C.HoldingTorqueNm < 0 then Exit;
  if Length(C.Curve) = 0 then begin if C.NoLoadSpeedRadS <= 0 then Exit; end
  else
  begin
    if (Length(C.Curve) < 2) or (C.Curve[0].SpeedRadS <> 0) then Exit;
    for I := 0 to High(C.Curve) do
    begin
      if not (Finite(C.Curve[I].SpeedRadS) and Finite(C.Curve[I].TorqueNm)) or
        (C.Curve[I].SpeedRadS < 0) or (C.Curve[I].TorqueNm < 0) then Exit;
      if I > 0 then
        if C.Curve[I].SpeedRadS <= C.Curve[I-1].SpeedRadS then Exit;
    end;
  end;
  Result := 'Curso, partida, velocidade, aceleracao ou intervalo invalido';
  if (C.MinM >= C.MaxM) or (Cmd.StartM < C.MinM) or (Cmd.StartM > C.MaxM) or
    (Cmd.SpeedMS <= 0) or (Cmd.AccelMS2 <= 0) or (Cmd.DtS <= 0) then Exit;
  Result := '';
end;

function RunMotionAxis(const C: TAIAxisConfig; const Cmd: TAIAxisCommand;
  CancelCheck: TAIAxisCancelCheck): TAIAxisResult;
var
  R: TAIAxisResult;
  D, Dir, A, V, Ramp, Cruise, Total, T, NextT, PhaseEnd, Acc, Dist, Vel,
  Need, Avail, Avail0, Margin, TFail, XFail, LimitDist, MaxRealDist,
  PrevRealM, KnotV, KnotT: Double;
  I, N, Capacity: Integer;
  StalledAt, RealCap, Demand, Actual: Int64;
  S: TAIAxisSample;

  function CheckCancellation: Boolean;
  begin
    Result := False;
    if Assigned(CancelCheck) then Result := CancelCheck();
    if Result then
    begin
      R := Default(TAIAxisResult);
      R.StallTimeS := -1; R.LimitTimeS := -1;
      R.Cancelled := True; R.ErrorText := 'Simulacao cancelada';
    end;
  end;

  procedure Profile(Time: Double; out X, Speed: Double);
  var U: Double;
  begin
    Time := Max(0.0, Min(Total, Time));
    if Time <= Ramp then begin Speed := A * Time; X := 0.5 * A * Sqr(Time); end
    else if Time <= Ramp + Cruise then
    begin Speed := V; X := 0.5 * V * Ramp + V * (Time - Ramp); end
    else begin U := Total - Time; Speed := A * U; X := D - 0.5 * A * Sqr(U); end;
    if Time >= Total then begin X := D; Speed := 0; end;
  end;

  function PulseCount(X: Double): Int64;
  begin
    { Piso acumulado, nao arredonda a cada intervalo. Epsilon so para fronteira
      numerica de um pulso (nao cria um pulso quando o deslocamento e zero). }
    Result := Trunc(Max(0.0, X * R.StepsPerM + 1e-9));
  end;

  procedure AddSample(const Sample: TAIAxisSample);
  begin
    if N >= Capacity then
    begin
      Capacity := Min(MAX_SAMPLES, Max(16, Capacity * 2));
      if N >= Capacity then raise EArgumentException.Create('Limite de amostras excedido');
      SetLength(R.Samples, Capacity);
    end;
    R.Samples[N] := Sample; Inc(N);
  end;

  procedure MarkStall(WhenS: Double);
  var Dummy: Double;
  begin
    if R.Stalled then Exit;
    R.Stalled := True; R.StallTimeS := WhenS;
    { Modelo congela a posicao, mas nao modela queda gravitacional. }
    R.LoadMayFall := (C.MassKg > 0) and (Abs(Sin(C.InclineRad)) > 1e-12);
    Profile(WhenS, XFail, Dummy);
    StalledAt := Min(PulseCount(XFail), RealCap);
  end;

  function TimeAtDistance(X: Double): Double;
  var Xr: Double;
  begin
    Xr := 0.5 * V * Ramp;
    if X <= Xr then Exit(Sqrt(2 * X / A));
    if X >= D-Xr then Exit(Total-Sqrt(2*(D-X)/A));
    Result := Ramp+(X-Xr)/V;
  end;

begin
  R := Default(TAIAxisResult); R.StallTimeS := -1; R.LimitTimeS := -1;
  if CheckCancellation then Exit(R);
  R.ErrorText := Validate(C, Cmd);
  if R.ErrorText <> '' then Exit(R);
  try
    R.StepsPerM := AxisStepsPerM(C);
    D := Abs(Cmd.TargetM - Cmd.StartM); A := Cmd.AccelMS2;
    if (not Finite(D)) or (not Finite(D * R.StepsPerM)) or
      (D * R.StepsPerM > 9e15) then
      raise EArgumentException.Create('Percurso excede capacidade de contagem');
    if Cmd.TargetM >= Cmd.StartM then Dir := 1 else Dir := -1;
    V := Min(Cmd.SpeedMS, Sqrt(D*A)); Ramp := V/A;
    Cruise := 0;
    if V > 0 then Cruise := Max(0.0, (D - V*Ramp)/V);
    Total := 2*Ramp + Cruise;
    if not Finite(Total) or (Total/Cmd.DtS > MAX_SAMPLES-16) then
      raise EArgumentException.Create('Duracao ou intervalo excede limite de amostras');
    R.DurationS := Total; R.PeakSpeedMS := V;
    R.UsesEstimatedCurve := Length(C.Curve)=0;
    if not R.UsesEstimatedCurve then
      if V*2*Pi/AxisAdvancePerTurn(C) > C.Curve[High(C.Curve)].SpeedRadS + 1e-9 then
        raise EArgumentException.Create('Curva de torque nao cobre a velocidade atingida');
    R.HoldingRequiredNm := AxisHoldingTorque(C);
    R.HoldingAvailableNm := AxisAvailableTorque(C, 0);
    R.MinMovingMarginNm := R.HoldingAvailableNm - R.HoldingRequiredNm;
    if Dir > 0 then LimitDist := C.MaxM-Cmd.StartM else LimitDist := Cmd.StartM-C.MinM;
    MaxRealDist := Min(D, LimitDist);
    RealCap := PulseCount(MaxRealDist);
    StalledAt := RealCap;
    if (D > 0) and (D > LimitDist+1e-12) then
    begin R.LimitReached := True; R.LimitTimeS := TimeAtDistance(LimitDist); end;
    if (R.HoldingRequiredNm > R.HoldingAvailableNm) or ((D > 0) and C.Locked) then
      MarkStall(0);
    if (D > 0) and (R.HoldingAvailableNm <= 0) then MarkStall(0);

    N := 0; Capacity := 0; T := 0; PrevRealM := Cmd.StartM;
    S := Default(TAIAxisSample);
    S.IdealM := Cmd.StartM; S.CommandedM := Cmd.StartM; S.ActualM := Cmd.StartM;
    S.RequiredNm := R.HoldingRequiredNm; S.AvailableNm := R.HoldingAvailableNm;
    AddSample(S);
    while T < Total do
    begin
      if CheckCancellation then Exit(R);
      if T < Ramp then begin PhaseEnd := Ramp; Acc := A; end
      else if T < Ramp+Cruise then begin PhaseEnd := Ramp+Cruise; Acc := 0; end
      else begin PhaseEnd := Total; Acc := -A; end;
      NextT := Min(PhaseEnd, T + Cmd.DtS);
      { Divide tambem nas quebras da curva: margem linear em cada subintervalo,
        inclusive quando uma curva medida tem queda local. }
      if (Acc <> 0) and R.UsesEstimatedCurve then
      begin
        KnotV := C.NoLoadSpeedRadS * AxisAdvancePerTurn(C)/(2*Pi);
        if Acc > 0 then KnotT := KnotV/A else KnotT := Total-KnotV/A;
        if (KnotT > T+1e-12) and (KnotT < NextT) then NextT := KnotT;
      end;
      if Acc <> 0 then
        for I := 0 to High(C.Curve) do
        begin
          KnotV := C.Curve[I].SpeedRadS * AxisAdvancePerTurn(C)/(2*Pi);
          if Acc > 0 then KnotT := KnotV/A else KnotT := Total-KnotV/A;
          if (KnotT > T+1e-12) and (KnotT < NextT) then NextT := KnotT;
        end;
      if NextT <= T then raise EArgumentException.Create('Intervalo temporal muito pequeno');
      Profile(T, Dist, Vel); Avail0 := AxisAvailableTorque(C, Vel);
      Profile(NextT, Dist, Vel); Avail := AxisAvailableTorque(C, Vel);
      Need := AxisRequiredTorque(C, Dir*Acc, Dir);
      Margin := Min(Avail0, Avail)-Need;
      R.MinMovingMarginNm := Min(R.MinMovingMarginNm, Margin);
      if not R.Stalled then
      begin
        if Need > Avail0 then MarkStall(T)
        else if Need > Avail then
        begin
          TFail := T + (NextT-T) * (Avail0-Need)/(Avail0-Avail);
          MarkStall(TFail);
        end;
      end;
      Demand := PulseCount(Dist);
      Actual := Min(Demand, RealCap);
      if R.Stalled then Actual := Min(Actual, StalledAt);
      S.TimeS := NextT;
      S.IdealM := Cmd.StartM+Dir*Dist;
      S.CommandedM := Cmd.StartM+Dir*Demand/R.StepsPerM;
      S.ActualM := Cmd.StartM+Dir*Actual/R.StepsPerM;
      S.CommandSpeedMS := Dir*Vel;
      S.ActualSpeedMS := (S.ActualM-PrevRealM)/(NextT-T);
      S.RequiredNm := Need; S.AvailableNm := Avail;
      S.CommandedSteps := Demand; S.ActualSteps := Actual; S.LostSteps := Demand-Actual;
      AddSample(S); PrevRealM := S.ActualM; T := NextT;
    end;
    SetLength(R.Samples, N);
    R.CommandedSteps := S.CommandedSteps; R.ActualSteps := S.ActualSteps; R.LostSteps := S.LostSteps;
    R.Valid := True;
  except
    on E: Exception do begin R.Valid := False; R.ErrorText := E.Message; SetLength(R.Samples,0); end;
  end;
  Result := R;
end;

procedure TAIMotionAxis.Reset;
begin
  FResult := Default(TAIAxisResult);
  FResult.StallTimeS := -1; FResult.LimitTimeS := -1;
end;

function TAIMotionAxis.Run(const Config: TAIAxisConfig; const Command: TAIAxisCommand): TAIAxisResult;
begin
  Reset;
  FResult := RunMotionAxis(Config, Command);
  Result := FResult;
end;

end.

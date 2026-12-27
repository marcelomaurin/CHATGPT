program test_aimotionaxis;
{$mode objfpc}{$H+}
uses SysUtils, Math, aimotionaxis;

type
  TCancelProbe = class
    Calls, StopAt: Integer;
    function CancelNow: Boolean;
  end;

function TCancelProbe.CancelNow: Boolean;
begin
  Inc(Calls);
  Result := Calls >= StopAt;
end;

var Passed: Integer;

procedure Check(Condition: Boolean; const Msg: string);
begin
  if not Condition then begin Writeln('FAIL: ', Msg); Halt(1); end;
  Inc(Passed);
end;

function Near(A, B, Tol: Double): Boolean;
begin
  Result := Abs(A-B) <= Tol;
end;

function Config: TAIAxisConfig;
begin
  Result := Default(TAIAxisConfig);
  Result.Transmission := atScrew; Result.ScrewLeadM := 0.008;
  Result.Efficiency := 0.9; Result.MassKg := 2; Result.FrictionN := 5;
  Result.MotorInertiaKgM2 := 5.4e-6;
  Result.StepsPerTurn := 200; Result.Microsteps := 16;
  Result.HoldingTorqueNm := 0.020; Result.NoLoadSpeedRadS := 0.2*2*Pi/0.008;
  Result.MinM := 0; Result.MaxM := 0.2;
end;

function Command: TAIAxisCommand;
begin
  Result := Default(TAIAxisCommand);
  Result.TargetM := 0.1; Result.SpeedMS := 0.1;
  Result.AccelMS2 := 1; Result.DtS := 0.001;
end;

var
  C, D: TAIAxisConfig; M: TAIAxisCommand; R, S: TAIAxisResult;
  I: Integer; E: TAIMotionAxis; Need, Expected: Double; Probe: TCancelProbe;
begin
  C := Config; M := Command;
  Check(Near(AxisStepsPerM(C), 400000, 1e-6), '400 passos/mm');
  Need := 7*0.008/(2*Pi*0.9)+5.4e-6*(2*Pi/0.008);
  Check(Near(AxisRequiredTorque(C, 1, 1), Need, 1e-12), 'torque analitico sem duplicar massa');
  Check(Near(Need, 0.01414, 0.01414*0.005), 'torque ficha dentro de 0,5%');
  Check(Near(AxisAvailableTorque(C, 0.1),0.01,1e-12),'reta torque-velocidade');
  R := RunMotionAxis(C,M);
  Check(R.Valid and R.UsesEstimatedCurve, 'resultado valido e curva estimada: '+R.ErrorText);
  Check(Near(R.DurationS,1.1,0.0055), 'trapezio 1,100 s (0,5%)');
  Check(R.Stalled and Near(R.StallTimeS,0.0586,0.000293),'estol interpolado em 0,0586 s (0,5%)');
  Check(Near(R.StallTimeS,(1-Need/0.020)*0.2,1e-9), 'cruzamento analitico');
  Check((R.CommandedSteps=40000) and (R.ActualSteps<R.CommandedSteps) and
    (R.LostSteps=R.CommandedSteps-R.ActualSteps), 'perda de pulso coerente e comando completo');
  for I := 0 to High(R.Samples) do
    if R.Samples[I].TimeS >= R.StallTimeS then
      Check(R.Samples[I].ActualSteps=R.ActualSteps,'estol persiste ate fim');
  M.SpeedMS := 0.05; R := RunMotionAxis(C,M);
  Check(R.Valid and not R.Stalled and (R.LostSteps=0), '50 mm/s sem perda');
  Check(Near(R.DurationS,2.05,0.01025), '2,05 s (0,5%)');
  Check(Near(R.Samples[High(R.Samples)].ActualM,0.1,1e-9), 'posicao final real 100 mm');
  C.InclineRad := Pi/2; M.TargetM := 0;
  R := RunMotionAxis(C,M);
  Expected := 2*9.80665*0.008/(2*Pi*0.9);
  Check(R.Valid and Near(R.HoldingRequiredNm,Expected,1e-10),'eixo vertical parado: torque gravitacional');
  Check(R.Stalled and R.LoadMayFall,'motor fraco nao sustenta o eixo vertical: risco de queda');
  C := Config; C.HoldingTorqueNm := 0; M := Command;
  R := RunMotionAxis(C,M);
  Check(R.Valid and R.Stalled and (R.ActualSteps=0) and (R.StallTimeS=0),'torque zero');
  C := Config; C.Locked := True;
  R := RunMotionAxis(C,M);
  Check(R.Valid and R.Stalled and (R.ActualSteps=0),'travado');
  C := Config; C.HoldingTorqueNm := 1; C.MaxM := 0.025003;
  R := RunMotionAxis(C,M);
  Check(R.Valid and R.LimitReached and not R.Stalled,'fim de curso sem estol de torque');
  Check((R.ActualSteps=10001) and (R.LostSteps=29999) and
    (R.Samples[High(R.Samples)].ActualM<=C.MaxM),'fim de curso: ultimo pulso fisicamente permitido');
  M.TargetM := C.MaxM; R := RunMotionAxis(C,M);
  Check(R.Valid and not R.LimitReached and (R.LostSteps=0),'destino exatamente no limite nao e violacao');
  C := Config; C.HoldingTorqueNm := 1; M.TargetM := 0.001; M.SpeedMS := 0.0001;
  R := RunMotionAxis(C,M);
  Check(R.Valid and (R.Samples[1].CommandedSteps=0) and (R.CommandedSteps=400) and
    (R.LostSteps=0),'velocidade abaixo de um passo por intervalo nao inventa pulso');
  C := Config; M := Command; M.TargetM := 0.001;
  R := RunMotionAxis(C,M);
  Check(R.Valid and Near(R.DurationS,2*Sqrt(0.001),1e-9) and
    Near(R.PeakSpeedMS,Sqrt(0.001),1e-9),'perfil triangular curto');
  C := Config; M := Command; C.StepsPerTurn := 0;
  Check(not RunMotionAxis(C,M).Valid,'passos por volta zero recusado');
  C.StepsPerTurn := -1; Check(not RunMotionAxis(C,M).Valid,'passos por volta negativo recusado');
  C := Config; C.Microsteps := 0; Check(not RunMotionAxis(C,M).Valid,'micropasso zero recusado');
  C := Config; C.ScrewLeadM := 0; Check(not RunMotionAxis(C,M).Valid,'avanco zero recusado');
  C := Config; M.DtS := 0; Check(not RunMotionAxis(C,M).Valid,'dt zero recusado');
  C := Config; M := Command; C.Transmission := atBelt; C.BeltPitchM := 0.002; C.BeltTeeth := 20;
  Check(Near(AxisAdvancePerTurn(C),0.04,1e-12),'correia 40 mm por volta');
  Check(Near(AxisRequiredTorque(C,1,1),7*0.04/(2*Pi*0.9)+5.4e-6*2*Pi/0.04,1e-10),'torque correia');
  D := C; D.Microsteps := 8;
  Check(Near(AxisRequiredTorque(C,1,1),AxisRequiredTorque(D,1,1),1e-12) and
    Near(AxisStepsPerM(C),2*AxisStepsPerM(D),1e-9),'micropasso altera resolucao, nao torque');
  C := Config; SetLength(C.Curve,3);
  C.Curve[0].SpeedRadS:=0; C.Curve[0].TorqueNm:=0.03;
  C.Curve[1].SpeedRadS:=100; C.Curve[1].TorqueNm:=0.02;
  C.Curve[2].SpeedRadS:=200; C.Curve[2].TorqueNm:=0;
  Check(Near(AxisAvailableTorque(C,50*0.008/(2*Pi)),0.025,1e-10),'interpolacao curva');
  M := Command; R := RunMotionAxis(C,M);
  Check(R.Valid and not R.UsesEstimatedCurve,'curva informada');
  M.SpeedMS:=0.3; M.TargetM:=0.15;
  Check(not RunMotionAxis(C,M).Valid,'curva sem cobertura recusada');
  C := Config; M := Command; C.HoldingTorqueNm:=1; M.StartM:=0.1; M.TargetM:=0.025;
  R := RunMotionAxis(C,M);
  Check(R.Valid and (R.LostSteps=0) and Near(R.Samples[High(R.Samples)].ActualM,0.025,1e-9),'movimento reverso');
  E := TAIMotionAxis.Create;
  try
    C := Config; M := Command;
    R := E.Run(C,M); E.Reset;
    Check(not E.LastResult.Valid and (Length(E.LastResult.Samples)=0),'reset limpa resultado');
    S := E.Run(C,M);
    Check(R.Valid and S.Valid and (R.LostSteps=S.LostSteps) and
      (R.StallTimeS=S.StallTimeS) and (Length(R.Samples)=Length(S.Samples)),'reset deterministico');
    for I := 0 to High(R.Samples) do
      Check((R.Samples[I].ActualM=S.Samples[I].ActualM) and
        (R.Samples[I].CommandedM=S.Samples[I].CommandedM),'historico identico');
  finally E.Free; end;
  Probe := TCancelProbe.Create;
  try
    C := Config; M := Command;
    Probe.StopAt := 1;
    R := RunMotionAxis(C,M,@Probe.CancelNow);
    Check(R.Cancelled and not R.Valid and (Length(R.Samples)=0),'cancelamento antes de iniciar');
    Probe.Calls := 0; Probe.StopAt := 5;
    R := RunMotionAxis(C,M,@Probe.CancelNow);
    Check(R.Cancelled and not R.Valid and (Length(R.Samples)=0),'cancelamento no meio nao publica amostras parciais');
    Check(Probe.Calls=5,'consulta cancelamento por intervalo');
    R := RunMotionAxis(C,M);
    Check(R.Valid and not R.Cancelled and R.Stalled,'execucao seguinte independente');
  finally Probe.Free; end;
  Writeln('PASS aimotionaxis: ',Passed,' verificacoes');
end.

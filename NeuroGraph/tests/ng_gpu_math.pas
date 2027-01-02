program ng_gpu_math;
{$mode objfpc}{$H+}
uses SysUtils, Math, NeuroGraphGPU;
const
  A: array[0..5] of Single=(1,2,3,4,5,6);
  W: array[0..11] of Single=(1,0,2,1,0,2,1,0,1,1,0,3);
  D: array[0..7] of Single=(1,2,3,4,5,6,7,8);
var
  GPU:TTrainingGPU;
  Y:array[0..7] of Single;
  DW:array[0..11] of Single;
  DX:array[0..5] of Single;
  I,J,K:Integer;
  V:Single;
procedure Verify(X,Expected:Single);
begin
  if IsNan(X) or (Abs(X-Expected)>0.0001) then
    raise Exception.CreateFmt('got %f expected %f',[X,Expected]);
end;
begin
  GPU:=TTrainingGPU.Create;
  try
    GPU.Initialize;
    if not GPU.Available then begin
      if GetEnvironmentVariable('REQUIRE_GPU')='1' then raise Exception.Create('GPU required');
      WriteLn('SKIP GPU'); Exit;
    end;
    WriteLn(GPU.SummaryText);
    for I:=0 to High(Y) do Y[I]:=1;
    GPU.Forward(1,A,W,Y,2,3,4,True,0.5);
    GPU.Backward(1,A,W,D,DW,DX,2,3,4,0.5);
    for I:=0 to 1 do for J:=0 to 3 do begin
      V:=0;
      for K:=0 to 2 do V:=V+A[I*3+K]*W[K*4+J];
      Verify(Y[I*4+J],1+0.5*V);
    end;
    for I:=0 to 2 do for J:=0 to 3 do begin
      V:=0;
      for K:=0 to 1 do V:=V+A[K*3+I]*D[K*4+J];
      Verify(DW[I*4+J],0.5*V);
    end;
    for I:=0 to 1 do for J:=0 to 2 do begin
      V:=0;
      for K:=0 to 3 do V:=V+D[I*4+K]*W[J*4+K];
      Verify(DX[I*3+J],0.5*V);
    end;
    WriteLn('OK');
  finally GPU.Free; end;
end.

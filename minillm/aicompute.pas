unit aicompute;
{$mode objfpc}{$H+}
interface
uses SysUtils;
type
  TAIComputeDevice = (cdCPU, cdCUDA, cdAuto, cdOpenGL);
  TAIFloatVector = array of Single;
  TAIMatMulBackend = function(const A,B: array of Single;
    Rows, InnerSize, Cols: Integer; out C: TAIFloatVector): Boolean of object;
  TAICompute = class
  public
    Device: TAIComputeDevice;
    FallbackToCPU: Boolean;
    CUDA, OpenGL: TAIMatMulBackend;
    ActiveDevice: TAIComputeDevice;
    constructor Create;
    function MatMul(const A,B: array of Single; Rows, InnerSize, Cols: Integer): TAIFloatVector;
  end;
implementation
constructor TAICompute.Create;
begin
  inherited Create;
  Device:=cdCPU; ActiveDevice:=cdCPU; FallbackToCPU:=True;
end;
function TAICompute.MatMul(const A,B: array of Single; Rows, InnerSize, Cols: Integer): TAIFloatVector;
var I,J,K: Integer; Sum: Double;
  function TryBackend(Backend: TAIMatMulBackend; Kind: TAIComputeDevice): Boolean;
  var Output: TAIFloatVector;
  begin
    Result:=False;
    if not Assigned(Backend) then Exit;
    try
      if not Backend(A,B,Rows,InnerSize,Cols,Output) then Exit;
      if Length(Output)<>Rows*Cols then Exit;
      MatMul:=Output; ActiveDevice:=Kind; Result:=True;
    except
      if not FallbackToCPU then raise;
    end;
  end;
begin
  if (Rows<=0) or (InnerSize<=0) or (Cols<=0) or
     (Int64(Rows)*InnerSize>High(Integer)) or
     (Int64(InnerSize)*Cols>High(Integer)) or
     (Int64(Rows)*Cols>High(Integer)) then
    raise EArgumentException.Create('Invalid matrix dimensions');
  if (Length(A)<>Rows*InnerSize) or (Length(B)<>InnerSize*Cols) then
    raise EArgumentException.Create('Invalid matrix data');
  if Device in [cdCUDA,cdAuto] then
    if TryBackend(CUDA,cdCUDA) then Exit;
  if Device in [cdOpenGL,cdAuto] then
    if TryBackend(OpenGL,cdOpenGL) then Exit;
  if (Device<>cdCPU) and not FallbackToCPU then
    raise Exception.Create('Requested compute backend unavailable');
  ActiveDevice:=cdCPU;
  SetLength(Result,Rows*Cols);
  for I:=0 to Rows-1 do
    for J:=0 to Cols-1 do
    begin
      Sum:=0;
      for K:=0 to InnerSize-1 do
        Sum:=Sum+Double(A[I*InnerSize+K])*B[K*Cols+J];
      Result[I*Cols+J]:=Sum;
    end;
end;
end.

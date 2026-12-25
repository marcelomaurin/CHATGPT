unit aitransformerblock;
{$mode objfpc}{$H+}
interface
uses SysUtils, Math, aicompute, aitransformerprojection;
function TransformerBlock(Compute: TAICompute;
 const X,WQ,WK,WV,WO,W1,W2: array of Single;
 Tokens,Width,Heads,Hidden: Integer): TAIFloatVector;
implementation
function Normalize(const X: array of Single; Tokens,Width: Integer): TAIFloatVector;
var T,D,I: Integer; Mean,Variance,Delta: Double;
begin
 SetLength(Result,Length(X));
 for T:=0 to Tokens-1 do begin
  Mean:=0; Variance:=0;
  for D:=0 to Width-1 do Mean:=Mean+X[T*Width+D];
  Mean:=Mean/Width;
  for D:=0 to Width-1 do begin
   Delta:=X[T*Width+D]-Mean; Variance:=Variance+Delta*Delta;
  end;
  Variance:=Sqrt(Variance/Width+1E-5);
  for D:=0 to Width-1 do begin
   I:=T*Width+D; Result[I]:=(X[I]-Mean)/Variance;
  end;
 end;
end;
function TransformerBlock(Compute: TAICompute;
 const X,WQ,WK,WV,WO,W1,W2: array of Single;
 Tokens,Width,Heads,Hidden: Integer): TAIFloatVector;
var N,A,R,H,F: TAIFloatVector; I: Integer;
begin
 if Compute=nil then raise EArgumentException.Create('Compute required');
 if (Tokens<1) or (Tokens>512) or (Width<1) or (Width>1024) or
    (Hidden<1) or (Hidden>4096) then raise EArgumentException.Create('Invalid dimensions');
 if (Length(X)<>Tokens*Width) or (Length(W1)<>Width*Hidden) or
    (Length(W2)<>Hidden*Width) then raise EArgumentException.Create('Invalid weights');
 N:=Normalize(X,Tokens,Width);
 A:=ProjectAttention(Compute,N,WQ,WK,WV,WO,Tokens,Width,Heads);
 SetLength(R,Length(X));
 for I:=0 to High(R) do R[I]:=X[I]+A[I];
 N:=Normalize(R,Tokens,Width);
 H:=Compute.MatMul(N,W1,Tokens,Width,Hidden);
 for I:=0 to High(H) do if H[I]<0 then H[I]:=0;
 F:=Compute.MatMul(H,W2,Tokens,Hidden,Width);
 SetLength(Result,Length(R));
 for I:=0 to High(R) do Result[I]:=R[I]+F[I];
end;
end.

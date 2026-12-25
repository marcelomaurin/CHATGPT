unit aitransformerprojection;
{$mode objfpc}{$H+}
interface
uses SysUtils, aicompute, aitransformerattention;
function ProjectAttention(Compute: TAICompute; const X,WQ,WK,WV,WO: array of Single;
  Tokens,Width,Heads: Integer): TAIFloatVector;
implementation
function ProjectAttention(Compute: TAICompute; const X,WQ,WK,WV,WO: array of Single;
  Tokens,Width,Heads: Integer): TAIFloatVector;
var Q,K,V,A: TAIFloatVector; QD,KD,VD,AD: TAttentionVector; I: Integer;
begin
  if Compute=nil then raise EArgumentException.Create('Compute required');
  if (Tokens<1) or (Tokens>512) or (Width<1) or (Width>1024) or
     (Heads<1) or (Heads>Width) then raise EArgumentException.Create('Invalid dimensions');
  if Width mod Heads<>0 then raise EArgumentException.Create('Invalid head width');
  if (Length(X)<>Tokens*Width) or (Length(WQ)<>Width*Width) or
     (Length(WK)<>Width*Width) or (Length(WV)<>Width*Width) or
     (Length(WO)<>Width*Width) then raise EArgumentException.Create('Invalid projection weights');
  Q:=Compute.MatMul(X,WQ,Tokens,Width,Width);
  K:=Compute.MatMul(X,WK,Tokens,Width,Width);
  V:=Compute.MatMul(X,WV,Tokens,Width,Width);
  SetLength(QD,Length(Q)); SetLength(KD,Length(K)); SetLength(VD,Length(V));
  for I:=0 to High(Q) do begin QD[I]:=Q[I]; KD[I]:=K[I]; VD[I]:=V[I]; end;
  AD:=CausalAttention(QD,KD,VD,Tokens,Width,Heads);
  SetLength(A,Length(AD));
  for I:=0 to High(A) do A[I]:=AD[I];
  Result:=Compute.MatMul(A,WO,Tokens,Width,Width);
end;
end.

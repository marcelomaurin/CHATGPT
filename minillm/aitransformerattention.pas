unit aitransformerattention;
{$mode objfpc}{$H+}
interface
uses SysUtils, Math;
type
  TAttentionVector = array of Double;
function CausalAttention(const Q,K,V: array of Double;
  Tokens, Width, Heads: Integer): TAttentionVector;
implementation
function CausalAttention(const Q,K,V: array of Double;
  Tokens, Width, Heads: Integer): TAttentionVector;
var T,S,H,D,HeadWidth,Offset,I: Integer;
    Scale,Score,Peak,Total: Double;
    Weights: TAttentionVector;
begin
  if (Tokens<1) or (Tokens>512) or (Width<1) or (Width>1024) or
     (Heads<1) or (Heads>Width) then
    raise EArgumentException.Create('Invalid attention dimensions');
  if Width mod Heads<>0 then raise EArgumentException.Create('Invalid head width');
  if (Length(Q)<>Tokens*Width) or (Length(K)<>Length(Q)) or
     (Length(V)<>Length(Q)) then raise EArgumentException.Create('Invalid tensor size');
  for I:=0 to High(Q) do
    if IsNan(Q[I]) or IsInfinite(Q[I]) or IsNan(K[I]) or IsInfinite(K[I]) or
       IsNan(V[I]) or IsInfinite(V[I]) then raise EArgumentException.Create('Nonfinite tensor');
  HeadWidth:=Width div Heads;
  Scale:=1/Sqrt(HeadWidth);
  SetLength(Result,Tokens*Width);
  SetLength(Weights,Tokens);
  for T:=0 to Tokens-1 do
    for H:=0 to Heads-1 do
    begin
      Offset:=H*HeadWidth;
      Peak:=-Infinity;
      for S:=0 to T do
      begin
        Score:=0;
        for D:=0 to HeadWidth-1 do
          Score:=Score+Q[T*Width+Offset+D]*K[S*Width+Offset+D];
        Score:=Score*Scale;
        if IsNan(Score) or IsInfinite(Score) then raise EArgumentException.Create('Attention overflow');
        Weights[S]:=Score;
        if Score>Peak then Peak:=Score;
      end;
      Total:=0;
      for S:=0 to T do
      begin
        Weights[S]:=Exp(Weights[S]-Peak);
        Total:=Total+Weights[S];
      end;
      for D:=0 to HeadWidth-1 do
      begin
        Score:=0;
        for S:=0 to T do
          Score:=Score+(Weights[S]/Total)*V[S*Width+Offset+D];
        Result[T*Width+Offset+D]:=Score;
      end;
    end;
end;
end.

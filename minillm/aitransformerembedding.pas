unit aitransformerembedding;
{$mode objfpc}{$H+}
interface
uses SysUtils, Math, aicompute;
function EmbedTokens(const Tokens: array of Integer; const Weights: array of Single;
 Vocabulary,Width: Integer; StartPosition: Integer=0): TAIFloatVector;
implementation
function EmbedTokens(const Tokens: array of Integer; const Weights: array of Single;
 Vocabulary,Width: Integer; StartPosition: Integer): TAIFloatVector;
var T,D,ID: Integer; Angle,Value: Double;
begin
 if (Vocabulary<1) or (Width<1) or (Width>1024) or
    (Length(Tokens)<1) or (Length(Tokens)>512) or (StartPosition<0) or
    (Int64(StartPosition)+Length(Tokens)>High(Integer)) then
   raise EArgumentException.Create('Invalid embedding dimensions');
 if Int64(Vocabulary)*Width<>Length(Weights) then
   raise EArgumentException.Create('Invalid embedding weights');
 SetLength(Result,Length(Tokens)*Width);
 for T:=0 to High(Tokens) do begin
  ID:=Tokens[T];
  if (ID<0) or (ID>=Vocabulary) then raise EArgumentException.Create('Invalid token ID');
  for D:=0 to Width-1 do begin
   Angle:=(StartPosition+T)/Power(10000.0,2.0*(D div 2)/Width);
   if Odd(D) then Value:=Cos(Angle) else Value:=Sin(Angle);
   Result[T*Width+D]:=Weights[ID*Width+D]+Value;
  end;
 end;
end;
end.

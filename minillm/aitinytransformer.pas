unit aitinytransformer;
{$mode objfpc}{$H+}
interface
uses SysUtils, Math, aicompute, aitokenizer, aitransformerembedding,
 aitransformerblock, aitransformeroutput;
type
 TAITinyTransformer=class
 private
  FCompute: TAICompute;
  FWidth,FHeads,FHidden: Integer;
  E,Q,K,V,O,W1,W2,OutWeights: TAIFloatVector;
  FSeed: Cardinal;
  procedure InitWeights(var W: TAIFloatVector; Count,FanIn: Integer);
 public
  constructor Create(ACompute: TAICompute; Width,Heads,Hidden: Integer; Seed: Cardinal);
  function Logits(const Tokens: array of Integer): TAIFloatVector;
  function Predict(const Tokens: array of Integer): Integer;
  function TrainNextToken(const Tokens: array of Integer; Target: Integer; Rate: Single=0.01): Double;
 end;
implementation
procedure TAITinyTransformer.InitWeights(var W: TAIFloatVector; Count,FanIn: Integer);
var I: Integer; Scale: Double;
begin
 SetLength(W,Count); Scale:=Sqrt(3.0/FanIn);
 for I:=0 to High(W) do begin
  FSeed:=FSeed xor (FSeed shl 13);
  FSeed:=FSeed xor (FSeed shr 17);
  FSeed:=FSeed xor (FSeed shl 5);
  W[I]:=(2.0*(FSeed/4294967296.0)-1.0)*Scale;
 end;
end;
constructor TAITinyTransformer.Create(ACompute: TAICompute; Width,Heads,Hidden: Integer; Seed: Cardinal);
begin
 inherited Create;
 if ACompute=nil then raise EArgumentException.Create('Compute required');
 if (Width<1) or (Width>1024) or (Heads<1) or (Heads>Width) or
    (Hidden<1) or (Hidden>4096) then raise EArgumentException.Create('Invalid dimensions');
 if Width mod Heads<>0 then raise EArgumentException.Create('Invalid heads');
 FCompute:=ACompute; FWidth:=Width; FHeads:=Heads; FHidden:=Hidden;
 FSeed:=Seed; if FSeed=0 then FSeed:=1;
 InitWeights(E,TokenVocabulary*Width,Width);
 InitWeights(Q,Width*Width,Width); InitWeights(K,Width*Width,Width);
 InitWeights(V,Width*Width,Width); InitWeights(O,Width*Width,Width);
 InitWeights(W1,Width*Hidden,Width); InitWeights(W2,Hidden*Width,Hidden);
 InitWeights(OutWeights,Width*TokenVocabulary,Width);
end;
function TAITinyTransformer.Logits(const Tokens: array of Integer): TAIFloatVector;
var X,H: TAIFloatVector;
begin
 X:=EmbedTokens(Tokens,E,TokenVocabulary,FWidth);
 H:=TransformerBlock(FCompute,X,Q,K,V,O,W1,W2,Length(Tokens),FWidth,FHeads,FHidden);
 Result:=NextTokenLogits(FCompute,H,OutWeights,Length(Tokens),FWidth,TokenVocabulary);
end;
function TAITinyTransformer.Predict(const Tokens: array of Integer): Integer;
begin
 Result:=GreedyToken(Logits(Tokens));
end;
function TAITinyTransformer.TrainNextToken(const Tokens: array of Integer; Target: Integer; Rate: Single): Double;
var X,H,L,P: TAIFloatVector; D,J,Offset: Integer; G: Double;
begin
 if (Target<0) or (Target>=TokenVocabulary) or IsNan(Rate) or
    IsInfinite(Rate) or (Rate<=0) or (Rate>0.1) then
   raise EArgumentException.Create('Invalid training parameters');
 X:=EmbedTokens(Tokens,E,TokenVocabulary,FWidth);
 H:=TransformerBlock(FCompute,X,Q,K,V,O,W1,W2,Length(Tokens),FWidth,FHeads,FHidden);
 L:=NextTokenLogits(FCompute,H,OutWeights,Length(Tokens),FWidth,TokenVocabulary);
 P:=TokenProbabilities(L);
 Result:=-Ln(Max(Double(P[Target]),1E-30));
 Offset:=(Length(Tokens)-1)*FWidth;
 for D:=0 to FWidth-1 do
  for J:=0 to TokenVocabulary-1 do begin
   G:=P[J]-Ord(J=Target);
   OutWeights[D*TokenVocabulary+J]:=OutWeights[D*TokenVocabulary+J]-Rate*G*H[Offset+D];
  end;
end;
end.

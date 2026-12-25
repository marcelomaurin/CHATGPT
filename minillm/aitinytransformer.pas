unit aitinytransformer;
{$mode objfpc}{$H+}
interface
uses Classes, SysUtils, Math, aicompute, aitokenizer, aitransformerembedding,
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
  procedure LearnReward(const Tokens: array of Integer; ActionToken: Integer; Reward: Single; Rate: Single=0.01);
  procedure SaveWeights(Stream: TStream);
  procedure LoadWeights(Stream: TStream);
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
procedure TAITinyTransformer.SaveWeights(Stream: TStream);
var Header: array[0..4] of LongInt;
 procedure WriteVector(const W: TAIFloatVector);
 begin
  if Length(W)>0 then Stream.WriteBuffer(W[0],Length(W)*SizeOf(Single));
 end;
begin
 if Stream=nil then raise EArgumentException.Create('Stream required');
 Header[0]:=$31545441; Header[1]:=FWidth; Header[2]:=FHeads;
 Header[3]:=FHidden; Header[4]:=TokenVocabulary;
 Stream.WriteBuffer(Header,SizeOf(Header));
 WriteVector(E); WriteVector(Q); WriteVector(K); WriteVector(V); WriteVector(O);
 WriteVector(W1); WriteVector(W2); WriteVector(OutWeights);
end;
procedure TAITinyTransformer.LoadWeights(Stream: TStream);
var Header: array[0..4] of LongInt;
 NE,NQ,NK,NV,NO,N1,N2,NOut: TAIFloatVector;
 procedure ReadVector(var W: TAIFloatVector; Count: Integer);
 var I: Integer;
 begin
  SetLength(W,Count);
  if Count>0 then Stream.ReadBuffer(W[0],Count*SizeOf(Single));
  for I:=0 to High(W) do
   if IsNan(W[I]) or IsInfinite(W[I]) then raise EReadError.Create('Invalid neural weight');
 end;
begin
 if Stream=nil then raise EArgumentException.Create('Stream required');
 Stream.ReadBuffer(Header,SizeOf(Header));
 if (Header[0]<>$31545441) or (Header[1]<>FWidth) or
    (Header[2]<>FHeads) or (Header[3]<>FHidden) or
    (Header[4]<>TokenVocabulary) then raise EReadError.Create('Incompatible transformer weights');
 ReadVector(NE,Length(E)); ReadVector(NQ,Length(Q)); ReadVector(NK,Length(K));
 ReadVector(NV,Length(V)); ReadVector(NO,Length(O)); ReadVector(N1,Length(W1));
 ReadVector(N2,Length(W2)); ReadVector(NOut,Length(OutWeights));
 E:=NE; Q:=NQ; K:=NK; V:=NV; O:=NO; W1:=N1; W2:=N2; OutWeights:=NOut;
end;
procedure TAITinyTransformer.LearnReward(const Tokens: array of Integer; ActionToken: Integer; Reward: Single; Rate: Single);
var X,H,L,P: TAIFloatVector; D,J,Offset: Integer; G,Feature: Double;
begin
 if (ActionToken<0) or (ActionToken>=TokenVocabulary) or
    IsNan(Reward) or IsInfinite(Reward) or IsNan(Rate) or IsInfinite(Rate) or
    (Rate<=0) or (Rate>0.1) then raise EArgumentException.Create('Invalid reward parameters');
 Reward:=Max(-1.0,Min(1.0,Reward));
 if Reward=0 then Exit;
 X:=EmbedTokens(Tokens,E,TokenVocabulary,FWidth);
 H:=TransformerBlock(FCompute,X,Q,K,V,O,W1,W2,Length(Tokens),FWidth,FHeads,FHidden);
 L:=NextTokenLogits(FCompute,H,OutWeights,Length(Tokens),FWidth,TokenVocabulary);
 P:=TokenProbabilities(L);
 Offset:=(Length(Tokens)-1)*FWidth;
 for D:=0 to FWidth-1 do begin
  Feature:=Max(-5.0,Min(5.0,H[Offset+D]));
  for J:=0 to TokenVocabulary-1 do begin
   G:=Reward*(Ord(J=ActionToken)-P[J]);
   OutWeights[D*TokenVocabulary+J]:=Max(-10.0,Min(10.0,
    OutWeights[D*TokenVocabulary+J]+Rate*G*Feature));
  end;
 end;
end;
end.

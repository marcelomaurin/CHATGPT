unit aitransformeroutput;
{$mode objfpc}{$H+}
interface
uses SysUtils, Math, aicompute;
function NextTokenLogits(Compute: TAICompute; const State,Weights: array of Single;
 Tokens,Width,Vocabulary: Integer): TAIFloatVector;
function TokenProbabilities(const Logits: array of Single; Temperature: Single=1): TAIFloatVector;
function GreedyToken(const Logits: array of Single): Integer;
implementation
function NextTokenLogits(Compute: TAICompute; const State,Weights: array of Single;
 Tokens,Width,Vocabulary: Integer): TAIFloatVector;
var Last: TAIFloatVector; I: Integer;
begin
 if Compute=nil then raise EArgumentException.Create('Compute required');
 if (Tokens<1) or (Tokens>512) or (Width<1) or (Width>1024) or
    (Vocabulary<1) or (Vocabulary>65536) then raise EArgumentException.Create('Invalid dimensions');
 if (Length(State)<>Tokens*Width) or (Length(Weights)<>Width*Vocabulary) then
    raise EArgumentException.Create('Invalid output weights');
 SetLength(Last,Width);
 for I:=0 to Width-1 do Last[I]:=State[(Tokens-1)*Width+I];
 Result:=Compute.MatMul(Last,Weights,1,Width,Vocabulary);
end;
function TokenProbabilities(const Logits: array of Single; Temperature: Single): TAIFloatVector;
var I: Integer; Peak,Total: Double;
begin
 if (Length(Logits)=0) or IsNan(Temperature) or IsInfinite(Temperature) or
    (Temperature<=0) then raise EArgumentException.Create('Invalid softmax input');
 Peak:=-Infinity;
 for I:=0 to High(Logits) do begin
  if IsNan(Logits[I]) or IsInfinite(Logits[I]) then raise EArgumentException.Create('Nonfinite logit');
  if Logits[I]>Peak then Peak:=Logits[I];
 end;
 SetLength(Result,Length(Logits)); Total:=0;
 for I:=0 to High(Logits) do begin
  Result[I]:=Exp((Double(Logits[I])-Peak)/Temperature); Total:=Total+Result[I];
 end;
 for I:=0 to High(Result) do Result[I]:=Result[I]/Total;
end;
function GreedyToken(const Logits: array of Single): Integer;
var I: Integer;
begin
 if Length(Logits)=0 then raise EArgumentException.Create('Empty logits');
 Result:=0;
 for I:=0 to High(Logits) do begin
  if IsNan(Logits[I]) or IsInfinite(Logits[I]) then raise EArgumentException.Create('Nonfinite logit');
  if Logits[I]>Logits[Result] then Result:=I;
 end;
end;
end.

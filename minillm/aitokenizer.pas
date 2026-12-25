unit aitokenizer;
{$mode objfpc}{$H+}
interface
uses SysUtils;
const
  TokenPAD=256;
  TokenBOS=257;
  TokenEOS=258;
  TokenVocabulary=259;
type TTokenIDs=array of Integer;
function EncodeText(const Value: UTF8String; AddBoundary: Boolean=True): TTokenIDs;
function DecodeText(const Tokens: array of Integer): UTF8String;
implementation
function EncodeText(const Value: UTF8String; AddBoundary: Boolean): TTokenIDs;
var I,Offset: Integer;
begin
  Offset:=Ord(AddBoundary);
  if Length(Value)>512-2*Offset then raise EArgumentException.Create('Token context exceeds 512');
  SetLength(Result,Length(Value)+2*Offset);
  if AddBoundary then begin Result[0]:=TokenBOS; Result[High(Result)]:=TokenEOS; end;
  for I:=1 to Length(Value) do Result[I-1+Offset]:=Ord(Value[I]);
end;
function DecodeText(const Tokens: array of Integer): UTF8String;
var I,N: Integer;
begin
  SetLength(Result,Length(Tokens)); N:=0;
  for I:=0 to High(Tokens) do
    case Tokens[I] of
      0..255: begin Inc(N); Result[N]:=AnsiChar(Tokens[I]); end;
      TokenEOS: Break;
      TokenPAD,TokenBOS: ;
      else raise EArgumentException.Create('Invalid token');
    end;
  SetLength(Result,N);
end;
end.

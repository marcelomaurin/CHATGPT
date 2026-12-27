unit aisha256;

{ AI Project Core - SHA-256 de arquivo e de texto (FIPS 180-4), em hexadecimal
  minusculo. O FPC 3.2.2 nao traz. So RTL, sem tela. }

{$mode objfpc}{$H+}
{$Q-}{$R-}

interface

uses
  Classes, SysUtils;

function AISha256Stream(S: TStream): string;
function AISha256Text(const S: string): string;
{ '' se o arquivo nao existe ou nao abre }
function AISha256File(const AFileName: string): string;

implementation

const
  K: array[0..63] of LongWord = (
    $428a2f98, $71374491, $b5c0fbcf, $e9b5dba5, $3956c25b, $59f111f1, $923f82a4, $ab1c5ed5,
    $d807aa98, $12835b01, $243185be, $550c7dc3, $72be5d74, $80deb1fe, $9bdc06a7, $c19bf174,
    $e49b69c1, $efbe4786, $0fc19dc6, $240ca1cc, $2de92c6f, $4a7484aa, $5cb0a9dc, $76f988da,
    $983e5152, $a831c66d, $b00327c8, $bf597fc7, $c6e00bf3, $d5a79147, $06ca6351, $14292967,
    $27b70a85, $2e1b2138, $4d2c6dfc, $53380d13, $650a7354, $766a0abb, $81c2c92e, $92722c85,
    $a2bfe8a1, $a81a664b, $c24b8b70, $c76c51a3, $d192e819, $d6990624, $f40e3585, $106aa070,
    $19a4c116, $1e376c08, $2748774c, $34b0bcb5, $391c0cb3, $4ed8aa4a, $5b9cca4f, $682e6ff3,
    $748f82ee, $78a5636f, $84c87814, $8cc70208, $90befffa, $a4506ceb, $bef9a3f7, $c67178f2);

type
  TState = array[0..7] of LongWord;
  TBlock = array[0..63] of Byte;

procedure Compress(var H: TState; const B: TBlock);
var W: array[0..63] of LongWord; S: TState; I, J: Integer; T1, T2: LongWord;
begin
  for I := 0 to 15 do
    W[I] := (LongWord(B[4 * I]) shl 24) or (LongWord(B[4 * I + 1]) shl 16) or (LongWord(B[4 * I + 2]) shl 8) or B[4 * I + 3];
  for I := 16 to 63 do
    W[I] := W[I - 16] + (RorDWord(W[I - 15], 7) xor RorDWord(W[I - 15], 18) xor (W[I - 15] shr 3)) +
      W[I - 7] + (RorDWord(W[I - 2], 17) xor RorDWord(W[I - 2], 19) xor (W[I - 2] shr 10));
  S := H;
  for I := 0 to 63 do
  begin
    T1 := S[7] + (RorDWord(S[4], 6) xor RorDWord(S[4], 11) xor RorDWord(S[4], 25)) +
      ((S[4] and S[5]) xor ((not S[4]) and S[6])) + K[I] + W[I];
    T2 := (RorDWord(S[0], 2) xor RorDWord(S[0], 13) xor RorDWord(S[0], 22)) +
      ((S[0] and S[1]) xor (S[0] and S[2]) xor (S[1] and S[2]));
    for J := 7 downto 1 do S[J] := S[J - 1];
    S[4] := S[4] + T1;
    S[0] := T1 + T2;
  end;
  for I := 0 to 7 do H[I] := H[I] + S[I];
end;

function AISha256Stream(S: TStream): string;
const START: TState = ($6a09e667, $bb67ae85, $3c6ef372, $a54ff53a, $510e527f, $9b05688c, $1f83d9ab, $5be0cd19);
var H: TState; B: TBlock; Buf: array[0..65535] of Byte; N, P, Used, I: Integer; Total: QWord;
begin
  H := START; Total := 0; Used := 0; B := Default(TBlock);
  repeat
    N := S.Read(Buf, SizeOf(Buf));
    P := 0; Inc(Total, N);
    while P < N do
    begin
      I := SizeOf(B) - Used;
      if I > N - P then I := N - P;
      Move(Buf[P], B[Used], I);
      Inc(Used, I); Inc(P, I);
      if Used = SizeOf(B) then begin Compress(H, B); Used := 0; end;
    end;
  until N <= 0;
  { fim: um bit 1, zeros e o tamanho em bits }
  B[Used] := $80; Inc(Used);
  if Used > 56 then
  begin
    FillChar(B[Used], SizeOf(B) - Used, 0);
    Compress(H, B); Used := 0;
  end;
  FillChar(B[Used], SizeOf(B) - Used, 0);
  Total := Total * 8;
  for I := 0 to 7 do B[63 - I] := Byte(Total shr (8 * I));
  Compress(H, B);
  Result := '';
  for I := 0 to 7 do Result := Result + LowerCase(IntToHex(Int64(H[I]), 8));
end;

function AISha256Text(const S: string): string;
var M: TStringStream;
begin
  M := TStringStream.Create(S);
  try Result := AISha256Stream(M); finally M.Free; end;
end;

function AISha256File(const AFileName: string): string;
var F: TFileStream;
begin
  Result := '';
  if not FileExists(AFileName) then Exit;
  try
    F := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
    try Result := AISha256Stream(F); finally F.Free; end;
  except
    on E: EStreamError do Result := '';
  end;
end;

end.

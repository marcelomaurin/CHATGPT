unit aisha256;

{ AI Project Core - SHA-256 de arquivo e de texto (FIPS 180-4), em hexadecimal
  minusculo. O FPC 3.2.2 nao traz. So RTL, sem tela. }

{$mode objfpc}{$H+}
{$Q-}{$R-}

interface

uses
  Classes, SysUtils;

type
  TAISha256State = array[0..7] of LongWord;
  TAISha256Block = array[0..63] of Byte;

const
  AI_SHA256_START: TAISha256State = ($6a09e667, $bb67ae85, $3c6ef372, $a54ff53a, $510e527f, $9b05688c, $1f83d9ab, $5be0cd19);

{ um bloco de 64 bytes, para quem monta outra conta em cima (HMAC, PBKDF2) }
procedure AISha256Compress(var H: TAISha256State; const B: TAISha256Block);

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

{ as oito variaveis trocam de papel em vez de andar: a conta de senha chama isto
  mais de um milhao de vezes }
procedure AISha256Compress(var H: TAISha256State; const B: TAISha256Block);
{$PUSH}{$R-}{$Q-}
var W: array[0..63] of LongWord; I: Integer; A0, B0, C0, D0, E0, F0, G0, H0: LongWord;

begin
  for I := 0 to 15 do W[I] := BEtoN(PLongWord(@B[4 * I])^);
  for I := 16 to 63 do
    W[I] := W[I - 16] + (RorDWord(W[I - 15], 7) xor RorDWord(W[I - 15], 18) xor (W[I - 15] shr 3)) +
      W[I - 7] + (RorDWord(W[I - 2], 17) xor RorDWord(W[I - 2], 19) xor (W[I - 2] shr 10));
  A0 := H[0]; B0 := H[1]; C0 := H[2]; D0 := H[3]; E0 := H[4]; F0 := H[5]; G0 := H[6]; H0 := H[7];
  I := 0;
  repeat
    H0 := H0 + (RorDWord(E0, 6) xor RorDWord(E0, 11) xor RorDWord(E0, 25)) + ((E0 and F0) xor ((not E0) and G0)) + K[I + 0] + W[I + 0];
    D0 := D0 + H0;
    H0 := H0 + (RorDWord(A0, 2) xor RorDWord(A0, 13) xor RorDWord(A0, 22)) + ((A0 and B0) xor (A0 and C0) xor (B0 and C0));
    G0 := G0 + (RorDWord(D0, 6) xor RorDWord(D0, 11) xor RorDWord(D0, 25)) + ((D0 and E0) xor ((not D0) and F0)) + K[I + 1] + W[I + 1];
    C0 := C0 + G0;
    G0 := G0 + (RorDWord(H0, 2) xor RorDWord(H0, 13) xor RorDWord(H0, 22)) + ((H0 and A0) xor (H0 and B0) xor (A0 and B0));
    F0 := F0 + (RorDWord(C0, 6) xor RorDWord(C0, 11) xor RorDWord(C0, 25)) + ((C0 and D0) xor ((not C0) and E0)) + K[I + 2] + W[I + 2];
    B0 := B0 + F0;
    F0 := F0 + (RorDWord(G0, 2) xor RorDWord(G0, 13) xor RorDWord(G0, 22)) + ((G0 and H0) xor (G0 and A0) xor (H0 and A0));
    E0 := E0 + (RorDWord(B0, 6) xor RorDWord(B0, 11) xor RorDWord(B0, 25)) + ((B0 and C0) xor ((not B0) and D0)) + K[I + 3] + W[I + 3];
    A0 := A0 + E0;
    E0 := E0 + (RorDWord(F0, 2) xor RorDWord(F0, 13) xor RorDWord(F0, 22)) + ((F0 and G0) xor (F0 and H0) xor (G0 and H0));
    D0 := D0 + (RorDWord(A0, 6) xor RorDWord(A0, 11) xor RorDWord(A0, 25)) + ((A0 and B0) xor ((not A0) and C0)) + K[I + 4] + W[I + 4];
    H0 := H0 + D0;
    D0 := D0 + (RorDWord(E0, 2) xor RorDWord(E0, 13) xor RorDWord(E0, 22)) + ((E0 and F0) xor (E0 and G0) xor (F0 and G0));
    C0 := C0 + (RorDWord(H0, 6) xor RorDWord(H0, 11) xor RorDWord(H0, 25)) + ((H0 and A0) xor ((not H0) and B0)) + K[I + 5] + W[I + 5];
    G0 := G0 + C0;
    C0 := C0 + (RorDWord(D0, 2) xor RorDWord(D0, 13) xor RorDWord(D0, 22)) + ((D0 and E0) xor (D0 and F0) xor (E0 and F0));
    B0 := B0 + (RorDWord(G0, 6) xor RorDWord(G0, 11) xor RorDWord(G0, 25)) + ((G0 and H0) xor ((not G0) and A0)) + K[I + 6] + W[I + 6];
    F0 := F0 + B0;
    B0 := B0 + (RorDWord(C0, 2) xor RorDWord(C0, 13) xor RorDWord(C0, 22)) + ((C0 and D0) xor (C0 and E0) xor (D0 and E0));
    A0 := A0 + (RorDWord(F0, 6) xor RorDWord(F0, 11) xor RorDWord(F0, 25)) + ((F0 and G0) xor ((not F0) and H0)) + K[I + 7] + W[I + 7];
    E0 := E0 + A0;
    A0 := A0 + (RorDWord(B0, 2) xor RorDWord(B0, 13) xor RorDWord(B0, 22)) + ((B0 and C0) xor (B0 and D0) xor (C0 and D0));
    Inc(I, 8);
  until I = 64;
  Inc(H[0], A0); Inc(H[1], B0); Inc(H[2], C0); Inc(H[3], D0); Inc(H[4], E0); Inc(H[5], F0); Inc(H[6], G0); Inc(H[7], H0);
end;
{$POP}

function AISha256Stream(S: TStream): string;
var H: TAISha256State; B: TAISha256Block; Buf: array[0..65535] of Byte; N, P, Used, I: Integer; Total: QWord;
begin
  H := AI_SHA256_START; Total := 0; Used := 0; B := Default(TAISha256Block);
  repeat
    N := S.Read(Buf, SizeOf(Buf));
    P := 0; Inc(Total, N);
    while P < N do
    begin
      I := SizeOf(B) - Used;
      if I > N - P then I := N - P;
      Move(Buf[P], B[Used], I);
      Inc(Used, I); Inc(P, I);
      if Used = SizeOf(B) then begin AISha256Compress(H, B); Used := 0; end;
    end;
  until N <= 0;
  { fim: um bit 1, zeros e o tamanho em bits }
  B[Used] := $80; Inc(Used);
  if Used > 56 then
  begin
    FillChar(B[Used], SizeOf(B) - Used, 0);
    AISha256Compress(H, B); Used := 0;
  end;
  FillChar(B[Used], SizeOf(B) - Used, 0);
  Total := Total * 8;
  for I := 0 to 7 do B[63 - I] := Byte(Total shr (8 * I));
  AISha256Compress(H, B);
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

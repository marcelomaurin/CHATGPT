unit aipasswordkey;

{ Senha de pessoa, sem guardar a senha: PBKDF2 com HMAC-SHA256 (RFC 8018).

  Quem entra faz a conta com o sal dela e entrega so o resultado; quem confere
  guarda so o SHA-256 desse resultado. Assim nem o servidor ve a senha, e uma
  copia do que ele guarda nao serve para entrar.

  Nao tem tela, rede nem arquivo. A conta demora de proposito: chame fora da
  linha da tela. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, aisha256;

const
  { recomendacao da OWASP para PBKDF2-HMAC-SHA256 }
  AI_PASSWORD_ROUNDS = 600000;

{ 32 bytes, em hexadecimal minusculo. ASaltHex em hexadecimal }
function AIDerivePassword(const APassword, ASaltHex: string; ARounds: Integer): string;
{ bytes sorteados pelo sistema, em hexadecimal. Levanta erro se o sistema nao der }
function AIRandomHex(ABytes: Integer): string;
{ codigo para ditar: sem 0, O, 1, I nem L. "K7QM-2XWD-9FRT" }
function AIInviteCode: string;
{ maiusculas, e sem espaco nem hifen: como a pessoa digitar }
function AINormalCode(const ACode: string): string;

implementation

{$IFDEF Windows}
{ RtlGenRandom }
function SystemRandom(Buffer: Pointer; Length: LongWord): ByteBool; stdcall; external 'advapi32.dll' name 'SystemFunction036';
{$ENDIF}

procedure RandomBytes(var B: TBytes);
{$IFNDEF Windows}var F: TFileStream;{$ENDIF}
begin
  if B = nil then Exit;
  {$IFDEF Windows}
  if not SystemRandom(@B[0], Length(B)) then raise Exception.Create('O sistema não gerou um número aleatório.');
  {$ELSE}
  F := TFileStream.Create('/dev/urandom', fmOpenRead or fmShareDenyNone);
  try F.ReadBuffer(B[0], Length(B)); finally F.Free; end;
  {$ENDIF}
end;

function AIRandomHex(ABytes: Integer): string;
var B: TBytes; I: Integer;
begin
  B := nil; SetLength(B, ABytes); RandomBytes(B); Result := '';
  for I := 0 to High(B) do Result := Result + LowerCase(IntToHex(B[I], 2));
end;

function AIInviteCode: string;
const LETTERS = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';   { 31 }
var B: TBytes; I, N: Integer;
begin
  Result := ''; B := nil; SetLength(B, 32); N := 0;
  repeat
    RandomBytes(B);
    for I := 0 to High(B) do
      { 248 = 8 * 31: o resto sairia mais para as primeiras letras }
      if (B[I] < 248) and (N < 12) then
      begin
        if (N > 0) and (N mod 4 = 0) then Result := Result + '-';
        Result := Result + LETTERS[B[I] mod 31 + 1]; Inc(N);
      end;
  until N = 12;
end;

function AINormalCode(const ACode: string): string;
var C: Char;
begin
  Result := '';
  for C in UpperCase(ACode) do if C in ['A'..'Z', '0'..'9'] then Result := Result + C;
end;

type
  { o HMAC com a chave ja absorvida: dois blocos a menos em cada volta }
  TMac = record Inner, Outer: TAISha256State; end;

procedure Put(var B: TAISha256Block; const H: TAISha256State);
var I: Integer;
begin
  for I := 0 to 7 do PLongWord(@B[4 * I])^ := NtoBE(H[I]);
end;

{ fecha um bloco com 32 bytes uteis, depois dos 64 da chave }
procedure Seal(var B: TAISha256Block);
begin
  FillChar(B[32], 32, 0); B[32] := $80; B[62] := 3; B[63] := 0;    { (64 + 32) * 8 = 768 }
end;

function MacOf(const AKey: string): TMac;
var B: TAISha256Block; I: Integer; K: string; D: string;
begin
  K := AKey;
  if Length(K) > 64 then
  begin
    D := AISha256Text(K); K := '';
    for I := 0 to 31 do K := K + Chr(StrToInt('$' + Copy(D, 2 * I + 1, 2)));
  end;
  for I := 0 to 63 do if I < Length(K) then B[I] := Ord(K[I + 1]) xor $36 else B[I] := $36;
  Result.Inner := AI_SHA256_START; AISha256Compress(Result.Inner, B);
  for I := 0 to 63 do B[I] := B[I] xor $36 xor $5C;
  Result.Outer := AI_SHA256_START; AISha256Compress(Result.Outer, B);
end;

{ HMAC de um texto qualquer }
function Mac(const M: TMac; const AText: string): TAISha256State;
var B: TAISha256Block; S: string; I: Integer; Bits: QWord;
begin
  Bits := QWord(64 + Length(AText)) * 8; S := AText + #$80;
  while Length(S) mod 64 <> 56 do S := S + #0;
  for I := 7 downto 0 do S := S + Chr((Bits shr (8 * I)) and $FF);
  Result := M.Inner;
  for I := 0 to Length(S) div 64 - 1 do begin Move(S[64 * I + 1], B, 64); AISha256Compress(Result, B); end;
  Put(B, Result); Seal(B);
  Result := M.Outer; AISha256Compress(Result, B);
end;

function AIDerivePassword(const APassword, ASaltHex: string; ARounds: Integer): string;
var M: TMac; U, T: TAISha256State; B: TAISha256Block; Salt: string; I, J, V: Integer;
begin
  if ARounds < 1 then raise Exception.Create('Número de voltas inválido.');
  if Odd(Length(ASaltHex)) then raise Exception.Create('Sal inválido.');
  Salt := '';
  for I := 0 to Length(ASaltHex) div 2 - 1 do
  begin
    if not TryStrToInt('$' + Copy(ASaltHex, 2 * I + 1, 2), V) then raise Exception.Create('Sal inválido.');
    Salt := Salt + Chr(V);
  end;
  M := MacOf(APassword);
  U := Mac(M, Salt + #0#0#0#1); T := U;
  for I := 2 to ARounds do
  begin
    Put(B, U); Seal(B); U := M.Inner; AISha256Compress(U, B);
    Put(B, U); Seal(B); U := M.Outer; AISha256Compress(U, B);
    for J := 0 to 7 do T[J] := T[J] xor U[J];
  end;
  Result := '';
  for I := 0 to 7 do Result := Result + LowerCase(IntToHex(Int64(T[I]), 8));
  FillChar(M, SizeOf(M), 0); FillChar(B, SizeOf(B), 0);
end;

end.

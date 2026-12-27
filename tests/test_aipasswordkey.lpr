program test_aipasswordkey;

{ Vetores do RFC 7914 e valores conferidos com hashlib.pbkdf2_hmac do Python. }

{$mode objfpc}{$H+}

uses
  SysUtils, aisha256, aipasswordkey;

var Passed, Failed: Integer;

procedure Check(Cond: Boolean; const What: string);
begin
  if Cond then Inc(Passed) else begin Inc(Failed); Writeln('FALHOU: ', What); end;
end;

function Hex(const S: string): string;
var C: Char;
begin
  Result := ''; for C in S do Result := Result + LowerCase(IntToHex(Ord(C), 2));
end;

function Refused(const ASalt: string; ARounds: Integer): Boolean;
begin
  Result := False; try Result := AIDerivePassword('x', ASalt, ARounds) = '-'; except Result := True; end;
end;

var S, T: string; I: Integer; Q: QWord; Ok: Boolean;
begin
  Check(AISha256Text('') = 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855', 'sha vazio');
  Check(AISha256Text('abc') = 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad', 'sha abc');
  Check(AISha256Text(StringOfChar('a', 1000000)) = 'cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0', 'sha de um milhao');
  Check(AIDerivePassword('passwd', Hex('salt'), 1) = '55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc', 'RFC 7914, 1 volta');
  Check(AIDerivePassword('Password', Hex('NaCl'), 80000) = '4ddcd8f60b98be21830cee5ef22701f9641a4418d04c0414aeff08876b34ab56', 'RFC 7914, 80 mil voltas');
  Check(AIDerivePassword(StringOfChar('x', 100), '00ff10', 3) = '0dad2570468c4dcf52ae86654ee0063a151561ec1a4834e4fcdcf4e003311301', 'senha maior que um bloco');
  Check(AIDerivePassword('', '', 2) = '97398411d6aea43a77acef92226ab8278d4db0668bd1d7a76a725f7680ac45c5', 'tudo vazio');
  Check(AIDerivePassword('a', '00', 2) <> AIDerivePassword('a', '01', 2), 'o sal muda tudo');
  Check(Refused('0', 1) and Refused('zz', 1) and Refused('00', 0), 'entrada errada e recusada');
  S := AIRandomHex(16); T := AIRandomHex(16);
  Check((Length(S) = 32) and (S <> T) and (AIRandomHex(0) = ''), 'sorteio');
  Ok := True;
  for I := 1 to 200 do begin S := AIInviteCode; Ok := Ok and (Length(S) = 14) and (S[5] = '-') and (S[10] = '-') and (Pos('0', S) + Pos('O', S) + Pos('1', S) + Pos('I', S) + Pos('L', S) = 0); end;
  Check(Ok and (AIInviteCode <> AIInviteCode), 'codigo para ditar');
  Check(AINormalCode(' k7qm 2xwd-9frt ') = 'K7QM2XWD9FRT', 'como a pessoa digitar');
  Q := GetTickCount64; S := AIDerivePassword('senha', '00', AI_PASSWORD_ROUNDS); Writeln('600 mil voltas: ', GetTickCount64 - Q, ' ms');
  if Failed = 0 then Writeln('PASS: ', Passed, ' checks') else begin Writeln('FAIL: ', Failed); Halt(1); end;
end.

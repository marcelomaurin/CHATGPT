program test_aichattranscript;
{ Teste de console (sem LCL) da conversa guardada.
  Compilar: fpc -Fu"../pacote/AI Project Core" test_aichattranscript.lpr }
{$mode objfpc}{$H+}
uses Classes, SysUtils, fpjson, jsonparser, aijsonutils, aichattranscript;
var Passed, Failed: Integer; A, B: TAIChatTranscript; J: TJSONArray; D: TJSONData; S1, S2: string; Raised: Boolean; T0: TDateTime;
procedure Check(Cond: Boolean; const What: string);
begin
  if Cond then Inc(Passed) else begin Inc(Failed); Writeln('FALHOU: ', What); end;
end;
begin
  T0 := EncodeDate(2026, 12, 27);
  A := TAIChatTranscript.Create; B := TAIChatTranscript.Create;
  try
    Check(not A.Add(acrUser, '  ', T0) and (A.Count = 0), 'fala vazia nao entra');
    Check((A.RecentStart(10) = 0), 'conversa vazia');
    A.Add(acrUser, '1234567890', T0); A.Add(acrAssistant, 'abcde', T0); A.Add(acrUser, 'fim', T0);
    Check((A.RecentStart(100) = 0) and (A.RecentStart(8) = 1) and (A.RecentStart(7) = 2), 'corta falas inteiras do inicio');
    Check(A.RecentStart(1) = 2, 'a ultima fala sempre entra');
    J := A.RecentJSON(8); try Check((J.Count = 2) and (J.Objects[0].Get('role', '') = 'assistant'), 'trecho em JSON'); finally J.Free; end;
    J := A.ToJSON; try S1 := J.AsJSON; B.LoadJSON(J); finally J.Free; end;
    J := B.ToJSON; try S2 := J.AsJSON; finally J.Free; end;
    Check((S1 = S2) and (B.Count = 3), 'ida e volta');
    D := GetJSON('[{"role":"system","text":"x"}]'); Raised := False;
    try try B.LoadJSON(D as TJSONArray); except on EAIJSONFormat do Raised := True; end; finally D.Free; end;
    Check(Raised and (B.Count = 3), 'papel desconhecido recusado');
    B.LoadJSON(nil); Check(B.Count = 0, 'nil limpa');
  finally A.Free; B.Free; end;
  if Failed = 0 then Writeln(Format('PASS: %d checks (conversa guardada)', [Passed]))
  else begin Writeln(Format('FAIL: %d de %d checks', [Failed, Passed + Failed])); Halt(1); end;
end.

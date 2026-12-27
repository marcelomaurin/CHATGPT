program test_aisurvey;

{ Teste de console (sem LCL) do levantamento.
  Compilar: fpc -Fu"../pacote/AI Project Core" test_aisurvey.lpr }

{$mode objfpc}{$H+}

uses
  Classes, SysUtils, fpjson, jsonparser, aijsonutils, aisurvey;

var
  Passed, Failed: Integer;
  S, T: TAISurvey; Err, A: string; O: TJSONObject; R: TJSONArray;

procedure Check(Cond: Boolean; const What: string);
begin
  if Cond then Inc(Passed) else begin Inc(Failed); Writeln('FALHOU: ', What); end;
end;

procedure Bad(const AItems, AReqs, What: string);
var J, Q: TJSONData; Raised: Boolean; N: Integer;
begin
  J := GetJSON(AItems); Q := GetJSON(AReqs); Raised := False; N := S.Count;
  try
    try S.LoadJSON(J as TJSONObject, Q as TJSONArray); except on EAIJSONFormat do Raised := True; end;
  finally J.Free; Q.Free; end;
  Check(Raised and (S.Count = N), What);
end;

begin
  S := TAISurvey.Create; T := TAISurvey.Create;
  Check(not S.Complete and not S.Confirm(Now, Err), 'vazio nao confirma');
  Check(S.Define('alcance', 'spec', '', True) and S.Define('cor', 'spec', 'Cor', False) and not S.Define('ALCANCE', 'x', '', True), 'define sem repetir');
  Check(not S.SetItem('alcance', assAnswered, '200 mm', '', '', 1, Now, Err) and (Pos('fala', Err) > 0), 'resposta sem fala e recusada');
  Check(not S.SetItem('alcance', assNotApplicable, '', 'motivo', '', 1, Now, Err), 'item obrigatorio so sai com a fala');
  Check(not S.SetItem('alcance', assEstimated, '200 mm', '', '', 1, Now, Err), 'estimativa sem base');
  Check(not S.SetItem('nada', assAnswered, 'x', '', 'x', 1, Now, Err), 'item inexistente');
  S.Asking(['alcance']);
  Check((S[0].State = assAsking) and not S.Resolved(0), 'perguntando nao conta');
  Check(S.SetItem('alcance', assAnswered, '200 mm', '', 'uns 200 mm', 1, Now, Err) and (S.ResolvedCount = 1), 'respondido');
  S.Asking(['cor', 'alcance']);
  Check((S[0].State = assAnswered) and (S[1].State = assAsking), 'perguntar nao apaga resposta');
  Check((S.FirstOpen = 1) and not S.Complete, 'falta a cor');
  A := S.AddRequirement('Alcança 200 mm', 'medir com régua: 200 mm', 'alcance', Now);
  Check((A = 'RQ-01') and (S.AddRequirement('alcança  200 MM', '', 'alcance', Now) = 'RQ-01') and (S.RequirementCount = 1), 'requisito repetido nao entra de novo');
  Check(S.SetItem('cor', assNotApplicable, '', 'peça interna', '', 1, Now, Err) and S.Complete, 'opcional sai com o motivo');
  Check(S.Confirm(Now, Err) and S.Confirmed and (S.Version = 1) and (S.Requirements[0].State = arsConfirmed), 'confirmar');
  O := S.ToJSON; R := S.RequirementsToJSON; A := O.AsJSON + R.AsJSON;
  T.LoadJSON(O, R); O.Free; R.Free;
  O := T.ToJSON; R := T.RequirementsToJSON;
  Check((O.AsJSON + R.AsJSON = A) and T.Confirmed, 'ida e volta igual'); O.Free; R.Free;
  Check(S.SetItem('alcance', assAnswered, '300 mm', '', 'agora 300 mm', 3, Now, Err) and not S.Confirmed, 'mudar reabre');
  S.ReplaceRequirements('alcance', '200 mm', '300 mm', Now);
  Check((S.RequirementCount = 2) and (S.Requirements[0].State = arsReplaced) and (S.Requirements[0].ReplacedBy = 'RQ-02') and
    (S.Requirements[1].Text = 'Alcança 300 mm') and (S.Requirements[1].Check = 'medir com régua: 300 mm'), 'requisito trocado, ID novo');
  Check(S.RejectRequirement('RQ-02') and not S.RejectRequirement('RQ-02') and (S.AddRequirement('Outro', '', '', Now) = 'RQ-03'), 'recusado nao devolve o ID');
  Check(S.Confirm(Now, Err) and (S.Version = 2), 'confirma de novo');
  Check(S.Define('novo', 'spec', 'Novo', False) and not S.Confirmed, 'item novo reabre');
  Bad('{"items":[{"id":"a","state":"talvez"}]}', '[]', 'estado desconhecido');
  Bad('{"items":[{"id":"a"},{"id":"A"}]}', '[]', 'id repetido');
  Bad('{"items":[{"id":"a","state":"answered","value":"x"}]}', '[]', 'respondido sem fala no arquivo');
  Bad('{"confirmed_at":"2026-01-01T00:00:00","items":[{"id":"a"}]}', '[]', 'confirmado incompleto');
  Bad('{"items":[]}', '[{"id":"RQ-01","text":"x","state":"y"}]', 'requisito com estado desconhecido');
  Bad('{"items":[]}', '[{"id":"RQ-01"}]', 'requisito sem texto');
  S.LoadJSON(nil, nil); Check((S.Count = 0) and (S.RequirementCount = 0) and (S.Version = 0), 'nil limpa');
  Check(AIQuoteFound('Uns  200 MM', 'são uns 200 mm de alcance'), 'trecho com espaco e maiuscula');
  Check(AIQuoteFound('É ÁGUA limpa', 'acho que é "água" limpa'), 'acento e aspas');
  Check(not AIQuoteFound('300 mm', 'uns 200 mm') and not AIQuoteFound('  ', 'x'), 'trecho inventado');
  S.Free; T.Free;
  if Failed = 0 then Writeln('PASS: ', Passed, ' checks') else begin Writeln('FAIL: ', Failed); Halt(1); end;
end.

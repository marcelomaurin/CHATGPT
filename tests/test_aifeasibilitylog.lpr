program test_aifeasibilitylog;

{ Teste de console (sem LCL) dos pareceres de viabilidade.
  Compilar: fpc -Fu"../pacote/AI Project Core" test_aifeasibilitylog.lpr }

{$mode objfpc}{$H+}

uses
  Classes, SysUtils, fpjson, jsonparser, aijsonutils, aifeasibilitylog;

var
  Passed, Failed: Integer;

procedure Check(Cond: Boolean; const What: string);
begin
  if Cond then Inc(Passed)
  else begin Inc(Failed); Writeln('FALHOU: ', What); end;
end;

function Op(V: TAIFeasibility; const Reasons, Alt, By, Accepted: string): TAIFeasibilityOpinion;
begin
  Result := Default(TAIFeasibilityOpinion);
  Result.Verdict := V; Result.Reasons := Reasons; Result.Alternatives := Alt;
  Result.AssessedBy := By; Result.AcceptedBy := Accepted;
end;

procedure ExpectBad(L: TAIFeasibilityLog; const Text, What: string);
var D: TJSONData; Raised: Boolean; N: Integer;
begin
  D := GetJSON(Text); N := L.Count; Raised := False;
  try
    try L.LoadJSON(D as TJSONArray); except on EAIJSONFormat do Raised := True; end;
  finally D.Free; end;
  Check(Raised and (L.Count = N), What);
end;

var
  A, B: TAIFeasibilityLog;
  J: TJSONArray;
  Err, S1, S2: string;
  T0: TDateTime;
begin
  Passed := 0; Failed := 0;
  T0 := EncodeDate(2026, 12, 27) + EncodeTime(9, 30, 0, 0);
  A := TAIFeasibilityLog.Create; B := TAIFeasibilityLog.Create;
  try
    Check(not A.Cleared('dobra') and (A.Current('dobra') = -1), 'sem parecer nao libera');
    Check(A.Add(Op(afvViable, 'ok', '', 'IA', 'M'), '  ', '', T0, Err) = '', 'escopo vazio recusado');
    Check(A.Add(Op(afvUnviable, 'Sem tecnologia', '', 'IA', ''), 'dobra', '', T0, Err) = '', 'inviavel sem alternativa recusado');
    Check(A.Add(Op(afvUnviable, 'Sem tecnologia', 'Simulador educacional', 'IA', 'M'), 'dobra', '', T0, Err) = 'V-0001', 'inviavel: ' + Err);
    Check(not A.Cleared('dobra') and (A[0].AcceptedBy = ''), 'inviavel nao libera nem fica como aceito');
    Check((A.Add(Op(afvViable, 'ok', '', 'IA', 'M'), 'dobra', '', T0, Err) = '') and (Pos('V-0001', Err) > 0), 'insistir sem mudar nada e recusado');
    Check(A.Add(Op(afvUndetermined, 'Falta potencia', '', 'IA', ''), 'dobra', 'artigo', T0, Err) = 'V-0002', 'evidencia nova permite reavaliar');
    Check(A.Add(Op(afvViable, 'Motor comum', '', 'IA', ''), 'motor', '', T0, Err) = '', 'viavel exige aceite');
    Check(A.Add(Op(afvViable, 'Motor comum', '', 'IA', 'Marcelo'), 'motor', '', T0, Err) = 'V-0003', 'viavel aceito');
    Check(A.Cleared('motor') and A.Cleared('motor'#13#10) and not A.Cleared('motor maior') and not A.Cleared('dobra'),
      'vale so para o escopo avaliado');
    J := A.ToJSON; try S1 := J.AsJSON; B.LoadJSON(J); finally J.Free; end;
    J := B.ToJSON; try S2 := J.AsJSON; finally J.Free; end;
    Check((S1 = S2) and B.Cleared('motor'), 'ida e volta em JSON');
    ExpectBad(B, '[{"id":"V-1","verdict":"talvez"}]', 'conclusao desconhecida');
    ExpectBad(B, '[{"id":"V-1","verdict":"viable"}]', 'viavel sem aceite');
    ExpectBad(B, '[{"verdict":"unviable"}]', 'sem ID');
    B.LoadJSON(nil); Check(B.Count = 0, 'nil limpa');
  finally A.Free; B.Free; end;
  if Failed = 0 then Writeln(Format('PASS: %d checks (pareceres de viabilidade)', [Passed]))
  else begin Writeln(Format('FAIL: %d de %d checks', [Failed, Passed + Failed])); Halt(1); end;
end.

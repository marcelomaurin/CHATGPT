program test_aireviewcycle;

{ Teste de console (sem LCL) dos ciclos de revisao em cascata.
  Compilar: fpc -Fu"../pacote/AI Project Core" test_aireviewcycle.lpr }

{$mode objfpc}{$H+}

uses
  Classes, SysUtils, fpjson, jsonparser, aijsonutils, aireviewcycle;

var
  Passed, Failed: Integer;

procedure Check(Cond: Boolean; const What: string);
begin
  if Cond then Inc(Passed)
  else begin Inc(Failed); Writeln('FALHOU: ', What); end;
end;

procedure ExpectBad(L: TAIReviewLog; const Text, What: string);
var D: TJSONData; Raised: Boolean; N: Integer;
begin
  D := GetJSON(Text); N := L.Count; Raised := False;
  try
    try L.LoadJSON(D as TJSONArray); except on EAIJSONFormat do Raised := True; end;
  finally D.Free; end;
  Check(Raised and (L.Count = N), What);
end;

var
  A, B: TAIReviewLog;
  J: TJSONArray;
  Err, S1, S2: string;
  T0: TDateTime;
begin
  Passed := 0; Failed := 0;
  T0 := EncodeDate(2026, 12, 27) + EncodeTime(9, 30, 0, 0);
  Check((AINextRevision('A') = 'B') and (AINextRevision('Z') = 'AA') and (AINextRevision('AZ') = 'BA'), 'letras');
  Check((AINextRevision('9') = '10') and (AINextRevision('') = 'A') and (AINextRevision('v2-x') = 'v2-x.1'), 'numero e outros');
  A := TAIReviewLog.Create; B := TAIReviewLog.Create;
  try
    Check(not A.Check('T-1', ariNone, 'ok', T0, Err) and (A.ActiveIndex = -1), 'sem revisao nao confere');
    Check(A.Start('D-0001', 'A', 'B', T0) = 'R-0001', 'abre R-0001');
    Check(not A.Check('T-1', ariNone, ' ', T0, Err), 'conferencia sem texto recusada');
    Check(A.Check('T-1', ariNone, 'Sem relacao', T0, Err) and A.Checked('t-1') and not A.Checked('T-2'), 'confere T-1');
    Check(not A.Check('T-1', ariInvalid, 'de novo', T0, Err), 'nao confere duas vezes');
    Check(A.Start('D-0002', 'B', 'C', T0 + 1, 'copia') = 'R-0002', 'abre R-0002');
    Check((A[0].State = arsReplaced) and (Length(A[0].Items) = 1) and not A.Checked('T-1'), 'a primeira fica guardada e recomeca');
    Check(A.Check('T-1', ariInvalid, 'Muda a espessura', T0 + 1, Err), 'confere de novo na nova');
    J := A.ToJSON; try S1 := J.AsJSON; B.LoadJSON(J); finally J.Free; end;
    J := B.ToJSON; try S2 := J.AsJSON; finally J.Free; end;
    Check((S1 = S2) and (B.ActiveIndex = 1) and (B[1].Items[0].Impact = ariInvalid) and (B[1].Snapshot = 'copia') and (B[0].Snapshot = ''), 'ida e volta em JSON');
    Check(not A.Approve('', T0 + 2, Err) and (A.ActiveIndex = 1), 'aprovar exige nome');
    Check(A.Approve('Marcelo', T0 + 2, Err) and (A.ActiveIndex = -1) and (A[1].State = arsApproved), 'aprovada');
    Check(not A.Approve('Marcelo', T0 + 2, Err), 'nada para aprovar');
    ExpectBad(B, '[{"id":"R-1","state":"x"}]', 'estado desconhecido');
    ExpectBad(B, '[{"id":"R-1","state":"active"},{"id":"R-2","state":"active"}]', 'duas ativas');
    ExpectBad(B, '[{"id":"R-1","state":"approved"}]', 'aprovada sem nome');
    ExpectBad(B, '[{"id":"R-1","state":"active","items":[{"ref":"T-1","impact":"?"}]}]', 'impacto desconhecido');
    B.LoadJSON(nil); Check(B.Count = 0, 'nil limpa');
  finally A.Free; B.Free; end;
  if Failed = 0 then Writeln(Format('PASS: %d checks (ciclos de revisao)', [Passed]))
  else begin Writeln(Format('FAIL: %d de %d checks', [Failed, Passed + Failed])); Halt(1); end;
end.

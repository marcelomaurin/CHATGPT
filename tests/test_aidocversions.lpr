program test_aidocversions;

{ Teste de console (sem LCL) do documento em capitulos, com versoes.
  Compilar: fpc -Fu"../pacote/AI Project Core" test_aidocversions.lpr }

{$mode objfpc}{$H+}{$codepage utf8}

uses
  {$IFDEF UNIX}cwstring,{$ENDIF} Classes, SysUtils, fpjson, jsonparser, aijsonutils, aidocversions;

var
  Passed, Failed: Integer;

procedure Check(Cond: Boolean; const What: string);
begin
  if Cond then Inc(Passed) else begin Inc(Failed); Writeln('FALHOU: ', What); end;
end;

function Doc(const ASize: string): TAIDocChapters;
var B: TAIDocBlock;
begin
  Result := nil; SetLength(Result, 2);
  Result[0].Id := 'what'; Result[0].Title := '1. O que é';
  AIDocAdd(Result[0], AIDocText('Um braço que pega tampinhas.', 'purpose'));
  Result[1].Id := 'req'; Result[1].Title := '2. Requisitos';
  B := AIDocTable('ID'#9'Requisito');
  AIDocRow(B, ['RQ-01', 'Alcance de ' + ASize], 'RQ-01');
  AIDocRow(B, ['RQ-02', 'Uma linha'#10'e outra'#9'coluna'], 'RQ-02');
  AIDocAdd(Result[1], B);
  AIDocAdd(Result[1], AIDocImage('referencias/a.png', 'abc', 'RF-01', 'RF-01'));
end;

procedure ExpectBad(L: TAIDocLog; const AFrom, ATo, What: string);
var D: TJSONData; Raised: Boolean; N: Integer; S: string; A: TJSONArray;
begin
  A := L.ToJSON; S := A.AsJSON; A.Free;
  Check(Pos(AFrom, S) > 0, What + ': texto a trocar existe');
  D := GetJSON(StringReplace(S, AFrom, ATo, []), True); N := L.Count; Raised := False;
  try
    try L.LoadJSON(D as TJSONArray); except on EAIJSONFormat do Raised := True; end;
  finally D.Free; end;
  Check(Raised and (L.Count = N), What);
end;

var
  A, B: TAIDocLog; J: TJSONArray; Err, P1, S1, S2: string; C, M: TAIDocChapters; N: Integer; T0: TDateTime;
begin
  Passed := 0; Failed := 0; T0 := EncodeDate(2026, 12, 27);
  C := Doc('200 mm');
  Check((Length(AIDocPrint(C)) = 64) and (AIDocPrint(C) = AIDocPrint(Doc('200 mm'))), 'mesmo conteudo, mesma impressao');
  Check(AIDocPrint(C) <> AIDocPrint(Doc('210 mm')), 'uma medida muda a impressao');
  Check(C[1].Blocks[0].Rows[2] = 'RQ-02'#9'Uma linha; e outra coluna', 'celula sem quebra: ' + C[1].Blocks[0].Rows[2]);
  M := Doc('200 mm'); M[1].Blocks[1].Hash := 'abd';
  Check(AIDocPrint(C) <> AIDocPrint(M), 'imagem trocada muda a impressao');
  { o tamanho na frente: juntar textos nao engana }
  M := Doc('200 mm'); M[0].Id := 'wha'; M[0].Title := 't' + M[0].Title;
  Check(AIDocPrint(C) <> AIDocPrint(M), 'campos vizinhos nao se misturam');

  A := TAIDocLog.Create; B := TAIDocLog.Create;
  try
    Check((A.Last = -1) and not A.Confirm('Ana', T0, Err) and (Err <> ''), 'nada para confirmar');
    Check((A.Put(C, 'f1', T0) = 1) and (A.Put(C, 'f1', T0 + 1) = 1) and (A.Count = 1), 'um rascunho por vez');
    P1 := A[0].Print;
    Check(P1 = AIDocPrint(C), 'gerada duas vezes, mesma impressao');
    Check(A.Write('what', ['Texto que explica.', ' ', 'Outro.']) and (Length(A[0].Chapters[0].Blocks) = 3) and A[0].Chapters[0].Blocks[0].Written and
      not A[0].Chapters[0].Blocks[2].Written and (A[0].Print <> P1) and (Length(C[0].Blocks) = 1), 'texto redigido entra antes, sem mexer no original');
    Check(A.Write('what', ['Um so.']) and (Length(A[0].Chapters[0].Blocks) = 2), 'escrever de novo troca so o redigido');
    Check(not A.Write('nada', ['x']), 'capitulo que nao existe');
    Check((Pos('Um so.', AIDocPlain(A[0].Chapters)) > 0) and (Pos('Um so.', AIDocPlain(A[0].Chapters, False)) = 0) and (Pos('RQ-01 | Alcance', AIDocPlain(A[0].Chapters)) > 0), 'texto corrido');
    Check(A.Write('what', nil) and (A[0].Print = P1), 'tirar o redigido volta ao que era');
    Check(not A.SetState(1, adsApproved), 'rascunho nao e aprovado');
    Check(not A.Confirm(' ', T0, Err) and A.Confirm('Ana', T0 + 2, Err) and (A[0].State = adsConfirmed) and (A[0].ConfirmedBy = 'Ana'), 'confirmar');
    Check(not A.Write('what', ['x']) and (A[0].Print = P1), 'confirmada nao muda');
    Check((A.Put(Doc('210 mm'), 'f2', T0 + 3) = 2) and (A[0].State = adsConfirmed) and (A[0].Print = P1), 'mudar cria a seguinte');
    Check(A.SetState(1, adsApproved) and A.Confirm('Ana', T0 + 4, Err) and (A[0].State = adsReplaced), 'a nova substitui a anterior');
    Check(not A.SetState(1, adsApproved) and not A.SetState(9, adsSent) and not A.SetState(2, adsDraft), 'estados que nao existem');
    Check(A.SetState(2, adsRejected) and (A.Put(C, 'f3', T0 + 5) = 3) and A.Confirm('Ana', T0, Err) and (A[1].State = adsRejected), 'a recusada continua recusada');

    J := A.ToJSON; S1 := J.AsJSON; B.LoadJSON(J); J.Free;
    J := B.ToJSON; S2 := J.AsJSON; J.Free;
    Check((B.Count = 3) and (S1 = S2) and (B[0].Chapters[1].Blocks[0].Refs[1] = 'RQ-01') and (B[0].ConfirmedAt = T0 + 2), 'JSON ida e volta');
    Check(Pos('row_marks', S1) = 0, 'marca de comparacao nao e gravada');
    ExpectBad(A, '200 mm', '900 mm', 'conteudo adulterado e recusado');
    ExpectBad(A, '"replaced"', '"talvez"', 'estado desconhecido');
    ExpectBad(A, '"replaced"', '"draft"', 'rascunho no meio');
    ExpectBad(A, '"table"', '"mapa"', 'bloco desconhecido');
    ExpectBad(A, '"version" : 2', '"version" : 1', 'numero repetido');
    B.LoadJSON(nil); Check(B.Count = 0, 'nil limpa');
  finally
    A.Free; B.Free;
  end;

  M := AIDocCompare(Doc('200 mm'), Doc('200 mm'), N);
  Check((N = 0) and (Length(M) = 2) and (M[1].Blocks[0].RowMarks[1] = admSame), 'iguais: nada marcado');
  M := AIDocCompare(Doc('200 mm'), Doc('210 mm'), N);
  Check((N = 2) and (Length(M[1].Blocks[0].Rows) = 4) and (M[1].Blocks[0].RowMarks[1] = admRemoved) and (M[1].Blocks[0].RowMarks[2] = admAdded) and
    (Pos('200 mm', M[1].Blocks[0].Rows[1]) > 0) and (Pos('210 mm', M[1].Blocks[0].Rows[2]) > 0) and (M[1].Blocks[0].Refs[2] = 'RQ-01'), 'so a linha que mudou, com o antes e o depois');
  C := Doc('200 mm'); AIDocAdd(C[0], AIDocText('Novo.')); SetLength(C, 3); C[2].Id := 'x'; AIDocAdd(C[2], AIDocText('Y'));
  M := AIDocCompare(Doc('200 mm'), C, N);
  Check((N = 2) and (M[0].Blocks[1].Mark = admAdded) and (M[0].Blocks[0].Mark = admSame) and (M[2].Blocks[0].Mark = admAdded), 'paragrafo e capitulo novos');
  M := AIDocCompare(C, Doc('200 mm'), N);
  Check((N = 2) and (Length(M) = 3) and (M[2].Blocks[0].Mark = admRemoved) and (C[2].Blocks[0].Mark = admSame), 'o que saiu aparece no lugar');

  if Failed = 0 then Writeln(Format('PASS: %d checks (capitulos, impressao, versoes, JSON, comparacao)', [Passed]))
  else begin Writeln(Format('FAIL: %d de %d checks', [Failed, Passed + Failed])); Halt(1); end;
end.

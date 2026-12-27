program test_aitasksheet;

{ ficha em 14 partes: a rasa e recusada com a lista do que falta, a detalhada passa }

{$mode objfpc}{$H+}{$codepage utf8}

uses {$IFDEF UNIX}cwstring,{$ENDIF}
  Classes, SysUtils, fpjson, jsonparser, aijsonutils, aitasksheet;

var
  Passed, Failed: Integer;
  R: TAISheetRules;

procedure Check(Cond: Boolean; const What: string);
begin
  if Cond then Inc(Passed) else begin Inc(Failed); Writeln('FALHOU: ', What); end;
end;

function List(const A: array of string): TAISheetStrings;
var I: Integer;
begin
  Result := nil; SetLength(Result, Length(A)); for I := 0 to High(A) do Result[I] := A[I];
end;

function Codes(const L: TAISheetIssues): string;
var X: TAISheetIssue;
begin
  Result := '';
  for X in L do Result := Result + AI_SHEET_PARTS[X.Part] + ':' + X.Code + '(' + X.Quote + ') ';
end;

procedure Txt(var P: TAISheetParts; A: TAISheetPart; const S: string);
begin P[A].Text := S; end;

function Row(const AName, AValue, AUnit, ASource, ARef, AText, AHow: string): TAISheetItem;
begin
  Result := AISheetItem(AName, AValue, AUnit, ASource, AText); Result.Ref := ARef; Result.How := AHow;
end;

function Shallow: TAISheetParts;
begin
  Result := Default(TAISheetParts);
  Txt(Result, aspSpec, 'Modelar a carcaça do motor. Material PETG. Deve ser resistente.');
end;

function Detailed: TAISheetParts;
begin
  Result := Default(TAISheetParts);
  Txt(Result, aspContext, 'A carcaça segura os dois ímãs e o mancal do motor didático de 12 V. A tampa (T-0004) encaixa nela.');
  Txt(Result, aspPurpose, 'Mantém o eixo centrado. Se sair torta, o rotor raspa nos ímãs e o motor não gira.');
  AISheetAdd(Result[aspRequirements], Row('', '', '', '', 'RQ-04', 'Caber no suporte de aula', ''));
  AISheetAdd(Result[aspInputs], Row('Ímã', '25 x 10 x 5', 'mm', 'catálogo', 'RF-01', '', ''));
  AISheetAdd(Result[aspSpec], Row('Diâmetro externo', '60', 'mm', 'RQ-04', '', '', ''));
  Result[aspSpec].Items[0].Tolerance := '± 0,3';
  AISheetAdd(Result[aspSpec], Row('Material', 'PETG', '', 'D-0001', '', '', ''));
  AISheetAdd(Result[aspInterfaces], Row('Alojamento do rolamento', '22', 'mm', 'catálogo', 'T-0004', 'folga de 0,10 a 0,15 mm', ''));
  AISheetAdd(Result[aspProcedure], Row('', '', '', '', '', 'Desenhar por revolução, para mudar o diâmetro numa medida só.', ''));
  Txt(Result, aspDecisions, 'PETG no lugar de PLA, porque o motor esquenta.');
  Txt(Result, aspLimits, 'Não mudar a posição dos furos da tampa.');
  Txt(Result, aspRisks, 'O furo impresso fecha: medir antes de encaixar.');
  AISheetAdd(Result[aspOutputs], Row('carcaca.mcad', '', '', '', '', 'modelo com as medidas nomeadas', ''));
  AISheetAdd(Result[aspAcceptance], Row('Diâmetro', '', '', '', '', '60 mm, com ± 0,3 mm', 'paquímetro, em três pontos'));
  Txt(Result, aspAsk, 'Se o ímã comprado tiver medida diferente de 25 x 10 x 5 mm.');
  Result[aspReferences].NotApplicable := True; Txt(Result, aspReferences, 'nenhuma imagem foi confirmada para esta peça');
end;

var P, Q: TAISheetParts; L: TAISheetIssues; S, T: TAITaskSheet; O: TJSONObject; Part: TAISheetPart; Txt1: string; Ok: Boolean;
begin
  R := Default(TAISheetRules);
  R.Vague := List(['resistente', 'leve', 'se necessario', 'etc', 'adequado']); R.Prefixes := List(['RQ', 'T', 'D', 'RF']);
  R.Known := List(['RQ-04', 'T-0004', 'RF-01', 'D-0001']);
  SetLength(R.Topics, 2); R.Topics[0].Name := 'Material'; R.Topics[0].Words := List(['material']); R.Topics[1].Name := 'Espessura'; R.Topics[1].Words := List(['espessura', 'parede']);

  { a rasa do documento de regras }
  L := AISheetCheck(Shallow, R); Txt1 := Codes(L);
  Check(Pos('spec:vague(resistente)', Txt1) > 0, 'palavra vaga: ' + Txt1);
  Check((Pos('context:empty', Txt1) > 0) and (Pos('acceptance:empty', Txt1) > 0) and (Pos('references:empty', Txt1) > 0) and (Pos('spec:empty', Txt1) > 0), 'partes em branco');
  Check((Pos('topic(Espessura)', Txt1) > 0) and (Pos('topic(Material)', Txt1) = 0), 'assunto que o tipo pede');
  { a detalhada }
  P := Detailed; Check(Codes(AISheetCheck(P, R)) = 'spec:topic(Espessura) ', 'so falta a parede: ' + Codes(AISheetCheck(P, R)));
  AISheetAdd(P[aspSpec], Row('Parede', '3', 'mm', 'cálculo', '', 'para não deformar com a força dos ímãs', ''));
  Check(AISheetCheck(P, R) = nil, 'detalhada passa: ' + Codes(AISheetCheck(P, R)));

  { cada defeito, um por vez }
  Q := P; SetLength(Q[aspSpec].Items, Length(P[aspSpec].Items)); Q[aspSpec].Items[0].UnitName := '';
  Check(Codes(AISheetCheck(Q, R)) = 'spec:no_unit(Diâmetro externo) ', 'sem unidade: ' + Codes(AISheetCheck(Q, R)));
  Q[aspSpec].Items[0].Value := '60 mm'; Check(AISheetCheck(Q, R) = nil, 'unidade junto do valor serve');
  Q[aspSpec].Items[0].Value := '23 x 12'; Check(Pos('no_unit', Codes(AISheetCheck(Q, R))) > 0, 'x nao e unidade');
  Q[aspSpec].Items[0].Value := 'M3'; Check(AISheetCheck(Q, R) = nil, 'codigo nao pede unidade');
  Q := P; SetLength(Q[aspSpec].Items, Length(P[aspSpec].Items)); Q[aspSpec].Items[1].Source := ''; Check(Codes(AISheetCheck(Q, R)) = 'spec:no_source(Material) ', 'sem origem');
  Q := P; SetLength(Q[aspAcceptance].Items, 1); Q[aspAcceptance].Items[0].How := ''; Check(Pos('acceptance:no_measure(Diâmetro)', Codes(AISheetCheck(Q, R))) > 0, 'sem jeito de medir');
  Q := P; SetLength(Q[aspInputs].Items, 1); Q[aspInputs].Items[0].Ref := ''; Q[aspInputs].Items[0].Source := ''; Check(Pos('inputs:no_origin', Codes(AISheetCheck(Q, R))) > 0, 'entrada sem origem');
  Q := P; Q[aspContext].Text := 'Depende da T-0099 e do RQ-04.'; Check(Codes(AISheetCheck(Q, R)) = 'context:bad_ref(T-0099) ', 'ID que nao existe: ' + Codes(AISheetCheck(Q, R)));
  Q := P; SetLength(Q[aspRequirements].Items, 1); Q[aspRequirements].Items[0].Ref := ''; Check(Codes(AISheetCheck(Q, R)) = 'requirements:no_requirement() ', 'sem requisito');
  Q := P; Q[aspAsk] := Default(TAISheetPartData); Q[aspAsk].NotApplicable := True; Q[aspAsk].Text := 'não há dúvida possível'; Check(Codes(AISheetCheck(Q, R)) = 'ask:na_never() ', 'parar e perguntar sempre se aplica');
  Q := P; Q[aspReferences].Text := 'não'; Check(Codes(AISheetCheck(Q, R)) = 'references:na_reason() ', 'nao se aplica pede motivo');
  { palavra vaga com numero na mesma frase vale; ID nao conta como numero; palavra parecida nao e ela }
  Q := P; Q[aspRisks].Text := 'Peça leve, com 40 g no máximo.'; Check(AISheetCheck(Q, R) = nil, 'vaga com numero');
  Q[aspRisks].Text := 'Peça leve, pelo RQ-04.'; Check(Pos('vague(leve)', Codes(AISheetCheck(Q, R))) > 0, 'ID nao e numero');
  Q[aspRisks].Text := 'Não eleve a mesa; o relevo fica por cima.'; Check(AISheetCheck(Q, R) = nil, 'palavra inteira');
  Q[aspRisks].Text := 'Peças leves. Lixar se necessário.'; Txt1 := Codes(AISheetCheck(Q, R)); Check((Pos('vague(leve)', Txt1) > 0) and (Pos('vague(se necessario)', Txt1) > 0), 'plural e expressao: ' + Txt1);

  { vizinhas }
  Q := Detailed; Q[aspInterfaces].Items := nil; AISheetAdd(Q[aspInterfaces], Row('alojamento do rolamento', '21,5', 'mm', 'x', 'T-0001', '', ''));
  L := AISheetClashes(P, Q, 'T-0001', 'T-0004'); Check((Length(L) = 1) and (L[0].Quote = 'Alojamento do rolamento') and (Pos('21,5', L[0].Sentence) > 0), 'medida diferente na vizinha: ' + Codes(L));
  Q[aspInterfaces].Items[0].Value := '2,2'; Q[aspInterfaces].Items[0].UnitName := 'cm'; Check(AISheetClashes(P, Q, 'T-0001', 'T-0004') = nil, 'mesma medida em outra unidade');
  Q[aspInterfaces].Items[0].Value := '9'; Q[aspInterfaces].Items[0].Ref := 'T-0007'; Check(AISheetClashes(P, Q, 'T-0001', 'T-0004') = nil, 'ligada a outra tarefa');
  { copia com o nome trocado }
  Q := Detailed; P := Detailed; Q[aspPurpose].Text := 'Outra finalidade.'; Q[aspSpec] := Default(TAISheetPartData);
  P[aspProcedure].Text := 'A tampa sai do desenho base; furar a tampa nos quatro cantos e arredondar a borda por fora.'; Q[aspProcedure].Text := 'A carcaça sai do desenho base; furar a carcaça nos quatro cantos e arredondar a borda por fora.';
  Q[aspProcedure].Items := nil; P[aspProcedure].Items := nil; P[aspRisks].Text := 'a'; Q[aspAcceptance].Items := nil;
  Check(AISheetCopied(P, Q, 'tampa', 'carcaça', Part) and (Part = aspProcedure), 'copiada da vizinha');
  Q[aspProcedure].Text := 'A carcaça nasce por revolução, com os rebaixos dos ímãs feitos depois do corpo e medidas nomeadas.'; Check(not AISheetCopied(P, Q, 'tampa', 'carcaça', Part), 'texto proprio');

  { pecas da mesma familia: a mesma lista de medidas com outros numeros nao e copia }
  P := Default(TAISheetParts); Q := Default(TAISheetParts);
  AISheetAdd(P[aspSpec], AISheetItem('Diâmetro externo', '60', 'mm', 'RQ-01', 'medido na face da frente, com a peça fria e já lixada nas bordas'));
  AISheetAdd(Q[aspSpec], AISheetItem('Diâmetro externo', '58', 'mm', 'RQ-01', 'medido na face da frente, com a peça fria e já lixada nas bordas'));
  Check(not AISheetCopied(P, Q, 'tampa', 'carcaça', Part), 'mesma familia, outra medida');
  Q[aspSpec].Items[0].Value := '60'; Check(AISheetCopied(P, Q, 'tampa', 'carcaça', Part) and (Part = aspSpec), 'medidas iguais, copia');

  { registro }
  S := TAITaskSheet.Create; T := TAITaskSheet.Create;
  Check(S.Empty, 'comeca vazia'); S.Parts := Detailed; S.WrittenBy := 'modelo'; S.WrittenAt := EncodeDate(2026, 12, 27); S.ReadPrint := S.Print('v');
  Check(not S.Empty and (S.Print('v') = S.ReadPrint) and (S.Print('w') <> S.ReadPrint), 'impressao pega o que fica fora');
  L := AISheetCheck(S.Parts, R); S.Accept(L[0], '', 'Ana', Now); Check(S.AcceptedCount = 0, 'aceitar pede motivo');
  S.Accept(L[0], 'peça maciça', 'Ana', EncodeDate(2026, 12, 27)); S.Accept(L[0], 'de novo', 'Ana', Now); Check((S.AcceptedCount = 1) and S.IsAccepted(L[0]) and (S.Accepted[0].Reason = 'peça maciça'), 'aceito nao volta a reclamar');
  SetLength(S.Questions, 1); S.Questions[0].Part := aspSpec; S.Questions[0].Question := 'Qual a parede?'; S.Questions[0].Suggestion := '3 mm';
  O := S.ToJSON; T.LoadJSON(O); Check((T.Print = S.Print) and (T.AcceptedCount = 1) and (T.Questions[0].Suggestion = '3 mm') and (T.WrittenBy = 'modelo'), 'ida e volta');
  Txt1 := T.Print; O.Objects['parts'].Add('extra', TJSONObject.Create); Ok := False;
  try T.LoadJSON(O); except on E: EAIJSONFormat do Ok := True; end; Check(Ok and (T.Print = Txt1), 'parte desconhecida recusa e nao muda'); O.Free;
  O := TJSONObject(GetJSON('{"spec":{"items":[{"nome":"x"}]}}')); Ok := False; try AISheetPartsFromJSON(O); except on E: EAIJSONFormat do Ok := True; end; Check(Ok, 'campo desconhecido'); O.Free;
  O := TJSONObject(GetJSON('{"spec":{"items":[{"name":"Furo","value":22,"unit":"mm","source":"RQ-04"}]}}')); P := AISheetPartsFromJSON(O); Check(P[aspSpec].Items[0].Value = '22', 'numero vira texto'); O.Free;
  O := TJSONObject(GetJSON('{"spec":{"items":[{}]}}')); Ok := False; try AISheetPartsFromJSON(O); except on E: EAIJSONFormat do Ok := True; end; Check(Ok, 'linha vazia'); O.Free;
  T.Assign(nil); Check(T.Empty and (T.AcceptedCount = 0), 'limpa');
  S.Free; T.Free;
  if Failed = 0 then Writeln(Format('PASS: %d checks (ficha de tarefa em 14 partes)', [Passed]))
  else begin Writeln(Format('FAIL: %d de %d', [Failed, Passed + Failed])); Halt(1); end;
end.

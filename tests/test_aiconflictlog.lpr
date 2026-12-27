program test_aiconflictlog;

{ Teste de console (sem LCL) das medidas em texto e do registro de contradicoes.
  Compilar: fpc -Fu"../pacote/AI Project Core" test_aiconflictlog.lpr }

{$mode objfpc}{$H+}{$codepage utf8}

uses
  Classes, SysUtils, Math, fpjson, jsonparser, aijsonutils, aiquantity, aiconflictlog, aisurvey;

var
  Passed, Failed: Integer;

procedure Check(Cond: Boolean; const What: string);
begin
  if Cond then Inc(Passed)
  else begin Inc(Failed); Writeln('FALHOU: ', What); end;
end;

{ uma medida so, com os limites esperados; -1 = sem limite }
procedure One(const S: string; AKind: TAIQuantityKind; ALow, AHigh: Double; const AWords: string);
var Q: TAIQuantities; W, T: string;
begin
  Q := AIFindQuantities(S);
  Check(Length(Q) = 1, Format('%s: %d medidas', [S, Length(Q)]));
  if Length(Q) <> 1 then Exit;
  Check(Q[0].Kind = AKind, S + ': grandeza');
  Check((Q[0].HasLow = (ALow >= 0)) and (not Q[0].HasLow or SameValue(Q[0].Low, ALow, Abs(ALow) * 1E-6 + 1E-9)) and
    (Q[0].HasHigh = (AHigh >= 0)) and (not Q[0].HasHigh or SameValue(Q[0].High, AHigh, Abs(AHigh) * 1E-6 + 1E-9)),
    Format('%s: %g a %g', [S, Q[0].Low, Q[0].High]));
  T := ''; for W in Q[0].Words do T := Trim(T + ' ' + W);
  Check(T = AWords, S + ': palavras "' + T + '"');
  Check(Copy(S, Q[0].Start, Length(Q[0].Raw)) = Q[0].Raw, S + ': trecho "' + Q[0].Raw + '"');
end;

procedure None(const S: string);
begin
  Check(Length(AIFindQuantities(S)) = 0, 'nao e medida: ' + S);
end;

procedure TestQuantities;
var Q: TAIQuantities;
begin
  One('Gabinete com no máximo 300 mm', aqkLength, -1, 300, 'gabinete');
  One('Gabinete com no máximo 30 cm', aqkLength, -1, 300, 'gabinete');
  One('Conjunto interno de 380 mm', aqkLength, 380, 380, 'conjunto interno');
  One('Pesa até 1,5 kg', aqkMass, -1, 1500, 'peso');
  One('Peso mínimo de 2 quilos', aqkMass, 2000, -1, 'peso');
  One('Motor não pode ser maior que 40 mm', aqkLength, -1, 40, 'motor');
  One('Motor não menos de 40 mm', aqkLength, 40, -1, 'motor');
  One('Largura entre 10 e 20 cm', aqkLength, 100, 200, 'largura');
  One('Altura de 10 a 20 mm', aqkLength, 10, 20, 'altura');
  One('Altura de 8 mm a 2 cm', aqkLength, 8, 20, 'altura');
  One('Custo de R$ 1.500,50', aqkMoney, 1500.5, 1500.5, 'custo');
  One('Gastar até R$ 2 mil', aqkMoney, -1, 2000, 'gastar');
  One('Furo de 1.250 mm', aqkLength, 1250, 1250, 'furo');
  One('Folga de 0.250 mm', aqkLength, 0.25, 0.25, 'folga');
  One('Velocidade 50 mm/s', aqkSpeed, 50, 50, 'velocidade');
  One('Fonte de 12 V', aqkVoltage, 12, 12, 'fonte');
  One('Motor puxa 2 A', aqkCurrent, 2, 2, 'motor puxa');
  One('Cerca de 100 g', aqkMass, 90, 110, '');
  One('300 mm de largura', aqkLength, 300, 300, 'largura');
  One('Comprimento 200 mm no máximo', aqkLength, -1, 200, 'comprimento');
  One('Tubo de 2"', aqkLength, 50.8, 50.8, 'tubo');
  None('Parafuso M3 e RQ-04'); None('Entregar em 12/05/2027'); None('2 a mais'); None('Quero 10 peças'); None('Carga de 3 kg/m');
  None('Não pode ter 30 mm'); None(''); None('Às 10:30');
  Q := AIFindQuantities('Impressora de 220x220x250 mm');
  Check((Length(Q) = 1) and (Length(Q[0].Sizes) = 3) and (Q[0].Sizes[2] = 250), 'caixa de tres lados');
  Q := AIFindQuantities('Mesa de 60 x 40 cm');
  Check((Length(Q) = 1) and (Length(Q[0].Sizes) = 2) and (Q[0].Sizes[0] = 600), 'caixa com espacos, unidade no fim');
  Q := AIFindQuantities('Largura até 300 mm e altura de 200 mm');
  Check((Length(Q) = 2) and not Q[0].HasLow and Q[1].Exact and AISameWords(Q[1].Words, TAIWords.Create('altura')), 'duas medidas, cada uma com a sua palavra');
  Check(AIQuantitiesMeet(AIFindQuantities('300 mm')[0], AIFindQuantities('30 cm')[0]), '300 mm e 30 cm sao iguais');
  Check(not AIQuantitiesMeet(AIFindQuantities('até 300 mm')[0], AIFindQuantities('380 mm')[0]), 'passa do limite');
  Check(AIQuantitiesMeet(AIFindQuantities('até 300 mm')[0], AIFindQuantities('pelo menos 200 mm')[0]), 'faixas que se cruzam');
  Check(not AIQuantitiesMeet(AIFindQuantities('até 300 mm')[0], AIFindQuantities('pelo menos 301,6 mm')[0]), 'faixas que nao se cruzam');
  Check(AIQuantitiesMeet(AIFindQuantities('3 kg')[0], AIFindQuantities('3 mm')[0]), 'grandezas diferentes nao se comparam');
  Check((AIQuantityText(aqkLength, 80) = '80 mm') and (AIQuantityText(aqkMass, 1500) = '1,5 kg') and (AIQuantityText(aqkMoney, 10) = 'R$ 10,00'), 'texto do valor');
  Check(AIFold('ÁREA MÁXIMA ção') = 'area maxima cao', 'sem acento: ' + AIFold('ÁREA MÁXIMA ção'));
end;

procedure TestLog;
var A, B: TAIConflictLog; C: TAIConflict; Err, S1, S2, Id: string; O: TJSONObject; D: TJSONData; Raised: Boolean;
begin
  A := TAIConflictLog.Create; B := TAIConflictLog.Create;
  try
    C := Default(TAIConflict);
    Check((A.Add(C, Now, Err) = '') and (Err <> ''), 'sem lados nao entra');
    SetLength(C.Sides, 2); C.Sides[0] := AIConflictSide('RQ-04', 'até 300 mm'); C.Sides[1] := AIConflictSide('RQ-09', '380 mm');
    C.Reason := 'faltam 80 mm'; C.Certain := True; C.Source := acfAI;
    Id := A.Add(C, 45000, Err);
    Check((Id = 'CF-01') and not A[0].Certain and (A.BlockingCount = 0) and (A.OpenCount = 1), 'a IA sozinha nunca trava');
    Check(A.Confirm(Id) and A.Blocks(0), 'com o sim da pessoa, trava');
    C.Source := acfProgram; C.Sides[1].Ref := 'RQ-10'; A.Add(C, 45000, Err);
    Check(A.Blocks(1) and (A.BlockingCount = 2) and not A.Confirm('CF-02'), 'conta certa trava');
    Check((A.Seen(C.Sides) = 1), 'ja visto');
    C.Sides[1].Text := '381 mm'; Check(A.Seen(C.Sides) = -1, 'texto novo e outro assunto');
    Check(not A.Close('CF-02', acsDismissed, ' ', 'Eu', 45001, Err) and (Err <> ''), 'descartar pede o motivo');
    Check(A.Close('CF-02', acsDismissed, 'fica por fora', 'Eu', 45001, Err) and (A.FirstOpen = 0) and not A.Reopen('CF-02', ''), 'descartada nao volta sozinha');
    Check(not A.Close('CF-02', acsResolved, 'x', 'Eu', 45001, Err), 'uma vez so');
    Check(A.Close('CF-01', acsGone, '', '', 45001, Err) and (A.FirstOpen = -1) and A.Reopen('CF-01', 'faltam 81 mm') and (A[0].Reason = 'faltam 81 mm'), 'some e volta com a conta');
    A.Checked := 'abc';
    O := A.ToJSON; S1 := O.AsJSON; B.LoadJSON(O); O.Free; O := B.ToJSON; S2 := O.AsJSON; O.Free;
    Check((S1 = S2) and (B.Checked = 'abc') and (B[1].Resolution = 'fica por fora'), 'ida e volta igual');
    D := GetJSON(StringReplace(S1, '"dismissed"', '"talvez"', [])); Raised := False;
    try try B.LoadJSON(D as TJSONObject); except on EAIJSONFormat do Raised := True; end; finally D.Free; end;
    Check(Raised and (B.Count = 2), 'estado desconhecido recusa tudo');
    B.LoadJSON(nil); Check((B.Count = 0) and (B.Checked = ''), 'nil limpa');
  finally A.Free; B.Free; end;
end;

procedure TestSwap;
var S: TAISurvey; Id: string;
begin
  S := TAISurvey.Create;
  try
    S.Define('sizes', 'spec', '', False);
    S.AddRequirement('Largura 300 mm', 'medir', 'sizes', Now); S.AddRequirement('Altura 300 mm', '', 'sizes', Now);
    Id := S.SwapRequirement('RQ-01', 'Largura 380 mm', Now);
    Check((Id = 'RQ-03') and (S.Requirements[0].State = arqReplaced) and (S.Requirements[0].ReplacedBy = Id) and (S.Requirements[2].Check = 'medir') and
      S.InForce(1), 'troca um requisito so');
    Check((S.SwapRequirement('RQ-01', 'x', Now) = '') and (S.SwapRequirement('RQ-03', 'Largura 380 mm', Now) = ''), 'trocado ou igual nao muda');
  finally S.Free; end;
end;

begin
  TestQuantities; TestLog; TestSwap;
  if Failed = 0 then Writeln(Format('PASS: %d checks (medidas em texto e contradicoes)', [Passed]))
  else begin Writeln(Format('FAIL: %d de %d', [Failed, Passed + Failed])); Halt(1); end;
end.

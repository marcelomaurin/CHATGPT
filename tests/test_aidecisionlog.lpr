program test_aidecisionlog;

{ Teste de console (sem LCL) do registro de duvidas e decisoes.
  Compilar: fpc -Fu"../pacote/AI Project Core" test_aidecisionlog.lpr }

{$mode objfpc}{$H+}

uses
  Classes, SysUtils, fpjson, jsonparser, aijsonutils, aidecisionlog;

var
  Passed, Failed: Integer;

procedure Check(Cond: Boolean; const What: string);
begin
  if Cond then Inc(Passed)
  else begin Inc(Failed); Writeln('FALHOU: ', What); end;
end;

procedure ExpectBad(L: TAIDecisionLog; const Text, What: string);
var D: TJSONData; Raised: Boolean; N: Integer;
begin
  D := GetJSON(Text); N := L.Count; Raised := False;
  try
    try L.LoadJSON(D as TJSONArray); except on EAIJSONFormat do Raised := True; end;
  finally D.Free; end;
  Check(Raised and (L.Count = N), What);
end;

var
  A, B: TAIDecisionLog;
  J: TJSONArray;
  Err, S1, S2: string;
  T0, T1: TDateTime;
  Opt: TAIDecisionOptions;
begin
  Passed := 0; Failed := 0;
  T0 := EncodeDate(2026, 12, 27) + EncodeTime(9, 30, 0, 0); T1 := T0 + 1;
  A := TAIDecisionLog.Create; B := TAIDecisionLog.Create;
  try
    Check((A.Add('  ', '', '', T0, Err) = '') and (Err <> '') and (A.Count = 0), 'duvida vazia recusada');
    Check(A.Add('Qual a temperatura maxima?', 'Analista', 'T-0002', T0, Err) = 'D-0001', 'primeiro ID');
    Check(A.Add('Qual o material?', '', '', T0, Err) = 'D-0002', 'segundo ID');
    Check((A.OpenCount = 2) and (A.OpenIds = 'D-0001, D-0002'), 'duas abertas');
    Check(not A.Resolve('D-0001', '', 'x', 'Marcelo', T1, Err) and (A.OpenCount = 2), 'sem resposta nao resolve');
    Check(not A.Resolve('D-0001', '60 C', 'x', ' ', T1, Err) and (Pos('aprovou', Err) > 0), 'sem aprovador nao resolve');
    Check(not A.Resolve('D-0099', '60 C', 'x', 'Marcelo', T1, Err), 'inexistente');
    Check(A.Resolve('d-0001', '60 °C', 'Ficha do PETG', 'Marcelo', T1, Err), 'resolve: ' + Err);
    Check((A.OpenIds = 'D-0002') and (A.Count = 2), 'resolvida continua no registro');
    Check(not A.Resolve('D-0001', '80 C', '', 'Outro', T1, Err) and (A[0].Answer = '60 °C'),
      'resposta aprovada nao e trocada');
    J := A.ToJSON;
    try S1 := J.AsJSON; B.LoadJSON(J); finally J.Free; end;
    J := B.ToJSON;
    try S2 := J.AsJSON; finally J.Free; end;
    Check(S1 = S2, 'ida e volta em JSON');
    Check((B[0].ApprovedBy = 'Marcelo') and (B[0].ResolvedAt = T1) and (B[1].State = adsOpen), 'campos preservados');
    Check(B.Add('Outra', '', '', T1, Err) = 'D-0003', 'ID continua depois de ler');
    ExpectBad(B, '[{"id":"D-1","state":"talvez"}]', 'estado desconhecido recusado, registro intacto');
    ExpectBad(B, '[{"id":"D-1"},{"id":"d-1"}]', 'ID repetido recusado');
    ExpectBad(B, '[{"question":"x"}]', 'sem ID recusado');
    ExpectBad(B, '[{"id":"D-1","state":"resolved","answer":"x"}]', 'resolvida sem aprovador recusada');
    ExpectBad(B, '[3]', 'item que nao e objeto recusado');
    ExpectBad(B, '[{"id":"D-1","options":[{"effect":"x"}]}]', 'saida sem resposta recusada');
    Check(Pos('options', S1) = 0, 'sem saidas, o arquivo e o de sempre');
    Opt := nil; SetLength(Opt, 2); Opt[0].Answer := 'Alargar'; Opt[0].Effect := 'refaz 1 peça'; Opt[1].Answer := ' ';
    Check(B.SetOptions('D-0002', Opt) and (Length(B[1].Options) = 1) and not B.SetOptions('D-0001', Opt), 'saidas so em duvida aberta');
    J := B.ToJSON; try S1 := J.AsJSON; B.LoadJSON(J); finally J.Free; end;
    J := B.ToJSON; try S2 := J.AsJSON; finally J.Free; end;
    Check((S1 = S2) and (B[1].Options[0].Effect = 'refaz 1 peça'), 'saidas voltam do arquivo');
    A.Assign(B); Check((Length(A[1].Options) = 1) and (A.Count = 3), 'Assign copia');
    B.LoadJSON(nil); Check((B.Count = 0) and (A.Count = 3), 'nil limpa so o destino');
  finally A.Free; B.Free; end;
  if Failed = 0 then Writeln(Format('PASS: %d checks (registro de decisoes)', [Passed]))
  else begin Writeln(Format('FAIL: %d de %d checks', [Failed, Passed + Failed])); Halt(1); end;
end.

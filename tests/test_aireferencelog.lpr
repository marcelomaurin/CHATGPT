program test_aireferencelog;

{ Teste de console (sem LCL) do registro de referencias e do SHA-256.
  Compilar: fpc -Fu"../pacote/AI Project Core" test_aireferencelog.lpr }

{$mode objfpc}{$H+}

uses
  Classes, SysUtils, fpjson, jsonparser, aijsonutils, aisha256, aireferencelog;

var
  Passed, Failed: Integer;

procedure Check(Cond: Boolean; const What: string);
begin
  if Cond then Inc(Passed)
  else begin Inc(Failed); Writeln('FALHOU: ', What); end;
end;

procedure ExpectBad(L: TAIReferenceLog; const AFrom, ATo, What: string);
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
  A, B: TAIReferenceLog; J: TJSONArray; R: TAIReference; Err, S1, S2, F: string; T0: TDateTime; L: TStringList;
begin
  Passed := 0; Failed := 0;
  { vetores do FIPS 180-4 e as bordas do bloco }
  Check(AISha256Text('') = 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855', 'sha vazio');
  Check(AISha256Text('abc') = 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad', 'sha abc');
  Check(AISha256Text('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq') =
    '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1', 'sha 56 bytes');
  Check(AISha256Text(StringOfChar('a', 1000000)) = 'cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0', 'sha 1 milhao');
  F := GetTempFileName('', 'ref');
  L := TStringList.Create; try L.Text := 'x'; L.SaveToFile(F); finally L.Free; end;
  Check(AISha256File(F) = AISha256Text('x' + LineEnding), 'sha do arquivo');
  DeleteFile(F);
  Check(AISha256File(F) = '', 'arquivo que nao existe');

  Check(AIIsWebAddress('https://exemplo.com/a?b=1') and AIIsWebAddress('HTTP://x.y'), 'endereco valido');
  Check(not AIIsWebAddress('file:///etc/passwd') and not AIIsWebAddress('https://') and not AIIsWebAddress('https:///x') and
    not AIIsWebAddress('javascript:alert(1)') and not AIIsWebAddress('https://a b'), 'endereco recusado');

  T0 := EncodeDate(2026, 12, 27) + EncodeTime(9, 30, 0, 0);
  A := TAIReferenceLog.Create; B := TAIReferenceLog.Create;
  try
    Check((A.Add(AIReference(arkImage, arfPerson, ''), T0, Err) = '') and (Err <> ''), 'sem nome');
    Check((A.Add(AIReference(arkImage, arfPerson, 'Foto'), T0, Err) = '') and (Err <> ''), 'imagem sem arquivo');
    R := AIReference(arkLink, arfWeb, 'Página'); R.Location := 'ftp://x';
    Check((A.Add(R, T0, Err) = '') and (Err <> ''), 'link invalido');
    R := AIReference(arkImage, arfPerson, 'Foto do suporte'); R.Location := 'documentos/foto.png'; R.Hash := 'abc'; R.Turn := 2;
    SetLength(R.Items, 1); R.Items[0] := 'looks';
    Check((A.Add(R, T0, Err) = 'RF-01') and A[0].Illustrative and (A[0].State = arsShown), 'primeira');
    Check(A.NewChoice = 'E-01', 'grupo livre');
    R := AIReference(arkIdea, arfAI, 'Articulado'); R.Choice := A.NewChoice;
    A.Add(R, T0, Err); R.Title := 'Reto'; A.Add(R, T0, Err);
    Check((A.Count = 3) and (A[2].Id = 'RF-03') and (A.NewChoice = 'E-02') and (A.FirstWaiting = 0), 'opcoes juntas');
    Check(not A.Decide('RF-09', arsConfirmed, '', T0, Err) and (Err <> ''), 'id desconhecido');
    Check(not A.Decide('RF-02', arsRejected, '', T0, Err), 'recusar pede o motivo');
    Check(not A.Decide('RF-02', arsShown, 'x', T0, Err), 'mostrar nao e decisao');
    Check(A.Decide('RF-02', arsRejected, 'frágil', T0 + 1, Err) and A.Decide('RF-03', arsChanged, 'mais baixo', T0 + 1, Err) and
      A.Decide('RF-01', arsConfirmed, 'só a forma', T0 + 1, Err), 'as tres decisoes');
    Check(A.InUse(0) and not A.InUse(1) and A.InUse(2) and (A.FirstWaiting < 0) and (A.CountOf(arsRejected) = 1), 'o que entra no projeto');
    Check(A.LinkRequirement('RF-01', 'RQ-01') and A.LinkRequirement('rf-01', 'rq-01') and (Length(A[0].Requirements) = 1), 'requisito uma vez so');
    Check(A.SetFile('RF-01', 'documentos/outra.png', 'def') and not A.SetFile('RF-02', 'x', 'y'), 'so imagem tem arquivo');
    B.Clear; B.Add(AIReference(arkIdea, arfAI, 'Em pinça'), T0, Err); B.Add(AIReference(arkIdea, arfPerson, 'Minha'), T0, Err);
    Check(B.Illustrate('RF-01', 'documentos/d.png', 'h') and (B[0].Kind = arkImage) and B[0].Illustrative and (B[0].Source = arfAI) and
      (B[0].State = arsShown), 'ideia da IA ganha desenho');
    Check(not B.Illustrate('RF-01', 'x', 'y') and not B.Illustrate('RF-02', 'x', 'y'), 'so ideia da IA, uma vez');
    J := A.ToJSON; S1 := J.AsJSON; B.LoadJSON(J); J.Free;
    J := B.ToJSON; S2 := J.AsJSON; J.Free;
    Check((S1 = S2) and (B[0].Items[0] = 'looks') and (B[0].Note = 'só a forma') and (B[0].Turn = 2), 'ida e volta igual');
    ExpectBad(B, '"changed"', '"maybe"', 'estado desconhecido');
    ExpectBad(B, '"idea"', '"video"', 'tipo desconhecido');
    ExpectBad(B, '"RF-02"', '"RF-01"', 'repetida');
    ExpectBad(B, '"image"', '"link"', 'link com caminho de arquivo');
    Check(B.Reopen('RF-01') and (B[0].State = arsShown) and (B[0].Note = 'só a forma'), 'reabrir conserva o que foi dito');
    B.LoadJSON(nil);
    Check(B.Count = 0, 'nil limpa');
  finally A.Free; B.Free; end;
  if Failed = 0 then Writeln(Format('PASS: %d checks (referencias e SHA-256)', [Passed]))
  else begin Writeln(Format('FAIL: %d de %d', [Failed, Passed + Failed])); Halt(1); end;
end.

unit aidocversions;

{ AI Project Core - documento em capitulos, com versoes.

  Um documento e uma lista de capitulos; um capitulo, uma lista de blocos:
  paragrafo, tabela ou imagem. Cada versao tem numero, data, estado e a
  impressao digital (SHA-256) do conteudo, feita em ordem fixa e sem data: o
  mesmo conteudo da sempre a mesma impressao.

  Regras garantidas aqui:
  - so existe um rascunho por vez, e so ele muda;
  - versao confirmada nao muda: alterar cria a seguinte;
  - confirmar uma versao marca as anteriores como substituidas;
  - conteudo gravado que nao bate com a impressao e recusado.

  Source e a impressao dos registros de que o documento nasceu: quem usa
  compara com a atual para saber se ele envelheceu.

  AIDocCompare junta duas versoes num documento so, com o que entrou e o que
  saiu. So FCL, sem tela e sem rede. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson, aijsonutils, aisha256;

type
  TAIDocBlockKind = (adbText, adbTable, adbImage);
  TAIDocMark = (admSame, admAdded, admRemoved);
  TAIDocState = (adsDraft, adsConfirmed, adsSent, adsApproved, adsRejected, adsReplaced);
  TAIDocStrings = array of string;

  TAIDocBlock = record
    Kind: TAIDocBlockKind;
    Text: string;                    // paragrafo, ou legenda da tabela e da imagem
    Rows: TAIDocStrings;             // tabela: colunas separadas por #9; a primeira linha e o titulo
    Refs: TAIDocStrings;             // de onde veio: um por linha da tabela, ou um so
    FileName, Hash: string;          // imagem
    Written: Boolean;                // redigido (por uma IA ou pessoa), e nao montado dos registros
    { so em comparacao; nao e gravado }
    Mark: TAIDocMark;
    RowMarks: array of TAIDocMark;
  end;
  TAIDocBlocks = array of TAIDocBlock;

  TAIDocChapter = record
    Id, Title: string;
    Blocks: TAIDocBlocks;
  end;
  TAIDocChapters = array of TAIDocChapter;

  TAIDocVersion = record
    Number: Integer;
    State: TAIDocState;
    CreatedAt, ConfirmedAt: TDateTime;
    ConfirmedBy: string;
    Print, Source: string;
    Chapters: TAIDocChapters;
  end;

  TAIDocLog = class
  private
    FItems: array of TAIDocVersion;
    function GetCount: Integer;
    function GetItem(I: Integer): TAIDocVersion;
  public
    procedure Clear;
    { troca o rascunho, ou cria a versao seguinte. Devolve o numero }
    function Put(const AChapters: TAIDocChapters; const ASource: string; AWhen: TDateTime): Integer;
    { troca os blocos redigidos de um capitulo do rascunho; os outros ficam.
      ATexts vazio tira. False se nao ha rascunho ou capitulo }
    function Write(const AChapter: string; const ATexts: TAIDocStrings): Boolean;
    function Confirm(const ABy: string; AWhen: TDateTime; out Err: string): Boolean;
    { so versao ja confirmada: enviada, aprovada, recusada }
    function SetState(ANumber: Integer; AState: TAIDocState): Boolean;
    { a mais nova; -1 = nenhuma }
    function Last: Integer;
    function IndexOf(ANumber: Integer): Integer;
    function ToJSON: TJSONArray;
    { nil limpa. Conteudo invalido levanta EAIJSONFormat e nao muda o registro }
    procedure LoadJSON(A: TJSONArray);
    property Count: Integer read GetCount;
    property Items[I: Integer]: TAIDocVersion read GetItem; default;
  end;

function AIDocText(const AText: string; const ARef: string = ''): TAIDocBlock;
function AIDocTable(const AHeader: string): TAIDocBlock;
procedure AIDocRow(var ABlock: TAIDocBlock; const ACells: array of string; const ARef: string = '');
function AIDocImage(const AFileName, AHash, ACaption, ARef: string): TAIDocBlock;
procedure AIDocAdd(var AChapter: TAIDocChapter; const ABlock: TAIDocBlock);
function AIDocChapterIndex(const C: TAIDocChapters; const AId: string): Integer;

function AIDocPrint(const C: TAIDocChapters): string;
{ tudo que esta escrito, em texto corrido. AWritten = False deixa de fora o que foi redigido }
function AIDocPlain(const C: TAIDocChapters; AWritten: Boolean = True): string;
{ os capitulos de ANew, com o que saiu de AOld no lugar em que estava }
function AIDocCompare(const AOld, ANew: TAIDocChapters; out AChanges: Integer): TAIDocChapters;
function AIDocStateName(S: TAIDocState): string;

implementation

const
  KINDS: array[TAIDocBlockKind] of string = ('text', 'table', 'image');
  STATES: array[TAIDocState] of string = ('draft', 'confirmed', 'sent', 'approved', 'rejected', 'replaced');

function AIDocStateName(S: TAIDocState): string;
begin
  Result := STATES[S];
end;

{ uma linha da tabela: nada de quebra nem tabulacao dentro da celula }
function Cell(const S: string): string;
begin
  Result := StringReplace(Trim(S), #9, ' ', [rfReplaceAll]);
  Result := StringReplace(Result, #13, '', [rfReplaceAll]);
  Result := StringReplace(Result, #10, '; ', [rfReplaceAll]);
end;

function AIDocText(const AText: string; const ARef: string): TAIDocBlock;
begin
  Result := Default(TAIDocBlock);
  Result.Text := Trim(StringReplace(AText, #13, '', [rfReplaceAll]));
  if ARef <> '' then Result.Refs := [ARef];
end;

function AIDocTable(const AHeader: string): TAIDocBlock;
begin
  Result := Default(TAIDocBlock);
  Result.Kind := adbTable; Result.Rows := [AHeader]; Result.Refs := [''];
end;

procedure AIDocRow(var ABlock: TAIDocBlock; const ACells: array of string; const ARef: string);
var S: string; I: Integer;
begin
  S := '';
  for I := 0 to High(ACells) do
  begin
    if I > 0 then S := S + #9;
    S := S + Cell(ACells[I]);
  end;
  SetLength(ABlock.Rows, Length(ABlock.Rows) + 1); ABlock.Rows[High(ABlock.Rows)] := S;
  SetLength(ABlock.Refs, Length(ABlock.Rows)); ABlock.Refs[High(ABlock.Refs)] := ARef;
end;

function AIDocImage(const AFileName, AHash, ACaption, ARef: string): TAIDocBlock;
begin
  Result := Default(TAIDocBlock);
  Result.Kind := adbImage; Result.FileName := AFileName; Result.Hash := AHash; Result.Text := ACaption; Result.Refs := [ARef];
end;

procedure AIDocAdd(var AChapter: TAIDocChapter; const ABlock: TAIDocBlock);
begin
  SetLength(AChapter.Blocks, Length(AChapter.Blocks) + 1);
  AChapter.Blocks[High(AChapter.Blocks)] := ABlock;
end;

function AIDocChapterIndex(const C: TAIDocChapters; const AId: string): Integer;
begin
  for Result := 0 to High(C) do if SameText(C[Result].Id, AId) then Exit;
  Result := -1;
end;

{ cada campo com o tamanho na frente: textos diferentes nunca viram o mesmo }
function Field(const S: string): string;
begin
  Result := IntToStr(Length(S)) + ':' + S + #10;
end;

function BlockKey(const B: TAIDocBlock): string;
var S: string;
begin
  Result := Field(KINDS[B.Kind]) + Field(B.Text) + Field(B.Hash) + Field(BoolToStr(B.Written, '1', '0'));
  { sem a impressao da imagem, vale o nome }
  if B.Hash = '' then Result := Result + Field(B.FileName);
  for S in B.Rows do Result := Result + Field(S);
end;

function AIDocPrint(const C: TAIDocChapters): string;
var I, K: Integer; S: string;
begin
  S := '';
  for I := 0 to High(C) do
  begin
    S := S + '#' + Field(C[I].Id) + Field(C[I].Title);
    for K := 0 to High(C[I].Blocks) do S := S + '-' + BlockKey(C[I].Blocks[K]);
  end;
  Result := AISha256Text(S);
end;

function AIDocPlain(const C: TAIDocChapters; AWritten: Boolean): string;
var I, K: Integer; S: string;
begin
  Result := '';
  for I := 0 to High(C) do
  begin
    Result := Result + C[I].Title + #10;
    for K := 0 to High(C[I].Blocks) do
    begin
      if C[I].Blocks[K].Written and not AWritten then Continue;
      if C[I].Blocks[K].Text <> '' then Result := Result + C[I].Blocks[K].Text + #10;
      for S in C[I].Blocks[K].Rows do Result := Result + StringReplace(S, #9, ' | ', [rfReplaceAll]) + #10;
    end;
    Result := Result + #10;
  end;
end;

{ ---------------- comparacao ---------------- }

type
  TMerge = record
    Mark: TAIDocMark;
    Index: Integer;                  // no antigo quando saiu; no novo nos outros
  end;
  TMerges = array of TMerge;

{ a maior sequencia comum: o que nao esta nela entrou ou saiu }
function Merge(const A, B: TAIDocStrings): TMerges;
var T: array of array of Integer; I, J: Integer;

  procedure Put(AMark: TAIDocMark; AIndex: Integer);
  begin
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)].Mark := AMark; Result[High(Result)].Index := AIndex;
  end;

begin
  Result := nil;
  SetLength(T, Length(A) + 1, Length(B) + 1);
  for I := High(A) downto 0 do
    for J := High(B) downto 0 do
      if A[I] = B[J] then T[I, J] := T[I + 1, J + 1] + 1
      else if T[I + 1, J] >= T[I, J + 1] then T[I, J] := T[I + 1, J]
      else T[I, J] := T[I, J + 1];
  I := 0; J := 0;
  while (I < Length(A)) or (J < Length(B)) do
    if (I < Length(A)) and (J < Length(B)) and (A[I] = B[J]) then begin Put(admSame, J); Inc(I); Inc(J); end
    else if (I < Length(A)) and ((J = Length(B)) or (T[I + 1, J] >= T[I, J + 1])) then begin Put(admRemoved, I); Inc(I); end
    else begin Put(admAdded, J); Inc(J); end;
end;

{ a tabela com o mesmo titulo e a mesma tabela: compara linha a linha }
function LooseKey(const B: TAIDocBlock): string;
begin
  if (B.Kind = adbTable) and (Length(B.Rows) > 0) then Result := 'table' + #10 + B.Text + #10 + B.Rows[0]
  else Result := BlockKey(B);
end;

function CompareBlocks(const A, B: TAIDocBlocks; var N: Integer): TAIDocBlocks;
var KA, KB: TAIDocStrings; M: TMerge; X, Y: TAIDocBlock; I: Integer; L: TMerges;

  function RowRef(const Z: TAIDocBlock; K: Integer): string;
  begin
    if K <= High(Z.Refs) then Result := Z.Refs[K] else Result := '';
  end;

begin
  Result := nil;
  SetLength(KA, Length(A)); for I := 0 to High(A) do KA[I] := LooseKey(A[I]);
  SetLength(KB, Length(B)); for I := 0 to High(B) do KB[I] := LooseKey(B[I]);
  for M in Merge(KA, KB) do
  begin
    if M.Mark = admRemoved then X := A[M.Index] else X := B[M.Index];
    X.Mark := M.Mark; X.RowMarks := nil;
    if M.Mark <> admSame then Inc(N)
    else if X.Kind = adbTable then
    begin
      Y := Default(TAIDocBlock);
      for I := 0 to High(A) do if KA[I] = KB[M.Index] then begin Y := A[I]; Break; end;
      L := Merge(Y.Rows, B[M.Index].Rows);
      SetLength(X.Rows, Length(L)); SetLength(X.Refs, Length(L)); SetLength(X.RowMarks, Length(L));
      for I := 0 to High(L) do
      begin
        X.RowMarks[I] := L[I].Mark;
        if L[I].Mark = admRemoved then begin X.Rows[I] := Y.Rows[L[I].Index]; X.Refs[I] := RowRef(Y, L[I].Index); end
        else begin X.Rows[I] := B[M.Index].Rows[L[I].Index]; X.Refs[I] := RowRef(B[M.Index], L[I].Index); end;
        if L[I].Mark <> admSame then Inc(N);
      end;
    end;
    SetLength(Result, Length(Result) + 1); Result[High(Result)] := X;
  end;
end;

function AIDocCompare(const AOld, ANew: TAIDocChapters; out AChanges: Integer): TAIDocChapters;
var KA, KB: TAIDocStrings; I, K, O: Integer; M: TMerge; X: TAIDocChapter;
begin
  Result := nil; AChanges := 0;
  SetLength(KA, Length(AOld)); for I := 0 to High(AOld) do KA[I] := AOld[I].Id;
  SetLength(KB, Length(ANew)); for I := 0 to High(ANew) do KB[I] := ANew[I].Id;
  for M in Merge(KA, KB) do
  begin
    if M.Mark = admRemoved then X := AOld[M.Index] else X := ANew[M.Index];
    if M.Mark = admSame then
    begin
      O := AIDocChapterIndex(AOld, X.Id);
      X.Blocks := CompareBlocks(AOld[O].Blocks, ANew[M.Index].Blocks, AChanges);
    end
    else
    begin
      X.Blocks := Copy(X.Blocks);
      for K := 0 to High(X.Blocks) do begin X.Blocks[K].Mark := M.Mark; Inc(AChanges); end;
    end;
    SetLength(Result, Length(Result) + 1); Result[High(Result)] := X;
  end;
end;

{ ---------------- registro ---------------- }

function TAIDocLog.GetCount: Integer;
begin
  Result := Length(FItems);
end;

function TAIDocLog.GetItem(I: Integer): TAIDocVersion;
begin
  if (I < 0) or (I > High(FItems)) then raise EListError.CreateFmt('indice de versao invalido: %d', [I]);
  Result := FItems[I];
end;

procedure TAIDocLog.Clear;
begin
  FItems := nil;
end;

function TAIDocLog.Last: Integer;
begin
  Result := High(FItems);
end;

function TAIDocLog.IndexOf(ANumber: Integer): Integer;
begin
  for Result := 0 to High(FItems) do if FItems[Result].Number = ANumber then Exit;
  Result := -1;
end;

function TAIDocLog.Put(const AChapters: TAIDocChapters; const ASource: string; AWhen: TDateTime): Integer;
var N: Integer;
begin
  if (Length(FItems) = 0) or (FItems[High(FItems)].State <> adsDraft) then
  begin
    N := 1;
    if Length(FItems) > 0 then N := FItems[High(FItems)].Number + 1;
    SetLength(FItems, Length(FItems) + 1);
    FItems[High(FItems)] := Default(TAIDocVersion);
    FItems[High(FItems)].Number := N;
  end;
  with FItems[High(FItems)] do
  begin
    CreatedAt := AWhen; Source := ASource; Chapters := Copy(AChapters);
    Print := AIDocPrint(Chapters);
    Result := Number;
  end;
end;

function TAIDocLog.Write(const AChapter: string; const ATexts: TAIDocStrings): Boolean;
var C, I: Integer; B: TAIDocBlocks; S: string; X: TAIDocBlock;
begin
  Result := False;
  if (Length(FItems) = 0) or (FItems[High(FItems)].State <> adsDraft) then Exit;
  C := AIDocChapterIndex(FItems[High(FItems)].Chapters, AChapter);
  if C < 0 then Exit;
  { o texto vem antes do que foi montado: explica, e depois mostra }
  B := nil;
  for S in ATexts do
    if Trim(S) <> '' then
    begin
      X := AIDocText(S); X.Written := True;
      SetLength(B, Length(B) + 1); B[High(B)] := X;
    end;
  with FItems[High(FItems)] do
  begin
    Chapters := Copy(Chapters);
    for I := 0 to High(Chapters[C].Blocks) do
      if not Chapters[C].Blocks[I].Written then begin SetLength(B, Length(B) + 1); B[High(B)] := Chapters[C].Blocks[I]; end;
    Chapters[C].Blocks := B;
    Print := AIDocPrint(Chapters);
  end;
  Result := True;
end;

function TAIDocLog.Confirm(const ABy: string; AWhen: TDateTime; out Err: string): Boolean;
var I: Integer;
begin
  Result := False; Err := '';
  if (Length(FItems) = 0) or (FItems[High(FItems)].State <> adsDraft) then begin Err := 'nenhum rascunho para confirmar'; Exit; end;
  if Trim(ABy) = '' then begin Err := 'falta quem confirma'; Exit; end;
  for I := 0 to High(FItems) - 1 do
    { a recusada continua dizendo que foi recusada }
    if FItems[I].State in [adsConfirmed, adsSent, adsApproved] then FItems[I].State := adsReplaced;
  with FItems[High(FItems)] do begin State := adsConfirmed; ConfirmedBy := Trim(ABy); ConfirmedAt := AWhen; end;
  Result := True;
end;

function TAIDocLog.SetState(ANumber: Integer; AState: TAIDocState): Boolean;
var I: Integer;
begin
  I := IndexOf(ANumber);
  Result := (I >= 0) and (AState <> adsDraft) and not (FItems[I].State in [adsDraft, adsReplaced]);
  if Result then FItems[I].State := AState;
end;

{ ---------------- JSON ---------------- }

function TextsToJSON(const A: TAIDocStrings): TJSONArray;
var S: string;
begin
  Result := TJSONArray.Create;
  for S in A do Result.Add(S);
end;

function TAIDocLog.ToJSON: TJSONArray;
var I, C, B: Integer; O, OC, OB: TJSONObject; AC, AB: TJSONArray;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(FItems) do
  begin
    O := TJSONObject.Create; Result.Add(O);
    O.Add('version', FItems[I].Number); O.Add('state', STATES[FItems[I].State]);
    O.Add('created_at', AIDateToISO(FItems[I].CreatedAt));
    O.Add('confirmed_by', FItems[I].ConfirmedBy); O.Add('confirmed_at', AIDateToISO(FItems[I].ConfirmedAt));
    O.Add('sha256', FItems[I].Print); O.Add('source_sha256', FItems[I].Source);
    AC := TJSONArray.Create; O.Add('chapters', AC);
    for C := 0 to High(FItems[I].Chapters) do
    begin
      OC := TJSONObject.Create; AC.Add(OC);
      OC.Add('id', FItems[I].Chapters[C].Id); OC.Add('title', FItems[I].Chapters[C].Title);
      AB := TJSONArray.Create; OC.Add('blocks', AB);
      for B := 0 to High(FItems[I].Chapters[C].Blocks) do
        with FItems[I].Chapters[C].Blocks[B] do
        begin
          OB := TJSONObject.Create; AB.Add(OB);
          OB.Add('kind', KINDS[Kind]);
          if Text <> '' then OB.Add('text', Text);
          if Written then OB.Add('written', True);
          if Rows <> nil then OB.Add('rows', TextsToJSON(Rows));
          if Refs <> nil then OB.Add('refs', TextsToJSON(Refs));
          if Kind = adbImage then begin OB.Add('file', FileName); OB.Add('file_sha256', Hash); end;
        end;
    end;
  end;
end;

procedure TAIDocLog.LoadJSON(A: TJSONArray);
var L: array of TAIDocVersion; I, C, B, N: Integer; O, OC: TJSONObject; AC, AB: TJSONArray;

  function Obj(Z: TJSONArray; K: Integer; const AWhere: string): TJSONObject;
  begin
    if not (Z.Items[K] is TJSONObject) then raise EAIJSONFormat.CreateFmt('%s %d invalido', [AWhere, K + 1]);
    Result := TJSONObject(Z.Items[K]);
  end;

  function Pick(Z: TJSONObject; const AKey: string; const Names: array of string): Integer;
  var V: string;
  begin
    V := AIJSONStr(Z, AKey);
    for Result := 0 to High(Names) do if V = Names[Result] then Exit;
    raise EAIJSONFormat.CreateFmt('versao %d: %s desconhecido "%s"', [L[I].Number, AKey, V]);
  end;

  function Texts(Z: TJSONObject; const AKey: string): TAIDocStrings;
  var T: TJSONArray; K: Integer;
  begin
    Result := nil;
    T := AIJSONArr(Z, AKey);
    if T = nil then Exit;
    SetLength(Result, T.Count);
    for K := 0 to T.Count - 1 do
    begin
      if T.Items[K].JSONType <> jtString then raise EAIJSONFormat.CreateFmt('versao %d: %s deve ter so textos', [L[I].Number, AKey]);
      Result[K] := T.Items[K].AsString;
    end;
  end;

  function ReadBlock(Z: TJSONObject): TAIDocBlock;
  begin
    Result := Default(TAIDocBlock);
    Result.Kind := TAIDocBlockKind(Pick(Z, 'kind', KINDS));
    Result.Text := AIJSONStr(Z, 'text'); Result.Written := AIJSONBool(Z, 'written', False);
    Result.Rows := Texts(Z, 'rows'); Result.Refs := Texts(Z, 'refs');
    Result.FileName := AIJSONStr(Z, 'file'); Result.Hash := AIJSONStr(Z, 'file_sha256');
  end;

begin
  L := nil; N := 0;
  if A <> nil then N := A.Count;
  SetLength(L, N);
  for I := 0 to N - 1 do
  begin
    O := Obj(A, I, 'versao');
    L[I] := Default(TAIDocVersion);
    L[I].Number := AIJSONInt64(O, 'version', 0);
    if (L[I].Number < 1) or ((I > 0) and (L[I].Number <= L[I - 1].Number)) then
      raise EAIJSONFormat.CreateFmt('versao %d fora de ordem', [L[I].Number]);
    L[I].State := TAIDocState(Pick(O, 'state', STATES));
    if (L[I].State = adsDraft) and (I < N - 1) then raise EAIJSONFormat.CreateFmt('versao %d: rascunho no meio', [L[I].Number]);
    L[I].CreatedAt := AIJSONDate(O, 'created_at'); L[I].ConfirmedAt := AIJSONDate(O, 'confirmed_at');
    L[I].ConfirmedBy := AIJSONStr(O, 'confirmed_by');
    L[I].Print := AIJSONStr(O, 'sha256'); L[I].Source := AIJSONStr(O, 'source_sha256');
    AC := AIJSONArr(O, 'chapters');
    if AC <> nil then SetLength(L[I].Chapters, AC.Count);
    for C := 0 to High(L[I].Chapters) do
    begin
      OC := Obj(AC, C, 'capitulo');
      L[I].Chapters[C].Id := AIJSONStr(OC, 'id'); L[I].Chapters[C].Title := AIJSONStr(OC, 'title');
      if L[I].Chapters[C].Id = '' then raise EAIJSONFormat.CreateFmt('versao %d: capitulo sem id', [L[I].Number]);
      AB := AIJSONArr(OC, 'blocks');
      if AB = nil then Continue;
      SetLength(L[I].Chapters[C].Blocks, AB.Count);
      for B := 0 to AB.Count - 1 do L[I].Chapters[C].Blocks[B] := ReadBlock(Obj(AB, B, 'bloco'));
    end;
    if AIDocPrint(L[I].Chapters) <> L[I].Print then
      raise EAIJSONFormat.CreateFmt('versao %d: o conteudo nao confere com a impressao digital', [L[I].Number]);
  end;
  SetLength(FItems, N);
  for I := 0 to N - 1 do FItems[I] := L[I];
end;

end.

unit aitasksheet;

{ AI Project Core - ficha detalhada de uma tarefa, em 14 partes.

  A medida: quem nunca viu a conversa executa a tarefa certa, e outra pessoa
  confere, so lendo a ficha. AISheetCheck aponta o que falta sem IA e sem
  opinar: devolve um codigo, o lugar e o trecho; o texto para a pessoa e de quem
  usa. Tamanho do texto nunca conta.

  Tres impressoes (SHA-256 do conteudo) dizem o que ainda vale: a da segunda
  leitura, a da liberacao e a dos registros de que a ficha nasceu. Mudou uma
  palavra, a leitura e a liberacao caem sozinhas.

  So FCL, sem tela e sem rede. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson, aijsonutils, aiquantity, aisha256;

type
  TAISheetPart = (aspContext, aspPurpose, aspRequirements, aspInputs, aspSpec, aspInterfaces, aspProcedure,
    aspDecisions, aspLimits, aspRisks, aspOutputs, aspAcceptance, aspAsk, aspReferences);
  TAISheetStrings = array of string;

  { uma linha: medida, entrada, passo, arquivo ou criterio. Cada parte usa o que precisa }
  TAISheetItem = record
    Name, Value, UnitName, Tolerance: string;
    Source: string;              // de onde veio o valor: requisito, calculo, catalogo, decisao
    Ref: string;                 // o que ela liga: RQ-01, T-0003, arquivo
    Text: string;
    How: string;                 // criterio: como medir e com o que
  end;
  TAISheetItems = array of TAISheetItem;

  TAISheetPartData = record
    NotApplicable: Boolean;      // Text e o motivo
    Text: string;
    Items: TAISheetItems;
  end;
  TAISheetParts = array[TAISheetPart] of TAISheetPartData;

  { ponto que a pessoa aceitou como esta }
  TAISheetAccepted = record
    Part: TAISheetPart;
    Code, Quote, Reason, By: string;
    At: TDateTime;
  end;

  { o que a segunda leitura ainda precisaria perguntar }
  TAISheetQuestion = record
    Part: TAISheetPart;
    Question, Suggestion, Answer: string;
  end;
  TAISheetQuestions = array of TAISheetQuestion;

  TAISheetIssue = record
    Part: TAISheetPart;
    Item: Integer;               // -1 = a parte
    Code: string;
    Quote: string;               // palavra vaga, ID ou nome da medida
    Sentence: string;            // a frase onde esta
  end;
  TAISheetIssues = array of TAISheetIssue;

  { assunto que um tipo de tarefa nao pode deixar de fora }
  TAISheetTopic = record
    Name: string;
    Words: TAISheetStrings;      // qualquer um deles no texto serve; sem acento, comeco da palavra
  end;
  TAISheetTopics = array of TAISheetTopic;

  TAISheetRules = record
    Vague: TAISheetStrings;      // sem acento
    Known: TAISheetStrings;      // IDs que existem
    Prefixes: TAISheetStrings;   // "RQ", "T", "D": so estes contam como ID
    Topics: TAISheetTopics;
  end;

  TAITaskSheet = class
  private
    FAccepted: array of TAISheetAccepted;
    function GetAccepted(I: Integer): TAISheetAccepted;
  public
    Parts: TAISheetParts;
    Questions: TAISheetQuestions;
    WrittenBy: string;           // quem redigiu: modelo da IA ou pessoa
    WrittenAt: TDateTime;
    Source: string;              // impressao dos registros usados
    ReadPrint: string;           // ficha que passou pela segunda leitura
    ReadBy: string;
    ReleasedPrint: string;
    ReleasedBy: string;
    ReleasedAt: TDateTime;
    procedure Clear;
    procedure Assign(ASource: TAITaskSheet);
    function Empty: Boolean;
    { AValues entra na conta: o que a ficha usa mas fica guardado fora dela }
    function Print(const AValues: string = ''): string;
    procedure Accept(const AIssue: TAISheetIssue; const AReason, ABy: string; AWhen: TDateTime);
    function AcceptedCount: Integer;
    function IsAccepted(const AIssue: TAISheetIssue): Boolean;
    function ToJSON: TJSONObject;
    { nil limpa. Conteudo invalido levanta EAIJSONFormat e nao muda a ficha }
    procedure LoadJSON(O: TJSONObject);
    property Accepted[I: Integer]: TAISheetAccepted read GetAccepted;
  end;

const
  AI_SHEET_PARTS: array[TAISheetPart] of string = ('context', 'purpose', 'requirements', 'inputs', 'spec', 'interfaces', 'procedure',
    'decisions', 'limits', 'risks', 'outputs', 'acceptance', 'ask', 'references');
  { estas nunca sao "nao se aplica" }
  AI_SHEET_ALWAYS = [aspContext, aspPurpose, aspRequirements, aspProcedure, aspOutputs, aspAcceptance, aspAsk];

function AISheetPartFromId(const AId: string; out APart: TAISheetPart): Boolean;
function AISheetItem(const AName, AValue, AUnit, ASource: string; const AText: string = ''): TAISheetItem;
procedure AISheetAdd(var APart: TAISheetPartData; const AItem: TAISheetItem);
{ o que falta, na ordem das partes. Codigos: empty, na_reason, na_never, no_requirement,
  no_unit, no_source, no_origin, no_measure, vague, bad_ref, topic }
function AISheetCheck(const AParts: TAISheetParts; const ARules: TAISheetRules): TAISheetIssues;
{ a mesma medida, ligada nas duas fichas, com valores diferentes. AIds e o ID de cada
  tarefa. Item e a linha das interfaces de A }
function AISheetClashes(const A, B: TAISheetParts; const AId, BId: string): TAISheetIssues;
{ parte de A que repete a de B com o nome trocado; False = nenhuma }
function AISheetCopied(const A, B: TAISheetParts; const AName, BName: string; out APart: TAISheetPart): Boolean;
{ tudo que esta escrito numa parte }
function AISheetPartText(const APart: TAISheetPartData): string;
function AISheetPartsToJSON(const AParts: TAISheetParts): TJSONObject;
{ campo desconhecido, tipo errado ou parte que nao existe levanta EAIJSONFormat }
function AISheetPartsFromJSON(O: TJSONObject): TAISheetParts;

implementation

const
  FIELDS: array[0..7] of string = ('name', 'value', 'unit', 'tolerance', 'source', 'ref', 'text', 'how');

function AISheetPartFromId(const AId: string; out APart: TAISheetPart): Boolean;
var P: TAISheetPart;
begin
  for P := Low(P) to High(P) do if AI_SHEET_PARTS[P] = AId then begin APart := P; Exit(True); end;
  APart := aspContext; Result := False;
end;

function AISheetItem(const AName, AValue, AUnit, ASource: string; const AText: string): TAISheetItem;
begin
  Result := Default(TAISheetItem);
  Result.Name := AName; Result.Value := AValue; Result.UnitName := AUnit; Result.Source := ASource; Result.Text := AText;
end;

procedure AISheetAdd(var APart: TAISheetPartData; const AItem: TAISheetItem);
begin
  SetLength(APart.Items, Length(APart.Items) + 1);
  APart.Items[High(APart.Items)] := AItem;
end;

function Field(const T: TAISheetItem; I: Integer): string;
begin
  case I of
    0: Result := T.Name; 1: Result := T.Value; 2: Result := T.UnitName; 3: Result := T.Tolerance;
    4: Result := T.Source; 5: Result := T.Ref; 6: Result := T.Text; else Result := T.How;
  end;
end;

procedure SetField(var T: TAISheetItem; I: Integer; const S: string);
begin
  case I of
    0: T.Name := S; 1: T.Value := S; 2: T.UnitName := S; 3: T.Tolerance := S;
    4: T.Source := S; 5: T.Ref := S; 6: T.Text := S; else T.How := S;
  end;
end;

function ItemText(const T: TAISheetItem): string;
var I: Integer;
begin
  Result := '';
  for I := 0 to High(FIELDS) do
    if Trim(Field(T, I)) <> '' then
    begin
      if Result <> '' then begin if I in [2, 3] then Result := Result + ' ' else Result := Result + ' | '; end;
      Result := Result + Trim(Field(T, I));
    end;
end;

function AISheetPartText(const APart: TAISheetPartData): string;
var T: TAISheetItem;
begin
  Result := Trim(APart.Text);
  for T in APart.Items do
  begin
    if Result <> '' then Result := Result + LineEnding;
    Result := Result + ItemText(T);
  end;
end;

{ ---------------- conferencia ---------------- }

function IsWord(C: Char): Boolean;
begin
  Result := (C in ['a'..'z', 'A'..'Z', '0'..'9', '_']) or (C >= #128);
end;

function HasDigit(const S: string): Boolean;
var C: Char;
begin
  for C in S do if C in ['0'..'9'] then Exit(True);
  Result := False;
end;

{ "92", "+ 0,2", "-5", "23 x 12"; "M3" e "PETG" nao }
function IsNumber(const S: string): Boolean;
var I: Integer;
begin
  I := 1;
  while (I <= Length(S)) and not (S[I] in ['0'..'9', 'a'..'z', 'A'..'Z', '#', '"']) do Inc(I);
  Result := (I <= Length(S)) and (S[I] in ['0'..'9']);
end;

{ numero seguido de letra ou %: a unidade ja esta no valor }
function HasUnit(const S: string): Boolean;
var I: Integer; C: Boolean;
begin
  Result := False; C := False;
  for I := 1 to Length(S) do
    if S[I] in ['0'..'9'] then C := True
    else if C and (S[I] in ['A'..'W', 'Y', 'Z', 'a'..'w', 'y', 'z', '%', #194, #206]) then Exit(True);
end;

function IdsIn(const S: string; const APrefixes: TAISheetStrings): TAISheetStrings;
var P: string; I, K: Integer;
begin
  Result := nil;
  for P in APrefixes do
  begin
    I := Pos(P + '-', S);
    while I > 0 do
    begin
      K := I + Length(P) + 1;
      while (K <= Length(S)) and (S[K] in ['0'..'9']) do Inc(K);
      if (K > I + Length(P) + 1) and ((I = 1) or not (IsWord(S[I - 1]) or (S[I - 1] = '-'))) and ((K > Length(S)) or not IsWord(S[K])) then
      begin SetLength(Result, Length(Result) + 1); Result[High(Result)] := Copy(S, I, K - I); end;
      I := Pos(P + '-', S, K);
    end;
  end;
end;

function WithoutIds(const S: string; const APrefixes: TAISheetStrings): string;
var X: string;
begin
  Result := S;
  for X in IdsIn(S, APrefixes) do Result := StringReplace(Result, X, ' ', [rfReplaceAll]);
end;

{ a palavra inteira, aceitando o plural }
function FindWord(const AWord, AText: string; AStem: Boolean): Boolean;
var I, K: Integer;
begin
  Result := False;
  if AWord = '' then Exit;
  I := Pos(AWord, AText);
  while I > 0 do
  begin
    K := I + Length(AWord);
    { escrita sem espacos entre palavras nao tem borda }
    if AWord[1] >= #128 then Exit(True);
    if (I = 1) or not IsWord(AText[I - 1]) then
    begin
      if AStem or (K > Length(AText)) or not IsWord(AText[K]) then Exit(True);
      if (AText[K] = 's') and ((K = Length(AText)) or not IsWord(AText[K + 1])) then Exit(True);
      if (Copy(AText, K, 2) = 'es') and ((K + 1 >= Length(AText)) or not IsWord(AText[K + 2])) then Exit(True);
    end;
    I := Pos(AWord, AText, K);
  end;
end;

{ ponto entre numeros e abreviacao de unidade nao encerram a frase }
function Sentences(const S: string): TAISheetStrings;
var I, A: Integer;

  procedure Put(B: Integer);
  begin
    if Trim(Copy(S, A, B - A)) <> '' then begin SetLength(Result, Length(Result) + 1); Result[High(Result)] := Trim(Copy(S, A, B - A)); end;
    A := B;
  end;

begin
  Result := nil; A := 1;
  for I := 1 to Length(S) do
    if S[I] in [#10, ';'] then Put(I + 1)
    else if (S[I] in ['.', '!', '?']) and ((I = Length(S)) or (S[I + 1] in [' ', #10, #13])) then Put(I + 1)
    else if (I > 2) and ((Copy(S, I - 2, 3) = '。') or (Copy(S, I - 2, 3) = '।')) then Put(I + 1);
  Put(Length(S) + 1);
end;

function AISheetCheck(const AParts: TAISheetParts; const ARules: TAISheetRules): TAISheetIssues;
var R: TAISheetIssues; P: TAISheetPart; I: Integer; D: TAISheetPartData; All: string; T: TAISheetTopic; W: string; Ok: Boolean;

  procedure Put(AItem: Integer; const ACode, AQuote, ASentence: string);
  var X: TAISheetIssue;
  begin
    for X in R do if (X.Part = P) and (X.Code = ACode) and (X.Quote = AQuote) then Exit;
    SetLength(R, Length(R) + 1);
    R[High(R)].Part := P; R[High(R)].Item := AItem; R[High(R)].Code := ACode; R[High(R)].Quote := AQuote; R[High(R)].Sentence := ASentence;
  end;

  procedure Prose(AItem: Integer; const S: string);
  var X, Q, V, F: string; Found: Boolean;
  begin
    for X in IdsIn(S, ARules.Prefixes) do
    begin
      Found := False;
      for Q in ARules.Known do if Q = X then begin Found := True; Break; end;
      if not Found then Put(AItem, 'bad_ref', X, S);
    end;
    for X in Sentences(S) do
    begin
      F := AIFold(WithoutIds(X, ARules.Prefixes));
      if HasDigit(F) then Continue;
      for V in ARules.Vague do if FindWord(V, F, False) then Put(AItem, 'vague', V, X);
    end;
  end;

begin
  R := nil; All := '';
  for P := Low(P) to High(P) do
  begin
    D := AParts[P];
    if D.NotApplicable then
    begin
      if P in AI_SHEET_ALWAYS then Put(-1, 'na_never', '', '')
      else if Length(Trim(D.Text)) < 8 then Put(-1, 'na_reason', '', '');
      Continue;
    end;
    W := AISheetPartText(D);
    if W = '' then begin Put(-1, 'empty', '', ''); Continue; end;
    All := All + ' ' + W;
    Prose(-1, D.Text);
    if P = aspRequirements then
    begin
      Ok := False;
      for I := 0 to High(D.Items) do if Trim(D.Items[I].Ref) <> '' then Ok := True;
      if not Ok then Put(-1, 'no_requirement', '', '');
    end;
    if (P in [aspSpec, aspOutputs, aspAcceptance]) and (D.Items = nil) then Put(-1, 'empty', '', '');
    for I := 0 to High(D.Items) do
    begin
      { a frase inteira da linha: o numero pode estar no valor e a palavra no texto }
      Prose(I, StringReplace(ItemText(D.Items[I]), LineEnding, ' ', [rfReplaceAll]));
      if P in [aspSpec, aspInterfaces] then
      begin
        if IsNumber(D.Items[I].Value) and (Trim(D.Items[I].UnitName) = '') and not HasUnit(D.Items[I].Value) then Put(I, 'no_unit', D.Items[I].Name, '');
        if (Trim(D.Items[I].Value) <> '') and (Trim(D.Items[I].Source) = '') then Put(I, 'no_source', D.Items[I].Name, '');
      end;
      if (P = aspInputs) and (Trim(D.Items[I].Ref) = '') and (Trim(D.Items[I].Source) = '') then Put(I, 'no_origin', D.Items[I].Name, '');
      if (P = aspAcceptance) and (Trim(D.Items[I].How) = '') then Put(I, 'no_measure', D.Items[I].Name, D.Items[I].Text);
    end;
  end;
  { o que este tipo de tarefa nao pode deixar de dizer }
  P := aspSpec; All := AIFold(All);
  for T in ARules.Topics do
  begin
    Ok := False;
    for W in T.Words do if FindWord(W, All, True) then begin Ok := True; Break; end;
    if not Ok then Put(-1, 'topic', T.Name, '');
  end;
  Result := R;
end;

function AISheetClashes(const A, B: TAISheetParts; const AId, BId: string): TAISheetIssues;
var I, K: Integer; X, Y: TAISheetItem; Q1, Q2: TAIQuantities; P: TAISheetPart; Same: Boolean; V1, V2: string;
begin
  Result := nil;
  for I := 0 to High(A[aspInterfaces].Items) do
  begin
    X := A[aspInterfaces].Items[I];
    if (X.Ref <> BId) or (Trim(X.Name) = '') or (Trim(X.Value) = '') then Continue;
    for P in [aspInterfaces, aspSpec] do
      for K := 0 to High(B[P].Items) do
      begin
        Y := B[P].Items[K];
        if (P = aspInterfaces) and (Y.Ref <> AId) then Continue;
        if (Trim(Y.Value) = '') or (AIFold(Trim(X.Name)) <> AIFold(Trim(Y.Name))) then Continue;
        V1 := Trim(X.Value + ' ' + X.UnitName); V2 := Trim(Y.Value + ' ' + Y.UnitName);
        Same := AIFold(StringReplace(V1, ' ', '', [rfReplaceAll])) = AIFold(StringReplace(V2, ' ', '', [rfReplaceAll]));
        if not Same then
        begin
          Q1 := AIFindQuantities(V1); Q2 := AIFindQuantities(V2);
          Same := (Length(Q1) = 1) and (Length(Q2) = 1) and (Q1[0].Kind = Q2[0].Kind) and AIQuantitiesMeet(Q1[0], Q2[0]);
        end;
        if Same then Continue;
        SetLength(Result, Length(Result) + 1);
        with Result[High(Result)] do
        begin Part := aspInterfaces; Item := I; Code := 'clash'; Quote := X.Name; Sentence := V1 + ' / ' + BId + ': ' + V2; end;
        Break;
      end;
  end;
end;

function AISheetCopied(const A, B: TAISheetParts; const AName, BName: string; out APart: TAISheetPart): Boolean;

  function Plain(const S, AMine: string; ANumbers: Boolean): string;
  var C: Char; T: string;
  begin
    T := StringReplace(AIFold(S), AIFold(AMine), ' ', [rfReplaceAll]); Result := '';
    for C in T do if IsWord(C) and (ANumbers or not (C in ['0'..'9'])) then Result := Result + C;
  end;

var S: string; P: TAISheetPart; N: Boolean;
begin
  { contexto, requisitos e referencias podem ser iguais em duas tarefas do mesmo produto.
    Medidas e criterios de pecas da mesma familia mudam so no numero: ai o numero conta }
  for P in [aspPurpose, aspSpec, aspProcedure, aspRisks, aspAcceptance] do
  begin
    if A[P].NotApplicable or B[P].NotApplicable then Continue;
    N := P in [aspSpec, aspAcceptance];
    S := Plain(AISheetPartText(A[P]), AName, N);
    if (Length(S) >= 60) and (S = Plain(AISheetPartText(B[P]), BName, N)) then begin APart := P; Exit(True); end;
  end;
  APart := aspContext; Result := False;
end;

{ ---------------- JSON ---------------- }

function AISheetPartsToJSON(const AParts: TAISheetParts): TJSONObject;
var P: TAISheetPart; O, T: TJSONObject; A: TJSONArray; I, K: Integer;
begin
  Result := TJSONObject.Create;
  for P := Low(P) to High(P) do
  begin
    if not AParts[P].NotApplicable and (AParts[P].Items = nil) and (AParts[P].Text = '') then Continue;
    O := TJSONObject.Create; Result.Add(AI_SHEET_PARTS[P], O);
    if AParts[P].NotApplicable then O.Add('not_applicable', True);
    if AParts[P].Text <> '' then O.Add('text', AParts[P].Text);
    if AParts[P].Items = nil then Continue;
    A := TJSONArray.Create; O.Add('items', A);
    for I := 0 to High(AParts[P].Items) do
    begin
      T := TJSONObject.Create; A.Add(T);
      for K := 0 to High(FIELDS) do if Field(AParts[P].Items[I], K) <> '' then T.Add(FIELDS[K], Field(AParts[P].Items[I], K));
    end;
  end;
end;

function AISheetPartsFromJSON(O: TJSONObject): TAISheetParts;
var I, J, K, F: Integer; P: TAISheetPart; D, T: TJSONObject; A: TJSONArray; N: string; X: TAISheetItem;
begin
  Result := Default(TAISheetParts);
  if O = nil then Exit;
  for I := 0 to O.Count - 1 do
  begin
    if not AISheetPartFromId(O.Names[I], P) then raise EAIJSONFormat.CreateFmt('ficha: parte desconhecida "%s"', [O.Names[I]]);
    if not (O.Items[I] is TJSONObject) then raise EAIJSONFormat.CreateFmt('ficha: %s deveria ser um objeto', [O.Names[I]]);
    D := TJSONObject(O.Items[I]);
    for J := 0 to D.Count - 1 do
      if (D.Names[J] <> 'text') and (D.Names[J] <> 'items') and (D.Names[J] <> 'not_applicable') then
        raise EAIJSONFormat.CreateFmt('ficha: %s nao tem o campo "%s"', [O.Names[I], D.Names[J]]);
    Result[P].NotApplicable := AIJSONBool(D, 'not_applicable', False);
    Result[P].Text := Trim(AIJSONStr(D, 'text'));
    A := AIJSONArr(D, 'items');
    if A = nil then Continue;
    SetLength(Result[P].Items, A.Count);
    for J := 0 to A.Count - 1 do
    begin
      if not (A.Items[J] is TJSONObject) then raise EAIJSONFormat.CreateFmt('ficha: item %d de %s deveria ser um objeto', [J + 1, O.Names[I]]);
      T := TJSONObject(A.Items[J]); X := Default(TAISheetItem);
      for K := 0 to T.Count - 1 do
      begin
        N := T.Names[K]; F := High(FIELDS);
        while (F >= 0) and (FIELDS[F] <> N) do Dec(F);
        if F < 0 then raise EAIJSONFormat.CreateFmt('ficha: item de %s nao tem o campo "%s"', [O.Names[I], N]);
        if T.Items[K].JSONType in [jtArray, jtObject, jtBoolean] then raise EAIJSONFormat.CreateFmt('ficha: %s de %s deveria ser texto', [N, O.Names[I]]);
        if T.Items[K].JSONType <> jtNull then SetField(X, F, Trim(T.Items[K].AsString));
      end;
      if ItemText(X) = '' then raise EAIJSONFormat.CreateFmt('ficha: item %d de %s vazio', [J + 1, O.Names[I]]);
      Result[P].Items[J] := X;
    end;
  end;
end;

{ ---------------- TAITaskSheet ---------------- }

function TAITaskSheet.GetAccepted(I: Integer): TAISheetAccepted;
begin
  if (I < 0) or (I > High(FAccepted)) then raise EListError.CreateFmt('indice de ponto aceito invalido: %d', [I]);
  Result := FAccepted[I];
end;

function TAITaskSheet.AcceptedCount: Integer;
begin
  Result := Length(FAccepted);
end;

procedure TAITaskSheet.Clear;
begin
  Parts := Default(TAISheetParts); Questions := nil; FAccepted := nil;
  WrittenBy := ''; WrittenAt := 0; Source := ''; ReadPrint := ''; ReadBy := ''; ReleasedPrint := ''; ReleasedBy := ''; ReleasedAt := 0;
end;

procedure TAITaskSheet.Assign(ASource: TAITaskSheet);
var O: TJSONObject;
begin
  if ASource = Self then Exit;
  if ASource = nil then begin Clear; Exit; end;
  O := ASource.ToJSON;
  try LoadJSON(O); finally O.Free; end;
end;

function TAITaskSheet.Empty: Boolean;
var P: TAISheetPart;
begin
  for P := Low(P) to High(P) do
    if Parts[P].NotApplicable or (Parts[P].Items <> nil) or (Parts[P].Text <> '') then Exit(False);
  Result := True;
end;

function TAITaskSheet.Print(const AValues: string): string;
var O: TJSONObject;
begin
  O := AISheetPartsToJSON(Parts);
  try Result := AISha256Text(O.AsJSON + #10 + AValues); finally O.Free; end;
end;

procedure TAITaskSheet.Accept(const AIssue: TAISheetIssue; const AReason, ABy: string; AWhen: TDateTime);
begin
  if IsAccepted(AIssue) or (Trim(AReason) = '') then Exit;
  SetLength(FAccepted, Length(FAccepted) + 1);
  with FAccepted[High(FAccepted)] do
  begin Part := AIssue.Part; Code := AIssue.Code; Quote := AIssue.Quote; Reason := Trim(AReason); By := ABy; At := AWhen; end;
end;

function TAITaskSheet.IsAccepted(const AIssue: TAISheetIssue): Boolean;
var X: TAISheetAccepted;
begin
  for X in FAccepted do if (X.Part = AIssue.Part) and (X.Code = AIssue.Code) and (X.Quote = AIssue.Quote) then Exit(True);
  Result := False;
end;

function TAITaskSheet.ToJSON: TJSONObject;
var A: TJSONArray; X: TAISheetAccepted; Q: TAISheetQuestion; O: TJSONObject;

  procedure Put(const K, V: string);
  begin if V <> '' then Result.Add(K, V); end;

begin
  Result := TJSONObject.Create;
  Result.Add('parts', AISheetPartsToJSON(Parts));
  Put('written_by', WrittenBy); if WrittenAt > 0 then Result.Add('written_at', AIDateToISO(WrittenAt));
  Put('source', Source); Put('read_sha256', ReadPrint); Put('read_by', ReadBy);
  Put('released_sha256', ReleasedPrint); Put('released_by', ReleasedBy);
  if ReleasedAt > 0 then Result.Add('released_at', AIDateToISO(ReleasedAt));
  if Questions <> nil then
  begin
    A := TJSONArray.Create; Result.Add('questions', A);
    for Q in Questions do
    begin
      O := TJSONObject.Create(['part', AI_SHEET_PARTS[Q.Part], 'question', Q.Question]); A.Add(O);
      if Q.Suggestion <> '' then O.Add('suggestion', Q.Suggestion);
      if Q.Answer <> '' then O.Add('answer', Q.Answer);
    end;
  end;
  if FAccepted = nil then Exit;
  A := TJSONArray.Create; Result.Add('accepted', A);
  for X in FAccepted do
    A.Add(TJSONObject.Create(['part', AI_SHEET_PARTS[X.Part], 'code', X.Code, 'quote', X.Quote, 'reason', X.Reason, 'by', X.By, 'at', AIDateToISO(X.At)]));
end;

procedure TAITaskSheet.LoadJSON(O: TJSONObject);
var P: TAISheetParts; Q: TAISheetQuestions; L: array of TAISheetAccepted; A: TJSONArray; I: Integer; T: TJSONObject;

  function Part(X: TJSONObject): TAISheetPart;
  begin
    if not AISheetPartFromId(AIJSONStr(X, 'part'), Result) then raise EAIJSONFormat.CreateFmt('ficha: parte desconhecida "%s"', [AIJSONStr(X, 'part')]);
  end;
  function Obj(X: TJSONArray; K: Integer): TJSONObject;
  begin
    if not (X.Items[K] is TJSONObject) then raise EAIJSONFormat.Create('ficha: lista com item que nao e objeto');
    Result := TJSONObject(X.Items[K]);
  end;

begin
  if O = nil then begin Clear; Exit; end;
  { tudo lido antes de mudar qualquer coisa }
  P := AISheetPartsFromJSON(AIJSONObj(O, 'parts')); Q := nil; L := nil;
  A := AIJSONArr(O, 'questions');
  if A <> nil then
  begin
    SetLength(Q, A.Count);
    for I := 0 to A.Count - 1 do
    begin
      T := Obj(A, I); Q[I].Part := Part(T); Q[I].Question := AIJSONStr(T, 'question'); Q[I].Suggestion := AIJSONStr(T, 'suggestion'); Q[I].Answer := AIJSONStr(T, 'answer');
      if Trim(Q[I].Question) = '' then raise EAIJSONFormat.Create('ficha: pergunta vazia');
    end;
  end;
  A := AIJSONArr(O, 'accepted');
  if A <> nil then
  begin
    SetLength(L, A.Count);
    for I := 0 to A.Count - 1 do
    begin
      T := Obj(A, I); L[I].Part := Part(T); L[I].Code := AIJSONStr(T, 'code'); L[I].Quote := AIJSONStr(T, 'quote');
      L[I].Reason := AIJSONStr(T, 'reason'); L[I].By := AIJSONStr(T, 'by'); L[I].At := AIJSONDate(T, 'at');
      if (L[I].Code = '') or (Trim(L[I].Reason) = '') then raise EAIJSONFormat.Create('ficha: ponto aceito sem motivo');
    end;
  end;
  WrittenBy := AIJSONStr(O, 'written_by'); WrittenAt := AIJSONDate(O, 'written_at'); Source := AIJSONStr(O, 'source');
  ReadPrint := AIJSONStr(O, 'read_sha256'); ReadBy := AIJSONStr(O, 'read_by');
  ReleasedPrint := AIJSONStr(O, 'released_sha256'); ReleasedBy := AIJSONStr(O, 'released_by'); ReleasedAt := AIJSONDate(O, 'released_at');
  Parts := P; Questions := Q; FAccepted := nil; SetLength(FAccepted, Length(L));
  for I := 0 to High(L) do FAccepted[I] := L[I];
end;

end.

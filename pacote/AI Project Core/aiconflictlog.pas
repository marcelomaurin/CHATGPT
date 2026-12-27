unit aiconflictlog;

{ AI Project Core - registro do que nao combina num projeto.

  Dois tipos, que nunca se misturam:
  - conta certa (acfProgram): feita por programa, com a conta escrita. Trava;
  - suspeita: vinda da leitura da IA, ou de conta em que falta certeza. E uma
    pergunta: so trava depois que a pessoa confirma.

  Cada item guarda os dois lados com o texto daquele momento. Descartar pede o
  motivo, e o item descartado nao volta enquanto os textos forem os mesmos.
  Quando um lado muda, o item sai sozinho (acsGone) e a conferencia roda outra
  vez. Nada e apagado.

  So FCL, sem tela e sem rede. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson, aijsonutils;

type
  TAIConflictState = (acsOpen, acsResolved, acsDismissed, acsGone);
  TAIConflictSource = (acfProgram, acfAI);

  TAIConflictSide = record
    Ref, Text: string;             // RQ-04 e o que ele dizia
  end;
  TAIConflictSides = array of TAIConflictSide;

  TAIConflict = record
    Id, Rule: string;
    Source: TAIConflictSource;
    Certain: Boolean;              // contradicao; False = pergunta
    Confirmed: Boolean;            // era pergunta e a pessoa disse que e problema
    Reason: string;                // a conta, ou o que chamou a atencao
    Sides: TAIConflictSides;
    State: TAIConflictState;
    Resolution, By: string;
    CreatedAt, ClosedAt: TDateTime;
  end;

  TAIConflictLog = class
  private
    FItems: array of TAIConflict;
    FChecked: string;
    function GetCount: Integer;
    function GetItem(I: Integer): TAIConflict;
  public
    procedure Clear;
    { usa Rule, Source, Certain, Reason e Sides; o resto e daqui. '' com o motivo }
    function Add(const A: TAIConflict; AWhen: TDateTime; out Err: string): string;
    { mesmo assunto com os mesmos textos, em qualquer estado; -1 = nunca visto }
    function Seen(const ASides: TAIConflictSides): Integer;
    function Confirm(const AId: string): Boolean;
    { descartar exige o motivo; acsGone e do programa }
    function Close(const AId: string; AState: TAIConflictState; const AResolution, ABy: string; AWhen: TDateTime; out Err: string): Boolean;
    { volta a valer: a conta voltou a dar o mesmo resultado }
    function Reopen(const AId: string; const AReason: string): Boolean;
    function IndexOf(const AId: string): Integer;
    { aberto e certo }
    function Blocks(I: Integer): Boolean;
    { o que trava primeiro, depois as perguntas; -1 = nada aberto }
    function FirstOpen: Integer;
    function OpenCount: Integer;
    function BlockingCount: Integer;
    function ToJSON: TJSONObject;
    { nil limpa. Conteudo invalido levanta EAIJSONFormat e nao muda o registro }
    procedure LoadJSON(O: TJSONObject);
    property Count: Integer read GetCount;
    property Items[I: Integer]: TAIConflict read GetItem; default;
    { marca do conjunto que a IA ja leu: nao paga duas vezes pela mesma leitura }
    property Checked: string read FChecked write FChecked;
  end;

function AIConflictSide(const ARef, AText: string): TAIConflictSide;

implementation

const
  STATES: array[TAIConflictState] of string = ('open', 'resolved', 'dismissed', 'gone');
  SOURCES: array[TAIConflictSource] of string = ('program', 'ai');

function AIConflictSide(const ARef, AText: string): TAIConflictSide;
begin
  Result.Ref := ARef; Result.Text := AText;
end;

function SameSides(const A, B: TAIConflictSides): Boolean;
var I, K: Integer; Found: Boolean;
begin
  Result := Length(A) = Length(B);
  if Result then
    for I := 0 to High(A) do
    begin
      Found := False;
      for K := 0 to High(B) do Found := Found or (SameText(A[I].Ref, B[K].Ref) and (Trim(A[I].Text) = Trim(B[K].Text)));
      if not Found then Exit(False);
    end;
end;

function TAIConflictLog.GetCount: Integer;
begin
  Result := Length(FItems);
end;

function TAIConflictLog.GetItem(I: Integer): TAIConflict;
begin
  if (I < 0) or (I > High(FItems)) then raise EListError.CreateFmt('indice de contradicao invalido: %d', [I]);
  Result := FItems[I];
end;

procedure TAIConflictLog.Clear;
begin
  FItems := nil; FChecked := '';
end;

function TAIConflictLog.Add(const A: TAIConflict; AWhen: TDateTime; out Err: string): string;
var C: TAIConflict; I, N, M: Integer;
begin
  Result := ''; Err := '';
  if Length(A.Sides) = 0 then begin Err := 'diga quais itens não combinam'; Exit; end;
  if Trim(A.Reason) = '' then begin Err := 'falta o motivo'; Exit; end;
  M := 0;
  for I := 0 to High(FItems) do if TryStrToInt(Copy(FItems[I].Id, 4, MaxInt), N) and (N > M) then M := N;
  C := A; C.Sides := Copy(A.Sides); C.Reason := Trim(A.Reason);
  { a IA sozinha nunca trava }
  if C.Source = acfAI then C.Certain := False;
  C.Id := Format('CF-%.2d', [M + 1]); C.Confirmed := False; C.State := acsOpen; C.Resolution := ''; C.By := ''; C.CreatedAt := AWhen; C.ClosedAt := 0;
  SetLength(FItems, Length(FItems) + 1); FItems[High(FItems)] := C;
  Result := C.Id;
end;

function TAIConflictLog.Seen(const ASides: TAIConflictSides): Integer;
begin
  for Result := High(FItems) downto 0 do if SameSides(FItems[Result].Sides, ASides) then Exit;
  Result := -1;
end;

function TAIConflictLog.IndexOf(const AId: string): Integer;
begin
  for Result := 0 to High(FItems) do if SameText(FItems[Result].Id, AId) then Exit;
  Result := -1;
end;

function TAIConflictLog.Confirm(const AId: string): Boolean;
var I: Integer;
begin
  I := IndexOf(AId);
  Result := (I >= 0) and (FItems[I].State = acsOpen) and not FItems[I].Certain;
  if Result then FItems[I].Confirmed := True;
end;

function TAIConflictLog.Close(const AId: string; AState: TAIConflictState; const AResolution, ABy: string; AWhen: TDateTime; out Err: string): Boolean;
var I: Integer;
begin
  Result := False; Err := '';
  I := IndexOf(AId);
  if I < 0 then begin Err := 'contradição inexistente: ' + AId; Exit; end;
  if FItems[I].State <> acsOpen then begin Err := AId + ' já foi resolvida'; Exit; end;
  if AState = acsOpen then begin Err := 'escolha como resolver'; Exit; end;
  if (AState in [acsResolved, acsDismissed]) and (Trim(AResolution) = '') then begin Err := 'escreva o motivo'; Exit; end;
  FItems[I].State := AState; FItems[I].Resolution := Trim(AResolution); FItems[I].By := Trim(ABy); FItems[I].ClosedAt := AWhen;
  Result := True;
end;

function TAIConflictLog.Reopen(const AId: string; const AReason: string): Boolean;
var I: Integer;
begin
  I := IndexOf(AId);
  Result := (I >= 0) and (FItems[I].State in [acsGone, acsResolved]);
  if not Result then Exit;
  FItems[I].State := acsOpen; FItems[I].ClosedAt := 0; FItems[I].Resolution := ''; FItems[I].By := '';
  if Trim(AReason) <> '' then FItems[I].Reason := Trim(AReason);
end;

function TAIConflictLog.Blocks(I: Integer): Boolean;
begin
  with GetItem(I) do Result := (State = acsOpen) and (Certain or Confirmed);
end;

function TAIConflictLog.FirstOpen: Integer;
begin
  for Result := 0 to High(FItems) do if Blocks(Result) then Exit;
  for Result := 0 to High(FItems) do if FItems[Result].State = acsOpen then Exit;
  Result := -1;
end;

function TAIConflictLog.OpenCount: Integer;
var I: Integer;
begin
  Result := 0;
  for I := 0 to High(FItems) do if FItems[I].State = acsOpen then Inc(Result);
end;

function TAIConflictLog.BlockingCount: Integer;
var I: Integer;
begin
  Result := 0;
  for I := 0 to High(FItems) do if Blocks(I) then Inc(Result);
end;

function TAIConflictLog.ToJSON: TJSONObject;
var I, K: Integer; O, S: TJSONObject; A, L: TJSONArray;
begin
  Result := TJSONObject.Create;
  Result.Add('checked', FChecked);
  A := TJSONArray.Create; Result.Add('items', A);
  for I := 0 to High(FItems) do
    with FItems[I] do
    begin
      O := TJSONObject.Create; A.Add(O);
      O.Add('id', Id); O.Add('rule', Rule); O.Add('source', SOURCES[Source]); O.Add('certain', Certain); O.Add('confirmed', Confirmed);
      O.Add('state', STATES[State]); O.Add('reason', Reason);
      L := TJSONArray.Create; O.Add('sides', L);
      for K := 0 to High(Sides) do
      begin S := TJSONObject.Create; L.Add(S); S.Add('ref', Sides[K].Ref); S.Add('text', Sides[K].Text); end;
      O.Add('resolution', Resolution); O.Add('by', By);
      O.Add('created_at', AIDateToISO(CreatedAt)); O.Add('closed_at', AIDateToISO(ClosedAt));
    end;
end;

procedure TAIConflictLog.LoadJSON(O: TJSONObject);
var L: array of TAIConflict; A, B: TJSONArray; I, J, K, N: Integer; X, Y: TJSONObject; S: string;

  function Pick(const AKey: string; const Names: array of string): Integer;
  var V: string;
  begin
    V := AIJSONStr(X, AKey);
    for Result := 0 to High(Names) do if V = Names[Result] then Exit;
    { adivinhar poderia destravar o que estava travado }
    raise EAIJSONFormat.CreateFmt('%s: %s desconhecido "%s"', [L[I].Id, AKey, V]);
  end;

begin
  L := nil; N := 0; S := ''; A := nil;
  if O <> nil then begin S := AIJSONStr(O, 'checked'); A := AIJSONArr(O, 'items'); end;
  if A <> nil then N := A.Count;
  SetLength(L, N);
  for I := 0 to N - 1 do
  begin
    if not (A.Items[I] is TJSONObject) then raise EAIJSONFormat.CreateFmt('contradicao %d invalida', [I + 1]);
    X := TJSONObject(A.Items[I]);
    L[I] := Default(TAIConflict);
    L[I].Id := AIJSONStr(X, 'id');
    if L[I].Id = '' then raise EAIJSONFormat.CreateFmt('contradicao %d sem id', [I + 1]);
    for J := 0 to I - 1 do if SameText(L[J].Id, L[I].Id) then raise EAIJSONFormat.Create('contradicao repetida: ' + L[I].Id);
    L[I].Rule := AIJSONStr(X, 'rule'); L[I].Reason := AIJSONStr(X, 'reason');
    L[I].Source := TAIConflictSource(Pick('source', SOURCES)); L[I].State := TAIConflictState(Pick('state', STATES));
    L[I].Certain := AIJSONBool(X, 'certain', False); L[I].Confirmed := AIJSONBool(X, 'confirmed', False);
    B := AIJSONArr(X, 'sides');
    if (B = nil) or (B.Count = 0) then raise EAIJSONFormat.Create(L[I].Id + ': sem os itens');
    SetLength(L[I].Sides, B.Count);
    for K := 0 to B.Count - 1 do
    begin
      if not (B.Items[K] is TJSONObject) then raise EAIJSONFormat.Create(L[I].Id + ': item invalido');
      Y := TJSONObject(B.Items[K]);
      L[I].Sides[K] := AIConflictSide(AIJSONStr(Y, 'ref'), AIJSONStr(Y, 'text'));
    end;
    L[I].Resolution := AIJSONStr(X, 'resolution'); L[I].By := AIJSONStr(X, 'by');
    L[I].CreatedAt := AIJSONDate(X, 'created_at'); L[I].ClosedAt := AIJSONDate(X, 'closed_at');
  end;
  SetLength(FItems, N);
  for I := 0 to N - 1 do FItems[I] := L[I];
  FChecked := S;
end;

end.

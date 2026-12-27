unit aireferencelog;

{ AI Project Core - registro de imagens e referencias mostradas numa conversa.

  Cada referencia e uma imagem (arquivo copiado para o projeto), um endereco ou
  uma ideia descrita em palavras. Guarda de onde veio, de quem e, o SHA-256 do
  arquivo, o que a pessoa disse e o que ela decidiu: confirmada, recusada ou
  parecida com mudanca. Nada e apagado; recusada fica com o motivo.

  Confirmar uma referencia nao confirma requisito: a ligacao e feita pelos IDs
  em Items e Requirements. As opcoes mostradas juntas tem o mesmo Choice.

  So FCL, sem tela. Copiar, abrir e mostrar o arquivo e de quem usa. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson, aijsonutils;

type
  TAIReferenceKind = (arkImage, arkLink, arkIdea);
  TAIReferenceState = (arsShown, arsConfirmed, arsRejected, arsChanged);
  TAIReferenceSource = (arfPerson, arfExample, arfAI, arfWeb);
  TAIReferenceIds = array of string;

  TAIReference = record
    Id: string;
    Kind: TAIReferenceKind;
    Source: TAIReferenceSource;
    State: TAIReferenceState;
    Title: string;
    Detail: string;            // a diferenca que importa, dita por quem mostrou
    Location: string;          // arquivo (relativo ao projeto, com /) ou endereco
    Hash: string;              // SHA-256 do arquivo quando entrou
    Rights: string;            // autoria ou licenca, quando conhecida
    Illustrative: Boolean;     // vale pela ideia, nao pelas medidas
    Note: string;              // o que a pessoa disse dela
    Choice: string;            // opcoes mostradas juntas
    Turn: Integer;             // fala da conversa; -1 = nenhuma
    Items, Requirements: TAIReferenceIds;
    CreatedAt, DecidedAt: TDateTime;
  end;

  TAIReferenceLog = class
  private
    FItems: array of TAIReference;
    function GetCount: Integer;
    function GetItem(I: Integer): TAIReference;
  public
    procedure Clear;
    { usa Kind, Source, Title, Detail, Location, Hash, Rights, Note, Choice,
      Turn, Items e Requirements de A; devolve o ID novo, ou '' com o motivo }
    function Add(const A: TAIReference; AWhen: TDateTime; out Err: string): string;
    { confirmar, recusar ou pedir mudanca. ANote vazio conserva o que havia;
      mudar e recusar exigem o que a pessoa disse }
    function Decide(const AId: string; AState: TAIReferenceState; const ANote: string; AWhen: TDateTime; out Err: string): Boolean;
    { volta a esperar a decisao; o que foi dito continua }
    function Reopen(const AId: string): Boolean;
    { o arquivo mudou de lugar, ou a pessoa aceitou o arquivo novo }
    function SetFile(const AId, ALocation, AHash: string): Boolean;
    { a ideia proposta pela IA ganhou desenho: passa a ser imagem, com o mesmo id }
    function Illustrate(const AId, ALocation, AHash: string): Boolean;
    function LinkRequirement(const AId, ARequirement: string): Boolean;
    { grupo livre para mais opcoes: E-01, E-02... }
    function NewChoice: string;
    function IndexOf(const AId: string): Integer;
    function CountOf(AState: TAIReferenceState): Integer;
    { confirmada ou parecida com mudanca: entra no entendimento e na documentacao }
    function InUse(I: Integer): Boolean;
    { a primeira que espera a pessoa; -1 = nenhuma }
    function FirstWaiting: Integer;
    function ToJSON: TJSONArray;
    { nil limpa. Conteudo invalido levanta EAIJSONFormat e nao muda o registro }
    procedure LoadJSON(A: TJSONArray);
    property Count: Integer read GetCount;
    property Items[I: Integer]: TAIReference read GetItem; default;
  end;

function AIReferenceStateName(S: TAIReferenceState): string;
{ referencia nova, com os valores de sempre: ilustrativa e sem fala }
function AIReference(AKind: TAIReferenceKind; ASource: TAIReferenceSource; const ATitle: string): TAIReference;
{ so http e https, sem espaco }
function AIIsWebAddress(const S: string): Boolean;

implementation

const
  KINDS: array[TAIReferenceKind] of string = ('image', 'link', 'idea');
  STATES: array[TAIReferenceState] of string = ('shown', 'confirmed', 'rejected', 'changed');
  SOURCES: array[TAIReferenceSource] of string = ('person', 'example', 'ai', 'web');

function AIReferenceStateName(S: TAIReferenceState): string;
begin
  Result := STATES[S];
end;

function AIReference(AKind: TAIReferenceKind; ASource: TAIReferenceSource; const ATitle: string): TAIReference;
begin
  Result := Default(TAIReference);
  Result.Kind := AKind; Result.Source := ASource; Result.Title := ATitle;
  Result.Illustrative := True; Result.Turn := -1;
end;

function AIIsWebAddress(const S: string): Boolean;
var P: Integer; C: Char;
begin
  P := 0;
  if Pos('https://', LowerCase(S)) = 1 then P := 9 else if Pos('http://', LowerCase(S)) = 1 then P := 8;
  Result := (P > 0) and (Length(S) > P) and not (S[P] in ['/', '.', '?', '#']);
  if Result then for C in S do if C <= ' ' then Exit(False);
end;

function TAIReferenceLog.GetCount: Integer;
begin
  Result := Length(FItems);
end;

function TAIReferenceLog.GetItem(I: Integer): TAIReference;
begin
  if (I < 0) or (I > High(FItems)) then raise EListError.CreateFmt('indice de referencia invalido: %d', [I]);
  Result := FItems[I];
end;

procedure TAIReferenceLog.Clear;
begin
  FItems := nil;
end;

function Highest(const AId, APrefix: string): Integer;
begin
  if not SameText(Copy(AId, 1, Length(APrefix)), APrefix) or not TryStrToInt(Copy(AId, Length(APrefix) + 1, MaxInt), Result) then Result := 0;
end;

function TAIReferenceLog.NewChoice: string;
var I, N, M: Integer;
begin
  M := 0;
  for I := 0 to High(FItems) do begin N := Highest(FItems[I].Choice, 'E-'); if N > M then M := N; end;
  Result := Format('E-%.2d', [M + 1]);
end;

function TAIReferenceLog.Add(const A: TAIReference; AWhen: TDateTime; out Err: string): string;
var R: TAIReference; I, N, M: Integer;
begin
  Result := ''; Err := '';
  R := A;
  R.Title := Trim(R.Title); R.Location := Trim(R.Location); R.Note := Trim(R.Note); R.Detail := Trim(R.Detail);
  if R.Title = '' then begin Err := 'dê um nome à referência'; Exit; end;
  if (R.Kind = arkImage) and (R.Location = '') then begin Err := 'falta o arquivo da imagem'; Exit; end;
  if (R.Kind = arkLink) and not AIIsWebAddress(R.Location) then begin Err := 'endereço inválido'; Exit; end;
  M := 0;
  for I := 0 to High(FItems) do begin N := Highest(FItems[I].Id, 'RF-'); if N > M then M := N; end;
  R.Id := Format('RF-%.2d', [M + 1]);
  R.State := arsShown; R.CreatedAt := AWhen; R.DecidedAt := 0;
  R.Items := Copy(A.Items); R.Requirements := Copy(A.Requirements);
  SetLength(FItems, Length(FItems) + 1);
  FItems[High(FItems)] := R;
  Result := R.Id;
end;

function TAIReferenceLog.Decide(const AId: string; AState: TAIReferenceState; const ANote: string; AWhen: TDateTime; out Err: string): Boolean;
var I: Integer; S: string;
begin
  Result := False; Err := '';
  I := IndexOf(AId);
  if I < 0 then begin Err := 'referência inexistente: ' + AId; Exit; end;
  S := Trim(ANote);
  if S = '' then S := FItems[I].Note;
  if AState = arsShown then begin Err := 'escolha confirmar, recusar ou mudar'; Exit; end;
  if (AState in [arsRejected, arsChanged]) and (S = '') then begin Err := 'escreva o que muda ou por que não serve'; Exit; end;
  FItems[I].State := AState; FItems[I].Note := S; FItems[I].DecidedAt := AWhen;
  Result := True;
end;

function TAIReferenceLog.Reopen(const AId: string): Boolean;
var I: Integer;
begin
  I := IndexOf(AId);
  Result := I >= 0;
  if Result then begin FItems[I].State := arsShown; FItems[I].DecidedAt := 0; end;
end;

function TAIReferenceLog.SetFile(const AId, ALocation, AHash: string): Boolean;
var I: Integer;
begin
  I := IndexOf(AId);
  Result := (I >= 0) and (FItems[I].Kind = arkImage) and (Trim(ALocation) <> '');
  if Result then begin FItems[I].Location := Trim(ALocation); FItems[I].Hash := AHash; end;
end;

function TAIReferenceLog.Illustrate(const AId, ALocation, AHash: string): Boolean;
var I: Integer;
begin
  I := IndexOf(AId);
  Result := (I >= 0) and (FItems[I].Kind = arkIdea) and (FItems[I].Source = arfAI) and (Trim(ALocation) <> '');
  if not Result then Exit;
  FItems[I].Kind := arkImage; FItems[I].Illustrative := True;
  FItems[I].Location := Trim(ALocation); FItems[I].Hash := AHash;
end;

function TAIReferenceLog.LinkRequirement(const AId, ARequirement: string): Boolean;
var I: Integer; S: string;
begin
  I := IndexOf(AId);
  Result := (I >= 0) and (Trim(ARequirement) <> '');
  if not Result then Exit;
  for S in FItems[I].Requirements do if SameText(S, ARequirement) then Exit;
  SetLength(FItems[I].Requirements, Length(FItems[I].Requirements) + 1);
  FItems[I].Requirements[High(FItems[I].Requirements)] := Trim(ARequirement);
end;

function TAIReferenceLog.IndexOf(const AId: string): Integer;
begin
  for Result := 0 to High(FItems) do if SameText(FItems[Result].Id, AId) then Exit;
  Result := -1;
end;

function TAIReferenceLog.CountOf(AState: TAIReferenceState): Integer;
var I: Integer;
begin
  Result := 0;
  for I := 0 to High(FItems) do if FItems[I].State = AState then Inc(Result);
end;

function TAIReferenceLog.InUse(I: Integer): Boolean;
begin
  Result := GetItem(I).State in [arsConfirmed, arsChanged];
end;

function TAIReferenceLog.FirstWaiting: Integer;
begin
  for Result := 0 to High(FItems) do if FItems[Result].State = arsShown then Exit;
  Result := -1;
end;

function TAIReferenceLog.ToJSON: TJSONArray;
var I: Integer; O: TJSONObject;

  procedure Ids(const AKey: string; const L: TAIReferenceIds);
  var S: string; X: TJSONArray;
  begin
    X := TJSONArray.Create; O.Add(AKey, X);
    for S in L do X.Add(S);
  end;

begin
  Result := TJSONArray.Create;
  for I := 0 to High(FItems) do
  begin
    O := TJSONObject.Create; Result.Add(O);
    O.Add('id', FItems[I].Id); O.Add('kind', KINDS[FItems[I].Kind]); O.Add('source', SOURCES[FItems[I].Source]);
    O.Add('state', STATES[FItems[I].State]); O.Add('title', FItems[I].Title); O.Add('detail', FItems[I].Detail);
    O.Add('location', FItems[I].Location); O.Add('sha256', FItems[I].Hash); O.Add('rights', FItems[I].Rights);
    O.Add('illustrative', FItems[I].Illustrative); O.Add('note', FItems[I].Note); O.Add('choice', FItems[I].Choice);
    O.Add('turn', FItems[I].Turn);
    Ids('items', FItems[I].Items); Ids('requirements', FItems[I].Requirements);
    O.Add('created_at', AIDateToISO(FItems[I].CreatedAt)); O.Add('decided_at', AIDateToISO(FItems[I].DecidedAt));
  end;
end;

procedure TAIReferenceLog.LoadJSON(A: TJSONArray);
var L: array of TAIReference; I, J, N: Integer; O: TJSONObject;

  function Pick(const AKey: string; const Names: array of string): Integer;
  var S: string;
  begin
    S := AIJSONStr(O, AKey);
    for Result := 0 to High(Names) do if S = Names[Result] then Exit;
    { valor desconhecido: adivinhar mostraria como confirmada uma recusada }
    raise EAIJSONFormat.CreateFmt('%s: %s desconhecido "%s"', [L[I].Id, AKey, S]);
  end;

  function Ids(const AKey: string): TAIReferenceIds;
  var X: TJSONArray; K: Integer;
  begin
    Result := nil; X := AIJSONArr(O, AKey);
    if X = nil then Exit;
    SetLength(Result, X.Count);
    for K := 0 to X.Count - 1 do
    begin
      if X.Items[K].JSONType <> jtString then raise EAIJSONFormat.CreateFmt('%s: %s deveria ter textos', [L[I].Id, AKey]);
      Result[K] := X.Items[K].AsString;
    end;
  end;

begin
  L := nil; N := 0;
  if A <> nil then N := A.Count;
  SetLength(L, N);
  for I := 0 to N - 1 do
  begin
    if not (A.Items[I] is TJSONObject) then raise EAIJSONFormat.CreateFmt('referencia %d invalida', [I + 1]);
    O := TJSONObject(A.Items[I]);
    L[I] := Default(TAIReference);
    L[I].Id := AIJSONStr(O, 'id');
    if L[I].Id = '' then raise EAIJSONFormat.CreateFmt('referencia %d sem id', [I + 1]);
    for J := 0 to I - 1 do if SameText(L[J].Id, L[I].Id) then raise EAIJSONFormat.Create('referencia repetida: ' + L[I].Id);
    L[I].Kind := TAIReferenceKind(Pick('kind', KINDS));
    L[I].Source := TAIReferenceSource(Pick('source', SOURCES));
    L[I].State := TAIReferenceState(Pick('state', STATES));
    L[I].Title := AIJSONStr(O, 'title'); L[I].Detail := AIJSONStr(O, 'detail');
    L[I].Location := AIJSONStr(O, 'location'); L[I].Hash := AIJSONStr(O, 'sha256'); L[I].Rights := AIJSONStr(O, 'rights');
    { o endereco e aberto no navegador: arquivo adulterado nao pode trazer outro esquema }
    if (L[I].Kind = arkLink) and not AIIsWebAddress(L[I].Location) then raise EAIJSONFormat.Create(L[I].Id + ': endereco invalido');
    L[I].Illustrative := AIJSONBool(O, 'illustrative', True);
    L[I].Note := AIJSONStr(O, 'note'); L[I].Choice := AIJSONStr(O, 'choice'); L[I].Turn := AIJSONInt64(O, 'turn', -1);
    L[I].Items := Ids('items'); L[I].Requirements := Ids('requirements');
    L[I].CreatedAt := AIJSONDate(O, 'created_at'); L[I].DecidedAt := AIJSONDate(O, 'decided_at');
  end;
  SetLength(FItems, N);
  for I := 0 to N - 1 do FItems[I] := L[I];
end;

end.

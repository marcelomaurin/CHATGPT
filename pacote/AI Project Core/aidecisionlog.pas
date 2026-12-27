unit aidecisionlog;

{ AI Project Core - registro de duvidas e decisoes.

  Cada item guarda a pergunta, de onde ela veio, a que se refere (um ID livre,
  por exemplo uma tarefa) e, quando resolvida, a resposta, a evidencia, quem
  aprovou e quando. Resolver nao apaga: o item continua no registro.
  Uma resposta so entra com texto e aprovador; item resolvido nao e respondido
  de novo (registre outra duvida).

  So FCL, sem tela. Quem usa decide o que fazer com itens abertos. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson, aijsonutils;

type
  TAIDecisionState = (adsOpen, adsResolved);

  { uma saida possivel e o que ela muda }
  TAIDecisionOption = record
    Answer, Effect: string;
  end;
  TAIDecisionOptions = array of TAIDecisionOption;

  TAIDecision = record
    Id: string;
    Question: string;
    Origin: string;
    Ref: string;
    State: TAIDecisionState;
    Answer: string;
    Evidence: string;
    ApprovedBy: string;
    CreatedAt: TDateTime;
    ResolvedAt: TDateTime;
    Options: TAIDecisionOptions;   // opcional; so vale enquanto aberta, mas fica no registro
  end;

  TAIDecisionLog = class
  private
    FItems: array of TAIDecision;
    function GetCount: Integer;
    function GetItem(I: Integer): TAIDecision;
    function NewId: string;
  public
    procedure Clear;
    { devolve o ID novo, ou '' com o motivo }
    function Add(const AQuestion, AOrigin, ARef: string; AWhen: TDateTime; out Err: string): string;
    function Resolve(const AId, AAnswer, AEvidence, AApprovedBy: string; AWhen: TDateTime;
      out Err: string): Boolean;
    { saidas oferecidas; so em duvida aberta. As vazias sao ignoradas }
    function SetOptions(const AId: string; const AOptions: TAIDecisionOptions): Boolean;
    function IndexOf(const AId: string): Integer;
    function OpenCount: Integer;
    { IDs abertos separados por virgula }
    function OpenIds: string;
    function ToJSON: TJSONArray;
    { nil limpa. Conteudo invalido levanta EAIJSONFormat e nao muda o registro }
    procedure LoadJSON(A: TJSONArray);
    procedure Assign(ASource: TAIDecisionLog);
    property Count: Integer read GetCount;
    property Items[I: Integer]: TAIDecision read GetItem; default;
  end;

function AIDecisionStateName(S: TAIDecisionState): string;

implementation

const
  STATE_NAMES: array[TAIDecisionState] of string = ('open', 'resolved');

function AIDecisionStateName(S: TAIDecisionState): string;
begin
  Result := STATE_NAMES[S];
end;

function TAIDecisionLog.GetCount: Integer;
begin
  Result := Length(FItems);
end;

function TAIDecisionLog.GetItem(I: Integer): TAIDecision;
begin
  if (I < 0) or (I > High(FItems)) then
    raise EListError.CreateFmt('indice de decisao invalido: %d', [I]);
  Result := FItems[I];
end;

procedure TAIDecisionLog.Clear;
begin
  FItems := nil;
end;

function TAIDecisionLog.NewId: string;
var I, N, Max: Integer;
begin
  Max := 0;
  for I := 0 to High(FItems) do
    if SameText(Copy(FItems[I].Id, 1, 2), 'D-') and TryStrToInt(Copy(FItems[I].Id, 3, MaxInt), N) and
      (N > Max) then Max := N;
  Result := Format('D-%.4d', [Max + 1]);
end;

function TAIDecisionLog.Add(const AQuestion, AOrigin, ARef: string; AWhen: TDateTime;
  out Err: string): string;
var D: TAIDecision;
begin
  Result := '';
  Err := '';
  if Trim(AQuestion) = '' then
  begin
    Err := 'escreva a dúvida';
    Exit;
  end;
  D := Default(TAIDecision);
  D.Id := NewId;
  D.Question := Trim(AQuestion);
  D.Origin := Trim(AOrigin);
  D.Ref := Trim(ARef);
  D.CreatedAt := AWhen;
  SetLength(FItems, Length(FItems) + 1);
  FItems[High(FItems)] := D;
  Result := D.Id;
end;

function TAIDecisionLog.Resolve(const AId, AAnswer, AEvidence, AApprovedBy: string;
  AWhen: TDateTime; out Err: string): Boolean;
var I: Integer;
begin
  Result := False;
  Err := '';
  I := IndexOf(AId);
  if I < 0 then Err := 'dúvida inexistente: ' + AId
  else if FItems[I].State = adsResolved then Err := AId + ' já foi resolvida; registre outra dúvida'
  else if Trim(AAnswer) = '' then Err := 'escreva a resposta'
  else if Trim(AApprovedBy) = '' then Err := 'informe quem aprovou a resposta'
  else
  begin
    FItems[I].State := adsResolved;
    FItems[I].Answer := Trim(AAnswer);
    FItems[I].Evidence := Trim(AEvidence);
    FItems[I].ApprovedBy := Trim(AApprovedBy);
    FItems[I].ResolvedAt := AWhen;
    Result := True;
  end;
end;

function TAIDecisionLog.SetOptions(const AId: string; const AOptions: TAIDecisionOptions): Boolean;
var I, K: Integer; L: TAIDecisionOptions;
begin
  I := IndexOf(AId);
  Result := (I >= 0) and (FItems[I].State = adsOpen);
  if not Result then Exit;
  L := nil;
  for K := 0 to High(AOptions) do
    if Trim(AOptions[K].Answer) <> '' then
    begin
      SetLength(L, Length(L) + 1);
      L[High(L)].Answer := Trim(AOptions[K].Answer); L[High(L)].Effect := Trim(AOptions[K].Effect);
    end;
  FItems[I].Options := L;
end;

function TAIDecisionLog.IndexOf(const AId: string): Integer;
var I: Integer;
begin
  for I := 0 to High(FItems) do
    if SameText(FItems[I].Id, AId) then Exit(I);
  Result := -1;
end;

function TAIDecisionLog.OpenCount: Integer;
var I: Integer;
begin
  Result := 0;
  for I := 0 to High(FItems) do
    if FItems[I].State = adsOpen then Inc(Result);
end;

function TAIDecisionLog.OpenIds: string;
var I: Integer;
begin
  Result := '';
  for I := 0 to High(FItems) do
    if FItems[I].State = adsOpen then
    begin
      if Result <> '' then Result := Result + ', ';
      Result := Result + FItems[I].Id;
    end;
end;

function TAIDecisionLog.ToJSON: TJSONArray;
var I, K: Integer; O, X: TJSONObject; L: TJSONArray;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(FItems) do
  begin
    O := TJSONObject.Create;
    O.Add('id', FItems[I].Id);
    O.Add('question', FItems[I].Question);
    O.Add('origin', FItems[I].Origin);
    O.Add('ref', FItems[I].Ref);
    O.Add('state', AIDecisionStateName(FItems[I].State));
    O.Add('answer', FItems[I].Answer);
    O.Add('evidence', FItems[I].Evidence);
    O.Add('approved_by', FItems[I].ApprovedBy);
    O.Add('created_at', AIDateToISO(FItems[I].CreatedAt));
    O.Add('resolved_at', AIDateToISO(FItems[I].ResolvedAt));
    if Length(FItems[I].Options) > 0 then
    begin
      L := TJSONArray.Create; O.Add('options', L);
      for K := 0 to High(FItems[I].Options) do
      begin
        X := TJSONObject.Create; L.Add(X);
        X.Add('answer', FItems[I].Options[K].Answer); X.Add('effect', FItems[I].Options[K].Effect);
      end;
    end;
    Result.Add(O);
  end;
end;

procedure TAIDecisionLog.LoadJSON(A: TJSONArray);
var
  L: array of TAIDecision;
  I, J: Integer;
  O: TJSONObject;
  P: TJSONArray;
  S: string;
begin
  L := nil;
  if A <> nil then
  begin
    SetLength(L, A.Count);
    for I := 0 to A.Count - 1 do
    begin
      if not (A.Items[I] is TJSONObject) then
        raise EAIJSONFormat.CreateFmt('decisao %d invalida', [I + 1]);
      O := TJSONObject(A.Items[I]);
      L[I] := Default(TAIDecision);
      L[I].Id := AIJSONStr(O, 'id');
      if L[I].Id = '' then raise EAIJSONFormat.CreateFmt('decisao %d sem id', [I + 1]);
      for J := 0 to I - 1 do
        if SameText(L[J].Id, L[I].Id) then
          raise EAIJSONFormat.Create('decisao repetida: ' + L[I].Id);
      L[I].Question := AIJSONStr(O, 'question');
      L[I].Origin := AIJSONStr(O, 'origin');
      L[I].Ref := AIJSONStr(O, 'ref');
      { sem estado conhecido nao da para saber se esta aberta: recusa }
      S := AIJSONStr(O, 'state', 'open');
      if S = STATE_NAMES[adsOpen] then L[I].State := adsOpen
      else if S = STATE_NAMES[adsResolved] then L[I].State := adsResolved
      else raise EAIJSONFormat.CreateFmt('%s: estado de decisao desconhecido "%s"', [L[I].Id, S]);
      L[I].Answer := AIJSONStr(O, 'answer');
      L[I].Evidence := AIJSONStr(O, 'evidence');
      L[I].ApprovedBy := AIJSONStr(O, 'approved_by');
      if (L[I].State = adsResolved) and ((Trim(L[I].Answer) = '') or (Trim(L[I].ApprovedBy) = '')) then
        raise EAIJSONFormat.Create(L[I].Id + ': resolvida sem resposta ou aprovador');
      L[I].CreatedAt := AIJSONDate(O, 'created_at');
      L[I].ResolvedAt := AIJSONDate(O, 'resolved_at');
      P := AIJSONArr(O, 'options');
      if P <> nil then
        for J := 0 to P.Count - 1 do
        begin
          if not (P.Items[J] is TJSONObject) or (AIJSONStr(TJSONObject(P.Items[J]), 'answer') = '') then
            raise EAIJSONFormat.Create(L[I].Id + ': saida invalida');
          SetLength(L[I].Options, J + 1);
          L[I].Options[J].Answer := AIJSONStr(TJSONObject(P.Items[J]), 'answer');
          L[I].Options[J].Effect := AIJSONStr(TJSONObject(P.Items[J]), 'effect');
        end;
    end;
  end;
  SetLength(FItems, Length(L));
  for I := 0 to High(L) do FItems[I] := L[I];
end;

procedure TAIDecisionLog.Assign(ASource: TAIDecisionLog);
var I: Integer;
begin
  if ASource = Self then Exit;
  Clear;
  if ASource = nil then Exit;
  SetLength(FItems, ASource.Count);
  for I := 0 to ASource.Count - 1 do FItems[I] := ASource[I];
end;

end.

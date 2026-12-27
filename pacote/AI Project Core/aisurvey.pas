unit aisurvey;

{ AI Project Core - levantamento: o que e preciso saber antes de comecar.

  Uma lista de itens (assunto, pergunta que falta responder) e os requisitos
  numerados que saem das respostas. Quem guarda o que falta e o programa, e nao
  a memoria da IA: "falta algo?" tem resposta certa.

  Regras garantidas aqui:
  - respondido exige valor e a fala que sustenta (Quote);
  - estimado exige valor e a base; nao se aplica exige o motivo;
  - confirmar so com tudo resolvido; qualquer mudanca depois reabre;
  - ID de requisito nunca e reaproveitado.

  So FCL, sem tela e sem rede. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson, aijsonutils;

type
  TAISurveyState = (assOpen, assAsking, assAnswered, assEstimated, assNotApplicable);
  TAIRequirementState = (arqProposed, arqConfirmed, arqRejected, arqReplaced);

  TAISurveyItem = record
    Id, Group: string;
    Caption: string;               // vazio nos itens que o programa ja conhece
    Needed: Boolean;               // sempre pergunta: "nao se aplica" tambem exige a fala
    State: TAISurveyState;
    Value, Basis, Quote: string;
    Turn: Integer;                 // fala em que foi anotado; -1 = fora da conversa
    At: TDateTime;
  end;

  TAIRequirement = record
    Id, Text, Check, Item: string;
    State: TAIRequirementState;
    ReplacedBy: string;
    At: TDateTime;
  end;

  TAISurvey = class
  private
    FItems: array of TAISurveyItem;
    FReqs: array of TAIRequirement;
    FConfirmedAt: TDateTime;
    FVersion: Integer;
    function GetCount: Integer;
    function GetItem(I: Integer): TAISurveyItem;
    function GetReqCount: Integer;
    function GetReq(I: Integer): TAIRequirement;
    procedure Touch;
  public
    procedure Clear;
    { item novo; repetido e ignorado. Devolve False se ja existia ou e invalido }
    function Define(const AId, AGroup, ACaption: string; ANeeded: Boolean): Boolean;
    function IndexOf(const AId: string): Integer;
    { muda o item inteiro; confere as regras do estado }
    function SetItem(const AId: string; AState: TAISurveyState; const AValue, ABasis, AQuote: string;
      ATurn: Integer; AWhen: TDateTime; out Err: string): Boolean;
    { marca o que esta sendo perguntado; os que estavam assim voltam a aberto }
    procedure Asking(const AIds: array of string);
    function Resolved(I: Integer): Boolean;
    function ResolvedCount: Integer;
    { primeiro item sem resposta, ou -1 }
    function FirstOpen: Integer;
    function Complete: Boolean;
    { quem confirma e a pessoa }
    function Confirm(AWhen: TDateTime; out Err: string): Boolean;
    function Confirmed: Boolean;
    { devolve o ID novo }
    function AddRequirement(const AText, ACheck, AItem: string; AWhen: TDateTime): string;
    function IndexOfReq(const AId: string): Integer;
    function RejectRequirement(const AId: string): Boolean;
    { o valor do item mudou: os requisitos dele sao trocados por novos, com o valor novo no lugar }
    procedure ReplaceRequirements(const AItem, AOldValue, ANewValue: string; AWhen: TDateTime);
    { um requisito so, com o texto novo; o antigo fica como trocado. '' se nada mudou }
    function SwapRequirement(const AId, ANewText: string; AWhen: TDateTime): string;
    { requisito em vigor: proposto ou confirmado }
    function InForce(I: Integer): Boolean;
    function ToJSON: TJSONObject;
    function RequirementsToJSON: TJSONArray;
    { nil limpa. Conteudo invalido levanta EAIJSONFormat e nao muda nada }
    procedure LoadJSON(O: TJSONObject; AReqs: TJSONArray);
    property Count: Integer read GetCount;
    property Items[I: Integer]: TAISurveyItem read GetItem; default;
    property RequirementCount: Integer read GetReqCount;
    property Requirements[I: Integer]: TAIRequirement read GetReq;
    property ConfirmedAt: TDateTime read FConfirmedAt;
    property Version: Integer read FVersion;       // quantas vezes foi confirmado
  end;

function AISurveyStateName(S: TAISurveyState): string;
function AISurveyStateFromName(const S: string; out AState: TAISurveyState): Boolean;
{ o trecho esta no texto? Ignora maiusculas, acentos graficos de aspas e espacos repetidos }
function AIQuoteFound(const AQuote, AText: string): Boolean;

implementation

const
  STATE_NAMES: array[TAISurveyState] of string = ('open', 'asking', 'answered', 'estimated', 'not_applicable');
  REQ_NAMES: array[TAIRequirementState] of string = ('proposed', 'confirmed', 'rejected', 'replaced');

function AISurveyStateName(S: TAISurveyState): string;
begin
  Result := STATE_NAMES[S];
end;

function AISurveyStateFromName(const S: string; out AState: TAISurveyState): Boolean;
var X: TAISurveyState;
begin
  Result := False; AState := assOpen;
  for X := Low(X) to High(X) do if STATE_NAMES[X] = S then begin AState := X; Result := True; end;
end;

function Plain(const S: string): string;
var I: Integer; U: UnicodeString; Gap: Boolean;
begin
  U := UTF8Decode(S); Result := ''; Gap := False;
  for I := 1 to Length(U) do
  begin
    { minusculas sem depender do gerenciador de textos do sistema: latinas e cirilicas }
    case Ord(U[I]) of
      $41..$5A, $C0..$D6, $D8..$DE, $410..$42F: U[I] := WideChar(Ord(U[I]) + 32);
      $400..$40F: U[I] := WideChar(Ord(U[I]) + 80);
    end;
    case U[I] of
      #0..' ', #$00A0, '"', '''', #$2018..#$201F, '*': Gap := True;
      else
        begin
          if Gap and (Result <> '') then Result := Result + ' ';
          Gap := False;
          Result := Result + UTF8Encode(UnicodeString(U[I]));
        end;
    end;
  end;
end;

function AIQuoteFound(const AQuote, AText: string): Boolean;
var Q: string;
begin
  Q := Plain(AQuote);
  Result := (Q <> '') and (Pos(Q, Plain(AText)) > 0);
end;

procedure CheckRules(const X: TAISurveyItem; out Err: string);
begin
  Err := '';
  case X.State of
    assAnswered:
      if X.Value = '' then Err := 'resposta vazia'
      else if X.Quote = '' then Err := 'resposta sem a fala que sustenta';
    assEstimated:
      if X.Value = '' then Err := 'estimativa sem valor'
      else if X.Basis = '' then Err := 'estimativa sem a base';
    assNotApplicable:
      if X.Basis = '' then Err := 'diga por que não se aplica'
      else if X.Needed and (X.Quote = '') then Err := 'este item só sai com a fala da pessoa';
  end;
  if Err <> '' then Err := X.Id + ': ' + Err;
end;

function TAISurvey.GetCount: Integer;
begin
  Result := Length(FItems);
end;

function TAISurvey.GetItem(I: Integer): TAISurveyItem;
begin
  if (I < 0) or (I > High(FItems)) then raise EListError.CreateFmt('indice de item invalido: %d', [I]);
  Result := FItems[I];
end;

function TAISurvey.GetReqCount: Integer;
begin
  Result := Length(FReqs);
end;

function TAISurvey.GetReq(I: Integer): TAIRequirement;
begin
  if (I < 0) or (I > High(FReqs)) then raise EListError.CreateFmt('indice de requisito invalido: %d', [I]);
  Result := FReqs[I];
end;

{ mudou depois de confirmado: precisa confirmar de novo }
procedure TAISurvey.Touch;
begin
  FConfirmedAt := 0;
end;

procedure TAISurvey.Clear;
begin
  FItems := nil; FReqs := nil; FConfirmedAt := 0; FVersion := 0;
end;

function TAISurvey.Define(const AId, AGroup, ACaption: string; ANeeded: Boolean): Boolean;
var X: TAISurveyItem;
begin
  Result := (Trim(AId) <> '') and (IndexOf(AId) < 0);
  if not Result then Exit;
  X := Default(TAISurveyItem);
  X.Id := Trim(AId); X.Group := AGroup; X.Caption := Trim(ACaption); X.Needed := ANeeded; X.Turn := -1;
  SetLength(FItems, Length(FItems) + 1); FItems[High(FItems)] := X;
  Touch;
end;

function TAISurvey.IndexOf(const AId: string): Integer;
begin
  for Result := 0 to High(FItems) do if SameText(FItems[Result].Id, AId) then Exit;
  Result := -1;
end;

function TAISurvey.SetItem(const AId: string; AState: TAISurveyState; const AValue, ABasis, AQuote: string;
  ATurn: Integer; AWhen: TDateTime; out Err: string): Boolean;
var I: Integer; X: TAISurveyItem;
begin
  Result := False;
  I := IndexOf(AId);
  if I < 0 then begin Err := 'item inexistente: ' + AId; Exit; end;
  X := FItems[I];
  X.State := AState; X.Value := Trim(AValue); X.Basis := Trim(ABasis); X.Quote := Trim(AQuote); X.Turn := ATurn; X.At := AWhen;
  CheckRules(X, Err);
  if Err <> '' then Exit;
  FItems[I] := X;
  Touch;
  Result := True;
end;

procedure TAISurvey.Asking(const AIds: array of string);
var I: Integer; S: string;
begin
  for I := 0 to High(FItems) do
  begin
    if FItems[I].State = assAsking then FItems[I].State := assOpen;
    if FItems[I].State = assOpen then
      for S in AIds do if SameText(S, FItems[I].Id) then FItems[I].State := assAsking;
  end;
end;

function TAISurvey.Resolved(I: Integer): Boolean;
begin
  Result := GetItem(I).State in [assAnswered, assEstimated, assNotApplicable];
end;

function TAISurvey.ResolvedCount: Integer;
var I: Integer;
begin
  Result := 0;
  for I := 0 to High(FItems) do if Resolved(I) then Inc(Result);
end;

function TAISurvey.FirstOpen: Integer;
begin
  for Result := 0 to High(FItems) do if not Resolved(Result) then Exit;
  Result := -1;
end;

function TAISurvey.Complete: Boolean;
begin
  Result := (Length(FItems) > 0) and (FirstOpen < 0);
end;

function TAISurvey.Confirm(AWhen: TDateTime; out Err: string): Boolean;
var I: Integer;
begin
  Err := '';
  Result := Complete and (AWhen > 0);
  if not Result then begin Err := 'ainda há item sem resposta'; Exit; end;
  for I := 0 to High(FReqs) do if FReqs[I].State = arqProposed then FReqs[I].State := arqConfirmed;
  FConfirmedAt := AWhen; Inc(FVersion);
end;

function TAISurvey.Confirmed: Boolean;
begin
  Result := (FConfirmedAt > 0) and Complete;
end;

function TAISurvey.AddRequirement(const AText, ACheck, AItem: string; AWhen: TDateTime): string;
var R: TAIRequirement; I, N, Max: Integer;
begin
  Result := '';
  if Trim(AText) = '' then Exit;
  Max := 0;
  for I := 0 to High(FReqs) do
  begin
    if InForce(I) and (Plain(FReqs[I].Text) = Plain(AText)) then Exit(FReqs[I].Id);      { repetido }
    if TryStrToInt(Copy(FReqs[I].Id, 4, MaxInt), N) and (N > Max) then Max := N;
  end;
  R := Default(TAIRequirement);
  R.Id := Format('RQ-%.2d', [Max + 1]); R.Text := Trim(AText); R.Check := Trim(ACheck); R.Item := AItem; R.At := AWhen;
  SetLength(FReqs, Length(FReqs) + 1); FReqs[High(FReqs)] := R;
  Touch;
  Result := R.Id;
end;

function TAISurvey.IndexOfReq(const AId: string): Integer;
begin
  for Result := 0 to High(FReqs) do if SameText(FReqs[Result].Id, AId) then Exit;
  Result := -1;
end;

function TAISurvey.RejectRequirement(const AId: string): Boolean;
var I: Integer;
begin
  I := IndexOfReq(AId);
  Result := (I >= 0) and InForce(I);
  if Result then begin FReqs[I].State := arqRejected; Touch; end;
end;

function TAISurvey.SwapRequirement(const AId, ANewText: string; AWhen: TDateTime): string;
var I: Integer;
begin
  Result := ''; I := IndexOfReq(AId);
  if (I < 0) or not InForce(I) or (Trim(ANewText) = '') or (Trim(ANewText) = FReqs[I].Text) then Exit;
  FReqs[I].State := arqReplaced;
  Result := AddRequirement(ANewText, FReqs[I].Check, FReqs[I].Item, AWhen);
  FReqs[I].ReplacedBy := Result;
end;

procedure TAISurvey.ReplaceRequirements(const AItem, AOldValue, ANewValue: string; AWhen: TDateTime);
var I, Last: Integer; T, C, Id: string;
begin
  Last := High(FReqs);
  for I := 0 to Last do
    if InForce(I) and SameText(FReqs[I].Item, AItem) then
    begin
      T := FReqs[I].Text; C := FReqs[I].Check;
      if AOldValue <> '' then
      begin
        T := StringReplace(T, AOldValue, ANewValue, [rfReplaceAll, rfIgnoreCase]);
        C := StringReplace(C, AOldValue, ANewValue, [rfReplaceAll, rfIgnoreCase]);
      end;
      if T = FReqs[I].Text then T := ANewValue;      { o valor antigo nao estava escrito: vale a resposta nova }
      FReqs[I].State := arqReplaced;
      Id := AddRequirement(T, C, AItem, AWhen);
      FReqs[I].ReplacedBy := Id;
    end;
end;

function TAISurvey.InForce(I: Integer): Boolean;
begin
  Result := GetReq(I).State in [arqProposed, arqConfirmed];
end;

function TAISurvey.ToJSON: TJSONObject;
var A: TJSONArray; O: TJSONObject; I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('version', FVersion);
  Result.Add('confirmed_at', AIDateToISO(FConfirmedAt));
  A := TJSONArray.Create; Result.Add('items', A);
  for I := 0 to High(FItems) do
  begin
    O := TJSONObject.Create; A.Add(O);
    O.Add('id', FItems[I].Id); O.Add('group', FItems[I].Group); O.Add('caption', FItems[I].Caption);
    O.Add('needed', FItems[I].Needed); O.Add('state', STATE_NAMES[FItems[I].State]);
    O.Add('value', FItems[I].Value); O.Add('basis', FItems[I].Basis); O.Add('quote', FItems[I].Quote);
    O.Add('turn', FItems[I].Turn); O.Add('at', AIDateToISO(FItems[I].At));
  end;
end;

function TAISurvey.RequirementsToJSON: TJSONArray;
var O: TJSONObject; I: Integer;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(FReqs) do
  begin
    O := TJSONObject.Create; Result.Add(O);
    O.Add('id', FReqs[I].Id); O.Add('text', FReqs[I].Text); O.Add('check', FReqs[I].Check); O.Add('item', FReqs[I].Item);
    O.Add('state', REQ_NAMES[FReqs[I].State]); O.Add('replaced_by', FReqs[I].ReplacedBy); O.Add('at', AIDateToISO(FReqs[I].At));
  end;
end;

procedure TAISurvey.LoadJSON(O: TJSONObject; AReqs: TJSONArray);
var N: TAISurvey; A: TJSONArray; J: TJSONObject; I: Integer; X: TAISurveyItem; R: TAIRequirement; S, Err: string; Found: Boolean; Q: TAIRequirementState;
begin
  N := TAISurvey.Create;
  try
    if O <> nil then
    begin
      N.FVersion := AIJSONInt64(O, 'version', 0);
      A := AIJSONArr(O, 'items');
      if A <> nil then
        for I := 0 to A.Count - 1 do
        begin
          if not (A.Items[I] is TJSONObject) then raise EAIJSONFormat.CreateFmt('item %d invalido', [I + 1]);
          J := TJSONObject(A.Items[I]);
          X := Default(TAISurveyItem);
          X.Id := AIJSONStr(J, 'id');
          if (X.Id = '') or (N.IndexOf(X.Id) >= 0) then raise EAIJSONFormat.CreateFmt('item %d sem id ou repetido', [I + 1]);
          X.Group := AIJSONStr(J, 'group'); X.Caption := AIJSONStr(J, 'caption'); X.Needed := AIJSONBool(J, 'needed', True);
          S := AIJSONStr(J, 'state', 'open');
          if not AISurveyStateFromName(S, X.State) then raise EAIJSONFormat.CreateFmt('%s: estado desconhecido "%s"', [X.Id, S]);
          X.Value := AIJSONStr(J, 'value'); X.Basis := AIJSONStr(J, 'basis'); X.Quote := AIJSONStr(J, 'quote');
          X.Turn := AIJSONInt64(J, 'turn', -1); X.At := AIJSONDate(J, 'at');
          CheckRules(X, Err);
          if Err <> '' then raise EAIJSONFormat.Create(Err);
          SetLength(N.FItems, Length(N.FItems) + 1); N.FItems[High(N.FItems)] := X;
        end;
      N.FConfirmedAt := AIJSONDate(O, 'confirmed_at');
      if (N.FConfirmedAt > 0) and not N.Complete then raise EAIJSONFormat.Create('confirmado com item sem resposta');
    end;
    if AReqs <> nil then
      for I := 0 to AReqs.Count - 1 do
      begin
        if not (AReqs.Items[I] is TJSONObject) then raise EAIJSONFormat.CreateFmt('requisito %d invalido', [I + 1]);
        J := TJSONObject(AReqs.Items[I]);
        R := Default(TAIRequirement);
        R.Id := AIJSONStr(J, 'id'); R.Text := AIJSONStr(J, 'text');
        if (R.Id = '') or (R.Text = '') or (N.IndexOfReq(R.Id) >= 0) then raise EAIJSONFormat.CreateFmt('requisito %d sem id, sem texto ou repetido', [I + 1]);
        S := AIJSONStr(J, 'state', 'proposed'); Found := False;
        for Q := Low(Q) to High(Q) do if REQ_NAMES[Q] = S then begin R.State := Q; Found := True; end;
        if not Found then raise EAIJSONFormat.CreateFmt('%s: estado desconhecido "%s"', [R.Id, S]);
        R.Check := AIJSONStr(J, 'check'); R.Item := AIJSONStr(J, 'item'); R.ReplacedBy := AIJSONStr(J, 'replaced_by'); R.At := AIJSONDate(J, 'at');
        SetLength(N.FReqs, Length(N.FReqs) + 1); N.FReqs[High(N.FReqs)] := R;
      end;
    FItems := N.FItems; FReqs := N.FReqs; FConfirmedAt := N.FConfirmedAt; FVersion := N.FVersion;
  finally
    N.Free;
  end;
end;

end.

unit aifeasibilitylog;

{ AI Project Core - registro de pareceres de viabilidade.

  Cada parecer guarda o escopo avaliado (uma impressao do texto), a conclusao,
  as razoes, os limites, as alternativas, as referencias, quem avaliou e, quando
  viavel, quem aceitou o escopo. Nada e apagado nem trocado.

  Um parecer so vale para o escopo que avaliou: se o texto mudar, Current deixa
  de valer. Repetir a avaliacao sem mudar o escopo nem as evidencias e recusado,
  para nao insistir ate sair a resposta desejada. So FCL, sem tela. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson, sha1, aijsonutils;

type
  TAIFeasibility = (afvUndetermined, afvUnviable, afvViable);

  TAIFeasibilityOpinion = record
    Id: string;
    ScopeHash, EvidenceHash: string;
    Verdict: TAIFeasibility;
    Reasons, Limits, Alternatives, References: string;
    AssessedBy, AcceptedBy: string;
    AssessedAt: TDateTime;
  end;

  TAIFeasibilityLog = class
  private
    FItems: array of TAIFeasibilityOpinion;
    function GetCount: Integer;
    function GetItem(I: Integer): TAIFeasibilityOpinion;
  public
    procedure Clear;
    { AOpinion: preencher conclusao, textos, avaliador e quem aceitou; ID, data e
      impressoes sao postos aqui. Devolve o ID ou '' com o motivo. }
    function Add(const AOpinion: TAIFeasibilityOpinion; const AScope, AEvidence: string;
      AWhen: TDateTime; out Err: string): string;
    { o ultimo parecer, se foi feito sobre este escopo; senao -1 }
    function Current(const AScope: string): Integer;
    { viavel e aceito para este escopo }
    function Cleared(const AScope: string): Boolean;
    function ToJSON: TJSONArray;
    { nil limpa. Conteudo invalido levanta EAIJSONFormat e nao muda o registro }
    procedure LoadJSON(A: TJSONArray);
    property Count: Integer read GetCount;
    property Items[I: Integer]: TAIFeasibilityOpinion read GetItem; default;
  end;

function AIFeasibilityName(V: TAIFeasibility): string;
function AITryFeasibilityFromName(const S: string; out V: TAIFeasibility): Boolean;

implementation

const
  NAMES: array[TAIFeasibility] of string = ('undetermined', 'unviable', 'viable');

function AIFeasibilityName(V: TAIFeasibility): string;
begin
  Result := NAMES[V];
end;

function AITryFeasibilityFromName(const S: string; out V: TAIFeasibility): Boolean;
var I: TAIFeasibility;
begin
  for I := Low(I) to High(I) do
    if S = NAMES[I] then begin V := I; Exit(True); end;
  V := afvUndetermined;
  Result := False;
end;

function Print(const S: string): string;
begin
  { fim de linha do Windows e do Linux dao a mesma impressao }
  Result := SHA1Print(SHA1String(Trim(StringReplace(S, #13, '', [rfReplaceAll]))));
end;

function TAIFeasibilityLog.GetCount: Integer;
begin
  Result := Length(FItems);
end;

function TAIFeasibilityLog.GetItem(I: Integer): TAIFeasibilityOpinion;
begin
  if (I < 0) or (I > High(FItems)) then
    raise EListError.CreateFmt('indice de parecer invalido: %d', [I]);
  Result := FItems[I];
end;

procedure TAIFeasibilityLog.Clear;
begin
  FItems := nil;
end;

function TAIFeasibilityLog.Add(const AOpinion: TAIFeasibilityOpinion; const AScope, AEvidence: string;
  AWhen: TDateTime; out Err: string): string;
var O: TAIFeasibilityOpinion; I: Integer;
begin
  Result := '';
  Err := '';
  O := AOpinion;
  O.Reasons := Trim(O.Reasons);
  O.AssessedBy := Trim(O.AssessedBy);
  O.AcceptedBy := Trim(O.AcceptedBy);
  O.ScopeHash := Print(AScope);
  O.EvidenceHash := Print(AEvidence);
  I := Current(AScope);
  if Trim(AScope) = '' then Err := 'descreva antes o que será feito'
  else if O.Reasons = '' then Err := 'escreva as razões do parecer'
  else if O.AssessedBy = '' then Err := 'informe quem avaliou'
  else if (O.Verdict = afvUnviable) and (Trim(O.Alternatives) = '') then
    Err := 'parecer inviável precisa de pelo menos uma alternativa'
  else if (O.Verdict = afvViable) and (O.AcceptedBy = '') then
    Err := 'informe quem aceitou o escopo'
  else if (I >= 0) and (FItems[I].Verdict <> afvViable) and (FItems[I].EvidenceHash = O.EvidenceHash) then
    Err := 'este escopo já foi avaliado (' + FItems[I].Id + '); mude o escopo ou traga evidência nova';
  if Err <> '' then Exit;
  if O.Verdict <> afvViable then O.AcceptedBy := '';
  O.Id := Format('V-%.4d', [Length(FItems) + 1]);
  O.AssessedAt := AWhen;
  SetLength(FItems, Length(FItems) + 1);
  FItems[High(FItems)] := O;
  Result := O.Id;
end;

function TAIFeasibilityLog.Current(const AScope: string): Integer;
begin
  Result := High(FItems);
  if (Result >= 0) and (FItems[Result].ScopeHash <> Print(AScope)) then Result := -1;
end;

function TAIFeasibilityLog.Cleared(const AScope: string): Boolean;
var I: Integer;
begin
  I := Current(AScope);
  Result := (I >= 0) and (FItems[I].Verdict = afvViable);
end;

function TAIFeasibilityLog.ToJSON: TJSONArray;
var I: Integer; O: TJSONObject;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(FItems) do
  begin
    O := TJSONObject.Create;
    O.Add('id', FItems[I].Id);
    O.Add('scope_sha1', FItems[I].ScopeHash);
    O.Add('evidence_sha1', FItems[I].EvidenceHash);
    O.Add('verdict', NAMES[FItems[I].Verdict]);
    O.Add('reasons', FItems[I].Reasons);
    O.Add('limits', FItems[I].Limits);
    O.Add('alternatives', FItems[I].Alternatives);
    O.Add('references', FItems[I].References);
    O.Add('assessed_by', FItems[I].AssessedBy);
    O.Add('accepted_by', FItems[I].AcceptedBy);
    O.Add('assessed_at', AIDateToISO(FItems[I].AssessedAt));
    Result.Add(O);
  end;
end;

procedure TAIFeasibilityLog.LoadJSON(A: TJSONArray);
var L: array of TAIFeasibilityOpinion; I: Integer; O: TJSONObject;
begin
  L := nil;
  if A <> nil then
  begin
    SetLength(L, A.Count);
    for I := 0 to A.Count - 1 do
    begin
      if not (A.Items[I] is TJSONObject) then
        raise EAIJSONFormat.CreateFmt('parecer %d invalido', [I + 1]);
      O := TJSONObject(A.Items[I]);
      L[I] := Default(TAIFeasibilityOpinion);
      L[I].Id := AIJSONStr(O, 'id');
      if L[I].Id = '' then raise EAIJSONFormat.CreateFmt('parecer %d sem id', [I + 1]);
      if not AITryFeasibilityFromName(AIJSONStr(O, 'verdict'), L[I].Verdict) then
        raise EAIJSONFormat.CreateFmt('%s: conclusao desconhecida "%s"', [L[I].Id, AIJSONStr(O, 'verdict')]);
      L[I].ScopeHash := AIJSONStr(O, 'scope_sha1');
      L[I].EvidenceHash := AIJSONStr(O, 'evidence_sha1');
      L[I].Reasons := AIJSONStr(O, 'reasons');
      L[I].Limits := AIJSONStr(O, 'limits');
      L[I].Alternatives := AIJSONStr(O, 'alternatives');
      L[I].References := AIJSONStr(O, 'references');
      L[I].AssessedBy := AIJSONStr(O, 'assessed_by');
      L[I].AcceptedBy := AIJSONStr(O, 'accepted_by');
      if (L[I].Verdict = afvViable) and (Trim(L[I].AcceptedBy) = '') then
        raise EAIJSONFormat.Create(L[I].Id + ': viavel sem quem aceitou');
      L[I].AssessedAt := AIJSONDate(O, 'assessed_at');
    end;
  end;
  SetLength(FItems, Length(L));
  for I := 0 to High(L) do FItems[I] := L[I];
end;

end.

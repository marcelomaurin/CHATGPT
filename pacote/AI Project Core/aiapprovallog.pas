unit aiapprovallog;

{ AI Project Core - aprovacao de um documento por versao.

  A aprovacao e opcional: sem escolha feita (aanUnset) o estado diz isso, e nada
  e presumido. Quem usa pergunta.

  - Aprova-se uma versao exata: numero e impressao digital do conteudo. Outra
    versao pede outra aprovacao, a nao ser que quem usa registre que ela continua
    valendo (Carry), conforme a regra escolhida.
  - Duas formas, que nunca se confundem: informada por outra pessoa (aafReported,
    com quem informou) e dada pelo proprio aprovador (aafDirect).
  - Vale a ultima resposta de cada aprovador naquela versao. Todas ficam.
  - Silencio, prazo vencido e aprovador fora da lista nunca aprovam.
  - O registro so cresce: mudanca de regra, pedido, lembrete e cancelamento viram
    eventos com autor e data.

  So FCL, sem tela e sem rede. Quem confere a identidade do aprovador e quem usa. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson, aijsonutils;

type
  TAIApprovalNeed = (aanUnset, aanWaived, aanNeeded);
  TAIApprovalForms = (aapBoth, aapReported, aapDirect);
  TAIApprovalForm = (aafReported, aafDirect);
  TAIApprovalChange = (aacAlways, aacScope, aacNever);
  TAIApprovalDecision = (aadApproved, aadRejected, aadChanges);
  TAIApprovalState = (aasUnset, aasWaived, aasNoApprover, aasNoRequest, aasWaiting, aasApproved, aasRejected, aasExpired);

  TAIApprover = record
    Id, Name, Contact: string;     // Id vazio = novo
  end;
  TAIApprovers = array of TAIApprover;

  TAIApprovalRules = record
    Need: TAIApprovalNeed;
    Approvers: TAIApprovers;
    Quorum: Integer;               // 0 = todos
    Forms: TAIApprovalForms;
    DeveloperMay: Boolean;
    Change: TAIApprovalChange;
    Days: Integer;                 // 0 = sem prazo; passar do prazo so avisa
  end;

  TAIApprovalRequest = record
    Id, Print, By: string;
    Version: Integer;
    SentAt, RemindedAt, CancelledAt: TDateTime;
    Approvers: TAIApprovers;       // como estavam no pedido
    CancelReason: string;          // need, approvers, version ou texto livre
  end;

  TAIApprovalAnswer = record
    Approver, Name, Contact: string;  // Name e Contact como estavam na resposta
    Version: Integer;
    Print: string;
    Decision: TAIApprovalDecision;
    Reason, Through: string;          // por onde respondeu, se foi dito
    Form: TAIApprovalForm;
    By: string;                       // quem informou; vazio na direta
    Proof, ProofHash: string;
    At, RecordedAt: TDateTime;
  end;

  TAIApprovalEvent = record
    At: TDateTime;
    By, Kind, FromText, ToText: string;
  end;

  TAIApprovalStatus = record
    State: TAIApprovalState;
    Request: Integer;              // pedido desta versao; -1 = nenhum
    Approved, Needed: Integer;
    Missing: TAIApprovers;         // quem ainda nao respondeu
    Answers: array of Integer;     // a ultima resposta de cada um, na ordem da lista
    Blocking: Integer;             // a resposta que recusou; -1 = nenhuma
    Previous: Integer;             // versao aprovada antes desta; 0 = nenhuma
    Carried: Boolean;              // vale pela regra, e nao por resposta a esta versao
  end;

  TAIApprovalLog = class
  private type
    TCarry = record FromVersion, ToVersion: Integer; Print: string; At: TDateTime; end;
  private
    FRules: TAIApprovalRules;
    FRequests: array of TAIApprovalRequest;
    FAnswers: array of TAIApprovalAnswer;
    FEvents: array of TAIApprovalEvent;
    FCarried: array of TCarry;
    FNext: Integer;
    procedure Note(const ABy, AKind, AFrom, ATo: string; AWhen: TDateTime);
    procedure Drop(const ABy, AWhy: string; AWhen: TDateTime);
    function GetRequestCount: Integer;
    function GetAnswerCount: Integer;
    function GetEventCount: Integer;
    function GetRequest(I: Integer): TAIApprovalRequest;
    function GetAnswer(I: Integer): TAIApprovalAnswer;
    function GetEvent(I: Integer): TAIApprovalEvent;
    function Evaluate(AVersion: Integer; const APrint: string): TAIApprovalStatus;
  public
    constructor Create;
    procedure Clear;
    function Empty: Boolean;
    { cada mudanca vira evento; dispensar ou trocar aprovadores cancela o pedido aberto }
    function SetRules(const A: TAIApprovalRules; const ABy: string; AWhen: TDateTime; out Err: string): Boolean;
    { '' com o motivo. Pedido aberto de outra versao e cancelado }
    function AddRequest(AVersion: Integer; const APrint, ABy: string; AWhen: TDateTime; out Err: string): string;
    function Remind(AWhen: TDateTime): Boolean;
    function CancelRequest(const ABy, AWhy: string; AWhen: TDateTime): Boolean;
    { usa Approver, Version, Decision, Reason, Through, Form, By, Proof, ProofHash e At }
    function Respond(const A: TAIApprovalAnswer; const ADeveloper: string; AWhen: TDateTime; out Err: string): Boolean;
    { a regra diz que a aprovacao da versao anterior cobre a nova }
    function Carry(AFrom: Integer; const AFromPrint: string; ATo: Integer; const APrint: string; AWhen: TDateTime): Boolean;
    function Status(AVersion: Integer; const APrint: string): TAIApprovalStatus;
    { o pedido em aberto; -1 = nenhum }
    function OpenRequest: Integer;
    { ultimo pedido de uma versao; -1 = nenhum }
    function RequestOf(AVersion: Integer): Integer;
    { dias alem do prazo; 0 = dentro dele, sem prazo ou sem pedido }
    function LateDays(ANow: TDateTime): Integer;
    function IndexOfApprover(const AId: string): Integer;
    function ToJSON: TJSONObject;
    { nil limpa. Conteudo invalido levanta EAIJSONFormat e nao muda o registro }
    procedure LoadJSON(O: TJSONObject);
    property Rules: TAIApprovalRules read FRules;
    property RequestCount: Integer read GetRequestCount;
    property Requests[I: Integer]: TAIApprovalRequest read GetRequest;
    property AnswerCount: Integer read GetAnswerCount;
    property Answers[I: Integer]: TAIApprovalAnswer read GetAnswer;
    property EventCount: Integer read GetEventCount;
    property Events[I: Integer]: TAIApprovalEvent read GetEvent;
  end;

function AIApprover(const AName, AContact: string): TAIApprover;
{ "Carla Souza, carla@x.com; Bruno Lima (61) 99999-0000": nomes e contatos }
function AIReadApprovers(const AText: string): TAIApprovers;
{ "Carla Souza, Bruno Lima" }
function AIApproverNames(const A: TAIApprovers): string;
{ com os contatos, num texto que AIReadApprovers le de volta }
function AIPeopleText(const A: TAIApprovers): string;

implementation

const
  NEEDS: array[TAIApprovalNeed] of string = ('unset', 'no', 'yes');
  FORMS: array[TAIApprovalForms] of string = ('both', 'reported', 'direct');
  FORM_NAMES: array[TAIApprovalForm] of string = ('reported', 'direct');
  CHANGES: array[TAIApprovalChange] of string = ('always', 'scope', 'never');
  DECISIONS: array[TAIApprovalDecision] of string = ('approved', 'rejected', 'changes');

function AIApprover(const AName, AContact: string): TAIApprover;
begin
  Result.Id := ''; Result.Name := AName; Result.Contact := AContact;
end;

function AIApproverNames(const A: TAIApprovers): string;
var X: TAIApprover;
begin
  Result := '';
  for X in A do begin if Result <> '' then Result := Result + ', '; Result := Result + X.Name; end;
end;

function AIPeopleText(const A: TAIApprovers): string;
var X: TAIApprover;
begin
  Result := '';
  for X in A do begin if Result <> '' then Result := Result + '; '; Result := Result + Trim(X.Name + ' ' + X.Contact); end;
end;

{ endereco de e-mail, ou pelo menos 8 algarismos }
function IsContact(const S: string): Boolean;
var I, N: Integer;
begin
  if Pos('@', S) > 0 then Exit(True);
  N := 0;
  for I := 1 to Length(S) do
    if S[I] in ['0'..'9'] then Inc(N) else if not (S[I] in [' ', '(', ')', '-', '+', '.']) then Exit(False);
  Result := N >= 8;
end;

function AIReadApprovers(const AText: string): TAIApprovers;
var S, Part, Word, Name_, Contact_: string; I: Integer;

  procedure Flush;
  var W: TStringList; K: Integer; Phone: string;
  begin
    Part := Trim(Part);
    if Part = '' then Exit;
    Name_ := ''; Contact_ := '';
    if IsContact(Part) and (Pos(' ', Part) = 0) then Contact_ := Part
    else
    begin
      { o contato pode vir no meio: "Carla carla@x.com", "Bruno (61) 99999-0000" }
      W := TStringList.Create;
      try
        W.Delimiter := ' '; W.StrictDelimiter := True; W.QuoteChar := #0; W.DelimitedText := Part;
        Phone := '';
        for K := 0 to W.Count - 1 do
        begin
          Word := Trim(W[K]);
          if Word = '' then Continue;
          if Pos('@', Word) > 0 then Contact_ := Trim(Contact_ + ' ' + StringReplace(StringReplace(StringReplace(StringReplace(Word, '<', '', []), '>', '', []), '(', '', []), ')', '', []))
          else if Word[1] in ['0'..'9', '(', '+'] then Phone := Trim(Phone + ' ' + Word)
          else Name_ := Trim(Name_ + ' ' + Word);
        end;
        if Phone <> '' then
          if IsContact(Phone) then Contact_ := Trim(Contact_ + ' ' + Phone) else Name_ := Trim(Name_ + ' ' + Phone);
      finally
        W.Free;
      end;
    end;
    if Name_ = '' then
    begin
      { so o contato: e do nome anterior }
      if (Contact_ <> '') and (Result <> nil) then Result[High(Result)].Contact := Trim(Result[High(Result)].Contact + ' ' + Contact_);
    end
    else begin SetLength(Result, Length(Result) + 1); Result[High(Result)] := AIApprover(Name_, Contact_); end;
    Part := '';
  end;

begin
  Result := nil; Part := '';
  S := StringReplace(AText, ' e ', ';', [rfReplaceAll]);
  for I := 1 to Length(S) do
    if S[I] in [',', ';', #10, #13] then Flush else Part := Part + S[I];
  Flush;
end;

{ ---------------- TAIApprovalLog ---------------- }

constructor TAIApprovalLog.Create;
begin
  inherited Create;
  Clear;
end;

procedure TAIApprovalLog.Clear;
begin
  FRules := Default(TAIApprovalRules);
  FRequests := nil; FAnswers := nil; FEvents := nil; FCarried := nil; FNext := 1;
end;

function TAIApprovalLog.Empty: Boolean;
begin
  Result := (FRules.Need = aanUnset) and (FEvents = nil) and (FRequests = nil) and (FAnswers = nil);
end;

function TAIApprovalLog.GetRequestCount: Integer;
begin
  Result := Length(FRequests);
end;

function TAIApprovalLog.GetAnswerCount: Integer;
begin
  Result := Length(FAnswers);
end;

function TAIApprovalLog.GetEventCount: Integer;
begin
  Result := Length(FEvents);
end;

function TAIApprovalLog.GetRequest(I: Integer): TAIApprovalRequest;
begin
  if (I < 0) or (I > High(FRequests)) then raise EListError.CreateFmt('indice de pedido invalido: %d', [I]);
  Result := FRequests[I];
end;

function TAIApprovalLog.GetAnswer(I: Integer): TAIApprovalAnswer;
begin
  if (I < 0) or (I > High(FAnswers)) then raise EListError.CreateFmt('indice de resposta invalido: %d', [I]);
  Result := FAnswers[I];
end;

function TAIApprovalLog.GetEvent(I: Integer): TAIApprovalEvent;
begin
  if (I < 0) or (I > High(FEvents)) then raise EListError.CreateFmt('indice de evento invalido: %d', [I]);
  Result := FEvents[I];
end;

procedure TAIApprovalLog.Note(const ABy, AKind, AFrom, ATo: string; AWhen: TDateTime);
begin
  SetLength(FEvents, Length(FEvents) + 1);
  with FEvents[High(FEvents)] do
  begin At := AWhen; By := ABy; Kind := AKind; FromText := AFrom; ToText := ATo; end;
end;

function TAIApprovalLog.OpenRequest: Integer;
begin
  Result := High(FRequests);
  if (Result >= 0) and (FRequests[Result].CancelledAt > 0) then Result := -1;
end;

function TAIApprovalLog.RequestOf(AVersion: Integer): Integer;
begin
  Result := High(FRequests);
  while (Result >= 0) and (FRequests[Result].Version <> AVersion) do Dec(Result);
end;

procedure TAIApprovalLog.Drop(const ABy, AWhy: string; AWhen: TDateTime);
var I: Integer;
begin
  I := OpenRequest;
  if I < 0 then Exit;
  FRequests[I].CancelledAt := AWhen; FRequests[I].CancelReason := AWhy;
  Note(ABy, 'cancel', FRequests[I].Id, AWhy, AWhen);
end;

function TAIApprovalLog.IndexOfApprover(const AId: string): Integer;
begin
  for Result := 0 to High(FRules.Approvers) do if FRules.Approvers[Result].Id = AId then Exit;
  Result := -1;
end;

function SameApprovers(const A, B: TAIApprovers): Boolean;
var I: Integer;
begin
  Result := Length(A) = Length(B);
  if Result then
    for I := 0 to High(A) do
      if (A[I].Id <> B[I].Id) or (A[I].Name <> B[I].Name) or (A[I].Contact <> B[I].Contact) then Exit(False);
end;

function TAIApprovalLog.SetRules(const A: TAIApprovalRules; const ABy: string; AWhen: TDateTime; out Err: string): Boolean;
var R: TAIApprovalRules; I, K: Integer; Before: string;

  procedure Changed(const AKind, AFrom, ATo: string);
  begin
    if AFrom <> ATo then Note(ABy, AKind, AFrom, ATo, AWhen);
  end;

begin
  Result := False; Err := '';
  if Trim(ABy) = '' then begin Err := 'falta dizer quem mudou'; Exit; end;
  R := A; R.Approvers := Copy(A.Approvers);
  if R.Need = aanUnset then begin Err := 'falta dizer se precisa de aprovacao'; Exit; end;
  if (R.Days < 0) or (R.Days > 3650) then begin Err := 'prazo invalido'; Exit; end;
  for I := 0 to High(R.Approvers) do
  begin
    R.Approvers[I].Name := Trim(R.Approvers[I].Name); R.Approvers[I].Contact := Trim(R.Approvers[I].Contact);
    if R.Approvers[I].Name = '' then begin Err := 'aprovador sem nome'; Exit; end;
    if (R.Approvers[I].Id <> '') and (IndexOfApprover(R.Approvers[I].Id) < 0) then begin Err := 'aprovador desconhecido: ' + R.Approvers[I].Id; Exit; end;
    for K := 0 to I - 1 do
      if ((R.Approvers[I].Id <> '') and (R.Approvers[I].Id = R.Approvers[K].Id)) or
        (SameText(R.Approvers[I].Name, R.Approvers[K].Name) and SameText(R.Approvers[I].Contact, R.Approvers[K].Contact)) then
      begin Err := 'aprovador repetido: ' + R.Approvers[I].Name; Exit; end;
  end;
  { menos gente que a quantidade pedida: passa a ser todos }
  if (R.Quorum < 0) or (R.Quorum >= Length(R.Approvers)) and (Length(R.Approvers) > 1) then R.Quorum := 0;
  for I := 0 to High(R.Approvers) do
    if R.Approvers[I].Id = '' then begin R.Approvers[I].Id := 'AP-' + IntToStr(FNext); Inc(FNext); end;
  Before := AIApproverNames(FRules.Approvers);
  Changed('need', NEEDS[FRules.Need], NEEDS[R.Need]);
  if not SameApprovers(FRules.Approvers, R.Approvers) then
  begin
    Note(ABy, 'approvers', Before, AIApproverNames(R.Approvers), AWhen);
    Drop(ABy, 'approvers', AWhen);
  end;
  Changed('quorum', IntToStr(FRules.Quorum), IntToStr(R.Quorum));
  Changed('forms', FORMS[FRules.Forms], FORMS[R.Forms]);
  Changed('developer', BoolToStr(FRules.DeveloperMay, '1', '0'), BoolToStr(R.DeveloperMay, '1', '0'));
  Changed('on_change', CHANGES[FRules.Change], CHANGES[R.Change]);
  Changed('days', IntToStr(FRules.Days), IntToStr(R.Days));
  if R.Need = aanWaived then Drop(ABy, 'need', AWhen);
  FRules := R;
  Result := True;
end;

function TAIApprovalLog.AddRequest(AVersion: Integer; const APrint, ABy: string; AWhen: TDateTime; out Err: string): string;
var R: TAIApprovalRequest;
begin
  Result := ''; Err := '';
  if FRules.Need <> aanNeeded then begin Err := 'este projeto nao pede aprovacao'; Exit; end;
  if FRules.Approvers = nil then begin Err := 'falta dizer quem aprova'; Exit; end;
  if (AVersion < 1) or (APrint = '') then begin Err := 'versao invalida'; Exit; end;
  if Trim(ABy) = '' then begin Err := 'falta dizer quem pede'; Exit; end;
  if (OpenRequest >= 0) and (FRequests[OpenRequest].Version = AVersion) and (FRequests[OpenRequest].Print = APrint) then
    Exit(FRequests[OpenRequest].Id);
  Drop(ABy, 'version', AWhen);
  R := Default(TAIApprovalRequest);
  R.Id := Format('PA-%.2d', [Length(FRequests) + 1]);
  R.Version := AVersion; R.Print := APrint; R.By := ABy; R.SentAt := AWhen; R.Approvers := Copy(FRules.Approvers);
  SetLength(FRequests, Length(FRequests) + 1); FRequests[High(FRequests)] := R;
  Result := R.Id;
end;

function TAIApprovalLog.Remind(AWhen: TDateTime): Boolean;
var I: Integer;
begin
  I := OpenRequest;
  Result := I >= 0;
  if not Result then Exit;
  FRequests[I].RemindedAt := AWhen;
  Note(FRequests[I].By, 'remind', '', FRequests[I].Id, AWhen);
end;

function TAIApprovalLog.CancelRequest(const ABy, AWhy: string; AWhen: TDateTime): Boolean;
begin
  Result := OpenRequest >= 0;
  if Result then Drop(ABy, AWhy, AWhen);
end;

function TAIApprovalLog.Respond(const A: TAIApprovalAnswer; const ADeveloper: string; AWhen: TDateTime; out Err: string): Boolean;
var K, Q: Integer; R: TAIApprovalAnswer;
begin
  Result := False; Err := '';
  K := IndexOfApprover(A.Approver);
  if (FRules.Need <> aanNeeded) or (K < 0) then begin Err := 'quem respondeu nao esta entre os aprovadores'; Exit; end;
  Q := RequestOf(A.Version);
  if Q < 0 then begin Err := 'esta versao nao foi enviada para aprovacao'; Exit; end;
  if ((A.Form = aafReported) and (FRules.Forms = aapDirect)) or ((A.Form = aafDirect) and (FRules.Forms = aapReported)) then
  begin Err := 'este projeto nao aceita esta forma de aprovar'; Exit; end;
  if not FRules.DeveloperMay and (Trim(ADeveloper) <> '') and SameText(Trim(ADeveloper), FRules.Approvers[K].Name) then
  begin Err := 'quem desenvolve nao aprova o proprio projeto'; Exit; end;
  if (A.Decision <> aadApproved) and (Trim(A.Reason) = '') then begin Err := 'falta o motivo'; Exit; end;
  if (A.Form = aafReported) and (Trim(A.By) = '') then begin Err := 'falta dizer quem informou'; Exit; end;
  if A.At > AWhen + 1 / 1440 then begin Err := 'a data da resposta ainda nao chegou'; Exit; end;
  R := A;
  R.Name := FRules.Approvers[K].Name; R.Contact := FRules.Approvers[K].Contact; R.Print := FRequests[Q].Print;
  R.Reason := Trim(A.Reason); R.Through := Trim(A.Through); R.RecordedAt := AWhen;
  if R.At <= 0 then R.At := AWhen;
  if R.Form = aafDirect then R.By := '';
  SetLength(FAnswers, Length(FAnswers) + 1); FAnswers[High(FAnswers)] := R;
  Result := True;
end;

function TAIApprovalLog.Evaluate(AVersion: Integer; const APrint: string): TAIApprovalStatus;
var I, K, N: Integer;
begin
  Result := Default(TAIApprovalStatus);
  Result.Request := -1; Result.Blocking := -1;
  for I := 0 to High(FRequests) do
    if (FRequests[I].Version = AVersion) and (FRequests[I].Print = APrint) then Result.Request := I;
  SetLength(Result.Answers, Length(FRules.Approvers));
  for I := 0 to High(FRules.Approvers) do
  begin
    Result.Answers[I] := -1;
    for K := 0 to High(FAnswers) do
      if (FAnswers[K].Approver = FRules.Approvers[I].Id) and (FAnswers[K].Version = AVersion) and (FAnswers[K].Print = APrint) then Result.Answers[I] := K;
    K := Result.Answers[I];
    if K < 0 then
    begin SetLength(Result.Missing, Length(Result.Missing) + 1); Result.Missing[High(Result.Missing)] := FRules.Approvers[I]; end
    else if FAnswers[K].Decision = aadApproved then Inc(Result.Approved)
    else if Result.Blocking < 0 then Result.Blocking := K;
  end;
  N := Length(FRules.Approvers);
  if (FRules.Quorum > 0) and (FRules.Quorum < N) then N := FRules.Quorum;
  Result.Needed := N;
  if FRules.Approvers = nil then Result.State := aasNoApprover
  else if Result.Approved >= N then Result.State := aasApproved
  else if Result.Blocking >= 0 then Result.State := aasRejected
  else if (Result.Request >= 0) and (Result.Request = OpenRequest) then Result.State := aasWaiting
  else Result.State := aasNoRequest;
end;

function TAIApprovalLog.Status(AVersion: Integer; const APrint: string): TAIApprovalStatus;
var I: Integer; S: TAIApprovalStatus;
begin
  if FRules.Need <> aanNeeded then
  begin
    Result := Default(TAIApprovalStatus); Result.Request := -1; Result.Blocking := -1;
    if FRules.Need = aanWaived then Result.State := aasWaived;
    Exit;
  end;
  Result := Evaluate(AVersion, APrint);
  if not (Result.State in [aasNoRequest, aasWaiting]) then Exit;
  for I := High(FCarried) downto 0 do
    if (FCarried[I].ToVersion = AVersion) and (FCarried[I].Print = APrint) then
    begin Result.State := aasApproved; Result.Carried := True; Result.Previous := FCarried[I].FromVersion; Exit; end;
  for I := High(FRequests) downto 0 do
    if (FRequests[I].Version < AVersion) then
    begin
      S := Evaluate(FRequests[I].Version, FRequests[I].Print);
      if S.State <> aasApproved then Continue;
      Result.Previous := FRequests[I].Version;
      if Result.State = aasNoRequest then Result.State := aasExpired;
      Exit;
    end;
end;

function TAIApprovalLog.Carry(AFrom: Integer; const AFromPrint: string; ATo: Integer; const APrint: string; AWhen: TDateTime): Boolean;
begin
  Result := (FRules.Need = aanNeeded) and (FRules.Change <> aacAlways) and (ATo > AFrom) and (APrint <> '') and
    (Status(AFrom, AFromPrint).State = aasApproved);
  if not Result then Exit;
  SetLength(FCarried, Length(FCarried) + 1);
  with FCarried[High(FCarried)] do
  begin FromVersion := AFrom; ToVersion := ATo; Print := APrint; At := AWhen; end;
  Note('', 'carry', IntToStr(AFrom), IntToStr(ATo), AWhen);
end;

function TAIApprovalLog.LateDays(ANow: TDateTime): Integer;
var I: Integer;
begin
  Result := 0; I := OpenRequest;
  if (I < 0) or (FRules.Days = 0) then Exit;
  Result := Trunc(ANow - FRequests[I].SentAt) - FRules.Days;
  if Result < 0 then Result := 0;
end;

{ ---------------- JSON ---------------- }

function PeopleToJSON(const A: TAIApprovers): TJSONArray;
var X: TAIApprover; O: TJSONObject;
begin
  Result := TJSONArray.Create;
  for X in A do
  begin
    O := TJSONObject.Create; Result.Add(O);
    O.Add('id', X.Id); O.Add('name', X.Name); if X.Contact <> '' then O.Add('contact', X.Contact);
  end;
end;

function TAIApprovalLog.ToJSON: TJSONObject;
var A: TJSONArray; O: TJSONObject; I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('need', NEEDS[FRules.Need]); Result.Add('approvers', PeopleToJSON(FRules.Approvers));
  Result.Add('quorum', FRules.Quorum); Result.Add('forms', FORMS[FRules.Forms]);
  Result.Add('developer_may_approve', FRules.DeveloperMay); Result.Add('on_change', CHANGES[FRules.Change]);
  Result.Add('days', FRules.Days); Result.Add('next', FNext);
  A := TJSONArray.Create; Result.Add('requests', A);
  for I := 0 to High(FRequests) do
  begin
    O := TJSONObject.Create; A.Add(O);
    O.Add('id', FRequests[I].Id); O.Add('version', FRequests[I].Version); O.Add('sha256', FRequests[I].Print);
    O.Add('by', FRequests[I].By); O.Add('sent_at', AIDateToISO(FRequests[I].SentAt));
    if FRequests[I].RemindedAt > 0 then O.Add('reminded_at', AIDateToISO(FRequests[I].RemindedAt));
    if FRequests[I].CancelledAt > 0 then
    begin O.Add('cancelled_at', AIDateToISO(FRequests[I].CancelledAt)); O.Add('cancel_reason', FRequests[I].CancelReason); end;
    O.Add('approvers', PeopleToJSON(FRequests[I].Approvers));
  end;
  A := TJSONArray.Create; Result.Add('answers', A);
  for I := 0 to High(FAnswers) do
  begin
    O := TJSONObject.Create; A.Add(O);
    O.Add('approver', FAnswers[I].Approver); O.Add('name', FAnswers[I].Name); O.Add('contact', FAnswers[I].Contact);
    O.Add('version', FAnswers[I].Version); O.Add('sha256', FAnswers[I].Print);
    O.Add('decision', DECISIONS[FAnswers[I].Decision]); O.Add('reason', FAnswers[I].Reason);
    O.Add('form', FORM_NAMES[FAnswers[I].Form]); O.Add('reported_by', FAnswers[I].By); O.Add('through', FAnswers[I].Through);
    if FAnswers[I].Proof <> '' then begin O.Add('proof', FAnswers[I].Proof); O.Add('proof_sha256', FAnswers[I].ProofHash); end;
    O.Add('at', AIDateToISO(FAnswers[I].At)); O.Add('recorded_at', AIDateToISO(FAnswers[I].RecordedAt));
  end;
  if FCarried <> nil then
  begin
    A := TJSONArray.Create; Result.Add('carried', A);
    for I := 0 to High(FCarried) do
    begin
      O := TJSONObject.Create; A.Add(O);
      O.Add('from', FCarried[I].FromVersion); O.Add('to', FCarried[I].ToVersion); O.Add('sha256', FCarried[I].Print); O.Add('at', AIDateToISO(FCarried[I].At));
    end;
  end;
  A := TJSONArray.Create; Result.Add('events', A);
  for I := 0 to High(FEvents) do
  begin
    O := TJSONObject.Create; A.Add(O);
    O.Add('at', AIDateToISO(FEvents[I].At)); O.Add('by', FEvents[I].By); O.Add('kind', FEvents[I].Kind);
    O.Add('from', FEvents[I].FromText); O.Add('to', FEvents[I].ToText);
  end;
end;

procedure TAIApprovalLog.LoadJSON(O: TJSONObject);
var L: TAIApprovalLog; A: TJSONArray; X: TJSONObject; I: Integer;

  function Pick(Z: TJSONObject; const AKey: string; const Names: array of string): Integer;
  var V: string;
  begin
    V := AIJSONStr(Z, AKey);
    for Result := 0 to High(Names) do if V = Names[Result] then Exit;
    raise EAIJSONFormat.CreateFmt('%s desconhecido "%s"', [AKey, V]);
  end;
  function Item(Z: TJSONArray; K: Integer; const AWhere: string): TJSONObject;
  begin
    if not (Z.Items[K] is TJSONObject) then raise EAIJSONFormat.CreateFmt('%s %d invalido', [AWhere, K + 1]);
    Result := TJSONObject(Z.Items[K]);
  end;
  function Size(Z: TJSONArray): Integer;
  begin if Z = nil then Result := 0 else Result := Z.Count; end;
  function People(Z: TJSONObject): TAIApprovers;
  var B: TJSONArray; K: Integer;
  begin
    Result := nil; B := AIJSONArr(Z, 'approvers'); SetLength(Result, Size(B));
    for K := 0 to High(Result) do
    begin
      Result[K].Id := AIJSONStr(Item(B, K, 'aprovador'), 'id'); Result[K].Name := AIJSONStr(Item(B, K, 'aprovador'), 'name');
      Result[K].Contact := AIJSONStr(Item(B, K, 'aprovador'), 'contact');
      if (Result[K].Id = '') or (Trim(Result[K].Name) = '') then raise EAIJSONFormat.CreateFmt('aprovador %d sem id ou nome', [K + 1]);
    end;
  end;

begin
  if O = nil then begin Clear; Exit; end;
  L := TAIApprovalLog.Create;
  try
    L.FRules.Need := TAIApprovalNeed(Pick(O, 'need', NEEDS)); L.FRules.Approvers := People(O);
    L.FRules.Quorum := AIJSONInt64(O, 'quorum', 0); L.FRules.Forms := TAIApprovalForms(Pick(O, 'forms', FORMS));
    L.FRules.DeveloperMay := AIJSONBool(O, 'developer_may_approve', False); L.FRules.Change := TAIApprovalChange(Pick(O, 'on_change', CHANGES));
    L.FRules.Days := AIJSONInt64(O, 'days', 0); L.FNext := AIJSONInt64(O, 'next', 1);
    if (L.FRules.Quorum < 0) or (L.FRules.Days < 0) then raise EAIJSONFormat.Create('quantidade ou prazo invalido');
    A := AIJSONArr(O, 'requests'); SetLength(L.FRequests, Size(A));
    for I := 0 to High(L.FRequests) do
    begin
      X := Item(A, I, 'pedido');
      with L.FRequests[I] do
      begin
        Id := AIJSONStr(X, 'id'); Version := AIJSONInt64(X, 'version', 0); Print := AIJSONStr(X, 'sha256'); By := AIJSONStr(X, 'by');
        SentAt := AIJSONDate(X, 'sent_at'); RemindedAt := AIJSONDate(X, 'reminded_at'); CancelledAt := AIJSONDate(X, 'cancelled_at');
        CancelReason := AIJSONStr(X, 'cancel_reason'); Approvers := People(X);
        if (Id = '') or (Version < 1) or (Print = '') or (SentAt <= 0) then raise EAIJSONFormat.CreateFmt('pedido %d incompleto', [I + 1]);
        if (CancelledAt <= 0) and (I < High(L.FRequests)) then raise EAIJSONFormat.CreateFmt('pedido %s aberto no meio', [Id]);
      end;
    end;
    A := AIJSONArr(O, 'answers'); SetLength(L.FAnswers, Size(A));
    for I := 0 to High(L.FAnswers) do
    begin
      X := Item(A, I, 'resposta');
      with L.FAnswers[I] do
      begin
        Approver := AIJSONStr(X, 'approver'); Name := AIJSONStr(X, 'name'); Contact := AIJSONStr(X, 'contact');
        Version := AIJSONInt64(X, 'version', 0); Print := AIJSONStr(X, 'sha256');
        Decision := TAIApprovalDecision(Pick(X, 'decision', DECISIONS)); Reason := AIJSONStr(X, 'reason');
        Form := TAIApprovalForm(Pick(X, 'form', FORM_NAMES)); By := AIJSONStr(X, 'reported_by'); Through := AIJSONStr(X, 'through');
        Proof := AIJSONStr(X, 'proof'); ProofHash := AIJSONStr(X, 'proof_sha256');
        At := AIJSONDate(X, 'at'); RecordedAt := AIJSONDate(X, 'recorded_at');
        if (Approver = '') or (Version < 1) or (Print = '') or ((Form = aafReported) and (By = '')) then
          raise EAIJSONFormat.CreateFmt('resposta %d incompleta', [I + 1]);
      end;
    end;
    A := AIJSONArr(O, 'carried'); SetLength(L.FCarried, Size(A));
    for I := 0 to High(L.FCarried) do
    begin
      X := Item(A, I, 'aprovacao mantida');
      L.FCarried[I].FromVersion := AIJSONInt64(X, 'from', 0); L.FCarried[I].ToVersion := AIJSONInt64(X, 'to', 0);
      L.FCarried[I].Print := AIJSONStr(X, 'sha256'); L.FCarried[I].At := AIJSONDate(X, 'at');
      if (L.FCarried[I].Print = '') or (L.FCarried[I].ToVersion <= L.FCarried[I].FromVersion) then raise EAIJSONFormat.CreateFmt('aprovacao mantida %d invalida', [I + 1]);
    end;
    A := AIJSONArr(O, 'events'); SetLength(L.FEvents, Size(A));
    for I := 0 to High(L.FEvents) do
    begin
      X := Item(A, I, 'evento');
      L.FEvents[I].At := AIJSONDate(X, 'at'); L.FEvents[I].By := AIJSONStr(X, 'by'); L.FEvents[I].Kind := AIJSONStr(X, 'kind');
      L.FEvents[I].FromText := AIJSONStr(X, 'from'); L.FEvents[I].ToText := AIJSONStr(X, 'to');
    end;
    FRules := L.FRules; FRequests := L.FRequests; FAnswers := L.FAnswers; FCarried := L.FCarried; FEvents := L.FEvents; FNext := L.FNext;
  finally
    L.Free;
  end;
end;

end.

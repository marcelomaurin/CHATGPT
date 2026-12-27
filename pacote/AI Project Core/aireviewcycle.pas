unit aireviewcycle;

{ AI Project Core - ciclos de revisao em cascata.

  Um ciclo nasce de um motivo (por exemplo, uma duvida resolvida), registra a
  conferencia de cada item (um ID livre) e termina com a aprovacao de alguem.
  So ha um ciclo ativo; abrir outro encerra o anterior como substituido, com o
  que ja tinha sido conferido. Nada e apagado.

  Cada item pode trazer uma proposta: o impacto e as mudancas, campo a campo,
  com o valor de antes e o de depois. A proposta nao vale nada ate alguem decidir
  (Decide), e a decisao diz se foi aceita, mudada ou recusada. Este registro nao
  aplica mudanca nenhuma: quem usa aplica, na hora que quiser.

  A lista do que precisa ser conferido, e em que ordem, vem de quem usa: este
  registro guarda so o que foi feito. So FCL, sem tela. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson, aijsonutils;

type
  { nenhum efeito; precisa de ajuste; o resultado anterior nao vale mais }
  TAIReviewImpact = (ariNone, ariAdjust, ariInvalid);
  TAIReviewState = (arsActive, arsApproved, arsReplaced);

  TAIReviewDecision = (ardNone, ardAccepted, ardEdited, ardRefused);

  { Field e o que muda; Name, qual deles, quando ha mais de um }
  TAIReviewChange = record
    Field, Name, OldValue, NewValue, UnitName: string;
  end;
  TAIReviewChanges = array of TAIReviewChange;

  TAIReviewItem = record
    Ref: string;
    Impact: TAIReviewImpact;
    Note: string;                   // o motivo
    CheckedAt: TDateTime;
    Decision: TAIReviewDecision;
    Answer: string;                 // o que a pessoa disse ao decidir
    By: string;                     // quem propos ou quem decidiu
    Changes: TAIReviewChanges;
  end;
  TAIReviewItems = array of TAIReviewItem;

  TAIReviewCycle = record
    Id: string;
    Reason: string;
    FromRevision, ToRevision: string;
    State: TAIReviewState;
    StartedAt, ClosedAt: TDateTime;
    ApprovedBy: string;
    Snapshot: string;       // copia do que valia antes, no formato de quem usa
    Items: TAIReviewItems;
    Proposals: TAIReviewItems;      // esperando ou ja decididas
  end;

  TAIReviewLog = class
  private
    FCycles: array of TAIReviewCycle;
    function GetCount: Integer;
    function GetCycle(I: Integer): TAIReviewCycle;
  public
    procedure Clear;
    function Start(const AReason, AFromRevision, AToRevision: string; AWhen: TDateTime;
      const ASnapshot: string = ''): string;
    { indice do ciclo ativo, ou -1 }
    function ActiveIndex: Integer;
    function Checked(const ARef: string): Boolean;
    function Check(const ARef: string; AImpact: TAIReviewImpact; const ANote: string;
      AWhen: TDateTime; out Err: string): Boolean;
    { guarda a proposta no lugar da anterior; False se o item ja foi decidido }
    function Propose(const AItem: TAIReviewItem): Boolean;
    function FindProposal(const ARef: string; out AItem: TAIReviewItem): Boolean;
    { confere o item com as mudancas dele. Mudada e recusada pedem Answer }
    function Decide(const AItem: TAIReviewItem; AWhen: TDateTime; out Err: string): Boolean;
    { desfaz a ultima conferencia do ciclo ativo; a proposta continua. '' = nenhuma }
    function Reopen: string;
    function Approve(const AApprovedBy: string; AWhen: TDateTime; out Err: string): Boolean;
    function ToJSON: TJSONArray;
    { nil limpa. Conteudo invalido levanta EAIJSONFormat e nao muda o registro }
    procedure LoadJSON(A: TJSONArray);
    property Count: Integer read GetCount;
    property Cycles[I: Integer]: TAIReviewCycle read GetCycle; default;
  end;

{ A -> B, Z -> AA, 9 -> 10; outro formato ganha ".1" }
function AINextRevision(const S: string): string;
function AIReviewChange(const AField, AName, AOld, ANew: string; const AUnit: string = ''): TAIReviewChange;

implementation

const
  IMPACT_NAMES: array[TAIReviewImpact] of string = ('none', 'adjust', 'invalid');
  DECISION_NAMES: array[TAIReviewDecision] of string = ('', 'accepted', 'edited', 'refused');
  STATE_NAMES: array[TAIReviewState] of string = ('active', 'approved', 'replaced');

function AINextRevision(const S: string): string;
var I, N: Integer;
begin
  Result := UpperCase(Trim(S));
  if Result = '' then Exit('A');
  if TryStrToInt(Result, N) and (N >= 0) and (N < MaxInt) then Exit(IntToStr(N + 1));
  for I := 1 to Length(Result) do
    if not (Result[I] in ['A'..'Z']) then Exit(Trim(S) + '.1');
  I := Length(Result);
  while (I > 0) and (Result[I] = 'Z') do
  begin
    Result[I] := 'A';
    Dec(I);
  end;
  if I = 0 then Result := 'A' + Result else Inc(Result[I]);
end;

function AIReviewChange(const AField, AName, AOld, ANew: string; const AUnit: string): TAIReviewChange;
begin
  Result.Field := AField; Result.Name := AName; Result.OldValue := AOld; Result.NewValue := ANew; Result.UnitName := AUnit;
end;

function TAIReviewLog.GetCount: Integer;
begin
  Result := Length(FCycles);
end;

function TAIReviewLog.GetCycle(I: Integer): TAIReviewCycle;
begin
  if (I < 0) or (I > High(FCycles)) then
    raise EListError.CreateFmt('indice de revisao invalido: %d', [I]);
  Result := FCycles[I];
end;

procedure TAIReviewLog.Clear;
begin
  FCycles := nil;
end;

function TAIReviewLog.ActiveIndex: Integer;
begin
  for Result := High(FCycles) downto 0 do
    if FCycles[Result].State = arsActive then Exit;
  Result := -1;
end;

function TAIReviewLog.Start(const AReason, AFromRevision, AToRevision: string; AWhen: TDateTime;
  const ASnapshot: string): string;
var I: Integer; C: TAIReviewCycle;
begin
  I := ActiveIndex;
  if I >= 0 then
  begin
    FCycles[I].State := arsReplaced;
    FCycles[I].ClosedAt := AWhen;
  end;
  C := Default(TAIReviewCycle);
  C.Id := Format('R-%.4d', [Length(FCycles) + 1]);
  C.Reason := Trim(AReason);
  C.FromRevision := AFromRevision;
  C.ToRevision := AToRevision;
  C.StartedAt := AWhen;
  C.Snapshot := ASnapshot;
  SetLength(FCycles, Length(FCycles) + 1);
  FCycles[High(FCycles)] := C;
  Result := C.Id;
end;

function TAIReviewLog.Checked(const ARef: string): Boolean;
var I, J: Integer;
begin
  Result := False;
  I := ActiveIndex;
  if I < 0 then Exit;
  for J := 0 to High(FCycles[I].Items) do
    if SameText(FCycles[I].Items[J].Ref, ARef) then Exit(True);
end;

function TAIReviewLog.Check(const ARef: string; AImpact: TAIReviewImpact; const ANote: string;
  AWhen: TDateTime; out Err: string): Boolean;
var It: TAIReviewItem;
begin
  It := Default(TAIReviewItem);
  It.Ref := ARef; It.Impact := AImpact; It.Note := ANote;
  Result := Decide(It, AWhen, Err);
end;

function TAIReviewLog.Decide(const AItem: TAIReviewItem; AWhen: TDateTime; out Err: string): Boolean;
var I, N: Integer;
begin
  Result := False;
  Err := '';
  I := ActiveIndex;
  if I < 0 then Err := 'não há revisão em andamento'
  else if Trim(AItem.Ref) = '' then Err := 'item sem identificação'
  else if Checked(AItem.Ref) then Err := AItem.Ref + ' já foi conferida nesta revisão'
  else if (Trim(AItem.Note) = '') and (Trim(AItem.Answer) = '') then Err := 'escreva o que foi conferido'
  else if (AItem.Decision = ardRefused) and (Trim(AItem.Answer) = '') then Err := 'escreva o motivo'
  else
  begin
    N := Length(FCycles[I].Items);
    SetLength(FCycles[I].Items, N + 1);
    FCycles[I].Items[N] := AItem;
    FCycles[I].Items[N].Changes := Copy(AItem.Changes);
    FCycles[I].Items[N].Ref := Trim(AItem.Ref);
    FCycles[I].Items[N].Note := Trim(AItem.Note);
    FCycles[I].Items[N].Answer := Trim(AItem.Answer);
    FCycles[I].Items[N].CheckedAt := AWhen;
    Result := True;
  end;
end;

function TAIReviewLog.Propose(const AItem: TAIReviewItem): Boolean;
var I, N: Integer;
begin
  I := ActiveIndex;
  Result := (I >= 0) and (Trim(AItem.Ref) <> '') and not Checked(AItem.Ref);
  if not Result then Exit;
  N := 0;
  while (N < Length(FCycles[I].Proposals)) and not SameText(FCycles[I].Proposals[N].Ref, AItem.Ref) do Inc(N);
  if N = Length(FCycles[I].Proposals) then SetLength(FCycles[I].Proposals, N + 1);
  FCycles[I].Proposals[N] := AItem;
  FCycles[I].Proposals[N].Changes := Copy(AItem.Changes);
end;

function TAIReviewLog.FindProposal(const ARef: string; out AItem: TAIReviewItem): Boolean;
var I, N: Integer;
begin
  Result := False;
  AItem := Default(TAIReviewItem);
  I := ActiveIndex;
  if I < 0 then Exit;
  for N := 0 to High(FCycles[I].Proposals) do
    if SameText(FCycles[I].Proposals[N].Ref, ARef) then begin AItem := FCycles[I].Proposals[N]; Exit(True); end;
end;

function TAIReviewLog.Reopen: string;
var I, N: Integer;
begin
  Result := '';
  I := ActiveIndex;
  if I < 0 then Exit;
  N := High(FCycles[I].Items);
  if N < 0 then Exit;
  Result := FCycles[I].Items[N].Ref;
  SetLength(FCycles[I].Items, N);
end;

function TAIReviewLog.Approve(const AApprovedBy: string; AWhen: TDateTime; out Err: string): Boolean;
var I: Integer;
begin
  Result := False;
  Err := '';
  I := ActiveIndex;
  if I < 0 then Err := 'não há revisão em andamento'
  else if Trim(AApprovedBy) = '' then Err := 'informe quem aprovou a revisão'
  else
  begin
    FCycles[I].State := arsApproved;
    FCycles[I].ApprovedBy := Trim(AApprovedBy);
    FCycles[I].ClosedAt := AWhen;
    Result := True;
  end;
end;

function TAIReviewLog.ToJSON: TJSONArray;
var I: Integer; O: TJSONObject;

  { o que nao existe nao e gravado: registro antigo sai igual ao que entrou }
  function List(const A: TAIReviewItems; AProposal: Boolean): TJSONArray;
  var J, K: Integer; It, C: TJSONObject; B: TJSONArray;
  begin
    Result := TJSONArray.Create;
    for J := 0 to High(A) do
    begin
      It := TJSONObject.Create;
      It.Add('ref', A[J].Ref);
      It.Add('impact', IMPACT_NAMES[A[J].Impact]);
      It.Add('note', A[J].Note);
      if not AProposal then It.Add('checked_at', AIDateToISO(A[J].CheckedAt));
      if A[J].Decision <> ardNone then It.Add('decision', DECISION_NAMES[A[J].Decision]);
      if A[J].Answer <> '' then It.Add('answer', A[J].Answer);
      if A[J].By <> '' then It.Add('by', A[J].By);
      if Length(A[J].Changes) > 0 then
      begin
        B := TJSONArray.Create;
        It.Add('changes', B);
        for K := 0 to High(A[J].Changes) do
        begin
          C := TJSONObject.Create;
          C.Add('field', A[J].Changes[K].Field);
          if A[J].Changes[K].Name <> '' then C.Add('name', A[J].Changes[K].Name);
          C.Add('old', A[J].Changes[K].OldValue);
          C.Add('new', A[J].Changes[K].NewValue);
          if A[J].Changes[K].UnitName <> '' then C.Add('unit', A[J].Changes[K].UnitName);
          B.Add(C);
        end;
      end;
      Result.Add(It);
    end;
  end;

begin
  Result := TJSONArray.Create;
  for I := 0 to High(FCycles) do
  begin
    O := TJSONObject.Create;
    O.Add('id', FCycles[I].Id);
    O.Add('reason', FCycles[I].Reason);
    O.Add('from_revision', FCycles[I].FromRevision);
    O.Add('to_revision', FCycles[I].ToRevision);
    O.Add('state', STATE_NAMES[FCycles[I].State]);
    O.Add('started_at', AIDateToISO(FCycles[I].StartedAt));
    O.Add('closed_at', AIDateToISO(FCycles[I].ClosedAt));
    O.Add('approved_by', FCycles[I].ApprovedBy);
    if FCycles[I].Snapshot <> '' then O.Add('snapshot', FCycles[I].Snapshot);
    O.Add('items', List(FCycles[I].Items, False));
    if Length(FCycles[I].Proposals) > 0 then O.Add('proposals', List(FCycles[I].Proposals, True));
    Result.Add(O);
  end;
end;

procedure TAIReviewLog.LoadJSON(A: TJSONArray);
var
  L: array of TAIReviewCycle;
  I, Active: Integer;
  O: TJSONObject;
  S: string;
  St: TAIReviewState;
  Found: Boolean;

  function ReadItems(const AId, AKey: string): TAIReviewItems;
  var Arr, B: TJSONArray; J, K: Integer; It, C: TJSONObject; Im: TAIReviewImpact; De: TAIReviewDecision;
  begin
    Result := nil;
    Arr := AIJSONArr(O, AKey);
    if Arr = nil then Exit;
    SetLength(Result, Arr.Count);
    for J := 0 to Arr.Count - 1 do
    begin
      if not (Arr.Items[J] is TJSONObject) then
        raise EAIJSONFormat.CreateFmt('%s: item %d invalido', [AId, J + 1]);
      It := TJSONObject(Arr.Items[J]);
      Result[J] := Default(TAIReviewItem);
      Result[J].Ref := AIJSONStr(It, 'ref');
      S := AIJSONStr(It, 'impact');
      Found := False;
      for Im := Low(Im) to High(Im) do
        if S = IMPACT_NAMES[Im] then begin Result[J].Impact := Im; Found := True; end;
      if not Found then
        raise EAIJSONFormat.CreateFmt('%s: impacto desconhecido "%s"', [AId, S]);
      S := AIJSONStr(It, 'decision');
      Found := False;
      for De := Low(De) to High(De) do
        if S = DECISION_NAMES[De] then begin Result[J].Decision := De; Found := True; end;
      if not Found then
        raise EAIJSONFormat.CreateFmt('%s: decisao desconhecida "%s"', [AId, S]);
      Result[J].Note := AIJSONStr(It, 'note');
      Result[J].Answer := AIJSONStr(It, 'answer');
      Result[J].By := AIJSONStr(It, 'by');
      Result[J].CheckedAt := AIJSONDate(It, 'checked_at');
      B := AIJSONArr(It, 'changes');
      if B = nil then Continue;
      SetLength(Result[J].Changes, B.Count);
      for K := 0 to B.Count - 1 do
      begin
        if not (B.Items[K] is TJSONObject) then
          raise EAIJSONFormat.CreateFmt('%s: mudanca %d invalida', [AId, K + 1]);
        C := TJSONObject(B.Items[K]);
        if AIJSONStr(C, 'field') = '' then
          raise EAIJSONFormat.CreateFmt('%s: mudanca %d sem campo', [AId, K + 1]);
        Result[J].Changes[K] := AIReviewChange(AIJSONStr(C, 'field'), AIJSONStr(C, 'name'), AIJSONStr(C, 'old'), AIJSONStr(C, 'new'), AIJSONStr(C, 'unit'));
      end;
    end;
  end;

begin
  L := nil;
  Active := 0;
  if A <> nil then
  begin
    SetLength(L, A.Count);
    for I := 0 to A.Count - 1 do
    begin
      if not (A.Items[I] is TJSONObject) then
        raise EAIJSONFormat.CreateFmt('revisao %d invalida', [I + 1]);
      O := TJSONObject(A.Items[I]);
      L[I] := Default(TAIReviewCycle);
      L[I].Id := AIJSONStr(O, 'id');
      if L[I].Id = '' then raise EAIJSONFormat.CreateFmt('revisao %d sem id', [I + 1]);
      S := AIJSONStr(O, 'state');
      Found := False;
      for St := Low(St) to High(St) do
        if S = STATE_NAMES[St] then begin L[I].State := St; Found := True; end;
      if not Found then
        raise EAIJSONFormat.CreateFmt('%s: estado de revisao desconhecido "%s"', [L[I].Id, S]);
      if L[I].State = arsActive then Inc(Active);
      if Active > 1 then raise EAIJSONFormat.Create('mais de uma revisao ativa');
      L[I].Reason := AIJSONStr(O, 'reason');
      L[I].FromRevision := AIJSONStr(O, 'from_revision');
      L[I].ToRevision := AIJSONStr(O, 'to_revision');
      L[I].StartedAt := AIJSONDate(O, 'started_at');
      L[I].ClosedAt := AIJSONDate(O, 'closed_at');
      L[I].ApprovedBy := AIJSONStr(O, 'approved_by');
      L[I].Snapshot := AIJSONStr(O, 'snapshot');
      if (L[I].State = arsApproved) and (Trim(L[I].ApprovedBy) = '') then
        raise EAIJSONFormat.Create(L[I].Id + ': aprovada sem aprovador');
      L[I].Items := ReadItems(L[I].Id, 'items');
      L[I].Proposals := ReadItems(L[I].Id, 'proposals');
    end;
  end;
  SetLength(FCycles, Length(L));
  for I := 0 to High(L) do FCycles[I] := L[I];
end;

end.

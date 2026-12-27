unit aireviewcycle;

{ AI Project Core - ciclos de revisao em cascata.

  Um ciclo nasce de um motivo (por exemplo, uma duvida resolvida), registra a
  conferencia de cada item (um ID livre) e termina com a aprovacao de alguem.
  So ha um ciclo ativo; abrir outro encerra o anterior como substituido, com o
  que ja tinha sido conferido. Nada e apagado.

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

  TAIReviewItem = record
    Ref: string;
    Impact: TAIReviewImpact;
    Note: string;
    CheckedAt: TDateTime;
  end;

  TAIReviewCycle = record
    Id: string;
    Reason: string;
    FromRevision, ToRevision: string;
    State: TAIReviewState;
    StartedAt, ClosedAt: TDateTime;
    ApprovedBy: string;
    Snapshot: string;       // copia do que valia antes, no formato de quem usa
    Items: array of TAIReviewItem;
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
    function Approve(const AApprovedBy: string; AWhen: TDateTime; out Err: string): Boolean;
    function ToJSON: TJSONArray;
    { nil limpa. Conteudo invalido levanta EAIJSONFormat e nao muda o registro }
    procedure LoadJSON(A: TJSONArray);
    property Count: Integer read GetCount;
    property Cycles[I: Integer]: TAIReviewCycle read GetCycle; default;
  end;

{ A -> B, Z -> AA, 9 -> 10; outro formato ganha ".1" }
function AINextRevision(const S: string): string;

implementation

const
  IMPACT_NAMES: array[TAIReviewImpact] of string = ('none', 'adjust', 'invalid');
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
var I, N: Integer;
begin
  Result := False;
  Err := '';
  I := ActiveIndex;
  if I < 0 then Err := 'não há revisão em andamento'
  else if Trim(ARef) = '' then Err := 'item sem identificação'
  else if Checked(ARef) then Err := ARef + ' já foi conferida nesta revisão'
  else if Trim(ANote) = '' then Err := 'escreva o que foi conferido'
  else
  begin
    N := Length(FCycles[I].Items);
    SetLength(FCycles[I].Items, N + 1);
    FCycles[I].Items[N].Ref := Trim(ARef);
    FCycles[I].Items[N].Impact := AImpact;
    FCycles[I].Items[N].Note := Trim(ANote);
    FCycles[I].Items[N].CheckedAt := AWhen;
    Result := True;
  end;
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
var I, J: Integer; O, It: TJSONObject; L: TJSONArray;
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
    L := TJSONArray.Create;
    for J := 0 to High(FCycles[I].Items) do
    begin
      It := TJSONObject.Create;
      It.Add('ref', FCycles[I].Items[J].Ref);
      It.Add('impact', IMPACT_NAMES[FCycles[I].Items[J].Impact]);
      It.Add('note', FCycles[I].Items[J].Note);
      It.Add('checked_at', AIDateToISO(FCycles[I].Items[J].CheckedAt));
      L.Add(It);
    end;
    O.Add('items', L);
    Result.Add(O);
  end;
end;

procedure TAIReviewLog.LoadJSON(A: TJSONArray);
var
  L: array of TAIReviewCycle;
  I, J, Active: Integer;
  O, It: TJSONObject;
  Arr: TJSONArray;
  S: string;
  St: TAIReviewState;
  Im: TAIReviewImpact;
  Found: Boolean;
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
      Arr := AIJSONArr(O, 'items');
      if Arr = nil then Continue;
      SetLength(L[I].Items, Arr.Count);
      for J := 0 to Arr.Count - 1 do
      begin
        if not (Arr.Items[J] is TJSONObject) then
          raise EAIJSONFormat.CreateFmt('%s: item %d invalido', [L[I].Id, J + 1]);
        It := TJSONObject(Arr.Items[J]);
        L[I].Items[J].Ref := AIJSONStr(It, 'ref');
        S := AIJSONStr(It, 'impact');
        Found := False;
        for Im := Low(Im) to High(Im) do
          if S = IMPACT_NAMES[Im] then begin L[I].Items[J].Impact := Im; Found := True; end;
        if not Found then
          raise EAIJSONFormat.CreateFmt('%s: impacto desconhecido "%s"', [L[I].Id, S]);
        L[I].Items[J].Note := AIJSONStr(It, 'note');
        L[I].Items[J].CheckedAt := AIJSONDate(It, 'checked_at');
      end;
    end;
  end;
  SetLength(FCycles, Length(L));
  for I := 0 to High(L) do FCycles[I] := L[I];
end;

end.

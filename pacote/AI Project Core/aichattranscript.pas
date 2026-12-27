unit aichattranscript;

{ AI Project Core - conversa guardada entre uma pessoa e um assistente.
  Guarda quem falou, o texto e a hora; devolve o trecho final para mandar de
  novo ao modelo sem passar de um tamanho. So FCL, sem tela e sem rede. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson, aijsonutils;

type
  TAIChatRole = (acrUser, acrAssistant);

  TAIChatEntry = record
    Role: TAIChatRole;
    Text: string;
    At: TDateTime;
  end;

  TAIChatTranscript = class
  private
    FItems: array of TAIChatEntry;
    function GetCount: Integer;
    function GetItem(I: Integer): TAIChatEntry;
  public
    procedure Clear;
    function Add(ARole: TAIChatRole; const AText: string; AWhen: TDateTime): Boolean;
    { indice da primeira fala do trecho final que cabe em AMaxBytes; a ultima
      fala sempre entra }
    function RecentStart(AMaxBytes: Integer): Integer;
    { [{"role":"user","text":"..."}] do trecho final }
    function RecentJSON(AMaxBytes: Integer): TJSONArray;
    function ToJSON: TJSONArray;
    { nil limpa. Conteudo invalido levanta EAIJSONFormat e nao muda a conversa }
    procedure LoadJSON(A: TJSONArray);
    property Count: Integer read GetCount;
    property Items[I: Integer]: TAIChatEntry read GetItem; default;
  end;

implementation

const
  ROLE_NAMES: array[TAIChatRole] of string = ('user', 'assistant');

function TAIChatTranscript.GetCount: Integer;
begin
  Result := Length(FItems);
end;

function TAIChatTranscript.GetItem(I: Integer): TAIChatEntry;
begin
  if (I < 0) or (I > High(FItems)) then
    raise EListError.CreateFmt('indice de fala invalido: %d', [I]);
  Result := FItems[I];
end;

procedure TAIChatTranscript.Clear;
begin
  FItems := nil;
end;

function TAIChatTranscript.Add(ARole: TAIChatRole; const AText: string; AWhen: TDateTime): Boolean;
begin
  Result := Trim(AText) <> '';
  if not Result then Exit;
  SetLength(FItems, Length(FItems) + 1);
  FItems[High(FItems)].Role := ARole;
  FItems[High(FItems)].Text := Trim(AText);
  FItems[High(FItems)].At := AWhen;
end;

function TAIChatTranscript.RecentStart(AMaxBytes: Integer): Integer;
var Total: Integer;
begin
  Result := Length(FItems);
  Total := 0;
  while Result > 0 do
  begin
    Inc(Total, Length(FItems[Result - 1].Text));
    if (Total > AMaxBytes) and (Result < Length(FItems)) then Exit;
    Dec(Result);
  end;
end;

function TAIChatTranscript.RecentJSON(AMaxBytes: Integer): TJSONArray;
var I: Integer; O: TJSONObject;
begin
  Result := TJSONArray.Create;
  for I := RecentStart(AMaxBytes) to High(FItems) do
  begin
    O := TJSONObject.Create;
    O.Add('role', ROLE_NAMES[FItems[I].Role]);
    O.Add('text', FItems[I].Text);
    Result.Add(O);
  end;
end;

function TAIChatTranscript.ToJSON: TJSONArray;
var I: Integer; O: TJSONObject;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(FItems) do
  begin
    O := TJSONObject.Create;
    O.Add('role', ROLE_NAMES[FItems[I].Role]);
    O.Add('text', FItems[I].Text);
    O.Add('at', AIDateToISO(FItems[I].At));
    Result.Add(O);
  end;
end;

procedure TAIChatTranscript.LoadJSON(A: TJSONArray);
var L: array of TAIChatEntry; I: Integer; O: TJSONObject; S: string;
begin
  L := nil;
  if A <> nil then
  begin
    SetLength(L, A.Count);
    for I := 0 to A.Count - 1 do
    begin
      if not (A.Items[I] is TJSONObject) then
        raise EAIJSONFormat.CreateFmt('fala %d invalida', [I + 1]);
      O := TJSONObject(A.Items[I]);
      S := AIJSONStr(O, 'role');
      if S = ROLE_NAMES[acrUser] then L[I].Role := acrUser
      else if S = ROLE_NAMES[acrAssistant] then L[I].Role := acrAssistant
      else raise EAIJSONFormat.CreateFmt('fala %d: papel desconhecido "%s"', [I + 1, S]);
      L[I].Text := AIJSONStr(O, 'text');
      L[I].At := AIJSONDate(O, 'at');
    end;
  end;
  SetLength(FItems, Length(L));
  for I := 0 to High(L) do FItems[I] := L[I];
end;

end.

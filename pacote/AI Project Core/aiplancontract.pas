unit aiplancontract;
{$mode objfpc}{$H+}
interface
uses Classes, SysUtils, fpjson;
type EAIPlanContract = class(Exception);
function AIPlanString(O: TJSONObject; const Key: string; AllowEmpty: Boolean = False): string;
function AIPlanArray(O: TJSONObject; const Key: string): TJSONArray;
function AIPlanObject(O: TJSONObject; const Key: string): TJSONObject;
function AIPlanItem(A: TJSONArray; Index: Integer): TJSONObject;
function AIPlanBoolean(O: TJSONObject; const Key: string): Boolean;
function AIParsePlanEnvelope(const Text, FormatName: string; MaxTasks: Integer = 500): TJSONObject;
implementation
uses jsonparser;
function AIPlanString(O: TJSONObject; const Key: string; AllowEmpty: Boolean): string;
var D: TJSONData;
begin
  D := O.Find(Key);
  if (D = nil) or (D.JSONType <> jtString) then raise EAIPlanContract.Create('Campo textual obrigatorio: ' + Key);
  Result := Trim(D.AsString);
  if not AllowEmpty and (Result = '') then raise EAIPlanContract.Create('Campo vazio: ' + Key);
end;
function AIPlanArray(O: TJSONObject; const Key: string): TJSONArray;
var D: TJSONData;
begin
  D := O.Find(Key);
  if not (D is TJSONArray) then raise EAIPlanContract.Create('Lista obrigatoria: ' + Key);
  Result := TJSONArray(D);
end;
function AIPlanObject(O: TJSONObject; const Key: string): TJSONObject;
var D: TJSONData;
begin
  D := O.Find(Key);
  if not (D is TJSONObject) then raise EAIPlanContract.Create('Objeto obrigatorio: ' + Key);
  Result := TJSONObject(D);
end;
function AIPlanItem(A: TJSONArray; Index: Integer): TJSONObject;
begin
  if not (A.Items[Index] is TJSONObject) then raise EAIPlanContract.CreateFmt('Item %d deve ser objeto', [Index+1]);
  Result := A.Objects[Index];
end;
function AIPlanBoolean(O: TJSONObject; const Key: string): Boolean;
var D: TJSONData;
begin
  D := O.Find(Key);
  if (D = nil) or (D.JSONType <> jtBoolean) then raise EAIPlanContract.Create('Campo booleano obrigatorio: ' + Key);
  Result := D.AsBoolean;
end;
function AIParsePlanEnvelope(const Text, FormatName: string; MaxTasks: Integer): TJSONObject;
var D, V: TJSONData; O, Item: TJSONObject; A, Links: TJSONArray; Ids: TStringList; I: Integer; Ref: string;
begin
  Result := nil;
  if Length(Text) > 4*1024*1024 then raise EAIPlanContract.Create('Plano demasiado grande');
  D := GetJSON(Text, True);
  try
    if not (D is TJSONObject) then raise EAIPlanContract.Create('Plano deve ser objeto JSON');
    O := TJSONObject(D);
    if AIPlanString(O,'format') <> FormatName then raise EAIPlanContract.Create('Formato de plano incorreto');
    V := O.Find('schema_version');
    if (V = nil) or (V.JSONType <> jtNumber) or (V.AsString <> '1') then
      raise EAIPlanContract.Create('Versao do plano nao suportada');
    A := AIPlanArray(O,'tasks'); Links := AIPlanArray(O,'links');
    if (A.Count < 1) or (A.Count > MaxTasks) or (Links.Count > MaxTasks*MaxTasks) then
      raise EAIPlanContract.Create('Limites de tarefas ou vinculos excedidos');
    Ids := TStringList.Create;
    try
      Ids.CaseSensitive := False;
      for I := 0 to A.Count-1 do
      begin
        Item := AIPlanItem(A,I); Ref := AIPlanString(Item,'ref');
        if Ids.IndexOf(Ref) >= 0 then raise EAIPlanContract.Create('Referencia repetida: '+Ref);
        Ids.Add(Ref);
        AIPlanString(Item,'name'); AIPlanString(Item,'short'); AIPlanString(Item,'long',True);
      end;
      for I := 0 to A.Count-1 do
      begin
        Ref := AIPlanString(A.Objects[I],'parent_ref',True);
        if (Ref <> '') and (Ids.IndexOf(Ref) < 0) then raise EAIPlanContract.Create('Pai inexistente: '+Ref);
      end;
      for I := 0 to Links.Count-1 do
      begin
        Item := AIPlanItem(Links,I);
        if (Ids.IndexOf(AIPlanString(Item,'from_ref')) < 0) or (Ids.IndexOf(AIPlanString(Item,'to_ref')) < 0) then
          raise EAIPlanContract.Create('Vinculo com referencia desconhecida');
      end;
    finally Ids.Free; end;
    Result := O; D := nil;
  finally D.Free; end;
end;
end.

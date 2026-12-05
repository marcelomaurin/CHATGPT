unit NeuroGraphPaths;

{ Localiza a pasta raiz do NeuroGraph sem caminhos fixos de maquina.

  Ordem de busca:
    1. variavel de ambiente NEUROGRAPH_ROOT;
    2. pasta do executavel e ate 4 niveis acima;
    3. pasta atual e ate 4 niveis acima.
  A raiz e a primeira pasta que contem "experiments" e "treino". }

{$mode ObjFPC}{$H+}

interface

uses
  SysUtils;

{ Raiz do NeuroGraph, com separador no fim; '' se nao encontrada. }
function NeuroGraphRoot: string;

{ Caminho absoluto dentro da raiz. ARelative usa '/' como separador. }
function NGPath(const ARelative: string): string;

implementation

function IsNeuroGraphRoot(const ADir: string): Boolean;
begin
  Result := DirectoryExists(IncludeTrailingPathDelimiter(ADir) + 'experiments') and
    DirectoryExists(IncludeTrailingPathDelimiter(ADir) + 'treino');
end;

function SearchUpwards(const AStart: string): string;
var
  LDir, LParent: string;
  I: Integer;
begin
  Result := '';
  if AStart = '' then
    Exit;
  LDir := ExcludeTrailingPathDelimiter(ExpandFileName(AStart));
  for I := 0 to 4 do
  begin
    if IsNeuroGraphRoot(LDir) then
      Exit(IncludeTrailingPathDelimiter(LDir));
    LParent := ExcludeTrailingPathDelimiter(ExtractFileDir(LDir));
    if (LParent = '') or (LParent = LDir) then
      Break;
    LDir := LParent;
  end;
end;

var
  CachedRoot: string = '';
  RootResolved: Boolean = False;

function NeuroGraphRoot: string;
var
  LEnv: string;
begin
  if RootResolved then
    Exit(CachedRoot);
  LEnv := Trim(GetEnvironmentVariable('NEUROGRAPH_ROOT'));
  if (LEnv <> '') and IsNeuroGraphRoot(LEnv) then
    CachedRoot := IncludeTrailingPathDelimiter(ExpandFileName(LEnv))
  else
  begin
    CachedRoot := SearchUpwards(ExtractFilePath(ParamStr(0)));
    if CachedRoot = '' then
      CachedRoot := SearchUpwards(GetCurrentDir);
  end;
  RootResolved := True;
  Result := CachedRoot;
end;

function NGPath(const ARelative: string): string;
begin
  Result := NeuroGraphRoot + StringReplace(ARelative, '/', PathDelim, [rfReplaceAll]);
end;

end.

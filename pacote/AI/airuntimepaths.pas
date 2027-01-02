unit airuntimepaths;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, IniFiles, aiplatform;

type
  TAIRuntimeInfo = record
    RuntimeRoot: string;
    PythonPath: string;
    PythonLibrary: string;
    WorkerRoot: string;
    LibraryPath: string;
    PackagePath: string;
    PlatformName: string;
    ArchitectureName: string;
    LegacyWindows: Boolean;
  end;

function AIGetRuntimeFolderName: string;
function AIGetDefaultRuntimeRoot: string;
function AIGetRuntimeIniName: string;
function AIResolveWorkerPath(const ARuntimeRoot, AWorkerFile: string): string;
function AIResolvePythonExecutable(const ARuntimeRoot: string): string;
function AIResolvePythonLibrary(const ARuntimeRoot: string): string;
function AIResolveLibDataChannel(const ABaseDir: string = ''): string;
function AIResolveOpenSSLDirectory(const ABaseDir: string = ''): string;
function AIResolveOpenSSLLibraries(const ABaseDir: string; out ASSLLib, ACryptoLib: string): Boolean;
function AIEnsureOpenSSLRuntimeLoaded(const ABaseDir: string = ''): Boolean;
function AILoadRuntimeInfo(const AIniFile: string; out AInfo: TAIRuntimeInfo; out AError: string): Boolean;
procedure AIFillDefaultRuntimeInfo(out AInfo: TAIRuntimeInfo);

implementation

uses
  {$IFDEF MSWINDOWS}Windows,{$ENDIF}
  openssl;

{$IFDEF MSWINDOWS}
function SetDllDirectoryW(lpPathName: PWideChar): BOOL; stdcall; external 'kernel32.dll' name 'SetDllDirectoryW';
{$ENDIF}

function AIGetRuntimeFolderName: string;
begin
  Result := AIOSName + '-' + AIArchitectureName;
end;

function AIGetDefaultRuntimeRoot: string;
var
  AppDir: string;
begin
  AppDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  Result := AICombinePath(AppDir, 'runtime' + DirectorySeparator + AIGetRuntimeFolderName);
end;

function AIGetRuntimeIniName: string;
begin
  Result := AICombinePath(ExtractFilePath(ParamStr(0)), 'chatgpt_ai_runtime.ini');
end;

function AIResolveWorkerPath(const ARuntimeRoot, AWorkerFile: string): string;
begin
  Result := AICombinePath(AICombinePath(ARuntimeRoot, 'python'), AWorkerFile);
  if not FileExists(Result) then
    Result := AICombinePath(AICombinePath(ARuntimeRoot, 'workers'), AWorkerFile);
end;

function AIResolvePythonExecutable(const ARuntimeRoot: string): string;
var
  Candidate: string;
begin
  {$IFDEF MSWINDOWS}
  Candidate := AICombinePath(AICombinePath(ARuntimeRoot, 'python'), 'python.exe');
  {$ELSE}
  Candidate := AICombinePath(AICombinePath(AICombinePath(ARuntimeRoot, 'python'), 'bin'), 'python3');
  {$ENDIF}

  if FileExists(Candidate) then
    Result := Candidate
  else
  begin
    {$IFDEF MSWINDOWS}
    Result := 'python.exe';
    {$ELSE}
    Result := 'python3';
    {$ENDIF}
  end;
end;

function AIResolvePythonLibrary(const ARuntimeRoot: string): string;
begin
  {$IFDEF MSWINDOWS}
  Result := AICombinePath(AICombinePath(ARuntimeRoot, 'python'), 'python38.dll');
  if not FileExists(Result) then
    Result := AICombinePath(AICombinePath(ARuntimeRoot, 'python'), 'python311.dll');
  {$ELSE}
  Result := AICombinePath(AICombinePath(AICombinePath(ARuntimeRoot, 'python'), 'lib'), 'libpython3.11.so');
  if not FileExists(Result) then
    Result := AICombinePath(AICombinePath(AICombinePath(ARuntimeRoot, 'python'), 'lib'), 'libpython3.8.so');
  {$ENDIF}
end;

function AIResolveLibDataChannel(const ABaseDir: string): string;
var
  Roots: array[0..4] of string;
  I: Integer;
  Candidate, PlatformFolder, LibName: string;
begin
  Result := '';
  {$IF Defined(MSWINDOWS)}
  PlatformFolder := 'windows-x86_64'; LibName := 'datachannel.dll';
  {$ELSEIF Defined(CPUAARCH64)}
  PlatformFolder := 'linux-aarch64'; LibName := 'libdatachannel.so';
  {$ELSE}
  PlatformFolder := 'linux-x86_64'; LibName := 'libdatachannel.so';
  {$ENDIF}
  Roots[0] := ABaseDir;
  Roots[1] := ExtractFilePath(ParamStr(0));
  Roots[2] := ExpandFileName(ExtractFilePath(ParamStr(0)) + '..' + DirectorySeparator);
  Roots[3] := ExpandFileName(ExtractFilePath(ParamStr(0)) + '..' + DirectorySeparator + '..' + DirectorySeparator);
  Roots[4] := ExpandFileName(ExtractFilePath(ParamStr(0)) + '..' + DirectorySeparator + '..' + DirectorySeparator + '..' + DirectorySeparator);
  for I := 0 to High(Roots) do begin
    if Roots[I] = '' then Continue;
    Candidate := AICombinePath(Roots[I], 'runtime' + DirectorySeparator + 'libdatachannel' + DirectorySeparator + PlatformFolder + DirectorySeparator + LibName);
    if FileExists(Candidate) then Exit(Candidate);
    Candidate := AICombinePath(Roots[I], 'libdatachannel' + DirectorySeparator + PlatformFolder + DirectorySeparator + LibName);
    if FileExists(Candidate) then Exit(Candidate);
  end;
end;

function AIResolveOpenSSLDirectory(const ABaseDir: string): string;
var
  SearchRoots: array[0..4] of string;
  ArchFolder, SSLFile, CryptoFile: string;
  I: Integer;
  Candidate: string;
begin
  Result := '';
  {$IFDEF MSWINDOWS}
    {$IFDEF WIN64}
    ArchFolder := 'x64';
    SSLFile := 'libssl-1_1-x64.dll';
    CryptoFile := 'libcrypto-1_1-x64.dll';
    {$ELSE}
    ArchFolder := 'X86';
    SSLFile := 'libssl-1_1.dll';
    CryptoFile := 'libcrypto-1_1.dll';
    {$ENDIF}
  {$ELSE}
  ArchFolder := '';
  SSLFile := '';
  CryptoFile := '';
  {$ENDIF}

  SearchRoots[0] := ABaseDir;
  SearchRoots[1] := ExtractFilePath(ParamStr(0));
  SearchRoots[2] := ExpandFileName(ExtractFilePath(ParamStr(0)) + '..' + DirectorySeparator);
  SearchRoots[3] := ExpandFileName(ExtractFilePath(ParamStr(0)) + '..' + DirectorySeparator + '..' + DirectorySeparator);
  SearchRoots[4] := ExpandFileName(ExtractFilePath(ParamStr(0)) + '..' + DirectorySeparator + '..' + DirectorySeparator + '..' + DirectorySeparator);

  for I := 0 to High(SearchRoots) do
  begin
    if SearchRoots[I] = '' then Continue;
    {$IFDEF MSWINDOWS}
    { 1. DLLs instaladas diretamente na pasta do executavel/raiz }
    if FileExists(AICombinePath(SearchRoots[I], SSLFile)) and
       FileExists(AICombinePath(SearchRoots[I], CryptoFile)) then
      Exit(ExcludeTrailingPathDelimiter(SearchRoots[I]));

    { 2. Pasta runtime/openssl (instalador windows-x64/x86) }
    Candidate := AICombinePath(SearchRoots[I], 'runtime' + DirectorySeparator + 'openssl');
    if FileExists(AICombinePath(Candidate, SSLFile)) and
       FileExists(AICombinePath(Candidate, CryptoFile)) then
      Exit(Candidate);
    {$ENDIF}

    { 3. Pasta runtime/OpenSSL/1.1.1.10/<x64|X86> do repositorio }
    Candidate := AICombinePath(SearchRoots[I], 'runtime' + DirectorySeparator + 'OpenSSL' + DirectorySeparator + '1.1.1.10' + DirectorySeparator + ArchFolder);
    if DirectoryExists(Candidate) then
      Exit(Candidate);
    Candidate := AICombinePath(SearchRoots[I], 'OpenSSL' + DirectorySeparator + '1.1.1.10' + DirectorySeparator + ArchFolder);
    if DirectoryExists(Candidate) then
      Exit(Candidate);
  end;
end;

{$IFDEF MSWINDOWS}
function AIIsPEFile(const AFileName: string): Boolean;
var
  Stream: TFileStream;
  Magic: array[0..1] of Byte;
begin
  Result := False;
  if not FileExists(AFileName) then Exit;
  try
    Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
    try
      if Stream.Size < 64 then Exit;
      Stream.ReadBuffer(Magic, SizeOf(Magic));
      Result := (Magic[0] = 77) and (Magic[1] = 90);
    finally
      Stream.Free;
    end;
  except
    Result := False;
  end;
end;
{$ENDIF}

function AIResolveOpenSSLLibraries(const ABaseDir: string; out ASSLLib, ACryptoLib: string): Boolean;
var
  SSLDir: string;
begin
  Result := False;
  ASSLLib := '';
  ACryptoLib := '';
  SSLDir := AIResolveOpenSSLDirectory(ABaseDir);

  {$IFDEF MSWINDOWS}
    {$IFDEF WIN64}
    if SSLDir <> '' then
    begin
      ASSLLib := AICombinePath(SSLDir, 'libssl-1_1-x64.dll');
      ACryptoLib := AICombinePath(SSLDir, 'libcrypto-1_1-x64.dll');
    end
    else
    begin
      ASSLLib := 'libssl-1_1-x64.dll';
      ACryptoLib := 'libcrypto-1_1-x64.dll';
    end;
    {$ELSE}
    if SSLDir <> '' then
    begin
      ASSLLib := AICombinePath(SSLDir, 'libssl-1_1.dll');
      ACryptoLib := AICombinePath(SSLDir, 'libcrypto-1_1.dll');
    end
    else
    begin
      ASSLLib := 'libssl-1_1.dll';
      ACryptoLib := 'libcrypto-1_1.dll';
    end;
    {$ENDIF}
    Result := AIIsPEFile(ASSLLib) and AIIsPEFile(ACryptoLib);
  {$ELSE}
  ASSLLib := 'libssl.so.1.1';
  ACryptoLib := 'libcrypto.so.1.1';
  Result := True;
  {$ENDIF}
end;

function AIEnsureOpenSSLRuntimeLoaded(const ABaseDir: string): Boolean;
var
  SSLLib, CryptoLib, SSLDir: string;
  {$IFDEF MSWINDOWS}
  WDir: WideString;
  {$ENDIF}
begin
  if IsSSLloaded then Exit(True);
  {$IFDEF MSWINDOWS}
  if AIResolveOpenSSLLibraries(ABaseDir, SSLLib, CryptoLib) then
  begin
    SSLDir := ExtractFileDir(SSLLib);
    if SSLDir <> '' then
    begin
      WDir := UTF8Decode(SSLDir);
      SetDllDirectoryW(PWideChar(WDir));
    end;
    DLLSSLName := SSLLib;
    DLLSSLName2 := SSLLib;
    DLLSSLName3 := SSLLib;
    DLLUtilName := CryptoLib;
    DLLUtilName2 := CryptoLib;
  end;
  {$ENDIF}
  Result := InitSSLInterface;
end;

procedure AIFillDefaultRuntimeInfo(out AInfo: TAIRuntimeInfo);
begin
  FillChar(AInfo, SizeOf(AInfo), 0);
  AInfo.RuntimeRoot := AIGetDefaultRuntimeRoot;
  AInfo.PlatformName := AIOSName;
  AInfo.ArchitectureName := AIArchitectureName;
  AInfo.PythonPath := AIResolvePythonExecutable(AInfo.RuntimeRoot);
  AInfo.PythonLibrary := AIResolvePythonLibrary(AInfo.RuntimeRoot);
  AInfo.WorkerRoot := AICombinePath(AInfo.RuntimeRoot, 'workers');
  AInfo.LibraryPath := AICombinePath(AInfo.RuntimeRoot, 'lib');
  {$IFDEF MSWINDOWS}
  AInfo.LibraryPath := AICombinePath(AInfo.RuntimeRoot, 'dll');
  {$ENDIF}
  AInfo.PackagePath := AICombinePath(AInfo.RuntimeRoot, 'packages');
  AInfo.LegacyWindows := False;
end;

function AILoadRuntimeInfo(const AIniFile: string; out AInfo: TAIRuntimeInfo; out AError: string): Boolean;
var
  Ini: TIniFile;
begin
  Result := False;
  AError := '';
  AIFillDefaultRuntimeInfo(AInfo);

  if not FileExists(AIniFile) then
  begin
    AError := 'Runtime INI not found: ' + AIniFile;
    Exit;
  end;

  Ini := TIniFile.Create(AIniFile);
  try
    AInfo.PlatformName := Ini.ReadString('Runtime', 'Platform', AInfo.PlatformName);
    AInfo.ArchitectureName := Ini.ReadString('Runtime', 'Architecture', AInfo.ArchitectureName);
    AInfo.RuntimeRoot := Ini.ReadString('Runtime', 'InstallPath', AInfo.RuntimeRoot);
    AInfo.PythonPath := Ini.ReadString('Runtime', 'PythonPath', AInfo.PythonPath);
    AInfo.PythonLibrary := Ini.ReadString('Runtime', 'PythonLibrary', AInfo.PythonLibrary);
    AInfo.WorkerRoot := Ini.ReadString('Runtime', 'WorkerRoot', AInfo.WorkerRoot);
    AInfo.LibraryPath := Ini.ReadString('Runtime', 'LibraryPath', AInfo.LibraryPath);
    AInfo.PackagePath := Ini.ReadString('Runtime', 'PackagePath', AInfo.PackagePath);
    AInfo.LegacyWindows := Ini.ReadBool('Runtime', 'LegacyWindows', False);
    Result := True;
  finally
    Ini.Free;
  end;
end;

end.

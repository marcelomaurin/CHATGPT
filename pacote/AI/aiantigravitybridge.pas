unit aiantigravitybridge;

{ Provider que conversa com o agente do Google Antigravity.

  O Antigravity nao tem API HTTP publica. A entrada para a camada de agente
  (contexto do workspace, ferramentas, planejamento) e o CLI "agy", que tem
  modo nao interativo:

    agy -p "<prompt>" --output-format json [--model <id>] [--mode <modo>]

  e devolve no stdout um objeto JSON com os campos conversation_id,
  status ("SUCCESS" quando deu certo), response, duration_seconds,
  num_turns e usage.

  Mapeamento de TAILLMProviderConfig:
    Endpoint        -> caminho do agy(.exe) (vazio = detectar automaticamente)
    Model           -> id do modelo (ex.: gemini-4-neon-medium; "agy models")
    SystemPrompt    -> enviado antes da pergunta, no mesmo prompt
    WorkingDir      -> pasta de trabalho do agente (vazio = pasta atual)
    AgentMode       -> --mode: accept-edits, auto ou plan (vazio = padrao do agy)
    SkipPermissions -> --dangerously-skip-permissions (aprova ferramentas sozinho)
    Timeout         -> limite da resposta (ms; < 1000 = segundos) }

{$mode ObjFPC}{$H+}

interface

uses
  Classes, SysUtils, process, pipes, aillmproviders;

const
  ANTIGRAVITY_DEFAULT_TIMEOUT = 600000;
  ANTIGRAVITY_BRIDGE_DIR = '.antigravity_bridge';
  // Acima disso o prompt vai num arquivo, por causa do limite da linha de comando do Windows.
  ANTIGRAVITY_MAX_INLINE_PROMPT = 24000;

type

  { TAILLMAntigravityProvider }

  TAILLMAntigravityProvider = class(TAILLMProviderBase)
  private
    FCancelFlag: Boolean;
    FCancelLock: TRTLCriticalSection;
    FProcess: TProcess;
    function CancelRequested: Boolean;
    function ResolveWorkingDir(const AConfig: TAILLMProviderConfig): string;
    function BuildPrompt(const AConfig: TAILLMProviderConfig): string;
    function RunCLI(const ACLIPath, AWorkDir: string; AArgs: TStrings;
      ATimeoutMs: Integer; out AStdOut, AStdErr: string; out AExitCode: Integer;
      out ATimedOut: Boolean): Boolean;
  public
    constructor Create; override;
    destructor Destroy; override;
    function SupportsStreaming: Boolean; override;
    function SupportsTemperature: Boolean; override;
    function BuildEndpoint(const AConfig: TAILLMProviderConfig): string; override;
    function BuildRequest(const AConfig: TAILLMProviderConfig): string; override;
    procedure BuildHeaders(const AConfig: TAILLMProviderConfig;
      AHeaders: TStrings); override;
    function ParseResponse(const ARawResponse: string): string; override;
    function Send(const AConfig: TAILLMProviderConfig;
      const AOnStreamData: TAILLMStreamDataEvent; out AAnswer: string): Boolean; override;
    procedure Cancel; override;
  end;

{ Procura o CLI agy: %USERPROFILE%\.gemini\bin e depois o PATH. '' se nao achar. }
function FindAntigravityCLI: string;

{ Le a lista de modelos de "agy models" (id<TAB>nome). Retorna False se o CLI
  nao estiver disponivel. AList recebe "id=nome amigavel". }
function ListAntigravityModels(AList: TStrings; const ACLIPath: string = ''): Boolean;

{$IFDEF WINDOWS}
{ Coloca aspas num argumento seguindo as regras de CommandLineToArgvW. }
function QuoteWindowsArg(const AArg: string): string;
{$ENDIF}

implementation

uses
  fpjson, jsonparser;

function FindAntigravityCLI: string;
const
  CLINames: array[0..1] of string = ('agy', 'antigravity-cli');
var
  LHome, LName, LPath: string;
  I: Integer;
begin
  {$IFDEF WINDOWS}
  LHome := GetEnvironmentVariable('USERPROFILE');
  {$ELSE}
  LHome := GetEnvironmentVariable('HOME');
  {$ENDIF}
  if LHome <> '' then
  begin
    Result := IncludeTrailingPathDelimiter(LHome) + '.gemini' + PathDelim +
      'bin' + PathDelim + 'agy' {$IFDEF WINDOWS} + '.exe'{$ENDIF};
    if FileExists(Result) then
      Exit;
  end;
  LPath := GetEnvironmentVariable('PATH');
  for I := Low(CLINames) to High(CLINames) do
  begin
    LName := CLINames[I];
    {$IFDEF WINDOWS}
    Result := ExeSearch(LName + '.exe', LPath);
    {$ELSE}
    Result := ExeSearch(LName, LPath);
    {$ENDIF}
    if Result <> '' then
      Exit;
  end;
  Result := '';
end;

{$IFDEF WINDOWS}
function QuoteWindowsArg(const AArg: string): string;
var
  I, J, LSlashes: Integer;
begin
  Result := '"';
  I := 1;
  while I <= Length(AArg) do
  begin
    LSlashes := 0;
    while (I <= Length(AArg)) and (AArg[I] = '\') do
    begin
      Inc(LSlashes);
      Inc(I);
    end;
    if I > Length(AArg) then
    begin
      // Barras no fim: dobrar para nao escaparem a aspa de fechamento.
      for J := 1 to LSlashes * 2 do
        Result := Result + '\';
      Break;
    end;
    if AArg[I] = '"' then
    begin
      for J := 1 to LSlashes * 2 + 1 do
        Result := Result + '\';
      Result := Result + '"';
    end
    else
    begin
      for J := 1 to LSlashes do
        Result := Result + '\';
      Result := Result + AArg[I];
    end;
    Inc(I);
  end;
  Result := Result + '"';
end;
{$ENDIF}

procedure DrainPipe(AStream: TInputPipeStream; var AText: string);
var
  LBuf: array[0..8191] of Char;
  LAvail, LRead: LongInt;
begin
  if AStream = nil then
    Exit;
  LAvail := AStream.NumBytesAvailable;
  while LAvail > 0 do
  begin
    if LAvail > SizeOf(LBuf) then
      LAvail := SizeOf(LBuf);
    LRead := AStream.Read(LBuf, LAvail);
    if LRead <= 0 then
      Break;
    SetLength(AText, Length(AText) + LRead);
    Move(LBuf[0], AText[Length(AText) - LRead + 1], LRead);
    LAvail := AStream.NumBytesAvailable;
  end;
end;

procedure AddArg(AProc: TProcess; const AArg: string);
begin
  {$IFDEF WINDOWS}
  // TProcess do FPC 3.2 so poe aspas quando ha espaco e nao ha aspas;
  // com o argumento ja citado ele e repassado sem alteracao.
  AProc.Parameters.Add(QuoteWindowsArg(AArg));
  {$ELSE}
  AProc.Parameters.Add(AArg);
  {$ENDIF}
end;

function ListAntigravityModels(AList: TStrings; const ACLIPath: string): Boolean;
var
  LProc: TProcess;
  LOut, LErr, LCLI, LLine: string;
  LLines: TStringList;
  LStart: QWord;
  P, I: Integer;
begin
  Result := False;
  if AList = nil then
    Exit;
  AList.Clear;
  LCLI := Trim(ACLIPath);
  if LCLI = '' then
    LCLI := FindAntigravityCLI;
  if (LCLI = '') or not FileExists(LCLI) then
    Exit;
  LOut := '';
  LErr := '';
  LProc := TProcess.Create(nil);
  LLines := TStringList.Create;
  try
    LProc.Executable := LCLI;
    AddArg(LProc, 'models');
    LProc.Options := [poUsePipes, poNoConsole];
    try
      LProc.Execute;
    except
      Exit;
    end;
    LStart := GetTickCount64;
    while LProc.Running and (GetTickCount64 - LStart < 60000) do
    begin
      DrainPipe(LProc.Output, LOut);
      DrainPipe(LProc.Stderr, LErr);
      Sleep(50);
    end;
    if LProc.Running then
      LProc.Terminate(1);
    DrainPipe(LProc.Output, LOut);
    LLines.Text := LOut;
    for I := 0 to LLines.Count - 1 do
    begin
      LLine := Trim(LLines[I]);
      P := Pos(#9, LLine);
      if P > 1 then
        AList.Add(Trim(Copy(LLine, 1, P - 1)) + '=' + Trim(Copy(LLine, P + 1, MaxInt)));
    end;
    Result := AList.Count > 0;
  finally
    LLines.Free;
    LProc.Free;
  end;
end;

{ TAILLMAntigravityProvider }

constructor TAILLMAntigravityProvider.Create;
begin
  inherited Create;
  InitCriticalSection(FCancelLock);
  SetProviderIdentity('antigravity', 'Google Antigravity', '');
end;

destructor TAILLMAntigravityProvider.Destroy;
begin
  inherited Destroy;
  DoneCriticalSection(FCancelLock);
end;

function TAILLMAntigravityProvider.CancelRequested: Boolean;
begin
  EnterCriticalSection(FCancelLock);
  try
    Result := FCancelFlag;
  finally
    LeaveCriticalSection(FCancelLock);
  end;
end;

procedure TAILLMAntigravityProvider.Cancel;
begin
  EnterCriticalSection(FCancelLock);
  try
    FCancelFlag := True;
    if (FProcess <> nil) and FProcess.Running then
      FProcess.Terminate(1);
  finally
    LeaveCriticalSection(FCancelLock);
  end;
  inherited Cancel;
end;

function TAILLMAntigravityProvider.SupportsStreaming: Boolean;
begin
  Result := False;
end;

function TAILLMAntigravityProvider.SupportsTemperature: Boolean;
begin
  Result := False;
end;

function TAILLMAntigravityProvider.ResolveWorkingDir(
  const AConfig: TAILLMProviderConfig): string;
begin
  Result := Trim(AConfig.WorkingDir);
  if Result = '' then
    Result := GetCurrentDir;
  Result := ExcludeTrailingPathDelimiter(ExpandFileName(Result));
end;

function TAILLMAntigravityProvider.BuildEndpoint(
  const AConfig: TAILLMProviderConfig): string;
begin
  Result := Trim(AConfig.Endpoint);
  if Result = '' then
    Result := FindAntigravityCLI;
end;

function TAILLMAntigravityProvider.BuildPrompt(
  const AConfig: TAILLMProviderConfig): string;
begin
  if Trim(AConfig.SystemPrompt) = '' then
    Exit(AConfig.UserPrompt);
  Result := '# Instrucoes' + LineEnding + LineEnding + AConfig.SystemPrompt +
    LineEnding + LineEnding + '# Pergunta' + LineEnding + LineEnding +
    AConfig.UserPrompt;
end;

function TAILLMAntigravityProvider.BuildRequest(
  const AConfig: TAILLMProviderConfig): string;
var
  LRoot: TJSONObject;
begin
  // Diagnostico (TCHATGPT.LastJSON): o que sera passado ao agy.
  LRoot := TJSONObject.Create;
  try
    LRoot.Add('cli', BuildEndpoint(AConfig));
    LRoot.Add('cwd', ResolveWorkingDir(AConfig));
    LRoot.Add('model', AConfig.Model);
    LRoot.Add('mode', AConfig.AgentMode);
    LRoot.Add('skip_permissions', AConfig.SkipPermissions);
    LRoot.Add('prompt', BuildPrompt(AConfig));
    Result := LRoot.AsJSON;
  finally
    LRoot.Free;
  end;
end;

procedure TAILLMAntigravityProvider.BuildHeaders(
  const AConfig: TAILLMProviderConfig; AHeaders: TStrings);
begin
  if AHeaders <> nil then
    AHeaders.Clear;
end;

function TAILLMAntigravityProvider.ParseResponse(
  const ARawResponse: string): string;
var
  LData: TJSONData;
begin
  Result := '';
  LData := nil;
  try
    try
      LData := GetJSON(Trim(ARawResponse));
      if LData.JSONType = jtObject then
        Result := TJSONObject(LData).Get('response', '');
    except
      Result := '';
    end;
  finally
    LData.Free;
  end;
end;

function TAILLMAntigravityProvider.RunCLI(const ACLIPath, AWorkDir: string;
  AArgs: TStrings; ATimeoutMs: Integer; out AStdOut, AStdErr: string;
  out AExitCode: Integer; out ATimedOut: Boolean): Boolean;
var
  LProc: TProcess;
  LStart: QWord;
  I: Integer;
begin
  Result := False;
  AStdOut := '';
  AStdErr := '';
  AExitCode := -1;
  ATimedOut := False;
  LProc := TProcess.Create(nil);
  try
    LProc.Executable := ACLIPath;
    LProc.CurrentDirectory := AWorkDir;
    for I := 0 to AArgs.Count - 1 do
      AddArg(LProc, AArgs[I]);
    LProc.Options := [poUsePipes, poNoConsole];
    EnterCriticalSection(FCancelLock);
    try
      if FCancelFlag then
        Exit;
      FProcess := LProc;
    finally
      LeaveCriticalSection(FCancelLock);
    end;
    try
      LProc.Execute;
    except
      on E: Exception do
      begin
        AStdErr := E.Message;
        Exit;
      end;
    end;
    LProc.CloseInput;
    LStart := GetTickCount64;
    // Le so o que ja esta disponivel: processos filhos do agy podem herdar os
    // pipes, entao nao esperamos EOF, e sim o termino do proprio agy.
    while LProc.Running do
    begin
      DrainPipe(LProc.Output, AStdOut);
      DrainPipe(LProc.Stderr, AStdErr);
      if CancelRequested then
        Break;
      if GetTickCount64 - LStart >= QWord(ATimeoutMs) then
      begin
        ATimedOut := True;
        Break;
      end;
      Sleep(50);
    end;
    if LProc.Running then
      LProc.Terminate(1);
    DrainPipe(LProc.Output, AStdOut);
    DrainPipe(LProc.Stderr, AStdErr);
    AExitCode := LProc.ExitCode;
    Result := not ATimedOut and not CancelRequested;
  finally
    EnterCriticalSection(FCancelLock);
    try
      FProcess := nil;
    finally
      LeaveCriticalSection(FCancelLock);
    end;
    LProc.Free;
  end;
end;

function TAILLMAntigravityProvider.Send(const AConfig: TAILLMProviderConfig;
  const AOnStreamData: TAILLMStreamDataEvent; out AAnswer: string): Boolean;
var
  LCLI, LWorkDir, LPrompt, LPromptFile, LOut, LErr, LStatus, LMsg: string;
  LArgs: TStringList;
  LTimeout, LExitCode: Integer;
  LTimedOut: Boolean;
  LData: TJSONData;
  LStream: TFileStream;
begin
  Result := False;
  AAnswer := '';
  SetLastError('');
  SetLastRawResponse('');
  EnterCriticalSection(FCancelLock);
  try
    FCancelFlag := False;
  finally
    LeaveCriticalSection(FCancelLock);
  end;

  LCLI := BuildEndpoint(AConfig);
  if (LCLI = '') or not FileExists(LCLI) then
  begin
    SetLastError('CLI do Antigravity (agy) nao encontrado. Instale o Antigravity ' +
      'CLI ou informe o caminho do agy.exe em URL.');
    Exit;
  end;
  LWorkDir := ResolveWorkingDir(AConfig);
  if not DirectoryExists(LWorkDir) then
  begin
    SetLastError('Pasta de trabalho do Antigravity nao existe: ' + LWorkDir);
    Exit;
  end;

  LTimeout := AConfig.Timeout;
  if LTimeout <= 0 then
    LTimeout := ANTIGRAVITY_DEFAULT_TIMEOUT
  else if LTimeout < 1000 then
    LTimeout := LTimeout * 1000;

  LPrompt := BuildPrompt(AConfig);
  LPromptFile := '';
  if Length(LPrompt) > ANTIGRAVITY_MAX_INLINE_PROMPT then
  begin
    LPromptFile := IncludeTrailingPathDelimiter(LWorkDir) + ANTIGRAVITY_BRIDGE_DIR;
    ForceDirectories(LPromptFile);
    LPromptFile := IncludeTrailingPathDelimiter(LPromptFile) + 'prompt_' +
      FormatDateTime('yyyymmdd_hhnnsszzz', Now) + '.md';
    try
      LStream := TFileStream.Create(LPromptFile, fmCreate);
      try
        LStream.WriteBuffer(LPrompt[1], Length(LPrompt));
      finally
        LStream.Free;
      end;
    except
      on E: Exception do
      begin
        SetLastError('Nao foi possivel gravar ' + LPromptFile + ': ' + E.Message);
        Exit;
      end;
    end;
    LPrompt := 'A pergunta completa esta no arquivo ' + LPromptFile +
      '. Leia esse arquivo e responda ao que ele pede.';
  end;

  LArgs := TStringList.Create;
  try
    LArgs.Add('--print');
    LArgs.Add(LPrompt);
    LArgs.Add('--output-format');
    LArgs.Add('json');
    LArgs.Add('--print-timeout');
    LArgs.Add(IntToStr(LTimeout div 1000) + 's');
    if Trim(AConfig.Model) <> '' then
    begin
      LArgs.Add('--model');
      LArgs.Add(Trim(AConfig.Model));
    end;
    if Trim(AConfig.AgentMode) <> '' then
    begin
      LArgs.Add('--mode');
      LArgs.Add(Trim(AConfig.AgentMode));
    end;
    if AConfig.SkipPermissions then
      LArgs.Add('--dangerously-skip-permissions');

    // Margem para o agy encerrar sozinho pelo --print-timeout.
    RunCLI(LCLI, LWorkDir, LArgs, LTimeout + 15000, LOut, LErr, LExitCode,
      LTimedOut);
  finally
    LArgs.Free;
    if (LPromptFile <> '') and FileExists(LPromptFile) then
      DeleteFile(LPromptFile);
  end;

  SetLastRawResponse(LOut);
  if CancelRequested then
  begin
    SetLastError('Requisicao cancelada.');
    Exit;
  end;
  if LTimedOut then
  begin
    SetLastError('O Antigravity nao respondeu em ' + IntToStr(LTimeout div 1000) + ' s.');
    Exit;
  end;

  LStatus := '';
  LMsg := '';
  LData := nil;
  try
    try
      LData := GetJSON(Trim(LOut));
      if LData.JSONType = jtObject then
      begin
        LStatus := TJSONObject(LData).Get('status', '');
        AAnswer := TJSONObject(LData).Get('response', '');
        LMsg := TJSONObject(LData).Get('error', '');
        if LMsg = '' then
          LMsg := TJSONObject(LData).Get('message', '');
      end;
    except
      AAnswer := '';
    end;
  finally
    LData.Free;
  end;

  AAnswer := TrimRight(AAnswer);
  Result := SameText(LStatus, 'SUCCESS') and (Trim(AAnswer) <> '');
  if not Result then
  begin
    if LMsg = '' then
      LMsg := Trim(LErr);
    if LMsg = '' then
      LMsg := Trim(LOut);
    if LMsg = '' then
      LMsg := 'Resposta vazia do Antigravity (codigo de saida ' +
        IntToStr(LExitCode) + ').';
    if LStatus <> '' then
      LMsg := 'Antigravity: ' + LStatus + ' - ' + LMsg;
    SetLastError(LMsg);
    Exit;
  end;
  if AConfig.Stream and Assigned(AOnStreamData) then
    AOnStreamData(Self, AAnswer);
end;

end.

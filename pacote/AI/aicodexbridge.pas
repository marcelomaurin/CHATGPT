unit aicodexbridge;

{ Provider que usa a conta do ChatGPT da pessoa (Plus, Pro, Business...), e nao
  uma chave de API paga por uso. Executa o programa oficial da OpenAI, o Codex,
  no modo nao interativo:

    codex exec --sandbox read-only --ephemeral ... -o <arquivo> -

  O texto vai pela entrada padrao, e a resposta final vem no arquivo.

  A pessoa instala o Codex e entra uma vez com "codex login" (StartCodexLogin
  abre isso). Esta unidade nunca le nem guarda a credencial.

  Cuidados:
  - o uso conta no limite do plano da pessoa;
  - se o Codex estiver com uma CHAVE no lugar da conta, o pedido e recusado, para
    nao cobrar por uso sem a pessoa saber. As variaveis OPENAI_API_KEY e
    CODEX_API_KEY nao sao repassadas pelo mesmo motivo;
  - por padrao roda numa pasta vazia e so de leitura: responde, e nao mexe em
    arquivo nenhum da pessoa.

  Mapeamento de TAILLMProviderConfig:
    Endpoint     -> caminho do codex(.exe) (vazio = detectar)
    Model        -> modelo (vazio ou CODEX_ACCOUNT_MODEL = o padrao da conta)
    SystemPrompt -> enviado antes da pergunta, no mesmo texto
    WorkingDir   -> pasta que o agente pode LER (vazio = pasta vazia temporaria)
    Timeout      -> limite da resposta (ms; < 1000 = segundos) }

{$mode ObjFPC}{$H+}

interface

uses
  Classes, SysUtils, process, aillmproviders, aillmlocalcli;

const
  CODEX_DEFAULT_TIMEOUT = 600000;

type
  TAICodexLogin = (
    cxlNotInstalled,   { o programa nao foi encontrado }
    cxlNotLoggedIn,    { instalado, sem ninguem conectado }
    cxlAccount,        { conectado pela conta do ChatGPT }
    cxlAPIKey          { conectado por chave, que cobra por uso }
  );

  { TAILLMCodexProvider }

  TAILLMCodexProvider = class(TAILLMLocalCLIProvider)
  private
    function BuildPrompt(const AConfig: TAILLMProviderConfig): string;
    function LoginState(const ACLI: string): TAICodexLogin;
  protected
    procedure HiddenEnvironment(ANames: TStrings); override;
  public
    constructor Create; override;
    function BuildEndpoint(const AConfig: TAILLMProviderConfig): string; override;
    function BuildRequest(const AConfig: TAILLMProviderConfig): string; override;
    function ParseResponse(const ARawResponse: string): string; override;
    function Send(const AConfig: TAILLMProviderConfig;
      const AOnStreamData: TAILLMStreamDataEvent; out AAnswer: string): Boolean; override;
  end;

{ Procura o Codex no PATH e na pasta do npm. '' se nao achar. }
function FindCodexCLI: string;
{ Como o Codex esta conectado agora. Leva cerca de um segundo. }
function CodexLoginState(const ACLIPath: string = ''): TAICodexLogin;
{ Abre "codex login", que mostra a pagina oficial no navegador. So chame depois
  de um clique da pessoa. Nao espera terminar. }
function StartCodexLogin(out AError: string; const ACLIPath: string = ''): Boolean;

implementation

uses
  fpjson, aillmmodelcatalog;

{$IFDEF WINDOWS}
{ O npm instala um codex.cmd, que nao da para executar direto com seguranca;
  o programa de verdade fica dentro da pasta do pacote. }
function FindInside(const ADir, AFile: string; ADepth: Integer): string;
var
  LRec: TSearchRec;
  LBase: string;
begin
  LBase := IncludeTrailingPathDelimiter(ADir);
  Result := LBase + AFile;
  if FileExists(Result) then
    Exit;
  Result := '';
  if ADepth <= 0 then
    Exit;
  if FindFirst(LBase + '*', faDirectory, LRec) = 0 then
  try
    repeat
      if ((LRec.Attr and faDirectory) <> 0) and (LRec.Name <> '.') and
         (LRec.Name <> '..') then
        Result := FindInside(LBase + LRec.Name, AFile, ADepth - 1);
    until (Result <> '') or (FindNext(LRec) <> 0);
  finally
    FindClose(LRec);
  end;
end;
{$ENDIF}

function FindCodexCLI: string;
{$IFDEF WINDOWS}
var
  LShim: string;
{$ENDIF}
begin
  {$IFDEF WINDOWS}
  Result := ExeSearch('codex.exe', GetEnvironmentVariable('PATH'));
  if Result <> '' then
    Exit;
  LShim := ExeSearch('codex.cmd', GetEnvironmentVariable('PATH'));
  if LShim = '' then
    LShim := IncludeTrailingPathDelimiter(GetEnvironmentVariable('APPDATA')) +
      'npm\codex.cmd';
  if FileExists(LShim) then
    Result := FindInside(ExtractFilePath(LShim) + 'node_modules\@openai',
      'codex.exe', 8);
  {$ELSE}
  Result := ExeSearch('codex', GetEnvironmentVariable('PATH'));
  {$ENDIF}
end;

function CodexLoginState(const ACLIPath: string): TAICodexLogin;
var
  LProvider: TAILLMCodexProvider;
  LCLI: string;
begin
  LCLI := Trim(ACLIPath);
  if LCLI = '' then
    LCLI := FindCodexCLI;
  LProvider := TAILLMCodexProvider.Create;
  try
    Result := LProvider.LoginState(LCLI);
  finally
    LProvider.Free;
  end;
end;

function StartCodexLogin(out AError: string; const ACLIPath: string): Boolean;
var
  LProc: TProcess;
  LCLI: string;
begin
  Result := False;
  AError := '';
  LCLI := Trim(ACLIPath);
  if LCLI = '' then
    LCLI := FindCodexCLI;
  if (LCLI = '') or not FileExists(LCLI) then
  begin
    AError := 'Codex nao encontrado. Instale o Codex da OpenAI ou informe o caminho dele.';
    Exit;
  end;
  LProc := TProcess.Create(nil);
  try
    LProc.Executable := LCLI;
    AddCLIArg(LProc, 'login');
    // janela propria: a pessoa ve o endereco se o navegador nao abrir
    LProc.Options := [poNewConsole];
    try
      LProc.Execute;
      Result := True;
    except
      on E: Exception do
        AError := E.Message;
    end;
    {$IFDEF UNIX}
    { sem programa de terminal instalado: o proprio Codex abre o navegador }
    if not Result then
    begin
      LProc.Options := [];
      try
        LProc.Execute;
        Result := True;
        AError := '';
      except
        on E: Exception do
          AError := E.Message;
      end;
    end;
    {$ENDIF}
  finally
    LProc.Free;
  end;
end;

{ TAILLMCodexProvider }

constructor TAILLMCodexProvider.Create;
begin
  inherited Create;
  SetProviderIdentity('codex', 'ChatGPT (conta)', '');
end;

procedure TAILLMCodexProvider.HiddenEnvironment(ANames: TStrings);
begin
  ANames.Add('OPENAI_API_KEY');
  ANames.Add('CODEX_API_KEY');
end;

function TAILLMCodexProvider.BuildEndpoint(
  const AConfig: TAILLMProviderConfig): string;
begin
  Result := Trim(AConfig.Endpoint);
  if Result = '' then
    Result := FindCodexCLI;
end;

function TAILLMCodexProvider.BuildPrompt(
  const AConfig: TAILLMProviderConfig): string;
begin
  if Trim(AConfig.SystemPrompt) = '' then
    Exit(AConfig.UserPrompt);
  Result := '# Instrucoes' + LineEnding + LineEnding + AConfig.SystemPrompt +
    LineEnding + LineEnding + '# Pergunta' + LineEnding + LineEnding +
    AConfig.UserPrompt;
end;

function TAILLMCodexProvider.BuildRequest(
  const AConfig: TAILLMProviderConfig): string;
var
  LRoot: TJSONObject;
begin
  // Diagnostico (TCHATGPT.LastJSON): o que sera passado ao Codex.
  LRoot := TJSONObject.Create;
  try
    LRoot.Add('cli', BuildEndpoint(AConfig));
    LRoot.Add('cwd', AConfig.WorkingDir);
    LRoot.Add('model', AConfig.Model);
    LRoot.Add('sandbox', 'read-only');
    LRoot.Add('prompt', BuildPrompt(AConfig));
    Result := LRoot.AsJSON;
  finally
    LRoot.Free;
  end;
end;

function TAILLMCodexProvider.ParseResponse(const ARawResponse: string): string;
begin
  Result := TrimRight(ARawResponse);
end;

function TAILLMCodexProvider.LoginState(const ACLI: string): TAICodexLogin;
var
  LArgs: TStringList;
  LOut, LErr: string;
  LCode: Integer;
  LTimedOut: Boolean;
begin
  if (ACLI = '') or not FileExists(ACLI) then
    Exit(cxlNotInstalled);
  Result := cxlNotLoggedIn;
  LArgs := TStringList.Create;
  try
    LArgs.Add('login');
    LArgs.Add('status');
    if not RunCLI(ACLI, GetTempDir(False), LArgs, '', 30000, LOut, LErr, LCode,
      LTimedOut) then
      Exit;
    LOut := LowerCase(LOut + LErr);
    { so aceita o que diz claramente que e a conta: em duvida, nao usa }
    if (LCode = 0) and (Pos('logged in using chatgpt', LOut) > 0) then
      Result := cxlAccount
    else if (LCode = 0) and (Pos('api key', LOut) > 0) then
      Result := cxlAPIKey;
  finally
    LArgs.Free;
  end;
end;

{ Uma linha util para a pessoa: a ultima que comeca com "Error", ou a ultima. }
function LastErrorLine(const AText: string): string;
var
  LLines: TStringList;
  I: Integer;
begin
  Result := '';
  LLines := TStringList.Create;
  try
    LLines.Text := AText;
    for I := LLines.Count - 1 downto 0 do
      if Pos('error', LowerCase(Trim(LLines[I]))) = 1 then
        Exit(Trim(LLines[I]));
    for I := LLines.Count - 1 downto 0 do
      if Trim(LLines[I]) <> '' then
        Exit(Trim(LLines[I]));
  finally
    LLines.Free;
  end;
end;

function TAILLMCodexProvider.Send(const AConfig: TAILLMProviderConfig;
  const AOnStreamData: TAILLMStreamDataEvent; out AAnswer: string): Boolean;
var
  LCLI, LWorkDir, LTempDir, LAnswerFile, LOut, LErr, LMsg: string;
  LArgs, LAnswer: TStringList;
  LGuid: TGUID;
  LTimeout, LExitCode: Integer;
  LTimedOut: Boolean;
begin
  Result := False;
  AAnswer := '';
  SetLastError('');
  SetLastRawResponse('');
  ResetCancel;

  LCLI := BuildEndpoint(AConfig);
  if (Pos('http://', LowerCase(LCLI)) = 1) or
     (Pos('https://', LowerCase(LCLI)) = 1) then
  begin
    SetLastError('Este provedor usa a conta por CLI. Deixe URL vazia para detectar o executavel ou informe o caminho local.');
    Exit;
  end;
  case LoginState(LCLI) of
    cxlNotInstalled:
    begin
      SetLastError('Codex nao encontrado. Instale o Codex da OpenAI e entre com a ' +
        'sua conta, ou informe o caminho dele em URL.');
      Exit;
    end;
    cxlNotLoggedIn:
    begin
      if CancelRequested then
        SetLastError('Requisicao cancelada.')
      else
        SetLastError('Nenhuma conta do ChatGPT conectada. Entre com a sua conta (codex login).');
      Exit;
    end;
    cxlAPIKey:
    begin
      SetLastError('O Codex esta conectado com uma chave de API, que cobra por uso. ' +
        'Saia (codex logout) e entre com a conta do ChatGPT.');
      Exit;
    end;
    cxlAccount: ;
  end;

  LTimeout := AConfig.Timeout;
  if LTimeout <= 0 then
    LTimeout := CODEX_DEFAULT_TIMEOUT
  else if LTimeout < 1000 then
    LTimeout := LTimeout * 1000;

  CreateGUID(LGuid);
  LTempDir := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'codex_' +
    Copy(GUIDToString(LGuid), 2, 36);
  if not ForceDirectories(LTempDir + PathDelim + 'vazia') then
  begin
    SetLastError('Nao foi possivel criar a pasta temporaria ' + LTempDir);
    Exit;
  end;
  LAnswerFile := LTempDir + PathDelim + 'resposta.txt';
  LWorkDir := Trim(AConfig.WorkingDir);
  if LWorkDir = '' then
    LWorkDir := LTempDir + PathDelim + 'vazia';

  LArgs := TStringList.Create;
  LAnswer := TStringList.Create;
  try
    if not DirectoryExists(LWorkDir) then
    begin
      SetLastError('Pasta de trabalho nao existe: ' + LWorkDir);
      Exit;
    end;
    LArgs.Add('exec');
    LArgs.Add('--sandbox');
    LArgs.Add('read-only');
    LArgs.Add('--skip-git-repo-check');
    LArgs.Add('--ephemeral');
    LArgs.Add('--ignore-user-config');
    LArgs.Add('--color');
    LArgs.Add('never');
    LArgs.Add('--output-last-message');
    LArgs.Add(LAnswerFile);
    if (Trim(AConfig.Model) <> '') and
       not SameText(Trim(AConfig.Model), CODEX_ACCOUNT_MODEL) then
    begin
      LArgs.Add('--model');
      LArgs.Add(Trim(AConfig.Model));
    end;
    LArgs.Add('-');
    RunCLI(LCLI, LWorkDir, LArgs, BuildPrompt(AConfig), LTimeout, LOut, LErr,
      LExitCode, LTimedOut);
    SetLastRawResponse(LOut);
    if CancelRequested then
    begin
      SetLastError('Requisicao cancelada.');
      Exit;
    end;
    if LTimedOut then
    begin
      SetLastError('O ChatGPT nao respondeu em ' + IntToStr(LTimeout div 1000) + ' s.');
      Exit;
    end;
    if (LExitCode = 0) and FileExists(LAnswerFile) then
    begin
      LAnswer.LoadFromFile(LAnswerFile);
      AAnswer := ParseResponse(LAnswer.Text);
    end;
    Result := Trim(AAnswer) <> '';
    if not Result then
    begin
      LMsg := LastErrorLine(LErr);
      if LMsg = '' then
        LMsg := LastErrorLine(LOut);
      if LMsg = '' then
        LMsg := 'resposta vazia (codigo de saida ' + IntToStr(LExitCode) + ')';
      SetLastError('ChatGPT: ' + LMsg);
      Exit;
    end;
  finally
    LAnswer.Free;
    LArgs.Free;
    DeleteFile(LAnswerFile);
    RemoveDir(LTempDir + PathDelim + 'vazia');
    RemoveDir(LTempDir);
  end;
  if AConfig.Stream and Assigned(AOnStreamData) then
    AOnStreamData(Self, AAnswer);
end;

end.

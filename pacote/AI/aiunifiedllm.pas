unit aiunifiedllm;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, IniFiles, LResources, aibase, aillmproviders, aicapabilities,
  aimodelrouter;

type
  TAIUnifiedLLM = class(TAIBaseComponent)
  private
    FProviderKind: TAILLMProviderKind;
    FEndpoint: string;
    FToken: string;
    FModel: string;
    FWorkingDir: string;
    FAgentMode: string;
    FSystemPrompt: string;
    FTimeout: Integer;
    FMaxTokens: Integer;
    FTemperature: Double;
    FStream: Boolean;
    FAutoRoute: Boolean;
    FPreferLocal: Boolean;
    FRequiredCapabilities: TAICapabilities;
    FRouter: TAIModelRouter;
    FOnStreamData: TAILLMStreamDataEvent;
    FProvider: IAILLMProvider;
    procedure ApplyRouter;
    procedure SetRouter(AValue: TAIModelRouter);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure Cancel;
    function Ask(const AUserPrompt: string): Boolean;
    function AskText(const AUserPrompt: string): string;
    function ProviderCapabilities: TAICapabilities;
    function Supports(ACapability: TAICapability): Boolean;
    function LoadFromIni(const AFileName: string): Boolean;
    function SaveToIni(const AFileName: string): Boolean;
    function LoadConfigFromAppData(const AAppName: string = 'ChatGPT'): Boolean;
    function SaveConfigToAppData(const AAppName: string = 'ChatGPT'): Boolean;
    property RequiredCapabilities: TAICapabilities read FRequiredCapabilities write FRequiredCapabilities;
  published
    property ProviderKind: TAILLMProviderKind read FProviderKind write FProviderKind default llmOpenAICompatible;
    property Endpoint: string read FEndpoint write FEndpoint;
    property Token: string read FToken write FToken stored False;
    property Model: string read FModel write FModel;
    { so os provedores de conta: pasta que o programa oficial usa e, no Antigravity, o modo }
    property WorkingDir: string read FWorkingDir write FWorkingDir;
    property AgentMode: string read FAgentMode write FAgentMode;
    property SystemPrompt: string read FSystemPrompt write FSystemPrompt;
    property Timeout: Integer read FTimeout write FTimeout default 120000;
    property MaxTokens: Integer read FMaxTokens write FMaxTokens default 1000;
    property Temperature: Double read FTemperature write FTemperature;
    property Stream: Boolean read FStream write FStream default False;
    property AutoRoute: Boolean read FAutoRoute write FAutoRoute default False;
    property PreferLocal: Boolean read FPreferLocal write FPreferLocal default True;
    property Router: TAIModelRouter read FRouter write SetRouter;
    property OnStreamData: TAILLMStreamDataEvent read FOnStreamData write FOnStreamData;
  end;

procedure Register;

implementation

procedure Register;
begin
  RegisterComponents('AI Core', [TAIUnifiedLLM]);
end;

constructor TAIUnifiedLLM.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FCategory := ccModel;
  FProviderKind := llmOpenAICompatible;
  FTimeout := 120000;
  FMaxTokens := 1000;
  FTemperature := 0.7;
  FStream := False;
  FAutoRoute := False;
  FPreferLocal := True;
  FRequiredCapabilities := [aicChat];
end;

procedure TAIUnifiedLLM.SetRouter(AValue: TAIModelRouter);
begin
  if FRouter = AValue then
    Exit;
  if Assigned(FRouter) then
    FRouter.RemoveFreeNotification(Self);
  FRouter := AValue;
  if Assigned(FRouter) then
    FRouter.FreeNotification(Self);
end;

procedure TAIUnifiedLLM.Notification(AComponent: TComponent;
  Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and (AComponent = FRouter) then
    FRouter := nil;
end;

procedure TAIUnifiedLLM.ApplyRouter;
var
  R: TAIModelRoute;
begin
  if not FAutoRoute then
    Exit;
  if FRouter = nil then
    raise Exception.Create('AutoRoute ativo sem TAIModelRouter configurado.');

  FRouter.PreferLocal := FPreferLocal;
  R := FRouter.Select(FRequiredCapabilities);
  if R = nil then
    raise Exception.Create(FRouter.LastError);

  FProviderKind := R.ProviderKind;
  FModel := R.Model;
  FEndpoint := R.Endpoint;
  FToken := R.Token;
end;

function TAIUnifiedLLM.Ask(const AUserPrompt: string): Boolean;
var
  Cfg: TAILLMProviderConfig;
  Answer: string;
begin
  ClearError;
  FLastResult := '';
  Result := False;

  try
    ApplyRouter;
    FProvider := TAILLMProviderFactory.CreateProvider(FProviderKind);
    if FProvider = nil then
      raise Exception.Create('Nao foi possivel criar provider LLM.');

    InitAILLMProviderConfig(Cfg);
    Cfg.Endpoint := FEndpoint;
    Cfg.Token := FToken;
    Cfg.Model := FModel;
    Cfg.SystemPrompt := FSystemPrompt;
    Cfg.UserPrompt := AUserPrompt;
    Cfg.Timeout := FTimeout;
    Cfg.MaxTokens := FMaxTokens;
    Cfg.Temperature := FTemperature;
    Cfg.Stream := FStream;
    Cfg.WorkingDir := FWorkingDir;
    Cfg.AgentMode := FAgentMode;

    Result := FProvider.Send(Cfg, FOnStreamData, Answer);
    if Result then
    begin
      FLastResult := Answer;
      FLastSuccess := True;
    end
    else
      SetError(FProvider.GetLastError);
  except
    on E: Exception do
      SetError(E.Message);
  end;
end;

function TAIUnifiedLLM.AskText(const AUserPrompt: string): string;
begin
  if Ask(AUserPrompt) then
    Result := FLastResult
  else
    Result := '';
end;

procedure TAIUnifiedLLM.Cancel;
begin
  if FProvider <> nil then
    FProvider.Cancel;
end;

function TAIUnifiedLLM.ProviderCapabilities: TAICapabilities;
var
  Registry: TAICapabilityRegistry;
begin
  Registry := TAICapabilityRegistry.Create(nil);
  try
    Result := Registry.CapabilitiesOf(FProviderKind);
  finally
    Registry.Free;
  end;
end;

function TAIUnifiedLLM.Supports(ACapability: TAICapability): Boolean;
begin
  Result := ACapability in ProviderCapabilities;
end;

function TAIUnifiedLLM.LoadFromIni(const AFileName: string): Boolean;
var
  Ini: TIniFile;
  LProvStr: string;
begin
  Result := False;
  if not FileExists(AFileName) then
    Exit;
  Ini := TIniFile.Create(AFileName);
  try
    LProvStr := Ini.ReadString('LLM', 'Provider', '');
    if LProvStr <> '' then
      FProviderKind := TAILLMProviderFactory.KindFromName(LProvStr);
    FModel := Ini.ReadString('LLM', 'Model', FModel);
    FToken := Ini.ReadString('LLM', 'Token', Ini.ReadString('LLM', 'APIKey', FToken));
    FEndpoint := Ini.ReadString('LLM', 'URL', Ini.ReadString('LLM', 'Endpoint', FEndpoint));
    FTemperature := Ini.ReadFloat('LLM', 'Temperature', FTemperature);
    FMaxTokens := Ini.ReadInteger('LLM', 'MaxTokens', FMaxTokens);
    FTimeout := Ini.ReadInteger('LLM', 'Timeout', FTimeout);
    FStream := Ini.ReadBool('LLM', 'Streaming', FStream);
    Result := True;
  finally
    Ini.Free;
  end;
end;

function TAIUnifiedLLM.SaveToIni(const AFileName: string): Boolean;
var
  Ini: TIniFile;
  Dir: string;
begin
  Result := False;
  Dir := ExtractFilePath(AFileName);
  if (Dir <> '') and not DirectoryExists(Dir) then
    ForceDirectories(Dir);
  Ini := TIniFile.Create(AFileName);
  try
    Ini.WriteString('LLM', 'Provider', AILLMProviderKindName(FProviderKind));
    Ini.WriteString('LLM', 'Model', FModel);
    Ini.WriteString('LLM', 'Token', FToken);
    Ini.WriteString('LLM', 'URL', FEndpoint);
    Ini.WriteFloat('LLM', 'Temperature', FTemperature);
    Ini.WriteInteger('LLM', 'MaxTokens', FMaxTokens);
    Ini.WriteInteger('LLM', 'Timeout', FTimeout);
    Ini.WriteBool('LLM', 'Streaming', FStream);
    Result := True;
  finally
    Ini.Free;
  end;
end;

function TAIUnifiedLLM.LoadConfigFromAppData(const AAppName: string): Boolean;
var
  CfgDir, CfgFile: string;
begin
  CfgDir := IncludeTrailingPathDelimiter(GetAppConfigDir(False));
  if AAppName <> '' then
    CfgDir := IncludeTrailingPathDelimiter(ExtractFilePath(ExcludeTrailingPathDelimiter(CfgDir))) + AAppName + DirectorySeparator;
  CfgFile := CfgDir + 'chatgpt.ini';
  Result := LoadFromIni(CfgFile);
end;

function TAIUnifiedLLM.SaveConfigToAppData(const AAppName: string): Boolean;
var
  CfgDir, CfgFile: string;
begin
  CfgDir := IncludeTrailingPathDelimiter(GetAppConfigDir(False));
  if AAppName <> '' then
    CfgDir := IncludeTrailingPathDelimiter(ExtractFilePath(ExcludeTrailingPathDelimiter(CfgDir))) + AAppName + DirectorySeparator;
  CfgFile := CfgDir + 'chatgpt.ini';
  Result := SaveToIni(CfgFile);
end;

initialization
  {$I aiunifiedllm_icon.lrs}

end.

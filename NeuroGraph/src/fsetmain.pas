// Objetivo: construir e persistir os parâmetros de setup do NeuroGraph
// Padrão baseado em setmain.pas do projeto MNote2 (Marcelo Maurin Martins)
// Persistência em GetAppConfigDir(False) + 'neurograph.cfg' (formato CHAVE:VALOR)

unit fsetmain;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils;

const
  NG_CFG_FILENAME = 'neurograph.cfg';

  NG_DEVICE_CPU = 0;
  NG_DEVICE_GPU_OPENGL = 1;

type
  { TSetMain — Gerenciador central de Setup do NeuroGraph (padrão MNote2) }
  TSetMain = class(TObject)
  private
    arquivo: TStringList;
    FPath: string;
    FPosX: Integer;
    FPosY: Integer;
    FWidth: Integer;
    FHeight: Integer;

    // ===== Dispositivo de Treinamento (CPU vs. Placa Gráfica OpenGL) =====
    // 0 = CPU (Multi-Thread)
    // 1 = GPU (OpenGL 4.3+ Compute Shaders)
    FTrainingDevice: Integer;
    FUseOpenGL: Boolean;
    FCPUThreads: Integer;

    // ===== Arquitetura & Treino NeuroGraph =====
    FUseGraph: Boolean;
    FUseHiddenLayers: Boolean;
    FHiddenDim1: Integer;
    FHiddenDim2: Integer;
    FEpochs: Integer;
    FBatchSize: Integer;
    FLearningRate: string;
    FLabelSmoothing: string;

    // ===== Caminhos de Base e Modelo =====
    FRedeAlvo: string;
    FDocsReferenciaDir: string;
    FBaseAtiva: string;

    procedure SetTrainingDevice(const AValue: Integer);
    procedure SetUseOpenGL(const AValue: Boolean);
    function BuscaChave(ALista: TStringList; const AChave: string; out APosicao: Integer): Boolean;
    function RetiraInfo(const ALinha: string): string;
    function BoolToFlag(const AVal: Boolean): string;
  public
    constructor Create;
    destructor Destroy; override;

    procedure Default;
    procedure IdentificaArquivo(flag: Boolean);
    procedure CarregaContexto;
    procedure SalvaContexto(flag: Boolean);

    function ConfigFilePath: string;
    function DeviceDisplayName: string;

    property PosX: Integer read FPosX write FPosX;
    property PosY: Integer read FPosY write FPosY;
    property Width: Integer read FWidth write FWidth;
    property Height: Integer read FHeight write FHeight;

    property TrainingDevice: Integer read FTrainingDevice write SetTrainingDevice;
    property UseOpenGL: Boolean read FUseOpenGL write SetUseOpenGL;
    property CPUThreads: Integer read FCPUThreads write FCPUThreads;

    property UseGraph: Boolean read FUseGraph write FUseGraph;
    property UseHiddenLayers: Boolean read FUseHiddenLayers write FUseHiddenLayers;
    property HiddenDim1: Integer read FHiddenDim1 write FHiddenDim1;
    property HiddenDim2: Integer read FHiddenDim2 write FHiddenDim2;
    property Epochs: Integer read FEpochs write FEpochs;
    property BatchSize: Integer read FBatchSize write FBatchSize;
    property LearningRate: string read FLearningRate write FLearningRate;
    property LabelSmoothing: string read FLabelSmoothing write FLabelSmoothing;

    property RedeAlvo: string read FRedeAlvo write FRedeAlvo;
    property DocsReferenciaDir: string read FDocsReferenciaDir write FDocsReferenciaDir;
    property BaseAtiva: string read FBaseAtiva write FBaseAtiva;
  end;

var
  SetMain: TSetMain = nil;

function EnsureSetMain: TSetMain;

implementation

function EnsureSetMain: TSetMain;
begin
  if SetMain = nil then
    SetMain := TSetMain.Create;
  Result := SetMain;
end;

{ TSetMain }

function TSetMain.BuscaChave(ALista: TStringList; const AChave: string; out APosicao: Integer): Boolean;
var
  I: Integer;
  PrefixU: string;
begin
  Result := False;
  APosicao := -1;
  if ALista = nil then Exit;
  PrefixU := UpperCase(AChave);
  for I := 0 to ALista.Count - 1 do
  begin
    if Copy(UpperCase(ALista[I]), 1, Length(PrefixU)) = PrefixU then
    begin
      APosicao := I;
      Exit(True);
    end;
  end;
end;

function TSetMain.RetiraInfo(const ALinha: string): string;
var
  P: Integer;
begin
  P := Pos(':', ALinha);
  if P > 0 then
    Result := Trim(Copy(ALinha, P + 1, MaxInt))
  else
    Result := '';
end;

function TSetMain.BoolToFlag(const AVal: Boolean): string;
begin
  if AVal then Result := '1' else Result := '0';
end;

procedure TSetMain.SetTrainingDevice(const AValue: Integer);
begin
  if AValue = NG_DEVICE_GPU_OPENGL then
  begin
    FTrainingDevice := NG_DEVICE_GPU_OPENGL;
    FUseOpenGL := True;
  end
  else
  begin
    FTrainingDevice := NG_DEVICE_CPU;
    FUseOpenGL := False;
  end;
end;

procedure TSetMain.SetUseOpenGL(const AValue: Boolean);
begin
  FUseOpenGL := AValue;
  if AValue then
    FTrainingDevice := NG_DEVICE_GPU_OPENGL
  else
    FTrainingDevice := NG_DEVICE_CPU;
end;

procedure TSetMain.Default;
begin
  FPosX := 100;
  FPosY := 80;
  FWidth := 1120;
  FHeight := 760;

  FTrainingDevice := NG_DEVICE_CPU;
  FUseOpenGL := False;
  FCPUThreads := 0;

  FUseGraph := True;
  FUseHiddenLayers := True;
  FHiddenDim1 := 96;
  FHiddenDim2 := 48;
  FEpochs := 120;
  FBatchSize := 64;
  FLearningRate := '0.04';
  FLabelSmoothing := '0.05';

  FRedeAlvo := '';
  FDocsReferenciaDir := '';
  FBaseAtiva := 'base_pretreino';
end;

procedure TSetMain.IdentificaArquivo(flag: Boolean);
var
  BaseDir, ParentDir: string;
begin
  {$IFDEF DARWIN}
  BaseDir := ExcludeTrailingPathDelimiter(GetAppConfigDir(False));
  {$ELSE}
  {$IFDEF LINUX}
  BaseDir := ExcludeTrailingPathDelimiter(GetAppConfigDir(False));
  {$ELSE}
  {$IFDEF WINDOWS}
  BaseDir := ExcludeTrailingPathDelimiter(GetAppConfigDir(False));
  {$ELSE}
  BaseDir := ExcludeTrailingPathDelimiter(GetAppConfigDir(False));
  {$ENDIF}
  {$ENDIF}
  {$ENDIF}

  // Padroniza diretório compartilhado "NeuroGraph" sob GetAppConfigDir(False)
  // (ex.: %LOCALAPPDATA%\NeuroGraph\neurograph.cfg no Windows, ~/.config/NeuroGraph/ no Linux)
  // para que NeuroGraph Studio, NeuroGraph Native e CLI Python compartilhem o mesmo Setup.
  ParentDir := ExtractFileDir(BaseDir);
  if (ParentDir <> '') and DirectoryExists(ParentDir) then
    FPath := IncludeTrailingPathDelimiter(ParentDir) + 'NeuroGraph' + DirectorySeparator
  else
    FPath := IncludeTrailingPathDelimiter(BaseDir);

  if not DirectoryExists(FPath) then
    ForceDirectories(FPath);

  if FileExists(FPath + NG_CFG_FILENAME) then
  begin
    arquivo.LoadFromFile(FPath + NG_CFG_FILENAME);
    if flag then
      CarregaContexto;
  end
  else
    Default;
end;

constructor TSetMain.Create;
begin
  inherited Create;
  arquivo := TStringList.Create;
  Default;
  IdentificaArquivo(True);
end;

destructor TSetMain.Destroy;
begin
  FreeAndNil(arquivo);
  inherited Destroy;
end;

procedure TSetMain.CarregaContexto;
var
  Posicao: Integer;
  ValStr: string;
begin
  if BuscaChave(arquivo, 'POSX:', Posicao) then
    FPosX := StrToIntDef(RetiraInfo(arquivo[Posicao]), FPosX);
  if BuscaChave(arquivo, 'POSY:', Posicao) then
    FPosY := StrToIntDef(RetiraInfo(arquivo[Posicao]), FPosY);
  if BuscaChave(arquivo, 'WIDTH:', Posicao) then
    FWidth := StrToIntDef(RetiraInfo(arquivo[Posicao]), FWidth);
  if BuscaChave(arquivo, 'HEIGHT:', Posicao) then
    FHeight := StrToIntDef(RetiraInfo(arquivo[Posicao]), FHeight);

  if BuscaChave(arquivo, 'TRAININGDEVICE:', Posicao) then
    SetTrainingDevice(StrToIntDef(RetiraInfo(arquivo[Posicao]), NG_DEVICE_CPU));
  if BuscaChave(arquivo, 'USEOPENGL:', Posicao) then
  begin
    ValStr := RetiraInfo(arquivo[Posicao]);
    SetUseOpenGL((ValStr = '1') or SameText(ValStr, 'true'));
  end;
  if BuscaChave(arquivo, 'CPUTHREADS:', Posicao) then
    FCPUThreads := StrToIntDef(RetiraInfo(arquivo[Posicao]), 0);

  if BuscaChave(arquivo, 'USEGRAPH:', Posicao) then
  begin
    ValStr := RetiraInfo(arquivo[Posicao]);
    FUseGraph := (ValStr <> '0') and (not SameText(ValStr, 'false'));
  end;
  if BuscaChave(arquivo, 'USEHIDDENLAYERS:', Posicao) then
  begin
    ValStr := RetiraInfo(arquivo[Posicao]);
    FUseHiddenLayers := (ValStr <> '0') and (not SameText(ValStr, 'false'));
  end;
  if BuscaChave(arquivo, 'HIDDENDIM1:', Posicao) then
    FHiddenDim1 := StrToIntDef(RetiraInfo(arquivo[Posicao]), 96);
  if BuscaChave(arquivo, 'HIDDENDIM2:', Posicao) then
    FHiddenDim2 := StrToIntDef(RetiraInfo(arquivo[Posicao]), 48);
  if BuscaChave(arquivo, 'EPOCHS:', Posicao) then
    FEpochs := StrToIntDef(RetiraInfo(arquivo[Posicao]), 120);
  if BuscaChave(arquivo, 'BATCHSIZE:', Posicao) then
    FBatchSize := StrToIntDef(RetiraInfo(arquivo[Posicao]), 64);
  if BuscaChave(arquivo, 'LEARNINGRATE:', Posicao) then
  begin
    ValStr := RetiraInfo(arquivo[Posicao]);
    if ValStr <> '' then FLearningRate := ValStr;
  end;
  if BuscaChave(arquivo, 'LABELSMOOTHING:', Posicao) then
  begin
    ValStr := RetiraInfo(arquivo[Posicao]);
    if ValStr <> '' then FLabelSmoothing := ValStr;
  end;
  if BuscaChave(arquivo, 'REDEALVO:', Posicao) then
    FRedeAlvo := RetiraInfo(arquivo[Posicao]);
  if BuscaChave(arquivo, 'DOCSREFERENCIADIR:', Posicao) then
    FDocsReferenciaDir := RetiraInfo(arquivo[Posicao]);
  if BuscaChave(arquivo, 'BASEATIVA:', Posicao) then
    FBaseAtiva := RetiraInfo(arquivo[Posicao]);
end;

procedure TSetMain.SalvaContexto(flag: Boolean);
begin
  if flag then
    IdentificaArquivo(False);

  if not DirectoryExists(FPath) then
    ForceDirectories(FPath);

  arquivo.Clear;
  arquivo.Append('POSX:' + IntToStr(FPosX));
  arquivo.Append('POSY:' + IntToStr(FPosY));
  arquivo.Append('WIDTH:' + IntToStr(FWidth));
  arquivo.Append('HEIGHT:' + IntToStr(FHeight));

  // ===== Dispositivo de Treinamento (CPU ou Placa Gráfica OpenGL) =====
  arquivo.Append('TRAININGDEVICE:' + IntToStr(FTrainingDevice));
  arquivo.Append('USEOPENGL:' + BoolToFlag(FUseOpenGL));
  arquivo.Append('CPUTHREADS:' + IntToStr(FCPUThreads));

  // ===== Arquitetura & Treino NeuroGraph =====
  arquivo.Append('USEGRAPH:' + BoolToFlag(FUseGraph));
  arquivo.Append('USEHIDDENLAYERS:' + BoolToFlag(FUseHiddenLayers));
  arquivo.Append('HIDDENDIM1:' + IntToStr(FHiddenDim1));
  arquivo.Append('HIDDENDIM2:' + IntToStr(FHiddenDim2));
  arquivo.Append('EPOCHS:' + IntToStr(FEpochs));
  arquivo.Append('BATCHSIZE:' + IntToStr(FBatchSize));
  arquivo.Append('LEARNINGRATE:' + FLearningRate);
  arquivo.Append('LABELSMOOTHING:' + FLabelSmoothing);

  // ===== Caminhos =====
  arquivo.Append('REDEALVO:' + FRedeAlvo);
  arquivo.Append('DOCSREFERENCIADIR:' + FDocsReferenciaDir);
  arquivo.Append('BASEATIVA:' + FBaseAtiva);

  arquivo.SaveToFile(FPath + NG_CFG_FILENAME);
end;

function TSetMain.ConfigFilePath: string;
begin
  Result := FPath + NG_CFG_FILENAME;
end;

function TSetMain.DeviceDisplayName: string;
begin
  if FUseOpenGL then
    Result := 'Placa Gráfica — GPU (OpenGL 4.3+)'
  else
    Result := 'CPU (Processador Multi-Thread)';
end;

initialization
  SetMain := TSetMain.Create;

finalization
  FreeAndNil(SetMain);

end.

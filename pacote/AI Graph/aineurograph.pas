unit aineurograph;

{$mode objfpc}{$H+}
{$codepage utf8}

{ ============================================================================
  TAINeuroGraph — Componente Lazarus/Free Pascal para a suíte CHATGPT
  Converte as bibliotecas do NeuroGraph (NeuroGraphEngine, NeuroGraphCore,
  NeuroGraphPaths) em um componente integrado à suíte, reutilizando:
    - TTokenList (openai_core) com suporte BPE
    - TAIDatasetGenerator (openai_ml) com curadoria literária e filtro de qualidade
    - TAIBaseComponent (openai_core) para logging e tratamento de erros

  Inclui também o motor nativo TinyGPT int8 (Pre-Norm + Multi-Head Attention +
  KV-Cache + GELU + Weight Tying + Top-p/Temperatura + Trava) com TREINAMENTO
  E FINE-TUNING 100% EM FREE PASCAL (Forward + Backward analítico completo +
  AdamW β2=0.98 + Cosine Decay + Global Grad Clipping + exportação modelo.json
  / modelo.bin int8) e auditoria completa estilo medir.py (Trigramas EM,
  Cross-Entropy, Perplexidade, fidelidade lexical e detecção de cópia).

  Créditos & Inspirações:
    Projeto Machadinho (https://github.com/mandelli05/machadinho)
    Autor: Matheus Mandelli (https://mandelli05.github.io)
    Base literária: corpus público Machado (NLTK / machado.mec.gov.br)
  ============================================================================ }

interface

uses
  Classes, SysUtils, Types, Math, Contnrs, fpjson, jsonparser, LazUTF8,
  aibase, tokenizer, aidatasetgenerator, NeuroGraphEngine, NeuroGraphOpenGL;

type
  TAINGMode = (ngmWideDeep, ngmMachadoGPT, ngmHybrid);

  { Camada de um Transformer TinyGPT int8 (Machadinho) }
  TMachadoBlockWeights = record
    N1G, N1B: array of Single;
    N2G, N2B: array of Single;
    QKV, QKVB: array of Single;
    Proj, ProjB: array of Single;
    Sobe, SobeB: array of Single;
    Desce, DesceB: array of Single;
  end;

  TMachadoBlockAdam = record
    MN1G, VN1G, MN1B, VN1B: array of Single;
    MN2G, VN2G, MN2B, VN2B: array of Single;
    MQKV, VQKV, MQKVB, VQKVB: array of Single;
    MProj, VProj, MProjB, VProjB: array of Single;
    MSobe, VSobe, MSobeB, VSobeB: array of Single;
    MDesce, VDesce, MDesceB, VDesceB: array of Single;
  end;

  TMachadoAdamState = record
    Initialized: Boolean;
    Step: Integer;
    MFicha, VFicha: array of Single;
    MPosicao, VPosicao: array of Single;
    MNFG, VNFG, MNFB, VNFB: array of Single;
    Blocos: array of TMachadoBlockAdam;
  end;

  TMachadoTrainResult = record
    StepsCompleted: Integer;
    InitialLoss: Single;
    FinalLoss: Single;
    BestValLoss: Single;
    ParamCount: Integer;
    ElapsedMs: QWord;
  end;

  { Metricas de auditoria estilo medir.py do Machadinho }
  TNGMachadoMetrics = record
    GPTCrossEntropy: Double;
    GPTPerplexity: Double;
    TrigramCrossEntropy: Double;
    RandomCrossEntropy: Double;
    GainVsTrigram: Double;
    LexicalValidityPct: Double;
    MedianCopyNGram: Integer;
    MaxCopyNGram: Integer;
    EvalTokens: Integer;
    SamplesEvaluated: Integer;
    ElapsedMs: QWord;
  end;

  { Motor TinyGPT int8 nativo em Pascal (Inferencia KV-Cache + Treino/Fine-Tune AdamW) }
  TMachadoGPTEngine = class
  private
    FLoaded: Boolean;
    FVocabSize: Integer;
    FContextSize: Integer;
    FLayers: Integer;
    FHeads: Integer;
    FWidth: Integer;
    FFicha: array of Single;
    FPosicao: array of Single;
    FNFG, FNFB: array of Single;
    FBlocos: array of TMachadoBlockWeights;
    FKCache: array of array of Single;
    FVCache: array of array of Single;
    FT: Integer;
    FTrava: TStringList;
    FTokenizer: TTokenList;
    FOwnsTokenizer: Boolean;
    FUseOpenGL: Boolean;
    FUseCPU: Boolean;
    FGLAcc: TNGOpenGLAccelerator;
    FLastOpenGLStatus: string;
    procedure LayerNorm(const X, G, B: array of Single; var OutVec: array of Single);
    procedure LinearAdd(const X, W, Bias: array of Single; InDim, OutDim: Integer; var OutVec: array of Single);
    function GELUApprox(const X: Single): Single; inline;
    function GELUDerivApprox(const X: Single): Single; inline;
    procedure InitAdamState(var State: TMachadoAdamState);
  public
    constructor Create(ATokenizer: TTokenList = nil);
    destructor Destroy; override;
    procedure Clear;
    procedure ResetCache;
    procedure LoadDefaultTrava;
    function ParamCount: Integer;

    { Inicializacao do zero estilo GPT-2 / Machadinho (init residual escalado) }
    procedure InitRandom(AVocab, AContext, ALayers, AHeads, AWidth: Integer; ASeed: Cardinal = 1839);

    { Persistencia compativel 100% com modelo.json + modelo.bin (int8 por linha) }
    function LoadFromDirectory(const ADir: string): Boolean;
    procedure SaveToDirectory(const ADir: string);

    { Inferencia com KV-Cache }
    function StepLogits(TokenID: Integer): TSingleDynArray;
    function Generate(const APrompt: string; AMaxNewTokens: Integer = 48;
      ATemperature: Single = 0.8; ATopP: Single = 0.92; AApplyLock: Boolean = True): string;

    { Avaliacao de Cross-Entropy sobre uma janela de tokens }
    function EvalSequenceLoss(const SeqIds: array of Integer): Single;

    { Treino & Fine-Tuning nativo 100% Free Pascal (Backprop analitico + AdamW beta2=0.98) }
    function TrainSequenceStep(const SeqIds: array of Integer; ALearningRate: Single;
      AWeightDecay: Single; AMaxGradNorm: Single; var State: TMachadoAdamState): Single;
    function TrainCorpus(const ATrainText, AValText: string;
      ASteps: Integer = 100; ABaseLR: Single = 1.5e-3; AWeightDecay: Single = 0.05;
      AWindowSize: Integer = 48; AFineTune: Boolean = False;
      AOnProgress: TNGTrainProgressEvent = nil): TMachadoTrainResult;

    property Loaded: Boolean read FLoaded;
    property VocabSize: Integer read FVocabSize;
    property ContextSize: Integer read FContextSize;
    property Layers: Integer read FLayers;
    property Heads: Integer read FHeads;
    property Width: Integer read FWidth;
    property Tokenizer: TTokenList read FTokenizer;
    property Trava: TStringList read FTrava;
    property UseOpenGL: Boolean read FUseOpenGL write FUseOpenGL;
    property UseCPU: Boolean read FUseCPU write FUseCPU;
    property LastOpenGLStatus: string read FLastOpenGLStatus;
  end;

  { TAINeuroGraph — Componente oficial da suíte CHATGPT }
  TAINeuroGraph = class(TAIBaseComponent)
  private
    FEngine: TNGDeepEngine;
    FSession: TNGSession;
    FMachadoGPT: TMachadoGPTEngine;
    FTokenizer: TTokenList;
    FDatasetGenerator: TAIDatasetGenerator;

    FMode: TAINGMode;
    FModelPath: string;
    FMachadoModelDir: string;
    FUseGraph: Boolean;
    FUseHiddenLayers: Boolean;
    FHiddenDim1: Integer;
    FHiddenDim2: Integer;
    FUseOpenGL: Boolean;
    FUseCPU: Boolean;
    FDecay: Single;
    FConfidence: Single;
    FEpochs: Integer;
    FLearningRate: Single;
    FRegularization: Single;
    FUseCosineDecay: Boolean;
    FWarmupEpochs: Integer;
    FMaxGradNorm: Single;
    FAdamBeta2: Single;
    FUseDecoupledWeightDecay: Boolean;
    FUseGELU: Boolean;
    FTemperature: Single;
    FTopP: Single;
    FUseWordFilter: Boolean;
    FUseInt8Quantization: Boolean;
    FMaxContextTurns: Integer;

    { Hiperparametros avancados do Bloco 1 }
    FBatchSize: Integer;
    FLabelSmoothing: Single;
    FDropoutRate: Single;
    FDeepWarmupEpochs: Integer;
    FEarlyStopPatience: Integer;
    FAutoBalanceWeights: Boolean;
    FNumThreads: Integer;

    FOnTrainProgress: TNGTrainProgressEvent;

    procedure SyncEngineConfig;
    procedure HandleEngineProgress(const Epoch, TotalEpochs: Integer;
      const Loss, Accuracy: Single; var AbortTraining: Boolean);
    procedure SetTokenizer(AValue: TTokenList);
    procedure SetDatasetGenerator(AValue: TAIDatasetGenerator);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    { Operacoes principais do motor NeuroGraph }
    procedure Clear;
    procedure ResetSession;
    function TrainExamples(const Examples: array of TNGExample): TNGEpochReportArray;
    function TrainExamplesWithValidation(const Examples, ValExamples: array of TNGExample): TNGEpochReportArray;
    function TrainFromDatasetGenerator(const ACategory: string = 'dataset'): TNGEpochReportArray;
    function LoadCorpusAndTrain(const AMachadoCorpusDir: string; AMaxPairs: Integer = 300): TNGEpochReportArray;
    function Ask(const AQuestion: string; AKeepContext: Boolean = True; AMaxTokens: Integer = 64): TNGGeneration;
    function GenerateText(const APrompt: string; AMaxTokens: Integer = 48): string;

    { Treino/Fine-Tuning nativo do TinyGPT em Free Pascal }
    function TrainTinyGPT(const ATrainText, AValText: string;
      ASteps: Integer = 100; ABaseLR: Single = 1.5e-3; AWindowSize: Integer = 48;
      AFineTune: Boolean = False): TMachadoTrainResult;

    { Auditoria completa estilo medir.py (Cross-Entropy, Trigramas EM, Fidelidade Lexical e Copia) }
    function EvaluateMachadoBenchmark(const ATrainText, AValText: string;
      AGenSamples: Integer = 12; AGenTokens: Integer = 32): TNGMachadoMetrics;

    { Persistencia (.ngs, .ngm, .ngq8 e modelo Machadinho int8) }
    procedure SaveModel(const AFileName: string = '');
    procedure LoadModel(const AFileName: string = '');
    function LoadMachadoModel(const ADir: string = ''): Boolean;
    procedure SaveMachadoModel(const ADir: string = '');

    { Calibracao e avaliacao }
    function CalibrateConfidence(const ValidationExamples: array of TNGExample): Single;
    function EvaluateDataset(const TestExamples: array of TNGExample): TNGEvalSummary;

    { Acesso direto ao motor e sessao para integracao avancada }
    property Engine: TNGDeepEngine read FEngine;
    property Session: TNGSession read FSession;
    property MachadoGPT: TMachadoGPTEngine read FMachadoGPT;
  published
    property Mode: TAINGMode read FMode write FMode default ngmWideDeep;
    property Tokenizer: TTokenList read FTokenizer write SetTokenizer;
    property DatasetGenerator: TAIDatasetGenerator read FDatasetGenerator write SetDatasetGenerator;
    property ModelPath: string read FModelPath write FModelPath;
    property MachadoModelDir: string read FMachadoModelDir write FMachadoModelDir;

    property UseGraph: Boolean read FUseGraph write FUseGraph default True;
    property UseHiddenLayers: Boolean read FUseHiddenLayers write FUseHiddenLayers default True;
    property HiddenDim1: Integer read FHiddenDim1 write FHiddenDim1 default 96;
    property HiddenDim2: Integer read FHiddenDim2 write FHiddenDim2 default 48;
    property UseOpenGL: Boolean read FUseOpenGL write FUseOpenGL default False;
    property UseCPU: Boolean read FUseCPU write FUseCPU default True;
    property Decay: Single read FDecay write FDecay;
    property Confidence: Single read FConfidence write FConfidence;
    property Epochs: Integer read FEpochs write FEpochs default 120;
    property LearningRate: Single read FLearningRate write FLearningRate;
    property Regularization: Single read FRegularization write FRegularization;

    { Hiperparametros trazidos do Machadinho }
    property UseCosineDecay: Boolean read FUseCosineDecay write FUseCosineDecay default True;
    property WarmupEpochs: Integer read FWarmupEpochs write FWarmupEpochs default 10;
    property MaxGradNorm: Single read FMaxGradNorm write FMaxGradNorm;
    property AdamBeta2: Single read FAdamBeta2 write FAdamBeta2;
    property UseDecoupledWeightDecay: Boolean read FUseDecoupledWeightDecay write FUseDecoupledWeightDecay default True;
    property UseGELU: Boolean read FUseGELU write FUseGELU default False;
    property Temperature: Single read FTemperature write FTemperature;
    property TopP: Single read FTopP write FTopP;
    property UseWordFilter: Boolean read FUseWordFilter write FUseWordFilter default True;
    property UseInt8Quantization: Boolean read FUseInt8Quantization write FUseInt8Quantization default False;
    property MaxContextTurns: Integer read FMaxContextTurns write FMaxContextTurns default 3;

    { Otimizacoes avancadas de treino (Bloco 1) }
    property BatchSize: Integer read FBatchSize write FBatchSize default 64;
    property LabelSmoothing: Single read FLabelSmoothing write FLabelSmoothing;
    property DropoutRate: Single read FDropoutRate write FDropoutRate;
    property DeepWarmupEpochs: Integer read FDeepWarmupEpochs write FDeepWarmupEpochs default 15;
    property EarlyStopPatience: Integer read FEarlyStopPatience write FEarlyStopPatience default 4;
    property AutoBalanceWeights: Boolean read FAutoBalanceWeights write FAutoBalanceWeights default True;
    property NumThreads: Integer read FNumThreads write FNumThreads default 0;

    property OnTrainProgress: TNGTrainProgressEvent read FOnTrainProgress write FOnTrainProgress;
    property Category default ccModel;
  end;

procedure Register;

implementation

uses
  fsetmain;

procedure Register;
begin
  RegisterComponents('AI Graph', [TAINeuroGraph]);
end;

{ ==================== TMachadoGPTEngine ==================== }

constructor TMachadoGPTEngine.Create(ATokenizer: TTokenList);
begin
  inherited Create;
  FLoaded := False;
  FT := 0;
  FUseOpenGL := False;
  FUseCPU := True;
  FGLAcc := nil;
  FLastOpenGLStatus := 'CPU Multi-Thread';
  FTrava := TStringList.Create;
  if ATokenizer <> nil then
  begin
    FTokenizer := ATokenizer;
    FOwnsTokenizer := False;
  end
  else
  begin
    FTokenizer := TTokenList.Create(nil);
    FOwnsTokenizer := True;
  end;
  LoadDefaultTrava;
end;

destructor TMachadoGPTEngine.Destroy;
begin
  FreeAndNil(FGLAcc);
  Clear;
  FTrava.Free;
  if FOwnsTokenizer then
    FTokenizer.Free;
  inherited Destroy;
end;

procedure TMachadoGPTEngine.LoadDefaultTrava;
const
  DEFAULT_TRAVA: array[0..20] of string = (
    'brux', 'feitiç', 'feitic', 'diab', 'endiab', 'demôn', 'demoni',
    'satan', 'satã', 'lúcif', 'lucif', 'belzeb', 'capeta', 'infern',
    'cartoman', 'sortíl', 'sortil', 'crioul', 'mulat', 'mucam', 'negrinh'
  );
var
  I: Integer;
begin
  FTrava.Clear;
  for I := Low(DEFAULT_TRAVA) to High(DEFAULT_TRAVA) do
    FTrava.Add(DEFAULT_TRAVA[I]);
end;

procedure TMachadoGPTEngine.Clear;
begin
  FLoaded := False;
  FT := 0;
  SetLength(FFicha, 0);
  SetLength(FPosicao, 0);
  SetLength(FNFG, 0);
  SetLength(FNFB, 0);
  SetLength(FBlocos, 0);
  SetLength(FKCache, 0);
  SetLength(FVCache, 0);
  FTrava.Clear;
end;

procedure TMachadoGPTEngine.ResetCache;
var
  C: Integer;
begin
  FT := 0;
  for C := 0 to High(FKCache) do
  begin
    if Length(FKCache[C]) > 0 then
      FillChar(FKCache[C][0], Length(FKCache[C]) * SizeOf(Single), 0);
    if Length(FVCache[C]) > 0 then
      FillChar(FVCache[C][0], Length(FVCache[C]) * SizeOf(Single), 0);
  end;
end;

function TMachadoGPTEngine.ParamCount: Integer;
var
  L: Integer;
begin
  Result := Length(FFicha) + Length(FPosicao) + Length(FNFG) + Length(FNFB);
  for L := 0 to High(FBlocos) do
    Inc(Result,
      Length(FBlocos[L].N1G) + Length(FBlocos[L].N1B) +
      Length(FBlocos[L].N2G) + Length(FBlocos[L].N2B) +
      Length(FBlocos[L].QKV) + Length(FBlocos[L].QKVB) +
      Length(FBlocos[L].Proj) + Length(FBlocos[L].ProjB) +
      Length(FBlocos[L].Sobe) + Length(FBlocos[L].SobeB) +
      Length(FBlocos[L].Desce) + Length(FBlocos[L].DesceB));
end;

procedure TMachadoGPTEngine.InitRandom(AVocab, AContext, ALayers, AHeads, AWidth: Integer; ASeed: Cardinal);
var
  RngState: Cardinal;
  L, I: Integer;
  ResScale: Single;

  {$PUSH}{$Q-}{$R-}
  function RandUniform: Double;
  begin
    RngState := RngState * 1664525 + 1013904223;
    Result := ((RngState shr 8) + 1.0) / 16777217.0;
  end;
  {$POP}

  function RandNormal(Sigma: Single): Single;
  var
    U1, U2: Double;
  begin
    U1 := RandUniform;
    U2 := RandUniform;
    Result := Sqrt(-2.0 * Ln(U1)) * Cos(2.0 * Pi * U2) * Sigma;
  end;

  procedure FillNorm(var Arr: array of Single; Sigma: Single);
  var
    K: Integer;
  begin
    for K := 0 to High(Arr) do
      Arr[K] := RandNormal(Sigma);
  end;

begin
  Clear;
  LoadDefaultTrava;
  RngState := ASeed;
  if RngState = 0 then RngState := 1839;

  FVocabSize := Max(16, AVocab);
  FContextSize := Max(16, AContext);
  FLayers := Max(1, ALayers);
  FHeads := Max(1, AHeads);
  FWidth := Max(FHeads, (AWidth div FHeads) * FHeads);

  ResScale := 0.02 / Sqrt(2.0 * FLayers);

  SetLength(FFicha, FVocabSize * FWidth);
  FillNorm(FFicha, 0.02);
  SetLength(FPosicao, FContextSize * FWidth);
  FillNorm(FPosicao, 0.02);

  SetLength(FNFG, FWidth);
  SetLength(FNFB, FWidth);
  for I := 0 to FWidth - 1 do
  begin
    FNFG[I] := 1.0;
    FNFB[I] := 0.0;
  end;

  SetLength(FBlocos, FLayers);
  SetLength(FKCache, FLayers);
  SetLength(FVCache, FLayers);
  for L := 0 to FLayers - 1 do
  begin
    SetLength(FKCache[L], FContextSize * FWidth);
    SetLength(FVCache[L], FContextSize * FWidth);

    SetLength(FBlocos[L].N1G, FWidth);
    SetLength(FBlocos[L].N1B, FWidth);
    SetLength(FBlocos[L].N2G, FWidth);
    SetLength(FBlocos[L].N2B, FWidth);
    for I := 0 to FWidth - 1 do
    begin
      FBlocos[L].N1G[I] := 1.0; FBlocos[L].N1B[I] := 0.0;
      FBlocos[L].N2G[I] := 1.0; FBlocos[L].N2B[I] := 0.0;
    end;

    SetLength(FBlocos[L].QKV, FWidth * 3 * FWidth);
    FillNorm(FBlocos[L].QKV, 0.02);
    SetLength(FBlocos[L].QKVB, 3 * FWidth);
    FillChar(FBlocos[L].QKVB[0], 3 * FWidth * SizeOf(Single), 0);

    SetLength(FBlocos[L].Proj, FWidth * FWidth);
    FillNorm(FBlocos[L].Proj, ResScale);
    SetLength(FBlocos[L].ProjB, FWidth);
    FillChar(FBlocos[L].ProjB[0], FWidth * SizeOf(Single), 0);

    SetLength(FBlocos[L].Sobe, FWidth * 4 * FWidth);
    FillNorm(FBlocos[L].Sobe, 0.02);
    SetLength(FBlocos[L].SobeB, 4 * FWidth);
    FillChar(FBlocos[L].SobeB[0], 4 * FWidth * SizeOf(Single), 0);

    SetLength(FBlocos[L].Desce, 4 * FWidth * FWidth);
    FillNorm(FBlocos[L].Desce, ResScale);
    SetLength(FBlocos[L].DesceB, FWidth);
    FillChar(FBlocos[L].DesceB[0], FWidth * SizeOf(Single), 0);
  end;

  FLoaded := True;
  ResetCache;
end;

function TMachadoGPTEngine.GELUApprox(const X: Single): Single;
begin
  if X <= -10.0 then Exit(0.0);
  if X >= 10.0 then Exit(X);
  Result := 0.5 * X * (1.0 + Tanh(0.7978845608028654 * (X + 0.044715 * X * X * X)));
end;

function TMachadoGPTEngine.GELUDerivApprox(const X: Single): Single;
const
  SQRT_2_OVER_PI = 0.7978845608028654;
var
  Inner, T, Sech2, DInner: Single;
begin
  if X <= -10.0 then Exit(0.0);
  if X >= 10.0 then Exit(1.0);
  Inner := SQRT_2_OVER_PI * (X + 0.044715 * X * X * X);
  T := Tanh(Inner);
  Sech2 := 1.0 - T * T;
  DInner := SQRT_2_OVER_PI * (1.0 + 3.0 * 0.044715 * X * X);
  Result := 0.5 * (1.0 + T) + 0.5 * X * Sech2 * DInner;
end;

procedure TMachadoGPTEngine.LayerNorm(const X, G, B: array of Single; var OutVec: array of Single);
var
  I, N: Integer;
  Mean, VarSum, InvStd, Diff: Single;
begin
  N := Length(X);
  Mean := 0.0;
  for I := 0 to N - 1 do Mean := Mean + X[I];
  Mean := Mean / N;
  VarSum := 0.0;
  for I := 0 to N - 1 do
  begin
    Diff := X[I] - Mean;
    VarSum := VarSum + Diff * Diff;
  end;
  InvStd := 1.0 / Sqrt(VarSum / N + 1e-5);
  for I := 0 to N - 1 do
    OutVec[I] := (X[I] - Mean) * InvStd * G[I] + B[I];
end;

procedure TMachadoGPTEngine.LinearAdd(const X, W, Bias: array of Single;
  InDim, OutDim: Integer; var OutVec: array of Single);
var
  I, J, K: Integer;
  A: Single;
begin
  for J := 0 to OutDim - 1 do OutVec[J] := Bias[J];
  for I := 0 to InDim - 1 do
  begin
    A := X[I];
    if A = 0.0 then Continue;
    K := I * OutDim;
    for J := 0 to OutDim - 1 do
      OutVec[J] := OutVec[J] + A * W[K + J];
  end;
end;

function TMachadoGPTEngine.LoadFromDirectory(const ADir: string): Boolean;
var
  JsonPath, BinPath, JsonText, Nome, Tipo: string;
  SL: TStringList;
  Data: TJSONData;
  Root, CfgObj, MObj: TJSONObject;
  MapaArr, FormaArr, TravaArr: TJSONArray;
  FS: TFileStream;
  BinBuf: array of Byte;
  I, J, R, C, Rows, Cols, TotalN, Inicio, LayerIdx, DotPos: Integer;
  WVec: array of Single;
  Scales: array of Single;
  QPtr: PShortInt;
  SPtr: PSingle;
  Suffix: string;
begin
  Result := False;
  Clear;

  JsonPath := IncludeTrailingPathDelimiter(ADir) + 'modelo.json';
  BinPath := IncludeTrailingPathDelimiter(ADir) + 'modelo.bin';
  if (not FileExists(JsonPath)) or (not FileExists(BinPath)) then Exit;

  SL := TStringList.Create;
  try
    SL.LoadFromFile(JsonPath);
    JsonText := SL.Text;
  finally
    SL.Free;
  end;

  FTokenizer.LoadBPEFromJSON(JsonText);

  FS := TFileStream.Create(BinPath, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(BinBuf, FS.Size);
    if FS.Size > 0 then
      FS.ReadBuffer(BinBuf[0], FS.Size);
  finally
    FS.Free;
  end;

  Data := GetJSON(JsonText);
  try
    if not (Data is TJSONObject) then Exit;
    Root := TJSONObject(Data);
    CfgObj := Root.Objects['config'];
    FVocabSize := CfgObj.Integers['vocab'];
    FContextSize := CfgObj.Integers['contexto'];
    FLayers := CfgObj.Integers['camadas'];
    FHeads := CfgObj.Integers['cabecas'];
    FWidth := CfgObj.Integers['largura'];

    SetLength(FBlocos, FLayers);
    SetLength(FKCache, FLayers);
    SetLength(FVCache, FLayers);
    for I := 0 to FLayers - 1 do
    begin
      SetLength(FKCache[I], FContextSize * FWidth);
      SetLength(FVCache[I], FContextSize * FWidth);
    end;

    TravaArr := Root.Find('trava') as TJSONArray;
    if TravaArr <> nil then
      for I := 0 to TravaArr.Count - 1 do
        FTrava.Add(TravaArr.Strings[I])
    else
      LoadDefaultTrava;

    MapaArr := Root.Arrays['mapa'];
    for I := 0 to MapaArr.Count - 1 do
    begin
      MObj := MapaArr.Objects[I];
      Nome := MObj.Strings['nome'];
      Tipo := MObj.Strings['tipo'];
      Inicio := MObj.Integers['inicio'];
      FormaArr := MObj.Arrays['forma'];
      TotalN := 1;
      for J := 0 to FormaArr.Count - 1 do
        TotalN := TotalN * FormaArr.Integers[J];

      SetLength(WVec, TotalN);
      if Tipo = 'f32' then
      begin
        Move(BinBuf[Inicio], WVec[0], TotalN * SizeOf(Single));
      end
      else
      begin
        Rows := FormaArr.Integers[0];
        Cols := TotalN div Rows;
        SetLength(Scales, Rows);
        SPtr := PSingle(@BinBuf[Inicio]);
        for R := 0 to Rows - 1 do
          Scales[R] := SPtr[R];
        QPtr := PShortInt(@BinBuf[Inicio + Rows * SizeOf(Single)]);
        for R := 0 to Rows - 1 do
          for C := 0 to Cols - 1 do
            WVec[R * Cols + C] := QPtr[R * Cols + C] * Scales[R];
      end;

      if Nome = 'ficha' then FFicha := Copy(WVec)
      else if Nome = 'posicao' then FPosicao := Copy(WVec)
      else if Nome = 'nfg' then FNFG := Copy(WVec)
      else if Nome = 'nfb' then FNFB := Copy(WVec)
      else if (Length(Nome) > 2) and (Nome[1] = 'b') then
      begin
        DotPos := Pos('.', Nome);
        if DotPos > 2 then
        begin
          LayerIdx := StrToIntDef(Copy(Nome, 2, DotPos - 2), -1);
          Suffix := Copy(Nome, DotPos + 1, Length(Nome));
          if (LayerIdx >= 0) and (LayerIdx < FLayers) then
          begin
            if Suffix = 'n1g' then FBlocos[LayerIdx].N1G := Copy(WVec)
            else if Suffix = 'n1b' then FBlocos[LayerIdx].N1B := Copy(WVec)
            else if Suffix = 'n2g' then FBlocos[LayerIdx].N2G := Copy(WVec)
            else if Suffix = 'n2b' then FBlocos[LayerIdx].N2B := Copy(WVec)
            else if Suffix = 'qkv' then FBlocos[LayerIdx].QKV := Copy(WVec)
            else if Suffix = 'qkvb' then FBlocos[LayerIdx].QKVB := Copy(WVec)
            else if Suffix = 'proj' then FBlocos[LayerIdx].Proj := Copy(WVec)
            else if Suffix = 'projb' then FBlocos[LayerIdx].ProjB := Copy(WVec)
            else if Suffix = 'sobe' then FBlocos[LayerIdx].Sobe := Copy(WVec)
            else if Suffix = 'sobeb' then FBlocos[LayerIdx].SobeB := Copy(WVec)
            else if Suffix = 'desce' then FBlocos[LayerIdx].Desce := Copy(WVec)
            else if Suffix = 'desceb' then FBlocos[LayerIdx].DesceB := Copy(WVec);
          end;
        end;
      end;
    end;

    FLoaded := (Length(FFicha) > 0) and (FLayers > 0);
    ResetCache;
    Result := FLoaded;
  finally
    Data.Free;
  end;
end;

{ Exporta modelo no formato binario identico ao exportar.py do Machadinho (int8 por linha + f32 1D) }
procedure TMachadoGPTEngine.SaveToDirectory(const ADir: string);
var
  OutDir, BinPath, JsonPath: string;
  MS: TMemoryStream;
  Root, CfgObj, EntryObj: TJSONObject;
  MapaArr, FormaArr, TravaArr, VocabArr, FusoesArr, PairArr: TJSONArray;
  I, L: Integer;
  SL: TStringList;
  TokJson: TJSONData;
  TokFile: string;

  procedure Pad4;
  var
    Z: Byte;
  begin
    Z := 0;
    while (MS.Size mod 4) <> 0 do
      MS.WriteBuffer(Z, 1);
  end;

  procedure WriteTensor1D(const AName: string; const W: array of Single);
  var
    StartOff: Int64;
  begin
    StartOff := MS.Size;
    if Length(W) > 0 then
      MS.WriteBuffer(W[0], Length(W) * SizeOf(Single));
    Pad4;
    EntryObj := TJSONObject.Create;
    EntryObj.Add('nome', AName);
    FormaArr := TJSONArray.Create;
    FormaArr.Add(Length(W));
    EntryObj.Add('forma', FormaArr);
    EntryObj.Add('tipo', 'f32');
    EntryObj.Add('inicio', StartOff);
    MapaArr.Add(EntryObj);
  end;

  procedure WriteTensor2DInt8(const AName: string; const W: array of Single; Rows, Cols: Integer);
  var
    StartOff: Int64;
    R, C, Off: Integer;
    Scales: array of Single;
    QBuf: array of ShortInt;
    RowMax: Single;
  begin
    StartOff := MS.Size;
    SetLength(Scales, Rows);
    SetLength(QBuf, Rows * Cols);
    for R := 0 to Rows - 1 do
    begin
      Off := R * Cols;
      RowMax := 1e-9;
      for C := 0 to Cols - 1 do
        if Abs(W[Off + C]) > RowMax then RowMax := Abs(W[Off + C]);
      Scales[R] := RowMax / 127.0;
      for C := 0 to Cols - 1 do
        QBuf[Off + C] := ShortInt(Round(EnsureRange(W[Off + C] / Scales[R], -127.0, 127.0)));
    end;
    if Rows > 0 then MS.WriteBuffer(Scales[0], Rows * SizeOf(Single));
    if Rows * Cols > 0 then MS.WriteBuffer(QBuf[0], Rows * Cols * SizeOf(ShortInt));
    Pad4;

    EntryObj := TJSONObject.Create;
    EntryObj.Add('nome', AName);
    FormaArr := TJSONArray.Create;
    FormaArr.Add(Rows);
    FormaArr.Add(Cols);
    EntryObj.Add('forma', FormaArr);
    EntryObj.Add('tipo', 'int8');
    EntryObj.Add('inicio', StartOff);
    MapaArr.Add(EntryObj);
  end;

begin
  if not FLoaded then Exit;
  OutDir := IncludeTrailingPathDelimiter(ADir);
  ForceDirectories(OutDir);
  BinPath := OutDir + 'modelo.bin';
  JsonPath := OutDir + 'modelo.json';

  MS := TMemoryStream.Create;
  Root := TJSONObject.Create;
  try
    MapaArr := TJSONArray.Create;
    WriteTensor2DInt8('ficha', FFicha, FVocabSize, FWidth);
    WriteTensor2DInt8('posicao', FPosicao, FContextSize, FWidth);
    WriteTensor1D('nfg', FNFG);
    WriteTensor1D('nfb', FNFB);

    for L := 0 to FLayers - 1 do
    begin
      WriteTensor2DInt8(Format('b%d.desce', [L]), FBlocos[L].Desce, 4 * FWidth, FWidth);
      WriteTensor1D(Format('b%d.desceb', [L]), FBlocos[L].DesceB);
      WriteTensor1D(Format('b%d.n1b', [L]), FBlocos[L].N1B);
      WriteTensor1D(Format('b%d.n1g', [L]), FBlocos[L].N1G);
      WriteTensor1D(Format('b%d.n2b', [L]), FBlocos[L].N2B);
      WriteTensor1D(Format('b%d.n2g', [L]), FBlocos[L].N2G);
      WriteTensor2DInt8(Format('b%d.proj', [L]), FBlocos[L].Proj, FWidth, FWidth);
      WriteTensor1D(Format('b%d.projb', [L]), FBlocos[L].ProjB);
      WriteTensor2DInt8(Format('b%d.qkv', [L]), FBlocos[L].QKV, FWidth, 3 * FWidth);
      WriteTensor1D(Format('b%d.qkvb', [L]), FBlocos[L].QKVB);
      WriteTensor2DInt8(Format('b%d.sobe', [L]), FBlocos[L].Sobe, FWidth, 4 * FWidth);
      WriteTensor1D(Format('b%d.sobeb', [L]), FBlocos[L].SobeB);
    end;

    MS.SaveToFile(BinPath);

    CfgObj := TJSONObject.Create;
    CfgObj.Add('vocab', FVocabSize);
    CfgObj.Add('contexto', FContextSize);
    CfgObj.Add('camadas', FLayers);
    CfgObj.Add('cabecas', FHeads);
    CfgObj.Add('largura', FWidth);
    Root.Add('config', CfgObj);
    Root.Add('bytes', MS.Size);
    Root.Add('parametros', ParamCount);

    TravaArr := TJSONArray.Create;
    for I := 0 to FTrava.Count - 1 do TravaArr.Add(FTrava[I]);
    Root.Add('trava', TravaArr);
    Root.Add('mapa', MapaArr);

    { Salva vocab e fusoes BPE a partir do TTokenList }
    TokFile := OutDir + '_tmp_bpe.json';
    FTokenizer.SaveBPEToFile(TokFile);
    SL := TStringList.Create;
    try
      SL.LoadFromFile(TokFile);
      TokJson := GetJSON(SL.Text);
      try
        if TokJson is TJSONObject then
        begin
          VocabArr := TJSONObject(TokJson).Find('vocab') as TJSONArray;
          if VocabArr <> nil then Root.Add('vocab', VocabArr.Clone)
          else Root.Add('vocab', TJSONArray.Create);
          FusoesArr := TJSONObject(TokJson).Find('fusoes') as TJSONArray;
          if FusoesArr <> nil then Root.Add('fusoes', FusoesArr.Clone)
          else Root.Add('fusoes', TJSONArray.Create);
        end;
      finally
        TokJson.Free;
      end;
      if FileExists(TokFile) then DeleteFile(TokFile);
      SL.Text := Root.AsJSON;
      SL.SaveToFile(JsonPath);
    finally
      SL.Free;
    end;
  finally
    Root.Free;
    MS.Free;
  end;
  PairArr := nil;
  if PairArr <> nil then;
end;

function TMachadoGPTEngine.StepLogits(TokenID: Integer): TSingleDynArray;
var
  D, DC, C, A, I, J, Ini, F, KOff, CurT: Integer;
  Raiz, Maior, Soma, S, W: Single;
  X, H, QKV, Junto, OVec, SobeVec, Notas: array of Single;
begin
  Result := nil;
  if not FLoaded then Exit;
  if (TokenID < 0) or (TokenID >= FVocabSize) then TokenID := 0;
  if FT >= FContextSize then ResetCache;

  CurT := FT;
  Inc(FT);

  D := FWidth;
  DC := D div FHeads;
  Raiz := 1.0 / Sqrt(DC);

  SetLength(X, D);
  SetLength(H, D);
  SetLength(QKV, 3 * D);
  SetLength(Junto, D);
  SetLength(OVec, D);
  SetLength(SobeVec, 4 * D);
  SetLength(Notas, CurT + 1);

  for I := 0 to D - 1 do
    X[I] := FFicha[TokenID * D + I] + FPosicao[CurT * D + I];

  for C := 0 to FLayers - 1 do
  begin
    LayerNorm(X, FBlocos[C].N1G, FBlocos[C].N1B, H);
    LinearAdd(H, FBlocos[C].QKV, FBlocos[C].QKVB, D, 3 * D, QKV);

    Move(QKV[D], FKCache[C][CurT * D], D * SizeOf(Single));
    Move(QKV[2 * D], FVCache[C][CurT * D], D * SizeOf(Single));

    FillChar(Junto[0], D * SizeOf(Single), 0);
    for A := 0 to FHeads - 1 do
    begin
      Ini := A * DC;
      Maior := -1e30;
      for J := 0 to CurT do
      begin
        S := 0.0;
        KOff := J * D + Ini;
        for I := 0 to DC - 1 do
          S := S + QKV[Ini + I] * FKCache[C][KOff + I];
        Notas[J] := S * Raiz;
        if Notas[J] > Maior then Maior := Notas[J];
      end;

      Soma := 0.0;
      for J := 0 to CurT do
      begin
        Notas[J] := Exp(Notas[J] - Maior);
        Soma := Soma + Notas[J];
      end;

      for J := 0 to CurT do
      begin
        W := Notas[J] / Soma;
        KOff := J * D + Ini;
        for I := 0 to DC - 1 do
          Junto[Ini + I] := Junto[Ini + I] + W * FVCache[C][KOff + I];
      end;
    end;

    LinearAdd(Junto, FBlocos[C].Proj, FBlocos[C].ProjB, D, D, OVec);
    for I := 0 to D - 1 do X[I] := X[I] + OVec[I];

    LayerNorm(X, FBlocos[C].N2G, FBlocos[C].N2B, H);
    LinearAdd(H, FBlocos[C].Sobe, FBlocos[C].SobeB, D, 4 * D, SobeVec);
    for I := 0 to 4 * D - 1 do SobeVec[I] := GELUApprox(SobeVec[I]);
    LinearAdd(SobeVec, FBlocos[C].Desce, FBlocos[C].DesceB, 4 * D, D, OVec);
    for I := 0 to D - 1 do X[I] := X[I] + OVec[I];
  end;

  LayerNorm(X, FNFG, FNFB, H);
  SetLength(Result, FVocabSize);
  for F := 0 to FVocabSize - 1 do
  begin
    S := 0.0;
    KOff := F * D;
    for I := 0 to D - 1 do
      S := S + H[I] * FFicha[KOff + I];
    Result[F] := S;
  end;
end;

function TMachadoGPTEngine.Generate(const APrompt: string; AMaxNewTokens: Integer;
  ATemperature: Single; ATopP: Single; AApplyLock: Boolean): string;
var
  PromptIds, OutIds: TTokenIDArray;
  Logits, Probs: TSingleDynArray;
  I, Step, BestIdx, N, Picked, CurLen: Integer;
  Maior, Soma, R, Acc, Temp: Single;
  CurWord, TokStr, CleanTok: string;
  Order: array of Integer;
  TmpIdx, J, K: Integer;
  Blocked: Boolean;
begin
  Result := '';
  if not FLoaded then Exit;

  ResetCache;
  PromptIds := FTokenizer.EncodeBPE(APrompt);
  if Length(PromptIds) = 0 then Exit;

  if Length(PromptIds) >= FContextSize then
    PromptIds := Copy(PromptIds, Length(PromptIds) - (FContextSize div 2), FContextSize div 2);

  Logits := nil;
  for I := 0 to High(PromptIds) do
    Logits := StepLogits(PromptIds[I]);

  SetLength(OutIds, AMaxNewTokens);
  CurLen := 0;
  CurWord := '';
  Temp := ATemperature;
  if Temp < 0.05 then Temp := 0.05;

  SetLength(Probs, FVocabSize);
  SetLength(Order, FVocabSize);

  for Step := 0 to AMaxNewTokens - 1 do
  begin
    if FT >= FContextSize then
    begin
      ResetCache;
      N := Min(64, CurLen);
      for I := CurLen - N to CurLen - 1 do
        Logits := StepLogits(OutIds[I]);
    end;

    Maior := Logits[0];
    BestIdx := 0;
    for I := 1 to FVocabSize - 1 do
      if Logits[I] > Maior then
      begin
        Maior := Logits[I];
        BestIdx := I;
      end;

    if ATemperature <= 0.001 then
      Picked := BestIdx
    else
    begin
      Soma := 0.0;
      for I := 0 to FVocabSize - 1 do
      begin
        Probs[I] := Exp((Logits[I] - Maior) / Temp);
        Soma := Soma + Probs[I];
      end;
      for I := 0 to FVocabSize - 1 do
        Probs[I] := Probs[I] / Soma;

      if AApplyLock and (FTrava.Count > 0) then
      begin
        Soma := 0.0;
        for I := 0 to FVocabSize - 1 do
        begin
          TokStr := UTF8LowerCase(FTokenizer.BPETokens[I]);
          CleanTok := Trim(TokStr);
          if (TokStr <> '') and (TokStr[1] <> ' ') then
            CleanTok := CurWord + CleanTok;
          Blocked := False;
          if Length(CleanTok) > 3 then
            for J := 0 to FTrava.Count - 1 do
              if (FTrava[J] <> '') and (Pos(FTrava[J], CleanTok) = 1) then
              begin
                Blocked := True;
                Break;
              end;
          if Blocked then Probs[I] := 0.0;
          Soma := Soma + Probs[I];
        end;
        if Soma > 0.0 then
          for I := 0 to FVocabSize - 1 do
            Probs[I] := Probs[I] / Soma;
      end;

      for I := 0 to FVocabSize - 1 do Order[I] := I;
      for I := 0 to Min(63, FVocabSize - 1) do
      begin
        BestIdx := I;
        for J := I + 1 to FVocabSize - 1 do
          if Probs[Order[J]] > Probs[Order[BestIdx]] then BestIdx := J;
        TmpIdx := Order[I];
        Order[I] := Order[BestIdx];
        Order[BestIdx] := TmpIdx;
      end;

      Acc := 0.0;
      K := 0;
      while (K < Min(64, FVocabSize)) and (Acc < EnsureRange(ATopP, 0.1, 1.0)) do
      begin
        Acc := Acc + Probs[Order[K]];
        Inc(K);
      end;
      if K = 0 then K := 1;

      R := Random * Acc;
      Picked := Order[0];
      for I := 0 to K - 1 do
      begin
        R := R - Probs[Order[I]];
        if R <= 0.0 then
        begin
          Picked := Order[I];
          Break;
        end;
      end;
    end;

    OutIds[CurLen] := Picked;
    Inc(CurLen);

    TokStr := UTF8LowerCase(FTokenizer.BPETokens[Picked]);
    if (TokStr <> '') and (TokStr[1] = ' ') then
      CurWord := Trim(TokStr)
    else
      CurWord := CurWord + Trim(TokStr);

    Logits := StepLogits(Picked);
  end;

  SetLength(OutIds, CurLen);
  Result := FTokenizer.DecodeBPE(OutIds);
end;

function TMachadoGPTEngine.EvalSequenceLoss(const SeqIds: array of Integer): Single;
var
  T, I, V, Target: Integer;
  Logits: TSingleDynArray;
  MaxL, SumExp, LossSum: Double;
begin
  Result := 0.0;
  if (not FLoaded) or (Length(SeqIds) < 2) then Exit;
  T := Min(Length(SeqIds) - 1, FContextSize);
  ResetCache;
  LossSum := 0.0;
  for I := 0 to T - 1 do
  begin
    Logits := StepLogits(SeqIds[I]);
    Target := SeqIds[I + 1];
    if (Target < 0) or (Target >= FVocabSize) then Target := 0;
    MaxL := Logits[0];
    for V := 1 to FVocabSize - 1 do
      if Logits[V] > MaxL then MaxL := Logits[V];
    SumExp := 0.0;
    for V := 0 to FVocabSize - 1 do
      if Logits[V] - MaxL > -35.0 then
        SumExp := SumExp + Exp(Logits[V] - MaxL);
    LossSum := LossSum + (MaxL + Ln(Max(1e-12, SumExp)) - Logits[Target]);
  end;
  Result := LossSum / T;
end;

procedure TMachadoGPTEngine.InitAdamState(var State: TMachadoAdamState);
var
  L: Integer;
begin
  State.Step := 0;
  SetLength(State.MFicha, Length(FFicha)); FillChar(State.MFicha[0], Length(FFicha) * SizeOf(Single), 0);
  SetLength(State.VFicha, Length(FFicha)); FillChar(State.VFicha[0], Length(FFicha) * SizeOf(Single), 0);
  SetLength(State.MPosicao, Length(FPosicao)); FillChar(State.MPosicao[0], Length(FPosicao) * SizeOf(Single), 0);
  SetLength(State.VPosicao, Length(FPosicao)); FillChar(State.VPosicao[0], Length(FPosicao) * SizeOf(Single), 0);
  SetLength(State.MNFG, Length(FNFG)); FillChar(State.MNFG[0], Length(FNFG) * SizeOf(Single), 0);
  SetLength(State.VNFG, Length(FNFG)); FillChar(State.VNFG[0], Length(FNFG) * SizeOf(Single), 0);
  SetLength(State.MNFB, Length(FNFB)); FillChar(State.MNFB[0], Length(FNFB) * SizeOf(Single), 0);
  SetLength(State.VNFB, Length(FNFB)); FillChar(State.VNFB[0], Length(FNFB) * SizeOf(Single), 0);

  SetLength(State.Blocos, FLayers);
  for L := 0 to FLayers - 1 do
  begin
    SetLength(State.Blocos[L].MN1G, Length(FBlocos[L].N1G)); FillChar(State.Blocos[L].MN1G[0], Length(FBlocos[L].N1G) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].VN1G, Length(FBlocos[L].N1G)); FillChar(State.Blocos[L].VN1G[0], Length(FBlocos[L].N1G) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].MN1B, Length(FBlocos[L].N1B)); FillChar(State.Blocos[L].MN1B[0], Length(FBlocos[L].N1B) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].VN1B, Length(FBlocos[L].N1B)); FillChar(State.Blocos[L].VN1B[0], Length(FBlocos[L].N1B) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].MN2G, Length(FBlocos[L].N2G)); FillChar(State.Blocos[L].MN2G[0], Length(FBlocos[L].N2G) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].VN2G, Length(FBlocos[L].N2G)); FillChar(State.Blocos[L].VN2G[0], Length(FBlocos[L].N2G) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].MN2B, Length(FBlocos[L].N2B)); FillChar(State.Blocos[L].MN2B[0], Length(FBlocos[L].N2B) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].VN2B, Length(FBlocos[L].N2B)); FillChar(State.Blocos[L].VN2B[0], Length(FBlocos[L].N2B) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].MQKV, Length(FBlocos[L].QKV)); FillChar(State.Blocos[L].MQKV[0], Length(FBlocos[L].QKV) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].VQKV, Length(FBlocos[L].QKV)); FillChar(State.Blocos[L].VQKV[0], Length(FBlocos[L].QKV) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].MQKVB, Length(FBlocos[L].QKVB)); FillChar(State.Blocos[L].MQKVB[0], Length(FBlocos[L].QKVB) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].VQKVB, Length(FBlocos[L].QKVB)); FillChar(State.Blocos[L].VQKVB[0], Length(FBlocos[L].QKVB) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].MProj, Length(FBlocos[L].Proj)); FillChar(State.Blocos[L].MProj[0], Length(FBlocos[L].Proj) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].VProj, Length(FBlocos[L].Proj)); FillChar(State.Blocos[L].VProj[0], Length(FBlocos[L].Proj) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].MProjB, Length(FBlocos[L].ProjB)); FillChar(State.Blocos[L].MProjB[0], Length(FBlocos[L].ProjB) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].VProjB, Length(FBlocos[L].ProjB)); FillChar(State.Blocos[L].VProjB[0], Length(FBlocos[L].ProjB) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].MSobe, Length(FBlocos[L].Sobe)); FillChar(State.Blocos[L].MSobe[0], Length(FBlocos[L].Sobe) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].VSobe, Length(FBlocos[L].Sobe)); FillChar(State.Blocos[L].VSobe[0], Length(FBlocos[L].Sobe) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].MSobeB, Length(FBlocos[L].SobeB)); FillChar(State.Blocos[L].MSobeB[0], Length(FBlocos[L].SobeB) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].VSobeB, Length(FBlocos[L].SobeB)); FillChar(State.Blocos[L].VSobeB[0], Length(FBlocos[L].SobeB) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].MDesce, Length(FBlocos[L].Desce)); FillChar(State.Blocos[L].MDesce[0], Length(FBlocos[L].Desce) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].VDesce, Length(FBlocos[L].Desce)); FillChar(State.Blocos[L].VDesce[0], Length(FBlocos[L].Desce) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].MDesceB, Length(FBlocos[L].DesceB)); FillChar(State.Blocos[L].MDesceB[0], Length(FBlocos[L].DesceB) * SizeOf(Single), 0);
    SetLength(State.Blocos[L].VDesceB, Length(FBlocos[L].DesceB)); FillChar(State.Blocos[L].VDesceB[0], Length(FBlocos[L].DesceB) * SizeOf(Single), 0);
  end;
  State.Initialized := True;
end;

{ Forward + Backward analitico completo do Transformer causal + AdamW seletivo beta2=0.98 }
function TMachadoGPTEngine.TrainSequenceStep(const SeqIds: array of Integer;
  ALearningRate: Single; AWeightDecay: Single; AMaxGradNorm: Single;
  var State: TMachadoAdamState): Single;
type
  TLayerAct = record
    Norm1, LN1Out: array of Single;   // [T * D]
    InvStd1: array of Single;         // [T]
    QKV: array of Single;             // [T * 3 * D]
    AttnP: array of Single;           // [H * T * T]
    AttnOut: array of Single;         // [T * D]
    Norm2, LN2Out: array of Single;   // [T * D]
    InvStd2: array of Single;         // [T]
    FFNPre, FFNAct: array of Single;  // [T * 4 * D]
  end;
var
  T, D, D4, D3, DC, V, L, PosT, J, I, U, H, HOff, TokIn, TokTgt: Integer;
  X, NormF, HFinal, dX, dHFinal, dLNOut, dQKV, dAttnOut, dFFNAct, dFFNPre: array of Single;
  InvStdF, Logits, Probs, dP: array of Single;
  Acts: array of TLayerAct;

  GFicha, GPosicao, GNFG, GNFB: array of Single;
  GBlocos: array of TMachadoBlockWeights;

  Scale, Mean, VarSum, InvS, Diff, MaxL, SumExp, LossSum, S, Dot, dSc, W: Single;
  GradNormSq, ClipScale, BiasC1, BiasC2, StepSc: Double;

  procedure LNForwardSeq(const InX, G, B: array of Single;
    var NormOut, LNOut, InvStds: array of Single);
  var
    Pt, K, Off: Integer;
    Mn, Vs, Iv, Df: Single;
  begin
    for Pt := 0 to T - 1 do
    begin
      Off := Pt * D;
      Mn := 0.0;
      for K := 0 to D - 1 do Mn := Mn + InX[Off + K];
      Mn := Mn / D;
      Vs := 0.0;
      for K := 0 to D - 1 do
      begin
        Df := InX[Off + K] - Mn;
        Vs := Vs + Df * Df;
      end;
      Iv := 1.0 / Sqrt(Vs / D + 1e-5);
      InvStds[Pt] := Iv;
      for K := 0 to D - 1 do
      begin
        NormOut[Off + K] := (InX[Off + K] - Mn) * Iv;
        LNOut[Off + K] := NormOut[Off + K] * G[K] + B[K];
      end;
    end;
  end;

  procedure LNBackwardSeqAdd(const dY, NormIn, InvStds, G: array of Single;
    var dG, dB, dXAcc: array of Single);
  var
    Pt, K, Off: Integer;
    MeanDN, MeanDNN, dN, Iv: Single;
  begin
    for Pt := 0 to T - 1 do
    begin
      Off := Pt * D;
      Iv := InvStds[Pt];
      MeanDN := 0.0;
      MeanDNN := 0.0;
      for K := 0 to D - 1 do
      begin
        dG[K] := dG[K] + dY[Off + K] * NormIn[Off + K];
        dB[K] := dB[K] + dY[Off + K];
        dN := dY[Off + K] * G[K];
        MeanDN := MeanDN + dN;
        MeanDNN := MeanDNN + dN * NormIn[Off + K];
      end;
      MeanDN := MeanDN / D;
      MeanDNN := MeanDNN / D;
      for K := 0 to D - 1 do
      begin
        dN := dY[Off + K] * G[K];
        dXAcc[Off + K] := dXAcc[Off + K] + Iv * (dN - MeanDN - NormIn[Off + K] * MeanDNN);
      end;
    end;
  end;

  function SumSq(const A: array of Single): Double;
  var
    K: Integer;
  begin
    Result := 0.0;
    for K := 0 to High(A) do Result := Result + Double(A[K]) * Double(A[K]);
  end;

  procedure AdamWUpdate(var Param, M, VArr: array of Single; const Grad: array of Single; DecayRate: Single);
  var
    K: Integer;
    GVal: Double;
  begin
    for K := 0 to High(Param) do
    begin
      GVal := Grad[K] * ClipScale;
      M[K] := 0.9 * M[K] + 0.1 * GVal;
      VArr[K] := 0.98 * VArr[K] + 0.02 * GVal * GVal;
      Param[K] := Param[K] - StepSc * (M[K] / (Sqrt(VArr[K]) + 1e-8)) - ALearningRate * DecayRate * Param[K];
    end;
  end;

begin
  Result := 0.0;
  if (not FLoaded) or (Length(SeqIds) < 2) then Exit;
  if not State.Initialized then InitAdamState(State);

  T := Min(Length(SeqIds) - 1, FContextSize);
  D := FWidth;
  D3 := 3 * D;
  D4 := 4 * D;
  DC := D div FHeads;
  V := FVocabSize;
  Scale := 1.0 / Sqrt(DC);

  SetLength(X, T * D);
  SetLength(NormF, T * D);
  SetLength(HFinal, T * D);
  SetLength(InvStdF, T);
  SetLength(Acts, FLayers);

  { 1. Embeddings }
  for PosT := 0 to T - 1 do
  begin
    TokIn := SeqIds[PosT];
    if (TokIn < 0) or (TokIn >= V) then TokIn := 0;
    for I := 0 to D - 1 do
      X[PosT * D + I] := FFicha[TokIn * D + I] + FPosicao[PosT * D + I];
  end;

  { 2. Forward pelos L blocos Transformer }
  for L := 0 to FLayers - 1 do
  begin
    SetLength(Acts[L].Norm1, T * D);
    SetLength(Acts[L].LN1Out, T * D);
    SetLength(Acts[L].InvStd1, T);
    SetLength(Acts[L].QKV, T * D3);
    SetLength(Acts[L].AttnP, FHeads * T * T);
    SetLength(Acts[L].AttnOut, T * D);
    SetLength(Acts[L].Norm2, T * D);
    SetLength(Acts[L].LN2Out, T * D);
    SetLength(Acts[L].InvStd2, T);
    SetLength(Acts[L].FFNPre, T * D4);
    SetLength(Acts[L].FFNAct, T * D4);

    LNForwardSeq(X, FBlocos[L].N1G, FBlocos[L].N1B, Acts[L].Norm1, Acts[L].LN1Out, Acts[L].InvStd1);

    { QKV = LN1Out @ W_qkv + B_qkv }
    if FUseOpenGL and Assigned(FGLAcc) and FGLAcc.Available then
    begin
      FGLAcc.MatMul(Acts[L].LN1Out, FBlocos[L].QKV, Acts[L].QKV, T, D, D3, False, 1.0);
      for PosT := 0 to T - 1 do
        for U := 0 to D3 - 1 do
          Acts[L].QKV[PosT * D3 + U] := Acts[L].QKV[PosT * D3 + U] + FBlocos[L].QKVB[U];
    end
    else
      for PosT := 0 to T - 1 do
      begin
        Move(FBlocos[L].QKVB[0], Acts[L].QKV[PosT * D3], D3 * SizeOf(Single));
        for I := 0 to D - 1 do
        begin
          S := Acts[L].LN1Out[PosT * D + I];
          if S = 0.0 then Continue;
          for U := 0 to D3 - 1 do
            Acts[L].QKV[PosT * D3 + U] := Acts[L].QKV[PosT * D3 + U] + S * FBlocos[L].QKV[I * D3 + U];
        end;
      end;

    { Multi-Head Causal Attention }
    FillChar(Acts[L].AttnOut[0], T * D * SizeOf(Single), 0);
    FillChar(Acts[L].AttnP[0], FHeads * T * T * SizeOf(Single), 0);
    for H := 0 to FHeads - 1 do
    begin
      HOff := H * DC;
      for PosT := 0 to T - 1 do
      begin
        MaxL := -1e30;
        for J := 0 to PosT do
        begin
          S := 0.0;
          for I := 0 to DC - 1 do
            S := S + Acts[L].QKV[PosT * D3 + HOff + I] * Acts[L].QKV[J * D3 + D + HOff + I];
          S := S * Scale;
          Acts[L].AttnP[(H * T + PosT) * T + J] := S;
          if S > MaxL then MaxL := S;
        end;
        SumExp := 0.0;
        for J := 0 to PosT do
        begin
          W := Exp(Acts[L].AttnP[(H * T + PosT) * T + J] - MaxL);
          Acts[L].AttnP[(H * T + PosT) * T + J] := W;
          SumExp := SumExp + W;
        end;
        for J := 0 to PosT do
        begin
          W := Acts[L].AttnP[(H * T + PosT) * T + J] / SumExp;
          Acts[L].AttnP[(H * T + PosT) * T + J] := W;
          for I := 0 to DC - 1 do
            Acts[L].AttnOut[PosT * D + HOff + I] := Acts[L].AttnOut[PosT * D + HOff + I] +
              W * Acts[L].QKV[J * D3 + 2 * D + HOff + I];
        end;
      end;
    end;

    { Residual 1: X += AttnOut @ Proj + ProjB }
    if FUseOpenGL and Assigned(FGLAcc) and FGLAcc.Available then
    begin
      FGLAcc.MatMul(Acts[L].AttnOut, FBlocos[L].Proj, X, T, D, D, True, 1.0);
      for PosT := 0 to T - 1 do
        for J := 0 to D - 1 do
          X[PosT * D + J] := X[PosT * D + J] + FBlocos[L].ProjB[J];
    end
    else
      for PosT := 0 to T - 1 do
      begin
        for J := 0 to D - 1 do X[PosT * D + J] := X[PosT * D + J] + FBlocos[L].ProjB[J];
        for I := 0 to D - 1 do
        begin
          S := Acts[L].AttnOut[PosT * D + I];
          if S = 0.0 then Continue;
          for J := 0 to D - 1 do
            X[PosT * D + J] := X[PosT * D + J] + S * FBlocos[L].Proj[I * D + J];
        end;
      end;

    { LN2 + FFN }
    LNForwardSeq(X, FBlocos[L].N2G, FBlocos[L].N2B, Acts[L].Norm2, Acts[L].LN2Out, Acts[L].InvStd2);
    if FUseOpenGL and Assigned(FGLAcc) and FGLAcc.Available then
    begin
      FGLAcc.MatMul(Acts[L].LN2Out, FBlocos[L].Sobe, Acts[L].FFNPre, T, D, D4, False, 1.0);
      for PosT := 0 to T - 1 do
        for U := 0 to D4 - 1 do
        begin
          Acts[L].FFNPre[PosT * D4 + U] := Acts[L].FFNPre[PosT * D4 + U] + FBlocos[L].SobeB[U];
          Acts[L].FFNAct[PosT * D4 + U] := GELUApprox(Acts[L].FFNPre[PosT * D4 + U]);
        end;
      FGLAcc.MatMul(Acts[L].FFNAct, FBlocos[L].Desce, X, T, D4, D, True, 1.0);
      for PosT := 0 to T - 1 do
        for J := 0 to D - 1 do
          X[PosT * D + J] := X[PosT * D + J] + FBlocos[L].DesceB[J];
    end
    else
      for PosT := 0 to T - 1 do
      begin
        Move(FBlocos[L].SobeB[0], Acts[L].FFNPre[PosT * D4], D4 * SizeOf(Single));
        for I := 0 to D - 1 do
        begin
          S := Acts[L].LN2Out[PosT * D + I];
          if S = 0.0 then Continue;
          for U := 0 to D4 - 1 do
            Acts[L].FFNPre[PosT * D4 + U] := Acts[L].FFNPre[PosT * D4 + U] + S * FBlocos[L].Sobe[I * D4 + U];
        end;
        for U := 0 to D4 - 1 do
          Acts[L].FFNAct[PosT * D4 + U] := GELUApprox(Acts[L].FFNPre[PosT * D4 + U]);

        { Residual 2: X += FFNAct @ Desce + DesceB }
        for J := 0 to D - 1 do X[PosT * D + J] := X[PosT * D + J] + FBlocos[L].DesceB[J];
        for U := 0 to D4 - 1 do
        begin
          S := Acts[L].FFNAct[PosT * D4 + U];
          if S = 0.0 then Continue;
          for J := 0 to D - 1 do
            X[PosT * D + J] := X[PosT * D + J] + S * FBlocos[L].Desce[U * D + J];
        end;
      end;
  end;

  { 3. Final LN + Logits (Weight Tying) + Cross-Entropy }
  LNForwardSeq(X, FNFG, FNFB, NormF, HFinal, InvStdF);

  SetLength(GFicha, Length(FFicha)); FillChar(GFicha[0], Length(GFicha) * SizeOf(Single), 0);
  SetLength(GPosicao, Length(FPosicao)); FillChar(GPosicao[0], Length(GPosicao) * SizeOf(Single), 0);
  SetLength(GNFG, D); FillChar(GNFG[0], D * SizeOf(Single), 0);
  SetLength(GNFB, D); FillChar(GNFB[0], D * SizeOf(Single), 0);
  SetLength(GBlocos, FLayers);

  SetLength(dHFinal, T * D); FillChar(dHFinal[0], T * D * SizeOf(Single), 0);
  SetLength(Logits, V);
  SetLength(Probs, V);
  LossSum := 0.0;

  for PosT := 0 to T - 1 do
  begin
    TokTgt := SeqIds[PosT + 1];
    if (TokTgt < 0) or (TokTgt >= V) then TokTgt := 0;

    MaxL := -1e30;
    for U := 0 to V - 1 do
    begin
      S := 0.0;
      for I := 0 to D - 1 do
        S := S + HFinal[PosT * D + I] * FFicha[U * D + I];
      Logits[U] := S;
      if S > MaxL then MaxL := S;
    end;
    SumExp := 0.0;
    for U := 0 to V - 1 do
    begin
      Probs[U] := Exp(Logits[U] - MaxL);
      SumExp := SumExp + Probs[U];
    end;
    for U := 0 to V - 1 do Probs[U] := Probs[U] / SumExp;
    LossSum := LossSum - Ln(Max(1e-12, Probs[TokTgt]));

    { dLogits = (Probs - Y) / T }
    for U := 0 to V - 1 do
    begin
      if U = TokTgt then W := (Probs[U] - 1.0) / T else W := Probs[U] / T;
      for I := 0 to D - 1 do
      begin
        dHFinal[PosT * D + I] := dHFinal[PosT * D + I] + W * FFicha[U * D + I];
        GFicha[U * D + I] := GFicha[U * D + I] + W * HFinal[PosT * D + I];
      end;
    end;
  end;
  Result := LossSum / T;

  { 4. Backward Final LN }
  SetLength(dX, T * D); FillChar(dX[0], T * D * SizeOf(Single), 0);
  LNBackwardSeqAdd(dHFinal, NormF, InvStdF, FNFG, GNFG, GNFB, dX);

  SetLength(dLNOut, T * D);
  SetLength(dQKV, T * D3);
  SetLength(dAttnOut, T * D);
  SetLength(dFFNAct, T * D4);
  SetLength(dFFNPre, T * D4);
  SetLength(dP, T);

  { 5. Backward pelos L blocos (do topo para a base) }
  for L := FLayers - 1 downto 0 do
  begin
    SetLength(GBlocos[L].N1G, D); FillChar(GBlocos[L].N1G[0], D * SizeOf(Single), 0);
    SetLength(GBlocos[L].N1B, D); FillChar(GBlocos[L].N1B[0], D * SizeOf(Single), 0);
    SetLength(GBlocos[L].N2G, D); FillChar(GBlocos[L].N2G[0], D * SizeOf(Single), 0);
    SetLength(GBlocos[L].N2B, D); FillChar(GBlocos[L].N2B[0], D * SizeOf(Single), 0);
    SetLength(GBlocos[L].QKV, D * D3); FillChar(GBlocos[L].QKV[0], D * D3 * SizeOf(Single), 0);
    SetLength(GBlocos[L].QKVB, D3); FillChar(GBlocos[L].QKVB[0], D3 * SizeOf(Single), 0);
    SetLength(GBlocos[L].Proj, D * D); FillChar(GBlocos[L].Proj[0], D * D * SizeOf(Single), 0);
    SetLength(GBlocos[L].ProjB, D); FillChar(GBlocos[L].ProjB[0], D * SizeOf(Single), 0);
    SetLength(GBlocos[L].Sobe, D * D4); FillChar(GBlocos[L].Sobe[0], D * D4 * SizeOf(Single), 0);
    SetLength(GBlocos[L].SobeB, D4); FillChar(GBlocos[L].SobeB[0], D4 * SizeOf(Single), 0);
    SetLength(GBlocos[L].Desce, D4 * D); FillChar(GBlocos[L].Desce[0], D4 * D * SizeOf(Single), 0);
    SetLength(GBlocos[L].DesceB, D); FillChar(GBlocos[L].DesceB[0], D * SizeOf(Single), 0);

    { FFN backward }
    FillChar(dLNOut[0], T * D * SizeOf(Single), 0);
    if FUseOpenGL and Assigned(FGLAcc) and FGLAcc.Available then
    begin
      for PosT := 0 to T - 1 do
        for J := 0 to D - 1 do
          GBlocos[L].DesceB[J] := GBlocos[L].DesceB[J] + dX[PosT * D + J];
      FGLAcc.MatMulATB(Acts[L].FFNAct, dX, GBlocos[L].Desce, T, D4, D, False, 1.0);
      FGLAcc.MatMulABT(dX, FBlocos[L].Desce, dFFNAct, T, D, D4, False, 1.0);
      for PosT := 0 to T - 1 do
        for U := 0 to D4 - 1 do
        begin
          dFFNPre[PosT * D4 + U] := dFFNAct[PosT * D4 + U] * GELUDerivApprox(Acts[L].FFNPre[PosT * D4 + U]);
          GBlocos[L].SobeB[U] := GBlocos[L].SobeB[U] + dFFNPre[PosT * D4 + U];
        end;
      FGLAcc.MatMulATB(Acts[L].LN2Out, dFFNPre, GBlocos[L].Sobe, T, D, D4, False, 1.0);
      FGLAcc.MatMulABT(dFFNPre, FBlocos[L].Sobe, dLNOut, T, D4, D, False, 1.0);
    end
    else
      for PosT := 0 to T - 1 do
      begin
        for J := 0 to D - 1 do
          GBlocos[L].DesceB[J] := GBlocos[L].DesceB[J] + dX[PosT * D + J];
        for U := 0 to D4 - 1 do
        begin
          S := 0.0;
          W := Acts[L].FFNAct[PosT * D4 + U];
          for J := 0 to D - 1 do
          begin
            S := S + dX[PosT * D + J] * FBlocos[L].Desce[U * D + J];
            GBlocos[L].Desce[U * D + J] := GBlocos[L].Desce[U * D + J] + W * dX[PosT * D + J];
          end;
          dFFNAct[PosT * D4 + U] := S;
          dFFNPre[PosT * D4 + U] := S * GELUDerivApprox(Acts[L].FFNPre[PosT * D4 + U]);
          GBlocos[L].SobeB[U] := GBlocos[L].SobeB[U] + dFFNPre[PosT * D4 + U];
        end;
        for I := 0 to D - 1 do
        begin
          S := 0.0;
          W := Acts[L].LN2Out[PosT * D + I];
          for U := 0 to D4 - 1 do
          begin
            S := S + dFFNPre[PosT * D4 + U] * FBlocos[L].Sobe[I * D4 + U];
            GBlocos[L].Sobe[I * D4 + U] := GBlocos[L].Sobe[I * D4 + U] + W * dFFNPre[PosT * D4 + U];
          end;
          dLNOut[PosT * D + I] := S;
        end;
      end;
    { Adiciona gradiente da LN2 ao dX residual }
    LNBackwardSeqAdd(dLNOut, Acts[L].Norm2, Acts[L].InvStd2, FBlocos[L].N2G,
      GBlocos[L].N2G, GBlocos[L].N2B, dX);

    { Proj backward }
    if FUseOpenGL and Assigned(FGLAcc) and FGLAcc.Available then
    begin
      for PosT := 0 to T - 1 do
        for J := 0 to D - 1 do
          GBlocos[L].ProjB[J] := GBlocos[L].ProjB[J] + dX[PosT * D + J];
      FGLAcc.MatMulATB(Acts[L].AttnOut, dX, GBlocos[L].Proj, T, D, D, False, 1.0);
      FGLAcc.MatMulABT(dX, FBlocos[L].Proj, dAttnOut, T, D, D, False, 1.0);
    end
    else
      for PosT := 0 to T - 1 do
      begin
        for J := 0 to D - 1 do
          GBlocos[L].ProjB[J] := GBlocos[L].ProjB[J] + dX[PosT * D + J];
        for I := 0 to D - 1 do
        begin
          S := 0.0;
          W := Acts[L].AttnOut[PosT * D + I];
          for J := 0 to D - 1 do
          begin
            S := S + dX[PosT * D + J] * FBlocos[L].Proj[I * D + J];
            GBlocos[L].Proj[I * D + J] := GBlocos[L].Proj[I * D + J] + W * dX[PosT * D + J];
          end;
          dAttnOut[PosT * D + I] := S;
        end;
      end;

    { Multi-Head Causal Attention backward }
    FillChar(dQKV[0], T * D3 * SizeOf(Single), 0);
    for H := 0 to FHeads - 1 do
    begin
      HOff := H * DC;
      for PosT := 0 to T - 1 do
      begin
        Dot := 0.0;
        for J := 0 to PosT do
        begin
          S := 0.0;
          W := Acts[L].AttnP[(H * T + PosT) * T + J];
          for I := 0 to DC - 1 do
          begin
            S := S + dAttnOut[PosT * D + HOff + I] * Acts[L].QKV[J * D3 + 2 * D + HOff + I];
            dQKV[J * D3 + 2 * D + HOff + I] := dQKV[J * D3 + 2 * D + HOff + I] +
              W * dAttnOut[PosT * D + HOff + I];
          end;
          dP[J] := S;
          Dot := Dot + W * S;
        end;
        for J := 0 to PosT do
        begin
          W := Acts[L].AttnP[(H * T + PosT) * T + J];
          dSc := W * (dP[J] - Dot) * Scale;
          for I := 0 to DC - 1 do
          begin
            dQKV[PosT * D3 + HOff + I] := dQKV[PosT * D3 + HOff + I] + dSc * Acts[L].QKV[J * D3 + D + HOff + I];
            dQKV[J * D3 + D + HOff + I] := dQKV[J * D3 + D + HOff + I] + dSc * Acts[L].QKV[PosT * D3 + HOff + I];
          end;
        end;
      end;
    end;

    { QKV backward }
    FillChar(dLNOut[0], T * D * SizeOf(Single), 0);
    if FUseOpenGL and Assigned(FGLAcc) and FGLAcc.Available then
    begin
      for PosT := 0 to T - 1 do
        for U := 0 to D3 - 1 do
          GBlocos[L].QKVB[U] := GBlocos[L].QKVB[U] + dQKV[PosT * D3 + U];
      FGLAcc.MatMulATB(Acts[L].LN1Out, dQKV, GBlocos[L].QKV, T, D, D3, False, 1.0);
      FGLAcc.MatMulABT(dQKV, FBlocos[L].QKV, dLNOut, T, D3, D, False, 1.0);
    end
    else
      for PosT := 0 to T - 1 do
      begin
        for U := 0 to D3 - 1 do
          GBlocos[L].QKVB[U] := GBlocos[L].QKVB[U] + dQKV[PosT * D3 + U];
        for I := 0 to D - 1 do
        begin
          S := 0.0;
          W := Acts[L].LN1Out[PosT * D + I];
          for U := 0 to D3 - 1 do
          begin
            S := S + dQKV[PosT * D3 + U] * FBlocos[L].QKV[I * D3 + U];
            GBlocos[L].QKV[I * D3 + U] := GBlocos[L].QKV[I * D3 + U] + W * dQKV[PosT * D3 + U];
          end;
          dLNOut[PosT * D + I] := S;
        end;
      end;

    { Adiciona gradiente da LN1 ao dX residual }
    LNBackwardSeqAdd(dLNOut, Acts[L].Norm1, Acts[L].InvStd1, FBlocos[L].N1G,
      GBlocos[L].N1G, GBlocos[L].N1B, dX);
  end;

  { 6. Embeddings backward }
  for PosT := 0 to T - 1 do
  begin
    TokIn := SeqIds[PosT];
    if (TokIn < 0) or (TokIn >= V) then TokIn := 0;
    for I := 0 to D - 1 do
    begin
      GFicha[TokIn * D + I] := GFicha[TokIn * D + I] + dX[PosT * D + I];
      GPosicao[PosT * D + I] := GPosicao[PosT * D + I] + dX[PosT * D + I];
    end;
  end;

  { 7. Global L2 Gradient Clipping + Decoupled AdamW (beta2=0.98, decay apenas em 2D) }
  GradNormSq := SumSq(GFicha) + SumSq(GPosicao) + SumSq(GNFG) + SumSq(GNFB);
  for L := 0 to FLayers - 1 do
    GradNormSq := GradNormSq +
      SumSq(GBlocos[L].N1G) + SumSq(GBlocos[L].N1B) +
      SumSq(GBlocos[L].N2G) + SumSq(GBlocos[L].N2B) +
      SumSq(GBlocos[L].QKV) + SumSq(GBlocos[L].QKVB) +
      SumSq(GBlocos[L].Proj) + SumSq(GBlocos[L].ProjB) +
      SumSq(GBlocos[L].Sobe) + SumSq(GBlocos[L].SobeB) +
      SumSq(GBlocos[L].Desce) + SumSq(GBlocos[L].DesceB);
  GradNormSq := Sqrt(GradNormSq);
  if (AMaxGradNorm > 0.0) and (GradNormSq > AMaxGradNorm) then
    ClipScale := AMaxGradNorm / (GradNormSq + 1e-6)
  else
    ClipScale := 1.0;

  Inc(State.Step);
  BiasC1 := 1.0 - Power(0.9, State.Step);
  BiasC2 := Sqrt(1.0 - Power(0.98, State.Step));
  StepSc := ALearningRate * (BiasC2 / BiasC1);

  AdamWUpdate(FFicha, State.MFicha, State.VFicha, GFicha, AWeightDecay);
  AdamWUpdate(FPosicao, State.MPosicao, State.VPosicao, GPosicao, AWeightDecay);
  AdamWUpdate(FNFG, State.MNFG, State.VNFG, GNFG, 0.0);
  AdamWUpdate(FNFB, State.MNFB, State.VNFB, GNFB, 0.0);
  for L := 0 to FLayers - 1 do
  begin
    AdamWUpdate(FBlocos[L].N1G, State.Blocos[L].MN1G, State.Blocos[L].VN1G, GBlocos[L].N1G, 0.0);
    AdamWUpdate(FBlocos[L].N1B, State.Blocos[L].MN1B, State.Blocos[L].VN1B, GBlocos[L].N1B, 0.0);
    AdamWUpdate(FBlocos[L].N2G, State.Blocos[L].MN2G, State.Blocos[L].VN2G, GBlocos[L].N2G, 0.0);
    AdamWUpdate(FBlocos[L].N2B, State.Blocos[L].MN2B, State.Blocos[L].VN2B, GBlocos[L].N2B, 0.0);
    AdamWUpdate(FBlocos[L].QKV, State.Blocos[L].MQKV, State.Blocos[L].VQKV, GBlocos[L].QKV, AWeightDecay);
    AdamWUpdate(FBlocos[L].QKVB, State.Blocos[L].MQKVB, State.Blocos[L].VQKVB, GBlocos[L].QKVB, 0.0);
    AdamWUpdate(FBlocos[L].Proj, State.Blocos[L].MProj, State.Blocos[L].VProj, GBlocos[L].Proj, AWeightDecay);
    AdamWUpdate(FBlocos[L].ProjB, State.Blocos[L].MProjB, State.Blocos[L].VProjB, GBlocos[L].ProjB, 0.0);
    AdamWUpdate(FBlocos[L].Sobe, State.Blocos[L].MSobe, State.Blocos[L].VSobe, GBlocos[L].Sobe, AWeightDecay);
    AdamWUpdate(FBlocos[L].SobeB, State.Blocos[L].MSobeB, State.Blocos[L].VSobeB, GBlocos[L].SobeB, 0.0);
    AdamWUpdate(FBlocos[L].Desce, State.Blocos[L].MDesce, State.Blocos[L].VDesce, GBlocos[L].Desce, AWeightDecay);
    AdamWUpdate(FBlocos[L].DesceB, State.Blocos[L].MDesceB, State.Blocos[L].VDesceB, GBlocos[L].DesceB, 0.0);
  end;
  ResetCache;
end;

function TMachadoGPTEngine.TrainCorpus(const ATrainText, AValText: string;
  ASteps: Integer; ABaseLR: Single; AWeightDecay: Single; AWindowSize: Integer;
  AFineTune: Boolean; AOnProgress: TNGTrainProgressEvent): TMachadoTrainResult;
var
  TrainIds, ValIds, Win: TTokenIDArray;
  State: TMachadoAdamState;
  Step, Warmup, WinLen, StartIdx, MaxStart: Integer;
  CurLR, Progress, LossVal, ValLoss: Single;
  RngState: Cardinal;
  T0, LastHwTick: QWord;
  AbortFlag, CurUseGPU, CurUseCPU, NewG, NewC: Boolean;
  LastCfgAge: LongInt;

  {$PUSH}{$Q-}{$R-}
  function RandInt(MaxExcl: Integer): Integer;
  begin
    RngState := RngState * 1664525 + 1013904223;
    Result := Integer((RngState shr 8) mod Cardinal(MaxExcl));
  end;
  {$POP}

begin
  FillChar(Result, SizeOf(Result), 0);
  T0 := GetTickCount64;

  if not AFineTune then
  begin
    if FTokenizer.BPEVocabCount < 16 then
      FTokenizer.TrainBPE(Copy(ATrainText, 1, Min(Length(ATrainText), 150000)),
        Max(64, Min(512, FTokenizer.BPEVocabSize)));
    if not FLoaded then
      InitRandom(FTokenizer.BPEVocabCount, Max(32, AWindowSize), 2, 4, 64, 1839);
  end;

  if not FLoaded then Exit;

  TrainIds := FTokenizer.EncodeBPE(ATrainText);
  if Length(TrainIds) < 4 then Exit;
  if AValText <> '' then
    ValIds := FTokenizer.EncodeBPE(AValText)
  else
    ValIds := nil;

  WinLen := Min(FContextSize, Min(AWindowSize, Length(TrainIds) - 1));
  if WinLen < 2 then Exit;
  MaxStart := Length(TrainIds) - WinLen - 1;

  State.Initialized := False;
  InitAdamState(State);
  Warmup := Max(1, Min(20, ASteps div 5));
  RngState := 1908;
  Result.BestValLoss := 1e30;
  AbortFlag := False;

  FGLAcc := nil;
  CurUseGPU := FUseOpenGL;
  CurUseCPU := FUseCPU;
  if (not CurUseGPU) and (not CurUseCPU) then CurUseCPU := True;
  LastHwTick := GetTickCount64;
  LastCfgAge := FileAge(EnsureSetMain.ConfigFilePath);

  if CurUseGPU then
  begin
    FGLAcc := TNGOpenGLAccelerator.Create;
    FGLAcc.Initialize;
    if CurUseCPU and FGLAcc.Available then
      FLastOpenGLStatus := 'Híbrido GPU+CPU (' + FGLAcc.SummaryText + ')'
    else
      FLastOpenGLStatus := FGLAcc.SummaryText;
  end
  else
    FLastOpenGLStatus := 'CPU Multi-Thread';

  try
    for Step := 1 to ASteps do
    begin
      if (GetTickCount64 - LastHwTick) >= 250 then
      begin
        LastHwTick := GetTickCount64;
        if EnsureSetMain.ReloadLiveHardware(LastCfgAge, NewG, NewC) then
        begin
          CurUseGPU := NewG;
          CurUseCPU := NewC;
          FUseOpenGL := CurUseGPU;
          FUseCPU := CurUseCPU;
          if CurUseGPU and (FGLAcc = nil) then
          begin
            FGLAcc := TNGOpenGLAccelerator.Create;
            FGLAcc.Initialize;
          end;
          if CurUseGPU and CurUseCPU and Assigned(FGLAcc) and FGLAcc.Available then
            FLastOpenGLStatus := 'Híbrido GPU+CPU (' + FGLAcc.SummaryText + ')'
          else if CurUseGPU and Assigned(FGLAcc) and FGLAcc.Available then
            FLastOpenGLStatus := FGLAcc.SummaryText
          else
            FLastOpenGLStatus := 'CPU Multi-Thread';
        end;
      end;

      if (not CurUseGPU) and (not CurUseCPU) then Break;

      if Step <= Warmup then
        CurLR := ABaseLR * (Step / Warmup)
      else
      begin
        Progress := (Step - Warmup) / Max(1, ASteps - Warmup);
        CurLR := ABaseLR * (0.05 + 0.95 * 0.5 * (1.0 + Cos(Pi * Progress)));
      end;

      if MaxStart > 0 then StartIdx := RandInt(MaxStart + 1) else StartIdx := 0;
      Win := Copy(TrainIds, StartIdx, WinLen + 1);
      LossVal := TrainSequenceStep(Win, CurLR, AWeightDecay, 1.0, State);

      if CurUseGPU and (not CurUseCPU) then
        Sleep(2); { Modo Somente GPU: reduz pressão na CPU }

      if Step = 1 then Result.InitialLoss := LossVal;
      Result.FinalLoss := LossVal;
      Result.StepsCompleted := Step;

      if (Length(ValIds) > WinLen) and ((Step = 1) or (Step = ASteps) or (Step mod Max(1, ASteps div 5) = 0)) then
      begin
        Win := Copy(ValIds, 0, WinLen + 1);
        ValLoss := EvalSequenceLoss(Win);
        if ValLoss < Result.BestValLoss then
          Result.BestValLoss := ValLoss;
      end;

      if Assigned(AOnProgress) then
      begin
        AOnProgress(Step, ASteps, LossVal, 0.0, AbortFlag);
        if AbortFlag then Break;
      end;
    end;
  finally
    if Assigned(FGLAcc) then
    begin
      if FGLAcc.Available then
        FLastOpenGLStatus := Format('%s (%d dispatches GPU)', [FGLAcc.SummaryText, FGLAcc.Dispatches]);
      FreeAndNil(FGLAcc);
    end;
  end;

  if Result.BestValLoss > 1e20 then Result.BestValLoss := Result.FinalLoss;
  Result.ParamCount := ParamCount;
  Result.ElapsedMs := GetTickCount64 - T0;
end;

{ ==================== TAINeuroGraph ==================== }

constructor TAINeuroGraph.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FCategory := ccModel;
  FPrompt := 'Componente TAINeuroGraph: motor neural híbrido (Grafo Esparso + Deep MLP + TinyGPT int8 estilo Machadinho) 100% Free Pascal.';

  FMode := ngmWideDeep;
  FUseGraph := True;
  FUseHiddenLayers := True;
  FHiddenDim1 := 96;
  FHiddenDim2 := 48;
  FUseOpenGL := False;
  FUseCPU := True;
  FDecay := 0.65;
  FConfidence := 0.10;
  FEpochs := 120;
  FLearningRate := 0.04;
  FRegularization := 0.0001;

  FUseCosineDecay := True;
  FWarmupEpochs := 10;
  FMaxGradNorm := 1.0;
  FAdamBeta2 := 0.98;
  FUseDecoupledWeightDecay := True;
  FUseGELU := False;
  FTemperature := 0.0;
  FTopP := 0.92;
  FUseWordFilter := True;
  FUseInt8Quantization := False;
  FMaxContextTurns := 3;

  FBatchSize := 64;
  FLabelSmoothing := 0.05;
  FDropoutRate := 0.0;
  FDeepWarmupEpochs := 15;
  FEarlyStopPatience := 4;
  FAutoBalanceWeights := True;
  FNumThreads := 0;

  FEngine := TNGDeepEngine.Create(FUseHiddenLayers, FHiddenDim1, FHiddenDim2, FDecay, FConfidence);
  FEngine.OnProgress := @HandleEngineProgress;
  FSession := TNGSession.Create(FMaxContextTurns);
  FMachadoGPT := TMachadoGPTEngine.Create(nil);
end;

destructor TAINeuroGraph.Destroy;
begin
  FMachadoGPT.Free;
  FSession.Free;
  FEngine.Free;
  inherited Destroy;
end;

procedure TAINeuroGraph.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if Operation = opRemove then
  begin
    if AComponent = FTokenizer then FTokenizer := nil;
    if AComponent = FDatasetGenerator then FDatasetGenerator := nil;
  end;
end;

procedure TAINeuroGraph.SetTokenizer(AValue: TTokenList);
begin
  if FTokenizer <> AValue then
  begin
    if FTokenizer <> nil then FTokenizer.RemoveFreeNotification(Self);
    FTokenizer := AValue;
    if FTokenizer <> nil then FTokenizer.FreeNotification(Self);
  end;
end;

procedure TAINeuroGraph.SetDatasetGenerator(AValue: TAIDatasetGenerator);
begin
  if FDatasetGenerator <> AValue then
  begin
    if FDatasetGenerator <> nil then FDatasetGenerator.RemoveFreeNotification(Self);
    FDatasetGenerator := AValue;
    if FDatasetGenerator <> nil then FDatasetGenerator.FreeNotification(Self);
  end;
end;

procedure TAINeuroGraph.SyncEngineConfig;
begin
  FEngine.UseGraph := FUseGraph;
  FEngine.UseHiddenLayers := FUseHiddenLayers;
  FEngine.HiddenDim1 := FHiddenDim1;
  FEngine.HiddenDim2 := FHiddenDim2;
  FEngine.UseOpenGL := FUseOpenGL;
  FEngine.UseCPU := FUseCPU;
  FMachadoGPT.UseOpenGL := FUseOpenGL;
  FMachadoGPT.UseCPU := FUseCPU;
  FEngine.Decay := FDecay;
  FEngine.Confidence := FConfidence;
  FEngine.UseCosineDecay := FUseCosineDecay;
  FEngine.WarmupEpochs := FWarmupEpochs;
  FEngine.MaxGradNorm := FMaxGradNorm;
  FEngine.AdamBeta2 := FAdamBeta2;
  FEngine.UseDecoupledWeightDecay := FUseDecoupledWeightDecay;
  FEngine.UseGELU := FUseGELU;
  FEngine.Temperature := FTemperature;
  FEngine.TopP := FTopP;
  FEngine.BatchSize := FBatchSize;
  FEngine.LabelSmoothing := FLabelSmoothing;
  FEngine.DropoutRate := FDropoutRate;
  FEngine.DeepWarmupEpochs := FDeepWarmupEpochs;
  FEngine.EarlyStopPatience := FEarlyStopPatience;
  FEngine.AutoBalanceWeights := FAutoBalanceWeights;
  FEngine.NumThreads := FNumThreads;
  if FUseWordFilter then
    FEngine.LoadDefaultBlockedPrefixes
  else
    FEngine.BlockedPrefixes := nil;
  FSession.MaxTurns := FMaxContextTurns;
end;

procedure TAINeuroGraph.HandleEngineProgress(const Epoch, TotalEpochs: Integer;
  const Loss, Accuracy: Single; var AbortTraining: Boolean);
begin
  if Assigned(FOnTrainProgress) then
    FOnTrainProgress(Epoch, TotalEpochs, Loss, Accuracy, AbortTraining);
end;

procedure TAINeuroGraph.Clear;
begin
  FEngine.Clear;
  FSession.Clear;
  ClearError;
end;

procedure TAINeuroGraph.ResetSession;
begin
  FSession.Clear;
end;

function TAINeuroGraph.TrainExamples(const Examples: array of TNGExample): TNGEpochReportArray;
begin
  ClearError;
  SyncEngineConfig;
  Log(llInfo, Format('Iniciando treino TAINeuroGraph (%d exemplos, %d épocas, Batch=%d, Smooth=%.2f, Cosine=%s)',
    [Length(Examples), FEpochs, FBatchSize, FLabelSmoothing, BoolToStr(FUseCosineDecay, 'Sim', 'Não')]));
  Result := FEngine.Fit(Examples, FEpochs, FLearningRate, FRegularization);
  if Length(Result) > 0 then
    FLastResult := Format('Loss %.4f -> %.4f | Acc %.2f%%',
      [Result[0].CrossEntropyLoss, Result[High(Result)].CrossEntropyLoss,
       Result[High(Result)].TokenAccuracy * 100.0]);
end;

function TAINeuroGraph.TrainExamplesWithValidation(const Examples, ValExamples: array of TNGExample): TNGEpochReportArray;
begin
  ClearError;
  SyncEngineConfig;
  Log(llInfo, Format('Iniciando treino com validação (%d treino, %d val, Batch=%d, EarlyStop=%d)',
    [Length(Examples), Length(ValExamples), FBatchSize, FEarlyStopPatience]));
  Result := FEngine.FitWithValidation(Examples, ValExamples, FEpochs, FLearningRate, FRegularization);
  if Length(Result) > 0 then
    FLastResult := Format('Loss %.4f -> %.4f | Val %.4f | Acc %.2f%%',
      [Result[0].CrossEntropyLoss, Result[High(Result)].CrossEntropyLoss,
       Result[High(Result)].ValCrossEntropyLoss, Result[High(Result)].TokenAccuracy * 100.0]);
end;

function TAINeuroGraph.TrainFromDatasetGenerator(const ACategory: string): TNGEpochReportArray;
var
  Ex: TNGExampleArray;
  I: Integer;
  Item: TDatasetItem;
begin
  Result := nil;
  if FDatasetGenerator = nil then
  begin
    SetError('DatasetGenerator não associado ao TAINeuroGraph.');
    Exit;
  end;
  SetLength(Ex, FDatasetGenerator.Count);
  for I := 0 to FDatasetGenerator.Count - 1 do
  begin
    Item := TDatasetItem(FDatasetGenerator.Items[I]);
    Ex[I].Question := Item.Input;
    Ex[I].Answer := Item.Output;
    Ex[I].IsRefusal := False;
    Ex[I].Category := ACategory;
    Ex[I].SampleWeight := 0.0;
  end;
  Result := TrainExamples(Ex);
end;

function TAINeuroGraph.LoadCorpusAndTrain(const AMachadoCorpusDir: string;
  AMaxPairs: Integer): TNGEpochReportArray;
var
  Gen: TAIDatasetGenerator;
  OwnsGen: Boolean;
  TrainTxt, ValTxt: string;
  FileCnt: Integer;
begin
  Result := nil;
  ClearError;
  OwnsGen := (FDatasetGenerator = nil);
  if OwnsGen then
    Gen := TAIDatasetGenerator.Create(nil)
  else
    Gen := FDatasetGenerator;
  try
    if not Gen.LoadMachadoCorpusDir(AMachadoCorpusDir, TrainTxt, ValTxt, FileCnt) then
    begin
      SetError('Nenhum texto literário encontrado em: ' + AMachadoCorpusDir);
      Exit;
    end;

    Log(llInfo, Format('Corpus carregado (%d arquivos): treino=%d chars | validação=%d chars',
      [FileCnt, Length(TrainTxt), Length(ValTxt)]));

    if FTokenizer <> nil then
    begin
      FTokenizer.TrainBPE(Copy(TrainTxt, 1, Min(Length(TrainTxt), 200000)), FTokenizer.BPEVocabSize);
      Log(llInfo, Format('Tokenizador BPE treinado: %d tokens, %d fusões.',
        [FTokenizer.BPEVocabCount, FTokenizer.BPEMergeCount]));
    end;

    Gen.Clear;
    Gen.BuildContinuationPairsFromCorpus(TrainTxt, AMaxPairs);
    Gen.FilterLowQualityPairs(0.45);
    if OwnsGen then
    begin
      FDatasetGenerator := Gen;
      try
        Result := TrainFromDatasetGenerator('machado_corpus');
      finally
        FDatasetGenerator := nil;
      end;
    end
    else
      Result := TrainFromDatasetGenerator('machado_corpus');
  finally
    if OwnsGen then Gen.Free;
  end;
end;

function TAINeuroGraph.TrainTinyGPT(const ATrainText, AValText: string;
  ASteps: Integer; ABaseLR: Single; AWindowSize: Integer; AFineTune: Boolean): TMachadoTrainResult;
begin
  ClearError;
  FMachadoGPT.UseOpenGL := FUseOpenGL;
  Result := FMachadoGPT.TrainCorpus(ATrainText, AValText, ASteps, ABaseLR, 0.05, AWindowSize, AFineTune, @HandleEngineProgress);
  FLastResult := Format('TinyGPT treino: %d passos | Loss %.4f -> %.4f | Val %.4f | %d params (%d ms | %s)',
    [Result.StepsCompleted, Result.InitialLoss, Result.FinalLoss, Result.BestValLoss,
     Result.ParamCount, Result.ElapsedMs, FMachadoGPT.LastOpenGLStatus]);
  Log(llInfo, FLastResult);
end;

{ Auditoria completa estilo medir.py: Trigramas EM, Cross-Entropy GPT, Fidelidade Lexical e Deteccao de Copia }
function TAINeuroGraph.EvaluateMachadoBenchmark(const ATrainText, AValText: string;
  AGenSamples: Integer; AGenTokens: Integer): TNGMachadoMetrics;
const
  PROMPTS: array[0..7] of string = (
    'A vida é', 'Na Rua do Ouvidor,', 'O defunto', '-- Meu caro amigo,',
    'Marcela', 'Era uma noite de', 'O conselheiro', 'Dona Evarista'
  );
var
  T0: QWord;
  TrainIds, ValIds, BlockIds: TTokenIDArray;
  V, I, J, K, N, Blocks, WinLen, TotalWords, ValidWords, MaxC, CurC, MatchLen: Integer;
  Uni: array of Integer;
  BiHash, TriHash: TFPHashList;
  BiCounts, TriCounts: TIntegerDynArray;
  BiCap, TriCap, BiLen, TriLen: Integer;
  W1, W2, W3, P1, P2, P3, R1, R2, R3, Denom, S1, S2, S3, SumLoss: Double;
  KeyStr: ShortString;
  Ptr: Pointer;
  RefWords, GenWords: TNGStringArray;
  RefVocab, RefNGram: TFPHashList;
  CopyLens: array of Integer;
  GenTxt, GramKey: string;
  Tmp: Integer;

  procedure IncHash(H: TFPHashList; var Counts: TIntegerDynArray; var Len, Cap: Integer; const Key: ShortString);
  var
    P: Pointer;
    Idx: Integer;
  begin
    P := H.Find(Key);
    if P <> nil then
      Inc(Counts[Integer(PtrInt(P)) - 1])
    else
    begin
      if Len >= Cap then
      begin
        Cap := Max(1024, Cap * 2);
        SetLength(Counts, Cap);
      end;
      Idx := Len;
      Counts[Idx] := 1;
      H.Add(Key, Pointer(PtrInt(Idx + 1)));
      Inc(Len);
    end;
  end;

  function GetHashCount(H: TFPHashList; const Counts: array of Integer; const Key: ShortString): Integer;
  var
    P: Pointer;
  begin
    P := H.Find(Key);
    if P <> nil then Result := Counts[Integer(PtrInt(P)) - 1]
    else Result := 0;
  end;

begin
  FillChar(Result, SizeOf(Result), 0);
  T0 := GetTickCount64;
  if not FMachadoGPT.Loaded then Exit;

  V := FMachadoGPT.VocabSize;
  Result.RandomCrossEntropy := Ln(Max(2, V));

  TrainIds := FMachadoGPT.Tokenizer.EncodeBPE(ATrainText);
  ValIds := FMachadoGPT.Tokenizer.EncodeBPE(AValText);
  if Length(ValIds) < 8 then ValIds := TrainIds;

  { 1. Cross-Entropy e Perplexidade do TinyGPT na validacao }
  WinLen := Min(FMachadoGPT.ContextSize, 64);
  Blocks := Min(12, Length(ValIds) div (WinLen + 1));
  if Blocks > 0 then
  begin
    SumLoss := 0.0;
    for I := 0 to Blocks - 1 do
    begin
      BlockIds := Copy(ValIds, I * (WinLen + 1), WinLen + 1);
      SumLoss := SumLoss + FMachadoGPT.EvalSequenceLoss(BlockIds);
      Inc(Result.EvalTokens, WinLen);
    end;
    Result.GPTCrossEntropy := SumLoss / Blocks;
    Result.GPTPerplexity := Exp(Min(20.0, Result.GPTCrossEntropy));
  end;

  { 2. Baseline de Trigramas com interpolacao EM (equivalente ao medir.py) }
  if Length(TrainIds) >= 20 then
  begin
    SetLength(Uni, V);
    FillChar(Uni[0], V * SizeOf(Integer), 0);
    BiHash := TFPHashList.Create;
    TriHash := TFPHashList.Create;
    BiLen := 0; BiCap := 0; TriLen := 0; TriCap := 0;
    try
      N := (Length(TrainIds) * 19) div 20;
      for I := 0 to N - 1 do
        if (TrainIds[I] >= 0) and (TrainIds[I] < V) then Inc(Uni[TrainIds[I]]);
      for I := 0 to N - 2 do
      begin
        KeyStr := IntToStr(TrainIds[I]) + ':' + IntToStr(TrainIds[I + 1]);
        IncHash(BiHash, BiCounts, BiLen, BiCap, KeyStr);
      end;
      for I := 0 to N - 3 do
      begin
        KeyStr := IntToStr(TrainIds[I]) + ':' + IntToStr(TrainIds[I + 1]) + ':' + IntToStr(TrainIds[I + 2]);
        IncHash(TriHash, TriCounts, TriLen, TriCap, KeyStr);
      end;

      { Ajusta pesos (W1, W2, W3) via EM no 5% holdout do treino }
      W1 := 1.0 / 3.0; W2 := 1.0 / 3.0; W3 := 1.0 / 3.0;
      for K := 1 to 15 do
      begin
        S1 := 0.0; S2 := 0.0; S3 := 0.0;
        for I := N to Length(TrainIds) - 3 do
        begin
          P1 := (Uni[TrainIds[I + 2]] + 1.0) / (N + V);
          if Uni[TrainIds[I + 1]] > 0 then
            P2 := GetHashCount(BiHash, BiCounts, IntToStr(TrainIds[I + 1]) + ':' + IntToStr(TrainIds[I + 2])) / Uni[TrainIds[I + 1]]
          else
            P2 := 0.0;
          J := GetHashCount(BiHash, BiCounts, IntToStr(TrainIds[I]) + ':' + IntToStr(TrainIds[I + 1]));
          if J > 0 then
            P3 := GetHashCount(TriHash, TriCounts, IntToStr(TrainIds[I]) + ':' + IntToStr(TrainIds[I + 1]) + ':' + IntToStr(TrainIds[I + 2])) / J
          else
            P3 := 0.0;
          Denom := Max(1e-12, W1 * P1 + W2 * P2 + W3 * P3);
          S1 := S1 + (W1 * P1) / Denom;
          S2 := S2 + (W2 * P2) / Denom;
          S3 := S3 + (W3 * P3) / Denom;
        end;
        Denom := Max(1.0, S1 + S2 + S3);
        W1 := S1 / Denom; W2 := S2 / Denom; W3 := S3 / Denom;
      end;

      { Avalia trigrama na validacao }
      SumLoss := 0.0;
      for I := 0 to Length(ValIds) - 3 do
      begin
        P1 := (Uni[ValIds[I + 2]] + 1.0) / (N + V);
        if Uni[ValIds[I + 1]] > 0 then
          P2 := GetHashCount(BiHash, BiCounts, IntToStr(ValIds[I + 1]) + ':' + IntToStr(ValIds[I + 2])) / Uni[ValIds[I + 1]]
        else
          P2 := 0.0;
        J := GetHashCount(BiHash, BiCounts, IntToStr(ValIds[I]) + ':' + IntToStr(ValIds[I + 1]));
        if J > 0 then
          P3 := GetHashCount(TriHash, TriCounts, IntToStr(ValIds[I]) + ':' + IntToStr(ValIds[I + 1]) + ':' + IntToStr(ValIds[I + 2])) / J
        else
          P3 := 0.0;
        SumLoss := SumLoss - Ln(Max(1e-12, W1 * P1 + W2 * P2 + W3 * P3));
      end;
      if Length(ValIds) > 2 then
        Result.TrigramCrossEntropy := SumLoss / (Length(ValIds) - 2);
      if (Result.TrigramCrossEntropy > 0.0) and (Result.GPTCrossEntropy > 0.0) then
        Result.GainVsTrigram := Exp(EnsureRange(Result.TrigramCrossEntropy - Result.GPTCrossEntropy, -10.0, 10.0));
    finally
      TriHash.Free;
      BiHash.Free;
    end;
  end;

  { 3. Fidelidade Lexical e Deteccao de Copia (maior n-grama igual ao treino) }
  RefWords := NGTokenize(ATrainText);
  RefVocab := TFPHashList.Create;
  RefNGram := TFPHashList.Create;
  try
    for I := 0 to High(RefWords) do
      if (Length(RefWords[I]) <= 255) and (RefVocab.Find(RefWords[I]) = nil) then
        RefVocab.Add(RefWords[I], Pointer(1));

    { Indexa n-gramas de tamanho 2 a 8 do texto de referencia }
    for MatchLen := 2 to 8 do
      for I := 0 to High(RefWords) - MatchLen + 1 do
      begin
        GramKey := RefWords[I];
        for J := 1 to MatchLen - 1 do GramKey := GramKey + ' ' + RefWords[I + J];
        if (Length(GramKey) <= 255) and (RefNGram.Find(GramKey) = nil) then
          RefNGram.Add(GramKey, Pointer(1));
      end;

    TotalWords := 0;
    ValidWords := 0;
    MaxC := 0;
    SetLength(CopyLens, AGenSamples);
    Result.SamplesEvaluated := AGenSamples;

    for I := 0 to AGenSamples - 1 do
    begin
      GenTxt := FMachadoGPT.Generate(PROMPTS[I mod Length(PROMPTS)], AGenTokens, 0.8, 0.92, FUseWordFilter);
      GenWords := NGTokenize(GenTxt);
      for J := 0 to High(GenWords) do
      begin
        Inc(TotalWords);
        if (Length(GenWords[J]) <= 255) and (RefVocab.Find(GenWords[J]) <> nil) then
          Inc(ValidWords);
      end;

      CurC := 0;
      for MatchLen := 2 to Min(8, Length(GenWords)) do
      begin
        for J := 0 to High(GenWords) - MatchLen + 1 do
        begin
          GramKey := GenWords[J];
          for K := 1 to MatchLen - 1 do GramKey := GramKey + ' ' + GenWords[J + K];
          if (Length(GramKey) <= 255) and (RefNGram.Find(GramKey) <> nil) then
          begin
            CurC := MatchLen;
            Break;
          end;
        end;
      end;
      CopyLens[I] := CurC;
      if CurC > MaxC then MaxC := CurC;
    end;

    if TotalWords > 0 then
      Result.LexicalValidityPct := (ValidWords * 100.0) / TotalWords;
    Result.MaxCopyNGram := MaxC;

    { Mediana das copias }
    for I := 0 to High(CopyLens) - 1 do
      for J := I + 1 to High(CopyLens) do
        if CopyLens[J] < CopyLens[I] then
        begin
          Tmp := CopyLens[I]; CopyLens[I] := CopyLens[J]; CopyLens[J] := Tmp;
        end;
    if Length(CopyLens) > 0 then
      Result.MedianCopyNGram := CopyLens[Length(CopyLens) div 2];
  finally
    RefNGram.Free;
    RefVocab.Free;
  end;

  Ptr := nil;
  if Ptr <> nil then;
  Result.ElapsedMs := GetTickCount64 - T0;
end;

function TAINeuroGraph.Ask(const AQuestion: string; AKeepContext: Boolean;
  AMaxTokens: Integer): TNGGeneration;
var
  T0: QWord;
  GenTxt: string;
begin
  ClearError;
  SyncEngineConfig;

  if (FMode = ngmMachadoGPT) and FMachadoGPT.Loaded then
  begin
    T0 := GetTickCount64;
    GenTxt := FMachadoGPT.Generate(AQuestion, AMaxTokens, Max(0.1, FTemperature), FTopP, FUseWordFilter);
    Result.Text := GenTxt;
    Result.Tokens := NGTokenize(GenTxt);
    Result.Probabilities := nil;
    Result.Abstained := (Trim(GenTxt) = '');
    Result.Reason := 'machado_gpt';
    Result.LatencyMs := GetTickCount64 - T0;
    FLastResult := Result.Text;
    Exit;
  end;

  if AKeepContext then
    Result := FEngine.Respond(AQuestion, FSession)
  else
    Result := FEngine.Generate(AQuestion, AMaxTokens);

  if (FMode = ngmHybrid) and Result.Abstained and FMachadoGPT.Loaded then
  begin
    T0 := GetTickCount64;
    GenTxt := FMachadoGPT.Generate(AQuestion, AMaxTokens, Max(0.1, FTemperature), FTopP, FUseWordFilter);
    if Trim(GenTxt) <> '' then
    begin
      Result.Text := GenTxt;
      Result.Tokens := NGTokenize(GenTxt);
      Result.Abstained := False;
      Result.Reason := 'hybrid_machado_gpt';
      Result.LatencyMs := Result.LatencyMs + (GetTickCount64 - T0);
    end;
  end;

  FLastResult := Result.Text;
end;

function TAINeuroGraph.GenerateText(const APrompt: string; AMaxTokens: Integer): string;
begin
  if FMachadoGPT.Loaded then
  begin
    Result := FMachadoGPT.Generate(APrompt, AMaxTokens, Max(0.0, FTemperature), FTopP, FUseWordFilter);
    FLastResult := Result;
  end
  else
    Result := Ask(APrompt, False, AMaxTokens).Text;
end;

procedure TAINeuroGraph.SaveModel(const AFileName: string);
var
  Target: string;
begin
  ClearError;
  Target := AFileName;
  if Target = '' then Target := FModelPath;
  if Target = '' then
  begin
    SetError('Caminho do modelo não informado.');
    Exit;
  end;

  if FUseInt8Quantization or (LowerCase(ExtractFileExt(Target)) = '.ngq8') then
    FEngine.SaveQuantizedInt8(Target)
  else
    FEngine.SaveToFile(Target);
  FModelPath := Target;
end;

procedure TAINeuroGraph.LoadModel(const AFileName: string);
var
  Target: string;
begin
  ClearError;
  Target := AFileName;
  if Target = '' then Target := FModelPath;
  if not FileExists(Target) then
  begin
    SetError('Arquivo de modelo não encontrado: ' + Target);
    Exit;
  end;

  if LowerCase(ExtractFileExt(Target)) = '.ngq8' then
    FEngine.LoadQuantizedInt8(Target)
  else if LowerCase(ExtractFileExt(Target)) = '.ngm' then
    FEngine.LoadMatrixNGM(Target)
  else
    FEngine.LoadFromFile(Target);

  FModelPath := Target;
  FUseHiddenLayers := FEngine.UseHiddenLayers;
  FHiddenDim1 := FEngine.HiddenDim1;
  FHiddenDim2 := FEngine.HiddenDim2;
  FDecay := FEngine.Decay;
  FConfidence := FEngine.Confidence;
end;

function TAINeuroGraph.LoadMachadoModel(const ADir: string): Boolean;
var
  TargetDir: string;
begin
  ClearError;
  TargetDir := ADir;
  if TargetDir = '' then TargetDir := FMachadoModelDir;
  Result := FMachadoGPT.LoadFromDirectory(TargetDir);
  if Result then
  begin
    FMachadoModelDir := TargetDir;
    if FTokenizer <> nil then
      FTokenizer.LoadBPEFromFile(IncludeTrailingPathDelimiter(TargetDir) + 'modelo.json');
    Log(llInfo, Format('Modelo Machadinho TinyGPT int8 carregado: vocab=%d, ctx=%d, camadas=%d, cabecas=%d, d=%d',
      [FMachadoGPT.VocabSize, FMachadoGPT.ContextSize, FMachadoGPT.Layers, FMachadoGPT.Heads, FMachadoGPT.Width]));
  end
  else
    SetError('Não foi possível carregar modelo Machadinho (modelo.json/modelo.bin) em: ' + TargetDir);
end;

procedure TAINeuroGraph.SaveMachadoModel(const ADir: string);
var
  TargetDir: string;
begin
  ClearError;
  TargetDir := ADir;
  if TargetDir = '' then TargetDir := FMachadoModelDir;
  if TargetDir = '' then
  begin
    SetError('Pasta de destino do modelo TinyGPT não informada.');
    Exit;
  end;
  FMachadoGPT.SaveToDirectory(TargetDir);
  FMachadoModelDir := TargetDir;
  Log(llInfo, 'Modelo TinyGPT int8 exportado (modelo.json + modelo.bin) em: ' + TargetDir);
end;

function TAINeuroGraph.CalibrateConfidence(const ValidationExamples: array of TNGExample): Single;
begin
  SyncEngineConfig;
  Result := FEngine.CalibrateConfidence(ValidationExamples);
  FConfidence := Result;
end;

function TAINeuroGraph.EvaluateDataset(const TestExamples: array of TNGExample): TNGEvalSummary;
begin
  SyncEngineConfig;
  Result := FEngine.EvaluateDataset(TestExamples);
end;

end.

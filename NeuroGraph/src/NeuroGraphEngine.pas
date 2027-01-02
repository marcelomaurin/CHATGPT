unit NeuroGraphEngine;

{$mode objfpc}{$H+}
{$codepage utf8}

{ ============================================================================
  NeuroGraphEngine — Motor Neural Autoregressivo Híbrido (Grafo + Deep MLP)
  100% Free Pascal Nativo (CUDA/cuBLAS opcional, sem Python).

  Arquitetura (Wide & Deep Residual TokenGraph v8):
  1. Ramo Wide (Grafo Associativo Esparso):
     Conexões diretas ponderadas Feature -> Token para memória exata rápida.
  2. Ramo Deep (Camadas Ocultas Não-Lineares em CPU):
     Features Esparsas -> [W1 + b1] -> SiLU -> [W2 + b2] -> SiLU -> [W_out] -> Logits
     Permite separação não-linear de contextos (problema XOR semântico),
     agrupamento latente de sinônimos/morfologia e generalização estrutural.
  3. Treinamento em CPU Pura:
     Backpropagation analítico + Otimizador AdamW (momentos de 1ª e 2ª ordem
     com correção de viés) sobre perda de Entropia Cruzada (Cross-Entropy).
  ============================================================================ }

interface

uses
  Classes, SysUtils, Math, Contnrs, SyncObjs, fpjson, jsonparser, NeuroGraphOpenGL;

const
  NG_BOS = '<bos>';
  NG_EOS = '<eos>';
  NG_REFUSE = '<refuse>';
  NG_ABSTAIN_MSG = 'não tenho associações suficientes';

type
  TNGStringArray = array of string;

  TNGExample = record
    Question: string;
    Answer: string;
    IsRefusal: Boolean;
    Context: TNGStringArray;
    Category: string;
    SampleWeight: Single; { <= 0 usa peso automatico (retrocompativel) }
  end;
  TNGExampleArray = array of TNGExample;

  TNGGeneration = record
    Text: string;
    Tokens: TNGStringArray;
    Probabilities: array of Single;
    Abstained: Boolean;
    Reason: string;
    LatencyMs: Double;
  end;

  TNGFeatureVal = record
    FeatureID: Integer;
    Value: Single;
  end;
  TNGFeatureVec = array of TNGFeatureVal;

  TNGEpochReport = record
    Epoch: Integer;
    CrossEntropyLoss: Single;
    TokenAccuracy: Single;
    ElapsedMs: Double;
    ValCrossEntropyLoss: Single;
  end;
  TNGEpochReportArray = array of TNGEpochReport;

  TNGTrainProgressEvent = procedure(const Epoch, TotalEpochs: Integer;
    const Loss, Accuracy: Single; var AbortTraining: Boolean) of object;

  TNGTrainTelemetry = record
    DeviceName: string;
    UsingGPU: Boolean;
    UsingCPU: Boolean;
    GPUDispatches: QWord;
    InputTokens: Int64;
    OutputTokens: Int64;
    InputFeatures: Integer;
    OutputVocab: Integer;
    TotalDocs: Integer;
    ProcessedDocs: Integer;
    TotalSteps: Integer;
    ProcessedSteps: Integer;
    Epoch: Integer;
    TotalEpochs: Integer;
    Loss: Single;
    ValLoss: Single;
    Accuracy: Single;
    ElapsedMs: QWord;
  end;

  TNGTrainTelemetryEvent = procedure(const Telemetry: TNGTrainTelemetry;
    var AbortTraining: Boolean) of object;

  TNGEvalItemResult = record
    ID: Integer;
    Category: string;
    Question: string;
    Expected: string;
    Predicted: string;
    Abstained: Boolean;
    Correct: Boolean;
    ExactMatch: Single;
    F1: Single;
    Precision: Single;
    Recall: Single;
    LatencyMs: Double;
  end;
  TNGEvalItemResults = array of TNGEvalItemResult;

  TNGEvalSummary = record
    TotalQuestions: Integer;
    CorrectCount: Integer;
    AbstentionCount: Integer;
    WrongAnswers: Integer;
    ApprovalRatePct: Double;
    ExactMatchPct: Double;
    F1ScorePct: Double;
    PrecisionPct: Double;
    RecallPct: Double;
    AvgLatencyMs: Double;
    Items: TNGEvalItemResults;
  end;

  { Sessão de diálogo explícita com histórico limitado }
  TNGSession = class
  private
    FHistory: TNGStringArray;
    FMaxTurns: Integer;
  public
    constructor Create(const AMaxTurns: Integer = 3);
    procedure Clear;
    procedure Remember(const Question: string);
    function ContextArray: TNGStringArray;
    property MaxTurns: Integer read FMaxTurns write FMaxTurns;
  end;

  { Motor Neural Completo em Pascal Puro: TokenGraph + Camadas Ocultas (Deep MLP) }
  TNGDeepEngine = class
  private
    FDecay: Single;
    FConfidence: Single;
    FUseGraph: Boolean;
    FUseHiddenLayers: Boolean;
    FHiddenDim1: Integer;
    FHiddenDim2: Integer;
    FUseOpenGL: Boolean;
    FUseCPU: Boolean;
    FLiveHardwareSync: Boolean;
    FLastOpenGLStatus: string;

    { Tecnicas de treino & inferencia estilo Machadinho (retrocompativeis) }
    FUseCosineDecay: Boolean;
    FWarmupEpochs: Integer;
    FMaxGradNorm: Single;
    FAdamBeta2: Single;
    FUseDecoupledWeightDecay: Boolean;
    FUseGELU: Boolean;
    FTemperature: Single;
    FTopP: Single;
    FBlockedPrefixes: TNGStringArray;

    { Otimizacoes avancadas de treino (Bloco 1) }
    FBatchSize: Integer;
    FLabelSmoothing: Single;
    FDropoutRate: Single;
    FDeepWarmupEpochs: Integer;
    FEarlyStopPatience: Integer;
    FAutoBalanceWeights: Boolean;
    FNumThreads: Integer;

    FTokens: TStringList;
    FTokenHash: TFPHashList;

    FFeatures: TStringList;
    FFeatureHash: TFPHashList;
    FFeatureIsStem: array of Boolean;

    // Ramo Wide (Pesos Esparsos FeatureID -> Array de (TargetID, Weight))
    FSparseEdges: array of array of record
      TargetID: Integer;
      Weight: Single;
    end;

    // Ramo Deep (Camadas Ocultas Não-Lineares SiLU)
    FW1: array of Single;   // [NumFeatures * FHiddenDim1]
    FB1: array of Single;   // [FHiddenDim1]
    FW2: array of Single;   // [FHiddenDim1 * FHiddenDim2]
    FB2: array of Single;   // [FHiddenDim2]
    FWOut: array of Single; // [FHiddenDim2 * NumTokens]
    FBOut: array of Single; // [NumTokens]

    FCheckpointFile: string;
    FResumeFromCheckpoint: Boolean;
    FWasInterrupted: Boolean;
    FLastCompletedEpoch: Integer;
    FTotalInputTokens: Int64;
    FTotalOutputTokens: Int64;
    FTotalDocsCount: Integer;
    FLastTotalSteps: Integer;
    FLastProcessedSteps: Integer;

    FOnProgress: TNGTrainProgressEvent;
    FOnTelemetry: TNGTrainTelemetryEvent;

    function EnsureToken(const AToken: string): Integer;
    function FindToken(const AToken: string): Integer;
    function EnsureFeature(const AKey: string; const AIsStem: Boolean = False): Integer;
    function FindFeature(const AKey: string): Integer;

    function IsArticleOrPrep(const W: string): Boolean;
    function IsConnector(const W: string): Boolean;
    function IsQuestionFrame(const W: string): Boolean;

    procedure ExtractInputFeatures(const Question: string;
      const Context: array of string; out SourceFeats: TNGFeatureVec;
      out ConceptTokens: TNGStringArray; const CreateIfMissing: Boolean);
    procedure BuildStepFeatures(const SourceFeats: TNGFeatureVec;
      const ConceptTokens: TNGStringArray; const Prefix: TNGStringArray;
      const MemoryKeys: TNGStringArray; const MemoryVals: array of Single;
      out StepFeats: TNGFeatureVec; const CreateIfMissing: Boolean);
    procedure AdvanceMemory(var MemoryKeys: TNGStringArray;
      var MemoryVals: array of Single; var MemCount: Integer; const NewToken: string);

    function HasKnownConcept(const Question: string; const Context: array of string): Boolean;
    procedure PredictNext(const ActiveFeats: TNGFeatureVec;
      const Prefix: TNGStringArray; out BestToken: string; out BestProb: Single);

    function SiLU(const X: Single): Single; inline;
    function SiLUDeriv(const X: Single): Single; inline;
    function GELU(const X: Single): Single; inline;
    function GELUDeriv(const X: Single): Single; inline;
    function ActFn(const X: Single): Single; inline;
    function ActDerivFn(const X: Single): Single; inline;
    function IsTokenBlocked(const AToken: string): Boolean;
    function ScheduledLR(const BaseLR: Single; const Epoch, TotalEpochs: Integer): Single;
    function ComputeExampleBaseWeight(const Ex: TNGExample): Single;
    procedure WriteSnapshot(FS: TStream);
    procedure WriteMatrix(const FileName: string; Snapshot: TStream);
    function FitCore(const Examples, ValExamples: array of TNGExample;
      const Epochs: Integer; const LearningRate, Regularization: Single): TNGEpochReportArray;
  public
    constructor Create(const AUseHiddenLayers: Boolean = True;
      const AHiddenDim1: Integer = 96; const AHiddenDim2: Integer = 48;
      const ADecay: Single = 0.65; const AConfidence: Single = 0.10);
    destructor Destroy; override;

    procedure Clear;

    { Treinamento 100% em Free Pascal com Mini-Batch AdamW Multi-Thread em CPU }
    function Fit(const Examples: array of TNGExample;
      const Epochs: Integer = 150;
      const LearningRate: Single = 0.04;
      const Regularization: Single = 0.0001): TNGEpochReportArray;
    function FitWithValidation(const Examples, ValExamples: array of TNGExample;
      const Epochs: Integer = 150;
      const LearningRate: Single = 0.04;
      const Regularization: Single = 0.0001): TNGEpochReportArray;

    { Inferência e Geração Autorregressiva }
    function Generate(const Question: string; const Context: array of string;
      const MaxTokens: Integer = 64): TNGGeneration; overload;
    function Generate(const Question: string; const MaxTokens: Integer = 64): TNGGeneration; overload;
    function Respond(const Question: string; Session: TNGSession): TNGGeneration;

    { Persistência de Modelos (.ngs) e Matrizes (.ngm) e Carregamento de Datasets (.json) }
    procedure SaveToFile(const FileName: string);
    procedure LoadFromFile(const FileName: string);
    procedure SaveMatrixNGM(const FileName: string);
    procedure LoadMatrixNGM(const FileName: string);
    procedure SaveQuantizedInt8(const FileName: string);
    procedure LoadQuantizedInt8(const FileName: string);
    procedure LoadDefaultBlockedPrefixes;

    class function LoadExamplesFromJSONFile(const FileName: string;
      const Partition: string = 'train'): TNGExampleArray;
    function CalibrateConfidence(const ValidationExamples: array of TNGExample): Single;
    function EvaluateDataset(const TestExamples: array of TNGExample): TNGEvalSummary;

    function TokenCount: Integer;
    function FeatureCount: Integer;
    function EdgeCount: Integer;
    function HiddenParamCount: Integer;

    property Decay: Single read FDecay write FDecay;
    property Confidence: Single read FConfidence write FConfidence;
    property UseGraph: Boolean read FUseGraph write FUseGraph;
    property UseHiddenLayers: Boolean read FUseHiddenLayers write FUseHiddenLayers;
    property HiddenDim1: Integer read FHiddenDim1 write FHiddenDim1;
    property HiddenDim2: Integer read FHiddenDim2 write FHiddenDim2;
    property UseOpenGL: Boolean read FUseOpenGL write FUseOpenGL;
    property UseCPU: Boolean read FUseCPU write FUseCPU;
    property LiveHardwareSync: Boolean read FLiveHardwareSync write FLiveHardwareSync;
    property LastOpenGLStatus: string read FLastOpenGLStatus;
    property UseCosineDecay: Boolean read FUseCosineDecay write FUseCosineDecay;
    property WarmupEpochs: Integer read FWarmupEpochs write FWarmupEpochs;
    property MaxGradNorm: Single read FMaxGradNorm write FMaxGradNorm;
    property AdamBeta2: Single read FAdamBeta2 write FAdamBeta2;
    property UseDecoupledWeightDecay: Boolean read FUseDecoupledWeightDecay write FUseDecoupledWeightDecay;
    property UseGELU: Boolean read FUseGELU write FUseGELU;
    property Temperature: Single read FTemperature write FTemperature;
    property TopP: Single read FTopP write FTopP;
    property BlockedPrefixes: TNGStringArray read FBlockedPrefixes write FBlockedPrefixes;
    property BatchSize: Integer read FBatchSize write FBatchSize;
    property LabelSmoothing: Single read FLabelSmoothing write FLabelSmoothing;
    property DropoutRate: Single read FDropoutRate write FDropoutRate;
    property DeepWarmupEpochs: Integer read FDeepWarmupEpochs write FDeepWarmupEpochs;
    property EarlyStopPatience: Integer read FEarlyStopPatience write FEarlyStopPatience;
    property AutoBalanceWeights: Boolean read FAutoBalanceWeights write FAutoBalanceWeights;
    property NumThreads: Integer read FNumThreads write FNumThreads;
    property CheckpointFile: string read FCheckpointFile write FCheckpointFile;
    property ResumeFromCheckpoint: Boolean read FResumeFromCheckpoint write FResumeFromCheckpoint;
    property WasInterrupted: Boolean read FWasInterrupted;
    property LastCompletedEpoch: Integer read FLastCompletedEpoch;
    property TotalInputTokens: Int64 read FTotalInputTokens;
    property TotalOutputTokens: Int64 read FTotalOutputTokens;
    property TotalDocsCount: Integer read FTotalDocsCount;
    property LastTotalSteps: Integer read FLastTotalSteps;
    property LastProcessedSteps: Integer read FLastProcessedSteps;
    property OnProgress: TNGTrainProgressEvent read FOnProgress write FOnProgress;
    property OnTelemetry: TNGTrainTelemetryEvent read FOnTelemetry write FOnTelemetry;
  end;

{ Funções utilitárias de tokenização UTF-8 em Português }
function NGTokenize(const Text: string): TNGStringArray;
function NGJoinTokens(const Tokens: array of string; const Sep: string = ' '): string;
function NGLowerUTF8(const S: string): string;

implementation

uses
  fsetmain, NeuroGraphGPU;

const
  MAGIC_V7: array[0..7] of AnsiChar = ('N','G','C','T','X','0','0','7');
  MAGIC_NGM: array[0..7] of AnsiChar = ('N','G','M','A','P','0','0','1');
  MAGIC_NGQ8: array[0..7] of AnsiChar = ('N','G','Q','8','0','0','0','1');
  MAGIC_CKPT: array[0..7] of AnsiChar = ('N','G','C','K','P','T','0','1');

function NGLowerUTF8(const S: string): string;
var
  Res: string;
  I, L: Integer;
  B1, B2: Byte;
begin
  Res := LowerCase(S);
  { Converte caracteres acentuados maiúsculos UTF-8 de 2 bytes (0xC3 0x80..0x9F)
    para minúsculos equivalentes (0xC3 0xA0..0xBF) }
  L := Length(Res);
  I := 1;
  while I < L do
  begin
    B1 := Byte(Res[I]);
    if B1 = $C3 then
    begin
      B2 := Byte(Res[I + 1]);
      if (B2 >= $80) and (B2 <= $9E) and (B2 <> $97) then
        Res[I + 1] := AnsiChar(B2 + $20);
      Inc(I, 2);
    end
    else
      Inc(I);
  end;
  Result := Res;
end;

function IsUTF8WordByte(const S: string; var Idx: Integer; out CharBytes: string): Boolean;
var
  B1, B2: Byte;
begin
  CharBytes := '';
  if Idx > Length(S) then Exit(False);
  B1 := Byte(S[Idx]);
  if ((B1 >= Ord('a')) and (B1 <= Ord('z'))) or
     ((B1 >= Ord('0')) and (B1 <= Ord('9'))) then
  begin
    CharBytes := S[Idx];
    Inc(Idx);
    Exit(True);
  end;
  if (B1 = $C3) and (Idx < Length(S)) then
  begin
    B2 := Byte(S[Idx + 1]);
    if (B2 >= $A0) and (B2 <= $FE) and (B2 <> $B7) then
    begin
      CharBytes := Copy(S, Idx, 2);
      Inc(Idx, 2);
      Exit(True);
    end;
  end;
  Inc(Idx);
  Result := False;
end;

function NGTokenize(const Text: string): TNGStringArray;
var
  Low, Cur, Ch: string;
  Idx, Count: Integer;
begin
  Result := nil;
  Low := NGLowerUTF8(Text);
  Idx := 1;
  Cur := '';
  Count := 0;
  while Idx <= Length(Low) do
  begin
    if IsUTF8WordByte(Low, Idx, Ch) then
      Cur := Cur + Ch
    else if Cur <> '' then
    begin
      if Count >= Length(Result) then
        SetLength(Result, Max(16, Length(Result) * 2));
      Result[Count] := Cur;
      Inc(Count);
      Cur := '';
    end;
  end;
  if Cur <> '' then
  begin
    if Count >= Length(Result) then
      SetLength(Result, Count + 1);
    Result[Count] := Cur;
    Inc(Count);
  end;
  SetLength(Result, Count);
end;

function NGJoinTokens(const Tokens: array of string; const Sep: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(Tokens) do
  begin
    if I > 0 then Result := Result + Sep;
    Result := Result + Tokens[I];
  end;
end;

{ Extrai os primeiros N caracteres lógicos UTF-8 de uma palavra }
function UTF8Prefix(const S: string; const MaxChars: Integer): string;
var
  I, Chars: Integer;
  B: Byte;
begin
  I := 1;
  Chars := 0;
  while (I <= Length(S)) and (Chars < MaxChars) do
  begin
    B := Byte(S[I]);
    if (B and $80) = 0 then Inc(I)
    else if (B and $E0) = $C0 then Inc(I, 2)
    else if (B and $F0) = $E0 then Inc(I, 3)
    else Inc(I, 4);
    Inc(Chars);
  end;
  Result := Copy(S, 1, I - 1);
end;

function UTF8LengthFast(const S: string): Integer;
var
  I: Integer;
  B: Byte;
begin
  Result := 0;
  I := 1;
  while I <= Length(S) do
  begin
    B := Byte(S[I]);
    if (B and $80) = 0 then Inc(I)
    else if (B and $E0) = $C0 then Inc(I, 2)
    else if (B and $F0) = $E0 then Inc(I, 3)
    else Inc(I, 4);
    Inc(Result);
  end;
end;

{ TNGSession }

constructor TNGSession.Create(const AMaxTurns: Integer);
begin
  inherited Create;
  FMaxTurns := Max(1, Min(8, AMaxTurns));
  SetLength(FHistory, 0);
end;

procedure TNGSession.Clear;
begin
  SetLength(FHistory, 0);
end;

procedure TNGSession.Remember(const Question: string);
var
  Toks: TNGStringArray;
  Norm: string;
  I, L: Integer;
begin
  Toks := NGTokenize(Question);
  if Length(Toks) > 64 then SetLength(Toks, 64);
  Norm := NGJoinTokens(Toks, ' ');
  L := Length(FHistory);
  if L < FMaxTurns then
  begin
    SetLength(FHistory, L + 1);
    FHistory[L] := Norm;
  end
  else
  begin
    for I := 0 to FMaxTurns - 2 do
      FHistory[I] := FHistory[I + 1];
    FHistory[FMaxTurns - 1] := Norm;
  end;
end;

function TNGSession.ContextArray: TNGStringArray;
begin
  Result := Copy(FHistory, 0, Length(FHistory));
end;

{ TNGDeepEngine }

constructor TNGDeepEngine.Create(const AUseHiddenLayers: Boolean;
  const AHiddenDim1, AHiddenDim2: Integer; const ADecay, AConfidence: Single);
begin
  inherited Create;
  FUseHiddenLayers := AUseHiddenLayers;
  FHiddenDim1 := Max(16, AHiddenDim1);
  FHiddenDim2 := Max(16, AHiddenDim2);
  FDecay := Max(0.0, Min(0.99, ADecay));
  FConfidence := Max(0.0, Min(1.0, AConfidence));
  FUseGraph := True;
  FUseOpenGL := False;
  FLastOpenGLStatus := 'CPU Multi-Thread';

  FTokens := TStringList.Create;
  FTokens.CaseSensitive := True;
  FTokenHash := TFPHashList.Create;

  FFeatures := TStringList.Create;
  FFeatures.CaseSensitive := True;
  FFeatureHash := TFPHashList.Create;

  { Defaults das tecnicas do Machadinho (compativeis com treino/inferencia existentes) }
  FUseCosineDecay := True;
  FWarmupEpochs := 10;
  FMaxGradNorm := 1.0;
  FAdamBeta2 := 0.98;
  FUseDecoupledWeightDecay := True;
  FUseGELU := False;
  FTemperature := 0.0; // 0 = greedy deterministico (retrocompativel)
  FTopP := 0.92;
  FBlockedPrefixes := nil;

  { Otimizacoes avancadas de treino (Bloco 1) }
  FBatchSize := 64;
  FLabelSmoothing := 0.05;
  FDropoutRate := 0.0;
  FDeepWarmupEpochs := 15;
  FEarlyStopPatience := 4;
  FAutoBalanceWeights := True;
  FNumThreads := 0; // 0 = auto CPU count (max 4)
  FCheckpointFile := '';
  FResumeFromCheckpoint := False;
  FWasInterrupted := False;
  FUseCPU := True;
  FLiveHardwareSync := True;
  FLastCompletedEpoch := 0;
  FTotalInputTokens := 0;
  FTotalOutputTokens := 0;
  FTotalDocsCount := 0;
  FLastTotalSteps := 0;
  FLastProcessedSteps := 0;

  Clear;
end;

destructor TNGDeepEngine.Destroy;
begin
  FFeatureHash.Free;
  FFeatures.Free;
  FTokenHash.Free;
  FTokens.Free;
  inherited Destroy;
end;

procedure TNGDeepEngine.Clear;
begin
  FTokens.Clear;
  FTokenHash.Clear;
  FFeatures.Clear;
  FFeatureHash.Clear;
  SetLength(FFeatureIsStem, 0);
  SetLength(FSparseEdges, 0);
  SetLength(FW1, 0);
  SetLength(FB1, 0);
  SetLength(FW2, 0);
  SetLength(FB2, 0);
  SetLength(FWOut, 0);
  SetLength(FBOut, 0);

  EnsureToken(NG_EOS);
  EnsureToken(NG_REFUSE);
end;

function TNGDeepEngine.EnsureToken(const AToken: string): Integer;
var
  P: Pointer;
begin
  if AToken = '' then Exit(-1);
  P := FTokenHash.Find(AToken);
  if P <> nil then
    Exit(PtrInt(P) - 1);
  Result := FTokens.Add(AToken);
  FTokenHash.Add(AToken, Pointer(PtrInt(Result + 1)));
end;

function TNGDeepEngine.FindToken(const AToken: string): Integer;
var
  P: Pointer;
begin
  if AToken = '' then Exit(-1);
  P := FTokenHash.Find(AToken);
  if P = nil then Exit(-1);
  Result := PtrInt(P) - 1;
end;

function TNGDeepEngine.EnsureFeature(const AKey: string; const AIsStem: Boolean): Integer;
var
  P: Pointer;
begin
  if AKey = '' then Exit(-1);
  P := FFeatureHash.Find(AKey);
  if P <> nil then
    Exit(PtrInt(P) - 1);
  Result := FFeatures.Add(AKey);
  FFeatureHash.Add(AKey, Pointer(PtrInt(Result + 1)));
  if Result >= Length(FFeatureIsStem) then
    SetLength(FFeatureIsStem, Max(256, Length(FFeatureIsStem) * 2));
  FFeatureIsStem[Result] := AIsStem;
end;

function TNGDeepEngine.FindFeature(const AKey: string): Integer;
var
  P: Pointer;
begin
  if AKey = '' then Exit(-1);
  P := FFeatureHash.Find(AKey);
  if P = nil then Exit(-1);
  Result := PtrInt(P) - 1;
end;

function TNGDeepEngine.IsArticleOrPrep(const W: string): Boolean;
begin
  Result := (W = 'o') or (W = 'a') or (W = 'os') or (W = 'as') or
            (W = 'um') or (W = 'uma') or (W = 'uns') or (W = 'umas') or
            (W = 'de') or (W = 'do') or (W = 'da') or (W = 'dos') or
            (W = 'das') or (W = 'ao') or (W = 'à');
end;

function TNGDeepEngine.IsConnector(const W: string): Boolean;
begin
  Result := IsArticleOrPrep(W) or
            (W = 'em') or (W = 'no') or (W = 'na') or (W = 'nos') or (W = 'nas') or
            (W = 'por') or (W = 'para') or (W = 'com') or (W = 'sem') or
            (W = 'que') or (W = 'e') or (W = 'ou') or (W = 'se');
end;

function TNGDeepEngine.IsQuestionFrame(const W: string): Boolean;
begin
  Result := IsConnector(W) or
            (W = 'qual') or (W = 'quais') or (W = 'como') or (W = 'quando') or
            (W = 'onde') or (W = 'quem') or (W = 'quanto') or (W = 'quantos') or
            (W = 'é') or (W = 'são') or (W = 'foi') or (W = 'foram') or
            (W = 'era') or (W = 'ser') or (W = 'está') or (W = 'estão') or
            (W = 'explique') or (W = 'descreva') or (W = 'apresente') or
            (W = 'fale') or (W = 'diga') or (W = 'defina') or (W = 'resuma') or
            (W = 'conte') or (W = 'mostre') or (W = 'novo') or (W = 'novamente') or
            (W = 'sobre') or (W = 'funciona') or (W = 'serve') or (W = 'significa') or
            (W = 'conceito') or (W = 'importância') or (W = 'significado') or
            (W = 'função') or (W = 'objetivo') or (W = 'causa') or (W = 'descobriu') or
            (W = 'inventou') or (W = 'criou') or (W = 'existe') or (W = 'ocorreu') or
            (W = 'aconteceu') or (W = 'poderia') or (W = 'pode') or (W = 'me') or
            (W = 'explicar') or (W = 'dizer') or (W = 'ideia') or (W = 'lugar');
end;

procedure AddOrUpdateFeature(var Vec: TNGFeatureVec; var Count: Integer;
  const FID: Integer; const Val: Single; const Accumulate: Boolean = False);
var
  I: Integer;
begin
  if FID < 0 then Exit;
  for I := 0 to Count - 1 do
    if Vec[I].FeatureID = FID then
    begin
      if Accumulate then
        Vec[I].Value := Vec[I].Value + Val
      else
        Vec[I].Value := Val;
      Exit;
    end;
  if Count >= Length(Vec) then
    SetLength(Vec, Max(32, Length(Vec) * 2));
  Vec[Count].FeatureID := FID;
  Vec[Count].Value := Val;
  Inc(Count);
end;

procedure TNGDeepEngine.ExtractInputFeatures(const Question: string;
  const Context: array of string; out SourceFeats: TNGFeatureVec;
  out ConceptTokens: TNGStringArray; const CreateIfMissing: Boolean);
var
  Words, CtxWords, UniqueCtx: TNGStringArray;
  I, J, K, Count, CCount, UCount, FID, CharLen, AgeIdx, StartCtx: Integer;
  W, Key: string;
  Strength, DecayPow: Single;
  Seen: Boolean;

  function GetFeat(const KStr: string; const IsStem: Boolean = False): Integer;
  begin
    if CreateIfMissing then
      Result := EnsureFeature(KStr, IsStem)
    else
      Result := FindFeature(KStr);
  end;

begin
  SourceFeats := nil;
  ConceptTokens := nil;
  Count := 0;
  CCount := 0;

  Words := NGTokenize(Question);
  if Length(Words) > 64 then SetLength(Words, 64);

  for I := 0 to High(Words) do
  begin
    W := Words[I];
    if IsArticleOrPrep(W) then Strength := 0.25
    else if IsQuestionFrame(W) then Strength := 1.0
    else
    begin
      Strength := 1.25;
      { Registra conceito substantivo }
      Seen := False;
      for J := 0 to CCount - 1 do
        if ConceptTokens[J] = W then begin Seen := True; Break; end;
      if not Seen then
      begin
        SetLength(ConceptTokens, CCount + 1);
        ConceptTokens[CCount] := W;
        Inc(CCount);
      end;
    end;
    AddOrUpdateFeature(SourceFeats, Count, GetFeat('q'#9 + W), Strength);

    CharLen := UTF8LengthFast(W);
    if (CharLen >= 5) and (not IsQuestionFrame(W)) then
      AddOrUpdateFeature(SourceFeats, Count, GetFeat('stem'#9 + UTF8Prefix(W, 5), True), 0.20);
    if (CharLen >= 4) and (not IsQuestionFrame(W)) then
      AddOrUpdateFeature(SourceFeats, Count, GetFeat('stem4'#9 + UTF8Prefix(W, 4), True), 0.15);

    if IsArticleOrPrep(W) then Strength := 0.15 else Strength := 0.35;
    AddOrUpdateFeature(SourceFeats, Count, GetFeat('pos'#9 + IntToStr(I) + #9 + W), Strength);
  end;

  { Bigramas adjacentes }
  for I := 0 to High(Words) - 1 do
    AddOrUpdateFeature(SourceFeats, Count, GetFeat('pair'#9 + Words[I] + #9 + Words[I + 1]), 0.50);

  { Pares de conceitos semânticos (recurso exclusivo do modo Com Grafo) }
  if FUseGraph then
    for I := 0 to CCount - 2 do
      for J := I + 1 to CCount - 1 do
        AddOrUpdateFeature(SourceFeats, Count,
          GetFeat('cpair'#9 + ConceptTokens[I] + #9 + ConceptTokens[J], True), 0.45);

  { Histórico de contexto dos últimos 3 turnos }
  StartCtx := Max(0, Length(Context) - 3);
  AgeIdx := 0;
  for I := High(Context) downto StartCtx do
  begin
    CtxWords := NGTokenize(Context[I]);
    if Length(CtxWords) > 64 then SetLength(CtxWords, 64);
    UniqueCtx := nil;
    UCount := 0;
    for J := 0 to High(CtxWords) do
    begin
      Seen := False;
      for K := 0 to UCount - 1 do
        if UniqueCtx[K] = CtxWords[J] then begin Seen := True; Break; end;
      if not Seen then
      begin
        SetLength(UniqueCtx, UCount + 1);
        UniqueCtx[UCount] := CtxWords[J];
        Inc(UCount);
      end;
    end;
    DecayPow := Power(0.5, AgeIdx);
    for J := 0 to UCount - 1 do
    begin
      FID := GetFeat('context'#9 + UniqueCtx[J]);
      AddOrUpdateFeature(SourceFeats, Count, FID, DecayPow, True);
    end;
    Inc(AgeIdx);
  end;

  SetLength(SourceFeats, Count);
end;

procedure TNGDeepEngine.BuildStepFeatures(const SourceFeats: TNGFeatureVec;
  const ConceptTokens: TNGStringArray; const Prefix: TNGStringArray;
  const MemoryKeys: TNGStringArray; const MemoryVals: array of Single;
  out StepFeats: TNGFeatureVec; const CreateIfMissing: Boolean);
var
  LastTok, BeforeTok, SrcKey: string;
  I, J, Count, FID: Integer;
  Covered: Boolean;

  function GetFeat(const KStr: string; const IsStem: Boolean = False): Integer;
  begin
    if CreateIfMissing then
      Result := EnsureFeature(KStr, IsStem)
    else
      Result := FindFeature(KStr);
  end;

begin
  StepFeats := nil;
  Count := 0;
  if Length(Prefix) > 0 then LastTok := Prefix[High(Prefix)] else LastTok := NG_BOS;
  if Length(Prefix) > 1 then BeforeTok := Prefix[High(Prefix) - 1] else BeforeTok := NG_BOS;

  AddOrUpdateFeature(StepFeats, Count, GetFeat('bias'), 1.0);
  AddOrUpdateFeature(StepFeats, Count, GetFeat('prev'#9 + LastTok), 1.0);
  AddOrUpdateFeature(StepFeats, Count, GetFeat('prev2'#9 + BeforeTok + #9 + LastTok), 1.0);
  AddOrUpdateFeature(StepFeats, Count, GetFeat('step'#9 + IntToStr(Length(Prefix))), 0.5);

  for I := 0 to High(SourceFeats) do
  begin
    FID := SourceFeats[I].FeatureID;
    AddOrUpdateFeature(StepFeats, Count, FID, SourceFeats[I].Value);
    if FUseGraph and (FID >= 0) and (FID < FFeatures.Count) and (not FFeatureIsStem[FID]) then
    begin
      SrcKey := FFeatures[FID];
      AddOrUpdateFeature(StepFeats, Count,
        GetFeat('with_prev'#9 + SrcKey + #9 + LastTok), SourceFeats[I].Value);
    end;
  end;

  { Features associativas de cobertura e memória recorrente (modo Com Grafo) }
  if FUseGraph then
  begin
    for I := 0 to High(ConceptTokens) do
    begin
      Covered := False;
      for J := 0 to High(Prefix) do
        if Prefix[J] = ConceptTokens[I] then
        begin
          Covered := True;
          Break;
        end;
      if not Covered then
        AddOrUpdateFeature(StepFeats, Count,
          GetFeat('pending'#9 + ConceptTokens[I], True), 0.40);
    end;

    for I := 0 to High(MemoryKeys) do
      if MemoryKeys[I] <> '' then
        AddOrUpdateFeature(StepFeats, Count,
          GetFeat('memory'#9 + MemoryKeys[I]), MemoryVals[I]);
  end;

  SetLength(StepFeats, Count);
end;

procedure TNGDeepEngine.AdvanceMemory(var MemoryKeys: TNGStringArray;
  var MemoryVals: array of Single; var MemCount: Integer; const NewToken: string);
var
  I, WriteIdx, FoundIdx: Integer;
  NewVal: Single;
begin
  WriteIdx := 0;
  FoundIdx := -1;
  for I := 0 to MemCount - 1 do
  begin
    NewVal := MemoryVals[I] * FDecay;
    if NewVal >= 0.001 then
    begin
      MemoryKeys[WriteIdx] := MemoryKeys[I];
      MemoryVals[WriteIdx] := NewVal;
      if MemoryKeys[WriteIdx] = NewToken then
        FoundIdx := WriteIdx;
      Inc(WriteIdx);
    end;
  end;
  MemCount := WriteIdx;
  if FoundIdx >= 0 then
    MemoryVals[FoundIdx] := MemoryVals[FoundIdx] + 1.0
  else if MemCount < Length(MemoryVals) then
  begin
    if MemCount >= Length(MemoryKeys) then
      SetLength(MemoryKeys, MemCount + 8);
    MemoryKeys[MemCount] := NewToken;
    MemoryVals[MemCount] := 1.0;
    Inc(MemCount);
  end;
end;

function TNGDeepEngine.SiLU(const X: Single): Single;
begin
  if X <= -15.0 then Result := 0.0
  else if X >= 15.0 then Result := X
  else Result := X / (1.0 + Exp(-X));
end;

function TNGDeepEngine.SiLUDeriv(const X: Single): Single;
var
  Sig: Single;
begin
  if X <= -15.0 then Result := 0.0
  else if X >= 15.0 then Result := 1.0
  else
  begin
    Sig := 1.0 / (1.0 + Exp(-X));
    Result := Sig * (1.0 + X * (1.0 - Sig));
  end;
end;

function TNGDeepEngine.GELU(const X: Single): Single;
const
  SQRT_2_OVER_PI = 0.7978845608028654;
var
  Inner, T: Single;
begin
  if X <= -10.0 then Exit(0.0);
  if X >= 10.0 then Exit(X);
  Inner := SQRT_2_OVER_PI * (X + 0.044715 * X * X * X);
  T := Tanh(Inner);
  Result := 0.5 * X * (1.0 + T);
end;

function TNGDeepEngine.GELUDeriv(const X: Single): Single;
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

function TNGDeepEngine.ActFn(const X: Single): Single;
begin
  if FUseGELU then Result := GELU(X) else Result := SiLU(X);
end;

function TNGDeepEngine.ActDerivFn(const X: Single): Single;
begin
  if FUseGELU then Result := GELUDeriv(X) else Result := SiLUDeriv(X);
end;

procedure TNGDeepEngine.LoadDefaultBlockedPrefixes;
const
  DEFAULT_TRAVA: array[0..20] of string = (
    'brux', 'feitiç', 'feitic', 'diab', 'endiab', 'demôn', 'demoni',
    'satan', 'satã', 'lúcif', 'lucif', 'belzeb', 'capeta', 'infern',
    'cartoman', 'sortíl', 'sortil', 'crioul', 'mulat', 'mucam', 'negrinh'
  );
var
  I: Integer;
begin
  SetLength(FBlockedPrefixes, Length(DEFAULT_TRAVA));
  for I := Low(DEFAULT_TRAVA) to High(DEFAULT_TRAVA) do
    FBlockedPrefixes[I] := DEFAULT_TRAVA[I];
end;

function TNGDeepEngine.IsTokenBlocked(const AToken: string): Boolean;
var
  LowTok: string;
  I: Integer;
begin
  Result := False;
  if Length(FBlockedPrefixes) = 0 then Exit;
  LowTok := NGLowerUTF8(Trim(AToken));
  if Length(LowTok) <= 3 then Exit;
  for I := 0 to High(FBlockedPrefixes) do
    if (FBlockedPrefixes[I] <> '') and (Pos(FBlockedPrefixes[I], LowTok) = 1) then
      Exit(True);
end;

function TNGDeepEngine.ScheduledLR(const BaseLR: Single; const Epoch, TotalEpochs: Integer): Single;
var
  Warmup: Integer;
  Progress: Single;
begin
  if (not FUseCosineDecay) or (TotalEpochs <= 1) then
    Exit(BaseLR);
  Warmup := Max(1, Min(FWarmupEpochs, TotalEpochs div 5));
  if Epoch <= Warmup then
    Result := BaseLR * (Epoch / Warmup)
  else
  begin
    Progress := (Epoch - Warmup) / Max(1, TotalEpochs - Warmup);
    if Progress < 0.0 then Progress := 0.0
    else if Progress > 1.0 then Progress := 1.0;
    { Cosine decay estilo Machadinho: cai ate 5% do pico }
    Result := BaseLR * (0.05 + 0.95 * 0.5 * (1.0 + Cos(Pi * Progress)));
  end;
end;

type
  TNGSampleRecord = record
    Feats: TNGFeatureVec;
    TargetID: Integer;
    Weight: Single;
  end;
  TNGSampleArray = array of TNGSampleRecord;
  TNGIntArray = array of Integer;
  TNGSingleArr = array of Single;
  TNGBoolArray = array of Boolean;

  PSharedFitCtx = ^TSharedFitCtx;
  TSharedFitCtx = record
    Samples: ^TNGSampleArray;
    Perm: ^TNGIntArray;
    RowStart: ^TNGIntArray;
    EdgeTok: ^TNGIntArray;
    W_Sp: ^TNGSingleArr;
    FW1, FB1, FW2, FB2, FWOut, FBOut: ^TNGSingleArr;
    FeatToLocal: ^TNGIntArray;
    LocalEdgeOff: ^TNGIntArray;
    FeatIsWithPrev: ^TNGBoolArray;
    NumToks, H1, H2: Integer;
    UseGraph, UseDeep, UseGELU: Boolean;
    DeepScale, LabelSmooth, DropoutRate: Single;
    BatchFeatCount, BatchEdgeCount: Integer;
  end;

  TNGMiniBatchWorker = class(TThread)
  private
    FCtx: PSharedFitCtx;
    FStartEvent: TEvent;
    FDoneEvent: TEvent;
    FQuit: Boolean;
    FRangeStart, FRangeEnd: Integer;
    FRandState: Cardinal;
    function ActFn(const X: Single): Single; inline;
    function ActDerivFn(const X: Single): Single; inline;
    function NextRand01: Single; inline;
  public
    FinishedAt: QWord;
    LocalG_Sp: TNGSingleArr;
    LocalGradW1: TNGSingleArr;
    LocalGradB1: TNGSingleArr;
    LocalGradW2: TNGSingleArr;
    LocalGradB2: TNGSingleArr;
    LocalGradWOut: TNGSingleArr;
    LocalGradBOut: TNGSingleArr;
    LossSum: Double;
    AccCount: Double;
    WeightSum: Double;
    constructor Create(ACtx: PSharedFitCtx; ASeed: Cardinal);
    destructor Destroy; override;
    procedure RunSlice(AStart, AEnd: Integer);
    procedure WaitDone;
    procedure StopWorker;
    procedure Execute; override;
  end;

constructor TNGMiniBatchWorker.Create(ACtx: PSharedFitCtx; ASeed: Cardinal);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FCtx := ACtx;
  FRandState := ASeed;
  if FRandState = 0 then FRandState := 1337;
  FQuit := False;
  FStartEvent := TEvent.Create(nil, False, False, '');
  FDoneEvent := TEvent.Create(nil, False, False, '');
  Start; { eventos e contexto prontos antes de Execute }
end;

destructor TNGMiniBatchWorker.Destroy;
begin
  StopWorker;
  FDoneEvent.Free;
  FStartEvent.Free;
  inherited Destroy;
end;

procedure TNGMiniBatchWorker.StopWorker;
begin
  if not FQuit then
  begin
    FQuit := True;
    FStartEvent.SetEvent;
    WaitFor;
  end;
end;

procedure TNGMiniBatchWorker.RunSlice(AStart, AEnd: Integer);
begin
  FRangeStart := AStart;
  FRangeEnd := AEnd;
  FStartEvent.SetEvent;
end;

procedure TNGMiniBatchWorker.WaitDone;
begin
  FDoneEvent.WaitFor(INFINITE);
end;

function TNGMiniBatchWorker.ActFn(const X: Single): Single;
const
  SQRT_2_OVER_PI = 0.7978845608028654;
begin
  if FCtx^.UseGELU then
  begin
    if X <= -10.0 then Exit(0.0);
    if X >= 10.0 then Exit(X);
    Result := 0.5 * X * (1.0 + Tanh(SQRT_2_OVER_PI * (X + 0.044715 * X * X * X)));
  end
  else
  begin
    if X <= -15.0 then Result := 0.0
    else if X >= 15.0 then Result := X
    else Result := X / (1.0 + Exp(-X));
  end;
end;

function TNGMiniBatchWorker.ActDerivFn(const X: Single): Single;
const
  SQRT_2_OVER_PI = 0.7978845608028654;
var
  Sig, Inner, T, Sech2, DInner: Single;
begin
  if FCtx^.UseGELU then
  begin
    if X <= -10.0 then Exit(0.0);
    if X >= 10.0 then Exit(1.0);
    Inner := SQRT_2_OVER_PI * (X + 0.044715 * X * X * X);
    T := Tanh(Inner);
    Sech2 := 1.0 - T * T;
    DInner := SQRT_2_OVER_PI * (1.0 + 3.0 * 0.044715 * X * X);
    Result := 0.5 * (1.0 + T) + 0.5 * X * Sech2 * DInner;
  end
  else
  begin
    if X <= -15.0 then Result := 0.0
    else if X >= 15.0 then Result := 1.0
    else
    begin
      Sig := 1.0 / (1.0 + Exp(-X));
      Result := Sig * (1.0 + X * (1.0 - Sig));
    end;
  end;
end;

{$PUSH}{$Q-}{$R-}
function TNGMiniBatchWorker.NextRand01: Single;
begin
  FRandState := FRandState * 1664525 + 1013904223;
  Result := (FRandState shr 8) / 16777216.0;
end;
{$POP}

procedure TNGMiniBatchWorker.Execute;
var
  Logits, Probs, H1Pre, H1Act, H2Pre, H2Act, H1Mask, H2Mask: TNGSingleArr;
  GradH2, GradH2Pre, GradH1, GradH1Pre: TNGSingleArr;
  PIdx, SIdx, I, J, FID, LFID, TID, EIdx, EOff, RowOff, BestTok: Integer;
  NumToks, H1, H2: Integer;
  Val, SW, MaxLogit, SumExp, Smooth, SmoothUni, KeepProb, InvKeep, GVal, DScale: Single;
  UseDrop: Boolean;
begin
  while True do
  begin
    FStartEvent.WaitFor(INFINITE);
    if FQuit then Break;

    NumToks := FCtx^.NumToks;
    H1 := FCtx^.H1;
    H2 := FCtx^.H2;
    DScale := FCtx^.DeepScale;
    Smooth := FCtx^.LabelSmooth;
    if NumToks > 0 then SmoothUni := Smooth / NumToks else SmoothUni := 0.0;
    UseDrop := (FCtx^.DropoutRate > 0.001) and (FCtx^.DropoutRate < 0.9);
    if UseDrop then
    begin
      KeepProb := 1.0 - FCtx^.DropoutRate;
      InvKeep := 1.0 / KeepProb;
    end
    else
    begin
      KeepProb := 1.0;
      InvKeep := 1.0;
    end;

    if Length(Logits) < NumToks then
    begin
      SetLength(Logits, NumToks);
      SetLength(Probs, NumToks);
    end;
    if Length(LocalG_Sp) < FCtx^.BatchEdgeCount then
      SetLength(LocalG_Sp, Max(256, FCtx^.BatchEdgeCount));
    if FCtx^.BatchEdgeCount > 0 then
      FillChar(LocalG_Sp[0], FCtx^.BatchEdgeCount * SizeOf(Single), 0);

    if Length(LocalGradBOut) < NumToks then SetLength(LocalGradBOut, NumToks);
    if NumToks > 0 then
      FillChar(LocalGradBOut[0], NumToks * SizeOf(Single), 0);

    if FCtx^.UseDeep then
    begin
      if Length(H1Pre) < H1 then
      begin
        SetLength(H1Pre, H1); SetLength(H1Act, H1); SetLength(H1Mask, H1);
        SetLength(GradH1, H1); SetLength(GradH1Pre, H1);
        SetLength(LocalGradB1, H1);
      end;
      if Length(H2Pre) < H2 then
      begin
        SetLength(H2Pre, H2); SetLength(H2Act, H2); SetLength(H2Mask, H2);
        SetLength(GradH2, H2); SetLength(GradH2Pre, H2);
        SetLength(LocalGradB2, H2);
      end;
      if Length(LocalGradW1) < FCtx^.BatchFeatCount * H1 then
        SetLength(LocalGradW1, Max(256, FCtx^.BatchFeatCount * H1));
      if Length(LocalGradW2) < H1 * H2 then SetLength(LocalGradW2, H1 * H2);
      if Length(LocalGradWOut) < H2 * NumToks then SetLength(LocalGradWOut, H2 * NumToks);

      if FCtx^.BatchFeatCount * H1 > 0 then
        FillChar(LocalGradW1[0], FCtx^.BatchFeatCount * H1 * SizeOf(Single), 0);
      FillChar(LocalGradB1[0], H1 * SizeOf(Single), 0);
      FillChar(LocalGradW2[0], H1 * H2 * SizeOf(Single), 0);
      FillChar(LocalGradB2[0], H2 * SizeOf(Single), 0);
      FillChar(LocalGradWOut[0], H2 * NumToks * SizeOf(Single), 0);
    end;

    LossSum := 0.0;
    AccCount := 0.0;
    WeightSum := 0.0;

    for PIdx := FRangeStart to FRangeEnd do
    begin
      SIdx := FCtx^.Perm^[PIdx];
      TID := FCtx^.Samples^[SIdx].TargetID;
      SW := FCtx^.Samples^[SIdx].Weight;
      WeightSum := WeightSum + SW;

      { Inicializa logits com bias global por token (FBOut) }
      if Length(FCtx^.FBOut^) = NumToks then
        Move(FCtx^.FBOut^[0], Logits[0], NumToks * SizeOf(Single))
      else
        FillChar(Logits[0], NumToks * SizeOf(Single), 0);

      { Ramo Wide (CSR — ativo apenas quando UseGraph = True) }
      if FCtx^.UseGraph then
        for I := 0 to High(FCtx^.Samples^[SIdx].Feats) do
        begin
          FID := FCtx^.Samples^[SIdx].Feats[I].FeatureID;
          Val := FCtx^.Samples^[SIdx].Feats[I].Value;
          for EIdx := FCtx^.RowStart^[FID] to FCtx^.RowStart^[FID + 1] - 1 do
            Logits[FCtx^.EdgeTok^[EIdx]] := Logits[FCtx^.EdgeTok^[EIdx]] + Val * FCtx^.W_Sp^[EIdx];
        end;

      { Ramo Deep (MLP conjunto com warmup suave + dropout opcional) }
      if FCtx^.UseDeep and (DScale > 0.0) then
      begin
        Move(FCtx^.FB1^[0], H1Pre[0], H1 * SizeOf(Single));
        for I := 0 to High(FCtx^.Samples^[SIdx].Feats) do
        begin
          FID := FCtx^.Samples^[SIdx].Feats[I].FeatureID;
          if FCtx^.FeatIsWithPrev^[FID] then Continue;
          Val := FCtx^.Samples^[SIdx].Feats[I].Value;
          RowOff := FID * H1;
          for J := 0 to H1 - 1 do
            H1Pre[J] := H1Pre[J] + Val * FCtx^.FW1^[RowOff + J];
        end;
        for J := 0 to H1 - 1 do
        begin
          if UseDrop then
          begin
            if NextRand01 < KeepProb then H1Mask[J] := InvKeep else H1Mask[J] := 0.0;
            H1Act[J] := ActFn(H1Pre[J]) * H1Mask[J];
          end
          else
            H1Act[J] := ActFn(H1Pre[J]);
        end;

        Move(FCtx^.FB2^[0], H2Pre[0], H2 * SizeOf(Single));
        for I := 0 to H1 - 1 do
        begin
          Val := H1Act[I];
          if Abs(Val) > 1e-9 then
          begin
            RowOff := I * H2;
            for J := 0 to H2 - 1 do
              H2Pre[J] := H2Pre[J] + Val * FCtx^.FW2^[RowOff + J];
          end;
        end;
        for J := 0 to H2 - 1 do
        begin
          if UseDrop then
          begin
            if NextRand01 < KeepProb then H2Mask[J] := InvKeep else H2Mask[J] := 0.0;
            H2Act[J] := ActFn(H2Pre[J]) * H2Mask[J];
          end
          else
            H2Act[J] := ActFn(H2Pre[J]);
        end;

        for I := 0 to H2 - 1 do
        begin
          Val := H2Act[I] * DScale;
          if Abs(Val) > 1e-9 then
          begin
            RowOff := I * NumToks;
            for J := 0 to NumToks - 1 do
              Logits[J] := Logits[J] + Val * FCtx^.FWOut^[RowOff + J];
          end;
        end;
      end;

      { Softmax estavel + Loss NLL + Acuracia }
      MaxLogit := Logits[0];
      BestTok := 0;
      for J := 1 to NumToks - 1 do
        if Logits[J] > MaxLogit then
        begin
          MaxLogit := Logits[J];
          BestTok := J;
        end;
      if BestTok = TID then
        AccCount := AccCount + SW;

      SumExp := 0.0;
      for J := 0 to NumToks - 1 do
      begin
        if Logits[J] - MaxLogit > -35.0 then
          Probs[J] := Exp(Logits[J] - MaxLogit)
        else
          Probs[J] := 0.0;
        SumExp := SumExp + Probs[J];
      end;
      for J := 0 to NumToks - 1 do
        Probs[J] := Probs[J] / SumExp;

      LossSum := LossSum - SW * Ln(Max(1e-12, Probs[TID]));

      { Gradiente com Label Smoothing e SampleWeight }
      if Smooth > 0.0 then
      begin
        for J := 0 to NumToks - 1 do
          Probs[J] := (Probs[J] - SmoothUni) * SW;
        Probs[TID] := Probs[TID] - (1.0 - Smooth) * SW;
      end
      else
      begin
        for J := 0 to NumToks - 1 do
          Probs[J] := Probs[J] * SW;
        Probs[TID] := Probs[TID] - SW;
      end;

      { Gradiente de FBOut }
      for J := 0 to NumToks - 1 do
        LocalGradBOut[J] := LocalGradBOut[J] + Probs[J];

      { Gradiente Ramo Wide (ativo apenas quando UseGraph = True) }
      if FCtx^.UseGraph then
        for I := 0 to High(FCtx^.Samples^[SIdx].Feats) do
        begin
          FID := FCtx^.Samples^[SIdx].Feats[I].FeatureID;
          LFID := FCtx^.FeatToLocal^[FID];
          EOff := FCtx^.LocalEdgeOff^[LFID] - FCtx^.RowStart^[FID];
          Val := FCtx^.Samples^[SIdx].Feats[I].Value;
          for EIdx := FCtx^.RowStart^[FID] to FCtx^.RowStart^[FID + 1] - 1 do
            LocalG_Sp[EOff + EIdx] := LocalG_Sp[EOff + EIdx] + Val * Probs[FCtx^.EdgeTok^[EIdx]];
        end;

      { Backpropagation completo Ramo Deep (sem corte artificial -0.25) }
      if FCtx^.UseDeep and (DScale > 0.0) then
      begin
        for I := 0 to H2 - 1 do
        begin
          RowOff := I * NumToks;
          GVal := 0.0;
          Val := H2Act[I] * DScale;
          for J := 0 to NumToks - 1 do
          begin
            GVal := GVal + Probs[J] * FCtx^.FWOut^[RowOff + J];
            LocalGradWOut[RowOff + J] := LocalGradWOut[RowOff + J] + Val * Probs[J];
          end;
          GradH2[I] := GVal * DScale;
          if UseDrop then
            GradH2Pre[I] := GradH2[I] * H2Mask[I] * ActDerivFn(H2Pre[I])
          else
            GradH2Pre[I] := GradH2[I] * ActDerivFn(H2Pre[I]);
          LocalGradB2[I] := LocalGradB2[I] + GradH2Pre[I];
        end;

        for I := 0 to H1 - 1 do
        begin
          RowOff := I * H2;
          GVal := 0.0;
          Val := H1Act[I];
          for J := 0 to H2 - 1 do
          begin
            GVal := GVal + GradH2Pre[J] * FCtx^.FW2^[RowOff + J];
            LocalGradW2[RowOff + J] := LocalGradW2[RowOff + J] + Val * GradH2Pre[J];
          end;
          GradH1[I] := GVal;
          if UseDrop then
            GradH1Pre[I] := GradH1[I] * H1Mask[I] * ActDerivFn(H1Pre[I])
          else
            GradH1Pre[I] := GradH1[I] * ActDerivFn(H1Pre[I]);
          LocalGradB1[I] := LocalGradB1[I] + GradH1Pre[I];
        end;

        for I := 0 to High(FCtx^.Samples^[SIdx].Feats) do
        begin
          FID := FCtx^.Samples^[SIdx].Feats[I].FeatureID;
          if FCtx^.FeatIsWithPrev^[FID] then Continue;
          LFID := FCtx^.FeatToLocal^[FID];
          Val := FCtx^.Samples^[SIdx].Feats[I].Value;
          RowOff := LFID * H1;
          for J := 0 to H1 - 1 do
            LocalGradW1[RowOff + J] := LocalGradW1[RowOff + J] + Val * GradH1Pre[J];
        end;
      end;
    end;

    FinishedAt := GetTickCount64;
    FDoneEvent.SetEvent;
  end;
end;

function TNGDeepEngine.ComputeExampleBaseWeight(const Ex: TNGExample): Single;
var
  CatL: string;
begin
  if Ex.SampleWeight > 0.0 then Exit(Ex.SampleWeight);
  if not FAutoBalanceWeights then Exit(1.0);
  CatL := LowerCase(Trim(Ex.Category));
  if (CatL = 'youtube_curated') or (CatL = 'pdf_curated') or (CatL = 'web_curated') or
     (Pos('heuristic', CatL) > 0) then
    Result := 0.15
  else
    Result := 1.0;
end;

function TNGDeepEngine.Fit(const Examples: array of TNGExample;
  const Epochs: Integer; const LearningRate, Regularization: Single): TNGEpochReportArray;
var
  EmptyVal: array of TNGExample;
begin
  EmptyVal := nil;
  Result := FitCore(Examples, EmptyVal, Epochs, LearningRate, Regularization);
end;

function TNGDeepEngine.FitWithValidation(const Examples, ValExamples: array of TNGExample;
  const Epochs: Integer; const LearningRate, Regularization: Single): TNGEpochReportArray;
begin
  Result := FitCore(Examples, ValExamples, Epochs, LearningRate, Regularization);
end;

function TNGDeepEngine.FitCore(const Examples, ValExamples: array of TNGExample;
  const Epochs: Integer; const LearningRate, Regularization: Single): TNGEpochReportArray;
var
  Samples, ValSamples: TNGSampleArray;
  SampleCount, CapSamples, ValSampleCount, ValCap: Integer;
  ExIdx, TokIdx, I, J, K, Epoch, StepNum, TotalSteps, NumFeats, NumToks, H1, H2: Integer;
  AnsTokens, Prefix, MemKeys, Concepts: TNGStringArray;
  MemVals: array[0..127] of Single;
  MemCount: Integer;
  SourceFeats, StepFeats: TNGFeatureVec;

  RowStart, EdgeTok: TNGIntArray;
  W_Sp, M_Sp, V_Sp, G_Sp: TNGSingleArr;
  PairKeys: array of Int64;
  PairCount, NNZ, EIdx, ELo, EHi, EMid, FirstSample, TokPos: Integer;
  ExTokIDs: array of Integer;
  ExTokCount: Integer;

  M_W1, V_W1, M_B1, V_B1: TNGSingleArr;
  M_W2, V_W2, M_B2, V_B2: TNGSingleArr;
  M_WOut, V_WOut, M_BOut, V_BOut: TNGSingleArr;
  GradW1, GradB1, GradW2, GradB2, GradWOut, GradBOut: TNGSingleArr;

  { Best checkpoint snapshots (quando ha validacao) }
  BestW_Sp, BestFW1, BestFB1, BestFW2, BestFB2, BestFWOut, BestFBOut: TNGSingleArr;
  BestValLoss, CurValLoss: Single;
  HasBestCheckpoint: Boolean;
  NoImproveCount, EvalEvery: Integer;

  FeatToLocal, LocalEdgeOff, ActiveFeatList: TNGIntArray;
  FeatIsWithPrev: TNGBoolArray;
  BatchFeatCount, BatchEdgeCount, EffBatchSize, BatchesPerEpoch: Integer;
  BatchStart, BatchEnd, BatchLen, LFID, EOff: Integer;

  Val, GVal, StepScale, BiasCorr1, BiasCorr2, ExWeight: Single;
  CurLR, EffBaseLR, Beta2, OneMinusBeta2, GradNormSq, GradClipScale, RawG, WDecay, DeepScale: Single;
  PruneThreshold, CleanMass, NoisyMass, NoisyScale: Single;
  EpochLossSum, EpochAccSum, EpochWeightSum, BatchWeightSum: Double;
  RandState: Cardinal;
  Perm: TNGIntArray;
  SwapTmp, SIdx, FID, TID, RowOff, EdgeCnt, WIdx, NumWorkers, SliceStart, SliceEnd, SliceSize: Integer;
  EpochStartTime, FitStartTime, LastTelemetryTick, LastHwCheckTick: QWord;
  AbortFlag, EffUseGraph, EffUseDeep, UseGLNow, UseHybridNow, GLBuffersReady, AbortedMidEpoch: Boolean;
  CurUseGPU, CurUseCPU, NewG, NewC: Boolean;
  LastCfgAge: LongInt;
  StartEpoch, GLBatchLen, CPUStart, CPULen: Integer;
  Telem: TNGTrainTelemetry;
  SharedCtx: TSharedFitCtx;
  Workers: array of TNGMiniBatchWorker;
  GLAcc: TTrainingGPU;
  GPUShare: Double;
  StartedAt, CPUFinish, GPUTime, CPUTime: QWord;
  TimedBatches: Integer;
  BH1Pre, BH1Act, BH2Pre, BH2Act, BLogits, BProbs, BGradH2, BGradH2Pre, BGradH1, BGradH1Pre: TNGSingleArr;
  BH1Mask, BH2Mask: TNGSingleArr;
  KeepGL, InvKeepGL: Single;
  DropGL: Boolean;
  BI, BestTokGL, OffH1, OffH2, OffTok: Integer;
  MaxLGL, SumExpGL, SWGL, SmoothGL, SmoothUniGL: Single;

  procedure SaveFitCheckpoint(const ACurEpoch: Integer);
  var
    FS: TFileStream;
    Magic: array[0..7] of AnsiChar;
    FlagsByte: Byte;
    procedure WriteArr(const A: TNGSingleArr);
    var
      L: LongInt;
    begin
      L := Length(A);
      FS.WriteBuffer(L, SizeOf(L));
      if L > 0 then FS.WriteBuffer(A[0], L * SizeOf(Single));
    end;
  begin
    if FCheckpointFile = '' then Exit;
    try
      ForceDirectories(ExtractFileDir(ExpandFileName(FCheckpointFile)));
      FS := TFileStream.Create(FCheckpointFile, fmCreate);
      try
        Magic := MAGIC_CKPT;
        FS.WriteBuffer(Magic[0], 8);
        FS.WriteBuffer(NumFeats, SizeOf(NumFeats));
        FS.WriteBuffer(NumToks, SizeOf(NumToks));
        FS.WriteBuffer(H1, SizeOf(H1));
        FS.WriteBuffer(H2, SizeOf(H2));
        FS.WriteBuffer(NNZ, SizeOf(NNZ));
        FS.WriteBuffer(ACurEpoch, SizeOf(ACurEpoch));
        FS.WriteBuffer(StepNum, SizeOf(StepNum));
        FS.WriteBuffer(BestValLoss, SizeOf(BestValLoss));
        FlagsByte := 0;
        if EffUseGraph then FlagsByte := FlagsByte or 1;
        if EffUseDeep then FlagsByte := FlagsByte or 2;
        if HasBestCheckpoint then FlagsByte := FlagsByte or 4;
        FS.WriteBuffer(FlagsByte, 1);

        WriteArr(W_Sp); WriteArr(M_Sp); WriteArr(V_Sp);
        WriteArr(FBOut); WriteArr(M_BOut); WriteArr(V_BOut);
        if EffUseDeep then
        begin
          WriteArr(FW1); WriteArr(M_W1); WriteArr(V_W1);
          WriteArr(FB1); WriteArr(M_B1); WriteArr(V_B1);
          WriteArr(FW2); WriteArr(M_W2); WriteArr(V_W2);
          WriteArr(FB2); WriteArr(M_B2); WriteArr(V_B2);
          WriteArr(FWOut); WriteArr(M_WOut); WriteArr(V_WOut);
        end;
        if HasBestCheckpoint then
        begin
          WriteArr(BestW_Sp); WriteArr(BestFBOut);
          if EffUseDeep then
          begin
            WriteArr(BestFW1); WriteArr(BestFB1);
            WriteArr(BestFW2); WriteArr(BestFB2);
            WriteArr(BestFWOut);
          end;
        end;
      finally
        FS.Free;
      end;
    except
    end;
  end;

  function TryLoadFitCheckpoint(out ALoadedEpoch: Integer): Boolean;
  var
    FS: TFileStream;
    Magic: array[0..7] of AnsiChar;
    CkFeats, CkToks, CkH1, CkH2, CkNNZ, CkEpoch, CkStep: Integer;
    CkBestVal: Single;
    FlagsByte: Byte;
    function ReadArr(var A: TNGSingleArr; ExpectedLen: Integer): Boolean;
    var
      L: LongInt;
    begin
      Result := False;
      if FS.Position + SizeOf(L) > FS.Size then Exit;
      FS.ReadBuffer(L, SizeOf(L));
      if (ExpectedLen >= 0) and (L <> ExpectedLen) then Exit;
      SetLength(A, L);
      if L > 0 then
      begin
        if FS.Position + Int64(L) * SizeOf(Single) > FS.Size then Exit;
        FS.ReadBuffer(A[0], L * SizeOf(Single));
      end;
      Result := True;
    end;
  begin
    Result := False;
    ALoadedEpoch := 0;
    if (not FResumeFromCheckpoint) or (FCheckpointFile = '') or (not FileExists(FCheckpointFile)) then Exit;
    try
      FS := TFileStream.Create(FCheckpointFile, fmOpenRead or fmShareDenyNone);
      try
        if FS.Size < 41 then Exit;
        FS.ReadBuffer(Magic[0], 8);
        if not CompareMem(@Magic[0], @MAGIC_CKPT[0], 8) then Exit;
        FS.ReadBuffer(CkFeats, SizeOf(CkFeats));
        FS.ReadBuffer(CkToks, SizeOf(CkToks));
        FS.ReadBuffer(CkH1, SizeOf(CkH1));
        FS.ReadBuffer(CkH2, SizeOf(CkH2));
        FS.ReadBuffer(CkNNZ, SizeOf(CkNNZ));
        FS.ReadBuffer(CkEpoch, SizeOf(CkEpoch));
        FS.ReadBuffer(CkStep, SizeOf(CkStep));
        FS.ReadBuffer(CkBestVal, SizeOf(CkBestVal));
        FS.ReadBuffer(FlagsByte, 1);

        if (CkFeats <> NumFeats) or (CkToks <> NumToks) or (CkH1 <> H1) or
           (CkH2 <> H2) or (CkNNZ <> NNZ) then Exit;
        if ((FlagsByte and 1) <> 0) <> EffUseGraph then Exit;
        if ((FlagsByte and 2) <> 0) <> EffUseDeep then Exit;

        if not (ReadArr(W_Sp, NNZ) and ReadArr(M_Sp, NNZ) and ReadArr(V_Sp, NNZ) and
                ReadArr(FBOut, NumToks) and ReadArr(M_BOut, NumToks) and ReadArr(V_BOut, NumToks)) then Exit;
        if EffUseDeep then
          if not (ReadArr(FW1, Length(FW1)) and ReadArr(M_W1, Length(FW1)) and ReadArr(V_W1, Length(FW1)) and
                  ReadArr(FB1, H1) and ReadArr(M_B1, H1) and ReadArr(V_B1, H1) and
                  ReadArr(FW2, Length(FW2)) and ReadArr(M_W2, Length(FW2)) and ReadArr(V_W2, Length(FW2)) and
                  ReadArr(FB2, H2) and ReadArr(M_B2, H2) and ReadArr(V_B2, H2) and
                  ReadArr(FWOut, Length(FWOut)) and ReadArr(M_WOut, Length(FWOut)) and ReadArr(V_WOut, Length(FWOut))) then Exit;

        HasBestCheckpoint := (FlagsByte and 4) <> 0;
        if HasBestCheckpoint then
        begin
          if not (ReadArr(BestW_Sp, NNZ) and ReadArr(BestFBOut, NumToks)) then
            HasBestCheckpoint := False
          else if EffUseDeep then
            if not (ReadArr(BestFW1, Length(FW1)) and ReadArr(BestFB1, H1) and
                    ReadArr(BestFW2, Length(FW2)) and ReadArr(BestFB2, H2) and
                    ReadArr(BestFWOut, Length(FWOut))) then
              HasBestCheckpoint := False;
        end;

        ALoadedEpoch := CkEpoch;
        StepNum := CkStep;
        BestValLoss := CkBestVal;
        Result := True;
      finally
        FS.Free;
      end;
    except
      Result := False;
    end;
  end;

  {$PUSH}{$Q-}{$R-}
  function NextRandFloat: Single;
  begin
    RandState := RandState * 1664525 + 1013904223;
    Result := ((RandState shr 8) / 16777216.0) * 2.0 - 1.0;
  end;

  function NextRandInt(MaxExcl: Integer): Integer;
  begin
    RandState := RandState * 1664525 + 1013904223;
    Result := Integer((RandState shr 8) mod Cardinal(MaxExcl));
  end;
  {$POP}

  procedure AddPair(const AFeat, ATok: Integer);
  var
    AKey: Int64;
  begin
    AKey := (Int64(AFeat) shl 24) or Int64(ATok);
    if PairCount >= Length(PairKeys) then
      SetLength(PairKeys, Max(1024, Length(PairKeys) * 2));
    PairKeys[PairCount] := AKey;
    Inc(PairCount);
  end;

  procedure SortPairs(L, R: Integer);
  var
    A, B: Integer;
    Pivot, Tmp: Int64;
  begin
    while L < R do
    begin
      A := L;
      B := R;
      Pivot := PairKeys[L + (R - L) div 2];
      repeat
        while PairKeys[A] < Pivot do Inc(A);
        while PairKeys[B] > Pivot do Dec(B);
        if A <= B then
        begin
          Tmp := PairKeys[A];
          PairKeys[A] := PairKeys[B];
          PairKeys[B] := Tmp;
          Inc(A);
          Dec(B);
        end;
      until A > B;
      if (B - L) < (R - A) then
      begin
        if L < B then SortPairs(L, B);
        L := A;
      end
      else
      begin
        if A < R then SortPairs(A, R);
        R := B;
      end;
    end;
  end;

  function EvalValLoss(const DScaleVal: Single): Single;
  var
    VLogits, VH1, VH2: TNGSingleArr;
    SI, II, JJ, FF, TT, EE, ROff: Integer;
    VV, MaxL, SExp, LossAcc: Single;
  begin
    if ValSampleCount = 0 then Exit(-1.0);
    SetLength(VLogits, NumToks);
    if FUseHiddenLayers then
    begin
      SetLength(VH1, H1);
      SetLength(VH2, H2);
    end;
    LossAcc := 0.0;
    for SI := 0 to ValSampleCount - 1 do
    begin
      TT := ValSamples[SI].TargetID;
      if Length(FBOut) = NumToks then
        Move(FBOut[0], VLogits[0], NumToks * SizeOf(Single))
      else
        FillChar(VLogits[0], NumToks * SizeOf(Single), 0);

      if FUseGraph then
        for II := 0 to High(ValSamples[SI].Feats) do
        begin
          FF := ValSamples[SI].Feats[II].FeatureID;
          if (FF < 0) or (FF >= NumFeats) then Continue;
          VV := ValSamples[SI].Feats[II].Value;
          for EE := RowStart[FF] to RowStart[FF + 1] - 1 do
            VLogits[EdgeTok[EE]] := VLogits[EdgeTok[EE]] + VV * W_Sp[EE];
        end;

      if FUseHiddenLayers and (DScaleVal > 0.0) then
      begin
        Move(FB1[0], VH1[0], H1 * SizeOf(Single));
        for II := 0 to High(ValSamples[SI].Feats) do
        begin
          FF := ValSamples[SI].Feats[II].FeatureID;
          if (FF < 0) or (FF >= NumFeats) or FeatIsWithPrev[FF] then Continue;
          VV := ValSamples[SI].Feats[II].Value;
          ROff := FF * H1;
          for JJ := 0 to H1 - 1 do
            VH1[JJ] := VH1[JJ] + VV * FW1[ROff + JJ];
        end;
        for JJ := 0 to H1 - 1 do VH1[JJ] := ActFn(VH1[JJ]);

        Move(FB2[0], VH2[0], H2 * SizeOf(Single));
        for II := 0 to H1 - 1 do
        begin
          VV := VH1[II];
          if Abs(VV) > 1e-9 then
          begin
            ROff := II * H2;
            for JJ := 0 to H2 - 1 do
              VH2[JJ] := VH2[JJ] + VV * FW2[ROff + JJ];
          end;
        end;
        for JJ := 0 to H2 - 1 do VH2[JJ] := ActFn(VH2[JJ]);

        for II := 0 to H2 - 1 do
        begin
          VV := VH2[II] * DScaleVal;
          if Abs(VV) > 1e-9 then
          begin
            ROff := II * NumToks;
            for JJ := 0 to NumToks - 1 do
              VLogits[JJ] := VLogits[JJ] + VV * FWOut[ROff + JJ];
          end;
        end;
      end;

      MaxL := VLogits[0];
      for JJ := 1 to NumToks - 1 do
        if VLogits[JJ] > MaxL then MaxL := VLogits[JJ];
      SExp := 0.0;
      for JJ := 0 to NumToks - 1 do
        if VLogits[JJ] - MaxL > -35.0 then
          SExp := SExp + Exp(VLogits[JJ] - MaxL);
      LossAcc := LossAcc + (MaxL + Ln(Max(1e-12, SExp)) - VLogits[TT]);
    end;
    Result := LossAcc / ValSampleCount;
  end;

begin
  Result := nil;
  if Length(Examples) = 0 then Exit;

  EffUseGraph := FUseGraph;
  if not EffUseGraph then
    FUseHiddenLayers := True;
  EffUseDeep := FUseHiddenLayers;

  { 0. Balanceamento automatico de pesos entre exemplos limpos e heuristicos ruidosos }
  CleanMass := 0.0;
  NoisyMass := 0.0;
  for ExIdx := 0 to High(Examples) do
  begin
    ExWeight := ComputeExampleBaseWeight(Examples[ExIdx]);
    if ExWeight >= 0.8 then CleanMass := CleanMass + ExWeight
    else NoisyMass := NoisyMass + 1.0;
  end;
  if FAutoBalanceWeights and (CleanMass > 0.0) and (NoisyMass > CleanMass) then
    { Garante que exemplos heuristicos ruidosos nao esmaguem o benchmark limpo }
    NoisyScale := Min(0.20, (CleanMass * 0.45) / NoisyMass)
  else
    NoisyScale := 1.0;

  SampleCount := 0;
  CapSamples := 256;
  SetLength(Samples, CapSamples);
  PairCount := 0;
  SetLength(PairKeys, 1024);
  SetLength(ExTokIDs, 64);
  FTotalInputTokens := 0;
  FTotalOutputTokens := 0;
  FTotalDocsCount := 0;
  FWasInterrupted := False;
  FLastCompletedEpoch := 0;

  { 1. Constroi amostras de transicao token a token (Teacher Forcing) }
  for ExIdx := 0 to High(Examples) do
  begin
    I := Length(NGTokenize(Examples[ExIdx].Question));
    if I = 0 then Continue;
    Inc(FTotalDocsCount);
    Inc(FTotalInputTokens, I);
    for K := 0 to High(Examples[ExIdx].Context) do
      Inc(FTotalInputTokens, Length(NGTokenize(Examples[ExIdx].Context[K])));
    ExWeight := ComputeExampleBaseWeight(Examples[ExIdx]);
    if (ExWeight < 0.8) and (NoisyScale < 1.0) then
      ExWeight := NoisyScale;

    if Examples[ExIdx].IsRefusal or (Trim(Examples[ExIdx].Answer) = '') then
    begin
      SetLength(AnsTokens, 1);
      AnsTokens[0] := NG_REFUSE;
    end
    else
    begin
      AnsTokens := NGTokenize(Examples[ExIdx].Answer);
      if Length(AnsTokens) = 0 then Continue;
      if Length(AnsTokens) > 62 then SetLength(AnsTokens, 62);
    end;

    Inc(FTotalOutputTokens, Length(AnsTokens));

    SetLength(AnsTokens, Length(AnsTokens) + 1);
    AnsTokens[High(AnsTokens)] := NG_EOS;

    for TokIdx := 0 to High(AnsTokens) do
      EnsureToken(AnsTokens[TokIdx]);

    ExtractInputFeatures(Examples[ExIdx].Question, Examples[ExIdx].Context,
      SourceFeats, Concepts, True);

    Prefix := nil;
    MemKeys := nil;
    MemCount := 0;
    FirstSample := SampleCount;

    for TokIdx := 0 to High(AnsTokens) do
    begin
      BuildStepFeatures(SourceFeats, Concepts, Prefix,
        Copy(MemKeys, 0, MemCount), MemVals, StepFeats, True);

      if SampleCount >= CapSamples then
      begin
        CapSamples := CapSamples * 2;
        SetLength(Samples, CapSamples);
      end;
      Samples[SampleCount].Feats := StepFeats;
      Samples[SampleCount].TargetID := EnsureToken(AnsTokens[TokIdx]);
      Samples[SampleCount].Weight := ExWeight;
      Inc(SampleCount);

      SetLength(Prefix, Length(Prefix) + 1);
      Prefix[High(Prefix)] := AnsTokens[TokIdx];
      AdvanceMemory(MemKeys, MemVals, MemCount, AnsTokens[TokIdx]);
    end;

    if EffUseGraph then
    begin
      ExTokCount := 0;
      for TokIdx := 0 to High(AnsTokens) do
      begin
        TID := EnsureToken(AnsTokens[TokIdx]);
        TokPos := 0;
        while (TokPos < ExTokCount) and (ExTokIDs[TokPos] <> TID) do Inc(TokPos);
        if TokPos = ExTokCount then
        begin
          ExTokIDs[ExTokCount] := TID;
          Inc(ExTokCount);
        end;
      end;
      for SIdx := FirstSample to SampleCount - 1 do
        for I := 0 to High(Samples[SIdx].Feats) do
          for TokPos := 0 to ExTokCount - 1 do
            AddPair(Samples[SIdx].Feats[I].FeatureID, ExTokIDs[TokPos]);
    end;
  end;

  SetLength(Samples, SampleCount);
  if SampleCount = 0 then Exit;

  { 1b. Constroi amostras de validacao (somente features/tokens ja existentes, sem vazamento) }
  ValSampleCount := 0;
  ValCap := 0;
  ValSamples := nil;
  if Length(ValExamples) > 0 then
  begin
    ValCap := 128;
    SetLength(ValSamples, ValCap);
    for ExIdx := 0 to High(ValExamples) do
    begin
      if Length(NGTokenize(ValExamples[ExIdx].Question)) = 0 then Continue;
      if ValExamples[ExIdx].IsRefusal or (Trim(ValExamples[ExIdx].Answer) = '') then
      begin
        SetLength(AnsTokens, 1);
        AnsTokens[0] := NG_REFUSE;
      end
      else
      begin
        AnsTokens := NGTokenize(ValExamples[ExIdx].Answer);
        if Length(AnsTokens) = 0 then Continue;
        if Length(AnsTokens) > 62 then SetLength(AnsTokens, 62);
      end;
      SetLength(AnsTokens, Length(AnsTokens) + 1);
      AnsTokens[High(AnsTokens)] := NG_EOS;

      ExtractInputFeatures(ValExamples[ExIdx].Question, ValExamples[ExIdx].Context,
        SourceFeats, Concepts, False);
      Prefix := nil;
      MemKeys := nil;
      MemCount := 0;
      for TokIdx := 0 to High(AnsTokens) do
      begin
        TID := FindToken(AnsTokens[TokIdx]);
        if TID < 0 then Break;
        BuildStepFeatures(SourceFeats, Concepts, Prefix,
          Copy(MemKeys, 0, MemCount), MemVals, StepFeats, False);
        if ValSampleCount >= ValCap then
        begin
          ValCap := ValCap * 2;
          SetLength(ValSamples, ValCap);
        end;
        ValSamples[ValSampleCount].Feats := StepFeats;
        ValSamples[ValSampleCount].TargetID := TID;
        ValSamples[ValSampleCount].Weight := 1.0;
        Inc(ValSampleCount);

        SetLength(Prefix, Length(Prefix) + 1);
        Prefix[High(Prefix)] := AnsTokens[TokIdx];
        AdvanceMemory(MemKeys, MemVals, MemCount, AnsTokens[TokIdx]);
      end;
    end;
    SetLength(ValSamples, ValSampleCount);
  end;

  NumFeats := FFeatures.Count;
  NumToks := FTokens.Count;
  H1 := FHiddenDim1;
  H2 := FHiddenDim2;

  { Pre-computa mascara with_prev (elimina milhoes de buscas em string no loop interno) }
  SetLength(FeatIsWithPrev, NumFeats);
  for FID := 0 to NumFeats - 1 do
    FeatIsWithPrev[FID] := (Pos('with_prev'#9, FFeatures[FID]) = 1);

  { 2. Monta o Ramo Wide esparso (CSR — apenas quando EffUseGraph = True) }
  if EffUseGraph then
  begin
    for FID := 0 to Min(High(FSparseEdges), NumFeats - 1) do
      for K := 0 to High(FSparseEdges[FID]) do
      begin
        TID := FSparseEdges[FID][K].TargetID;
        if (TID >= 0) and (TID < NumToks) then
          AddPair(FID, TID);
      end;
    if PairCount > 1 then
      SortPairs(0, PairCount - 1);
  end
  else
    PairCount := 0;

  SetLength(RowStart, NumFeats + 1);
  for I := 0 to NumFeats do RowStart[I] := 0;
  SetLength(EdgeTok, PairCount);
  NNZ := 0;
  for I := 0 to PairCount - 1 do
    if (I = 0) or (PairKeys[I] <> PairKeys[I - 1]) then
    begin
      FID := Integer(PairKeys[I] shr 24);
      EdgeTok[NNZ] := Integer(PairKeys[I] and $FFFFFF);
      Inc(RowStart[FID + 1]);
      Inc(NNZ);
    end;
  SetLength(PairKeys, 0);
  SetLength(EdgeTok, NNZ);
  for I := 1 to NumFeats do
    RowStart[I] := RowStart[I] + RowStart[I - 1];

  SetLength(W_Sp, NNZ);
  SetLength(M_Sp, NNZ);
  SetLength(V_Sp, NNZ);
  SetLength(G_Sp, NNZ);
  if NNZ > 0 then
  begin
    FillChar(W_Sp[0], NNZ * SizeOf(Single), 0);
    FillChar(M_Sp[0], NNZ * SizeOf(Single), 0);
    FillChar(V_Sp[0], NNZ * SizeOf(Single), 0);
    FillChar(G_Sp[0], NNZ * SizeOf(Single), 0);
  end;
  for FID := 0 to Min(High(FSparseEdges), NumFeats - 1) do
    for K := 0 to High(FSparseEdges[FID]) do
    begin
      TID := FSparseEdges[FID][K].TargetID;
      ELo := RowStart[FID];
      EHi := RowStart[FID + 1] - 1;
      while ELo <= EHi do
      begin
        EMid := (ELo + EHi) div 2;
        if EdgeTok[EMid] < TID then ELo := EMid + 1
        else if EdgeTok[EMid] > TID then EHi := EMid - 1
        else
        begin
          W_Sp[EMid] := FSparseEdges[FID][K].Weight;
          Break;
        end;
      end;
    end;

  { 3. Inicializa Camadas Ocultas (init residual escalado estilo GPT-2 / Machadinho) e bias global FBOut }
  RandState := 1839;
  SetLength(FBOut, NumToks);
  SetLength(M_BOut, NumToks);
  SetLength(V_BOut, NumToks);
  SetLength(GradBOut, NumToks);
  FillChar(FBOut[0], NumToks * SizeOf(Single), 0);
  FillChar(M_BOut[0], NumToks * SizeOf(Single), 0);
  FillChar(V_BOut[0], NumToks * SizeOf(Single), 0);

  if FUseHiddenLayers then
  begin
    SetLength(FW1, NumFeats * H1);
    SetLength(FB1, H1);
    SetLength(FW2, H1 * H2);
    SetLength(FB2, H2);
    SetLength(FWOut, H2 * NumToks);

    Val := Sqrt(2.0 / Max(1, H1)) * 0.15;
    for I := 0 to High(FW1) do FW1[I] := NextRandFloat * Val;
    FillChar(FB1[0], H1 * SizeOf(Single), 0);

    Val := Sqrt(2.0 / Max(1, H1 + H2));
    for I := 0 to High(FW2) do FW2[I] := NextRandFloat * Val;
    FillChar(FB2[0], H2 * SizeOf(Single), 0);

    { Init residual escalado (0.02 / sqrt(2*camadas)) para fluxo imediato de gradiente }
    Val := 0.02 / Sqrt(4.0);
    for I := 0 to High(FWOut) do FWOut[I] := NextRandFloat * Val;

    SetLength(M_W1, Length(FW1)); FillChar(M_W1[0], Length(M_W1) * SizeOf(Single), 0);
    SetLength(V_W1, Length(FW1)); FillChar(V_W1[0], Length(V_W1) * SizeOf(Single), 0);
    SetLength(M_B1, H1);          FillChar(M_B1[0], H1 * SizeOf(Single), 0);
    SetLength(V_B1, H1);          FillChar(V_B1[0], H1 * SizeOf(Single), 0);
    SetLength(M_W2, Length(FW2)); FillChar(M_W2[0], Length(M_W2) * SizeOf(Single), 0);
    SetLength(V_W2, Length(FW2)); FillChar(V_W2[0], Length(V_W2) * SizeOf(Single), 0);
    SetLength(M_B2, H2);          FillChar(M_B2[0], H2 * SizeOf(Single), 0);
    SetLength(V_B2, H2);          FillChar(V_B2[0], H2 * SizeOf(Single), 0);
    SetLength(M_WOut, Length(FWOut)); FillChar(M_WOut[0], Length(M_WOut) * SizeOf(Single), 0);
    SetLength(V_WOut, Length(FWOut)); FillChar(V_WOut[0], Length(V_WOut) * SizeOf(Single), 0);

    SetLength(GradW1, Length(FW1));
    SetLength(GradB1, H1);
    SetLength(GradW2, Length(FW2));
    SetLength(GradB2, H2);
    SetLength(GradWOut, Length(FWOut));
  end;

  SetLength(FeatToLocal, NumFeats);
  for I := 0 to NumFeats - 1 do FeatToLocal[I] := -1;
  SetLength(ActiveFeatList, NumFeats);
  SetLength(LocalEdgeOff, NumFeats);
  SetLength(Perm, SampleCount);
  for I := 0 to SampleCount - 1 do Perm[I] := I;

  if (FBatchSize <= 0) or (FBatchSize >= SampleCount) then
    EffBatchSize := SampleCount
  else
    EffBatchSize := Max(16, FBatchSize);

  BatchesPerEpoch := (SampleCount + EffBatchSize - 1) div EffBatchSize;
  TotalSteps := Max(1, Epochs * BatchesPerEpoch);
  { Escala suave de LR para mini-batches mantendo compatibilidade com callers antigos }
  EffBaseLR := LearningRate / Sqrt(Max(1.0, BatchesPerEpoch));

  if FNumThreads > 0 then
    NumWorkers := Min(8, FNumThreads)
  else
    NumWorkers := Min(4, Max(1, Integer(TThread.ProcessorCount)));
  if EffBatchSize < 4 then NumWorkers := 1;

  SharedCtx.Samples := @Samples;
  SharedCtx.Perm := @Perm;
  SharedCtx.RowStart := @RowStart;
  SharedCtx.EdgeTok := @EdgeTok;
  SharedCtx.W_Sp := @W_Sp;
  SharedCtx.FW1 := @FW1; SharedCtx.FB1 := @FB1;
  SharedCtx.FW2 := @FW2; SharedCtx.FB2 := @FB2;
  SharedCtx.FWOut := @FWOut; SharedCtx.FBOut := @FBOut;
  SharedCtx.FeatToLocal := @FeatToLocal;
  SharedCtx.LocalEdgeOff := @LocalEdgeOff;
  SharedCtx.FeatIsWithPrev := @FeatIsWithPrev;
  SharedCtx.NumToks := NumToks;
  SharedCtx.H1 := H1;
  SharedCtx.H2 := H2;
  SharedCtx.UseGraph := EffUseGraph;
  SharedCtx.UseDeep := EffUseDeep;
  SharedCtx.UseGELU := FUseGELU;
  SharedCtx.LabelSmooth := EnsureRange(FLabelSmoothing, 0.0, 0.25);
  SharedCtx.DropoutRate := EnsureRange(FDropoutRate, 0.0, 0.5);

  GPUShare := 0.8;
  GPUTime := 0;
  CPUTime := 0;
  TimedBatches := 0;
  GLAcc := nil;
  GLBuffersReady := False;
  CurUseGPU := FUseOpenGL;
  CurUseCPU := FUseCPU;
  if (not CurUseGPU) and (not CurUseCPU) then CurUseCPU := True;
  LastHwCheckTick := GetTickCount64;
  LastCfgAge := FileAge(EnsureSetMain.ConfigFilePath);

  if CurUseGPU and EffUseDeep then
  begin
    GLAcc := TTrainingGPU.Create;
    GLAcc.Initialize;
    if GLAcc.Available then
    begin
      SetLength(BH1Pre, EffBatchSize * H1);
      SetLength(BH1Act, EffBatchSize * H1);
      SetLength(BH1Mask, EffBatchSize * H1);
      SetLength(BH2Pre, EffBatchSize * H2);
      SetLength(BH2Act, EffBatchSize * H2);
      SetLength(BH2Mask, EffBatchSize * H2);
      SetLength(BLogits, EffBatchSize * NumToks);
      SetLength(BProbs, EffBatchSize * NumToks);
      SetLength(BGradH2, EffBatchSize * H2);
      SetLength(BGradH2Pre, EffBatchSize * H2);
      SetLength(BGradH1, EffBatchSize * H1);
      SetLength(BGradH1Pre, EffBatchSize * H1);
      GLBuffersReady := True;
    end;
  end;

  if CurUseGPU and CurUseCPU and Assigned(GLAcc) and GLAcc.Available then
    FLastOpenGLStatus := 'Híbrido GPU+CPU (' + GLAcc.SummaryText + ')'
  else if CurUseGPU and Assigned(GLAcc) and GLAcc.Available then
    FLastOpenGLStatus := GLAcc.SummaryText
  else
    FLastOpenGLStatus := 'CPU Multi-Thread';

  SetLength(Workers, NumWorkers);
  for WIdx := 0 to NumWorkers - 1 do
    Workers[WIdx] := TNGMiniBatchWorker.Create(@SharedCtx, Cardinal(1908 + WIdx * 7919));

  BestValLoss := 1e30;
  HasBestCheckpoint := False;
  NoImproveCount := 0;
  EvalEvery := Max(1, Min(10, Epochs div 6));
  StepNum := 0;
  StartEpoch := 1;
  AbortFlag := False;
  FitStartTime := GetTickCount64;
  LastTelemetryTick := 0;
  FLastTotalSteps := TotalSteps;
  FLastProcessedSteps := 0;

  if TryLoadFitCheckpoint(I) and (I >= 1) and (I < Epochs) then
  begin
    StartEpoch := I + 1;
    FLastCompletedEpoch := I;
    FLastProcessedSteps := StepNum;
  end;

  try
    { 4. Loop Principal de Epocas com Mini-Batch Shuffled AdamW Multi-Thread }
    for Epoch := StartEpoch to Epochs do
    begin
      EpochStartTime := GetTickCount64;

      { Fisher-Yates shuffle a cada epoca }
      if BatchesPerEpoch > 1 then
        for I := SampleCount - 1 downto 1 do
        begin
          J := NextRandInt(I + 1);
          SwapTmp := Perm[I];
          Perm[I] := Perm[J];
          Perm[J] := SwapTmp;
        end;

      { Warmup suave do Ramo Deep (ativo desde a época 1 em 100% quando Sem Grafo) }
      if EffUseDeep then
      begin
        if (not EffUseGraph) or (FDeepWarmupEpochs <= 1) then
          DeepScale := 1.0
        else
          DeepScale := Min(1.0, Epoch / FDeepWarmupEpochs);
      end
      else
        DeepScale := 0.0;
      SharedCtx.DeepScale := DeepScale;

      EpochLossSum := 0.0;
      EpochAccSum := 0.0;
      EpochWeightSum := 0.0;
      AbortedMidEpoch := False;

      BatchStart := 0;
      while BatchStart < SampleCount do
      begin
        { Sincronização ao vivo de GPU/CPU (permite ligar/desligar GPU ou CPU em tempo real) }
        CurUseGPU := FUseOpenGL;
        CurUseCPU := FUseCPU;
        if FLiveHardwareSync and ((GetTickCount64 - LastHwCheckTick) >= 250) then
        begin
          LastHwCheckTick := GetTickCount64;
          if EnsureSetMain.ReloadLiveHardware(LastCfgAge, NewG, NewC) then
          begin
            CurUseGPU := NewG;
            CurUseCPU := NewC;
            FUseOpenGL := CurUseGPU;
            FUseCPU := CurUseCPU;
          end;
        end;
        if (not CurUseGPU) and (not CurUseCPU) then
        begin
          AbortFlag := True;
          AbortedMidEpoch := True;
          Break;
        end;
        if CurUseGPU and EffUseDeep and (not GLBuffersReady) then
        begin
          if GLAcc = nil then
          begin
            GLAcc := TTrainingGPU.Create;
            GLAcc.Initialize;
          end;
          if Assigned(GLAcc) and GLAcc.Available then
          begin
            SetLength(BH1Pre, EffBatchSize * H1);
            SetLength(BH1Act, EffBatchSize * H1);
            SetLength(BH1Mask, EffBatchSize * H1);
            SetLength(BH2Pre, EffBatchSize * H2);
            SetLength(BH2Act, EffBatchSize * H2);
            SetLength(BH2Mask, EffBatchSize * H2);
            SetLength(BLogits, EffBatchSize * NumToks);
            SetLength(BProbs, EffBatchSize * NumToks);
            SetLength(BGradH2, EffBatchSize * H2);
            SetLength(BGradH2Pre, EffBatchSize * H2);
            SetLength(BGradH1, EffBatchSize * H1);
            SetLength(BGradH1Pre, EffBatchSize * H1);
            GLBuffersReady := True;
          end;
        end;
        if CurUseGPU and CurUseCPU and Assigned(GLAcc) and GLAcc.Available then
          FLastOpenGLStatus := 'Híbrido GPU+CPU (' + GLAcc.SummaryText + ')'
        else if CurUseGPU and Assigned(GLAcc) and GLAcc.Available then
          FLastOpenGLStatus := GLAcc.SummaryText
        else
          FLastOpenGLStatus := 'CPU Multi-Thread';

        BatchEnd := Min(SampleCount - 1, BatchStart + EffBatchSize - 1);
        BatchLen := BatchEnd - BatchStart + 1;
        Inc(StepNum);

        { Coleta features unicas deste mini-batch para alocacao compacta dos workers }
        BatchFeatCount := 0;
        BatchEdgeCount := 0;
        for I := BatchStart to BatchEnd do
        begin
          SIdx := Perm[I];
          for J := 0 to High(Samples[SIdx].Feats) do
          begin
            FID := Samples[SIdx].Feats[J].FeatureID;
            if FeatToLocal[FID] < 0 then
            begin
              FeatToLocal[FID] := BatchFeatCount;
              ActiveFeatList[BatchFeatCount] := FID;
              LocalEdgeOff[BatchFeatCount] := BatchEdgeCount;
              Inc(BatchEdgeCount, RowStart[FID + 1] - RowStart[FID]);
              Inc(BatchFeatCount);
            end;
          end;
        end;
        SharedCtx.BatchFeatCount := BatchFeatCount;
        SharedCtx.BatchEdgeCount := BatchEdgeCount;

        { Zera acumuladores de gradiente deste mini-batch }
        for K := 0 to BatchFeatCount - 1 do
        begin
          FID := ActiveFeatList[K];
          if EffUseGraph then
            for EIdx := RowStart[FID] to RowStart[FID + 1] - 1 do G_Sp[EIdx] := 0.0;
          if EffUseDeep then
            FillChar(GradW1[FID * H1], H1 * SizeOf(Single), 0);
        end;
        FillChar(GradBOut[0], NumToks * SizeOf(Single), 0);
        if EffUseDeep then
        begin
          FillChar(GradB1[0], H1 * SizeOf(Single), 0);
          FillChar(GradW2[0], Length(GradW2) * SizeOf(Single), 0);
          FillChar(GradB2[0], H2 * SizeOf(Single), 0);
          FillChar(GradWOut[0], Length(GradWOut) * SizeOf(Single), 0);
        end;

        UseGLNow := CurUseGPU and Assigned(GLAcc) and GLAcc.Available and GLBuffersReady and
                    EffUseDeep and (DeepScale > 0.0) and (BatchLen >= 1) and (NumToks >= 2);
        UseHybridNow := UseGLNow and CurUseCPU and (NumWorkers >= 1) and (BatchLen >= 4);

        if UseGLNow then
        begin
          if UseHybridNow then
          begin
            { A CPU e as filas da GPU leem a mesma versão dos pesos. }
            StartedAt := GetTickCount64;
            GLBatchLen := EnsureRange(Round(BatchLen * GPUShare), 2, BatchLen-1);
            CPUStart := BatchStart + GLBatchLen;
            CPULen := BatchEnd - CPUStart + 1;
            SliceSize := (CPULen + NumWorkers - 1) div NumWorkers;
            for WIdx := 0 to NumWorkers - 1 do
            begin
              SliceStart := CPUStart + WIdx * SliceSize;
              SliceEnd := Min(BatchEnd, SliceStart + SliceSize - 1);
              if SliceStart <= SliceEnd then
                Workers[WIdx].RunSlice(SliceStart, SliceEnd);
            end;
          end
          else
          begin
            GLBatchLen := BatchLen;
            CPUStart := BatchEnd + 1;
            CPULen := 0;
            SliceSize := 1;
          end;

          { Caminho acelerado por GPU CUDA ou OpenGL }
          DropGL := SharedCtx.DropoutRate > 0.001;
          KeepGL := 1.0 - SharedCtx.DropoutRate;
          InvKeepGL := 1.0 / KeepGL;
          SmoothGL := SharedCtx.LabelSmooth;
          if NumToks > 0 then SmoothUniGL := SmoothGL / NumToks else SmoothUniGL := 0.0;
          BatchWeightSum := 0.0;

          { 1. Gather esparso: FBOut + Ramo Wide (se EffUseGraph) e Feats -> H1 }
          for BI := 0 to GLBatchLen - 1 do
          begin
            SIdx := Perm[BatchStart + BI];
            OffTok := BI * NumToks;
            OffH1 := BI * H1;
            Move(FBOut[0], BLogits[OffTok], NumToks * SizeOf(Single));
            Move(FB1[0], BH1Pre[OffH1], H1 * SizeOf(Single));

            for I := 0 to High(Samples[SIdx].Feats) do
            begin
              FID := Samples[SIdx].Feats[I].FeatureID;
              Val := Samples[SIdx].Feats[I].Value;
              if EffUseGraph then
                for EIdx := RowStart[FID] to RowStart[FID + 1] - 1 do
                  BLogits[OffTok + EdgeTok[EIdx]] := BLogits[OffTok + EdgeTok[EIdx]] + Val * W_Sp[EIdx];
              if not FeatIsWithPrev[FID] then
              begin
                RowOff := FID * H1;
                for J := 0 to H1 - 1 do
                  BH1Pre[OffH1 + J] := BH1Pre[OffH1 + J] + Val * FW1[RowOff + J];
              end;
            end;
            for J := 0 to H1 - 1 do
            begin
              BH1Mask[OffH1 + J] := 1.0;
              if DropGL then
                if (NextRandFloat + 1.0) * 0.5 < KeepGL then BH1Mask[OffH1 + J] := InvKeepGL
                else BH1Mask[OffH1 + J] := 0.0;
              BH1Act[OffH1 + J] := ActFn(BH1Pre[OffH1 + J]) * BH1Mask[OffH1 + J];
            end;
          end;

          { 2. Forward H1 -> H2 na GPU }
          GLAcc.Forward(0, BH1Act, FW2, BH2Pre, GLBatchLen, H1, H2, False, 1.0);
          for BI := 0 to GLBatchLen - 1 do
          begin
            OffH2 := BI * H2;
            for J := 0 to H2 - 1 do
            begin
              BH2Pre[OffH2 + J] := BH2Pre[OffH2 + J] + FB2[J];
              BH2Mask[OffH2 + J] := 1.0;
              if DropGL then
                if (NextRandFloat + 1.0) * 0.5 < KeepGL then BH2Mask[OffH2 + J] := InvKeepGL
                else BH2Mask[OffH2 + J] := 0.0;
              BH2Act[OffH2 + J] := ActFn(BH2Pre[OffH2 + J]) * BH2Mask[OffH2 + J];
            end;
          end;

          { 3. Forward H2 -> Logits (acumulando sobre BLogits) na GPU }
          GLAcc.Forward(1, BH2Act, FWOut, BLogits, GLBatchLen, H2, NumToks, True, DeepScale);

          { 4. Softmax, Loss, Label Smoothing, GradBOut e Grad Wide (se EffUseGraph) }
          for BI := 0 to GLBatchLen - 1 do
          begin
            SIdx := Perm[BatchStart + BI];
            TID := Samples[SIdx].TargetID;
            SWGL := Samples[SIdx].Weight;
            BatchWeightSum := BatchWeightSum + SWGL;
            EpochWeightSum := EpochWeightSum + SWGL;
            OffTok := BI * NumToks;

            MaxLGL := BLogits[OffTok];
            BestTokGL := 0;
            for J := 1 to NumToks - 1 do
              if BLogits[OffTok + J] > MaxLGL then
              begin
                MaxLGL := BLogits[OffTok + J];
                BestTokGL := J;
              end;
            if BestTokGL = TID then
              EpochAccSum := EpochAccSum + SWGL;

            SumExpGL := 0.0;
            for J := 0 to NumToks - 1 do
            begin
              if BLogits[OffTok + J] - MaxLGL > -35.0 then
                BProbs[OffTok + J] := Exp(BLogits[OffTok + J] - MaxLGL)
              else
                BProbs[OffTok + J] := 0.0;
              SumExpGL := SumExpGL + BProbs[OffTok + J];
            end;
            for J := 0 to NumToks - 1 do
              BProbs[OffTok + J] := BProbs[OffTok + J] / SumExpGL;

            EpochLossSum := EpochLossSum - SWGL * Ln(Max(1e-12, BProbs[OffTok + TID]));

            if SmoothGL > 0.0 then
            begin
              for J := 0 to NumToks - 1 do
                BProbs[OffTok + J] := (BProbs[OffTok + J] - SmoothUniGL) * SWGL;
              BProbs[OffTok + TID] := BProbs[OffTok + TID] - (1.0 - SmoothGL) * SWGL;
            end
            else
            begin
              for J := 0 to NumToks - 1 do
                BProbs[OffTok + J] := BProbs[OffTok + J] * SWGL;
              BProbs[OffTok + TID] := BProbs[OffTok + TID] - SWGL;
            end;

            for J := 0 to NumToks - 1 do
              GradBOut[J] := GradBOut[J] + BProbs[OffTok + J];

            if EffUseGraph then
              for I := 0 to High(Samples[SIdx].Feats) do
              begin
                FID := Samples[SIdx].Feats[I].FeatureID;
                Val := Samples[SIdx].Feats[I].Value;
                for EIdx := RowStart[FID] to RowStart[FID + 1] - 1 do
                  G_Sp[EIdx] := G_Sp[EIdx] + Val * BProbs[OffTok + EdgeTok[EIdx]];
              end;
          end;

          { 5. Backward WOut e dH2 na GPU }
          GLAcc.Backward(1, BH2Act, FWOut, BProbs, GradWOut, BGradH2, GLBatchLen, H2, NumToks, DeepScale);

          for BI := 0 to GLBatchLen - 1 do
          begin
            OffH2 := BI * H2;
            for J := 0 to H2 - 1 do
            begin
              BGradH2Pre[OffH2 + J] := BGradH2[OffH2 + J] * BH2Mask[OffH2 + J] * ActDerivFn(BH2Pre[OffH2 + J]);
              GradB2[J] := GradB2[J] + BGradH2Pre[OffH2 + J];
            end;
          end;

          { 6. Backward W2 e dH1 na GPU }
          GLAcc.Backward(0, BH1Act, FW2, BGradH2Pre, GradW2, BGradH1, GLBatchLen, H1, H2, 1.0);

          { 7. Derivada H1 e scatter esparso em GradW1 }
          for BI := 0 to GLBatchLen - 1 do
          begin
            SIdx := Perm[BatchStart + BI];
            OffH1 := BI * H1;
            for J := 0 to H1 - 1 do
            begin
              BGradH1Pre[OffH1 + J] := BGradH1[OffH1 + J] * BH1Mask[OffH1 + J] * ActDerivFn(BH1Pre[OffH1 + J]);
              GradB1[J] := GradB1[J] + BGradH1Pre[OffH1 + J];
            end;
            for I := 0 to High(Samples[SIdx].Feats) do
            begin
              FID := Samples[SIdx].Feats[I].FeatureID;
              if FeatIsWithPrev[FID] then Continue;
              Val := Samples[SIdx].Feats[I].Value;
              RowOff := FID * H1;
              for J := 0 to H1 - 1 do
                GradW1[RowOff + J] := GradW1[RowOff + J] + Val * BGradH1Pre[OffH1 + J];
            end;
          end;

          { 8. Se Híbrido (GPU+CPU), reduz gradientes das threads da CPU que rodaram em paralelo }
          if UseHybridNow then
          begin
            Inc(GPUTime, GetTickCount64 - StartedAt);
            CPUFinish := StartedAt;
            for WIdx := 0 to NumWorkers - 1 do
            begin
              SliceStart := CPUStart + WIdx * SliceSize;
              SliceEnd := Min(BatchEnd, SliceStart + SliceSize - 1);
              if SliceStart > SliceEnd then Continue;
              Workers[WIdx].WaitDone;
              if Workers[WIdx].FinishedAt > CPUFinish then
                CPUFinish := Workers[WIdx].FinishedAt;

              EpochLossSum := EpochLossSum + Workers[WIdx].LossSum;
              EpochAccSum := EpochAccSum + Workers[WIdx].AccCount;
              EpochWeightSum := EpochWeightSum + Workers[WIdx].WeightSum;
              BatchWeightSum := BatchWeightSum + Workers[WIdx].WeightSum;

              for J := 0 to NumToks - 1 do
                GradBOut[J] := GradBOut[J] + Workers[WIdx].LocalGradBOut[J];

              for K := 0 to BatchFeatCount - 1 do
              begin
                FID := ActiveFeatList[K];
                if EffUseGraph then
                begin
                  EOff := LocalEdgeOff[K] - RowStart[FID];
                  for EIdx := RowStart[FID] to RowStart[FID + 1] - 1 do
                    G_Sp[EIdx] := G_Sp[EIdx] + Workers[WIdx].LocalG_Sp[EOff + EIdx];
                end;
                if EffUseDeep and (not FeatIsWithPrev[FID]) then
                begin
                  RowOff := FID * H1;
                  LFID := K * H1;
                  for J := 0 to H1 - 1 do
                    GradW1[RowOff + J] := GradW1[RowOff + J] + Workers[WIdx].LocalGradW1[LFID + J];
                end;
              end;

              if EffUseDeep then
              begin
                for I := 0 to H1 - 1 do GradB1[I] := GradB1[I] + Workers[WIdx].LocalGradB1[I];
                for I := 0 to High(FW2) do GradW2[I] := GradW2[I] + Workers[WIdx].LocalGradW2[I];
                for I := 0 to H2 - 1 do GradB2[I] := GradB2[I] + Workers[WIdx].LocalGradB2[I];
                for I := 0 to High(FWOut) do GradWOut[I] := GradWOut[I] + Workers[WIdx].LocalGradWOut[I];
              end;
            end;
            { Ajusta a próxima janela conforme o tempo do ramo mais lento.
              Nunca atualiza pesos antes de reduzir os dois gradientes. }
            Inc(CPUTime, CPUFinish - StartedAt);
            Inc(TimedBatches);
            if (TimedBatches >= 8) and (GPUTime + CPUTime >= 8) then
            begin
              GPUShare := EnsureRange(GPUShare + 0.12 *
                (Double(CPUTime) - Double(GPUTime)) / (CPUTime + GPUTime), 0.5, 0.99);
              TimedBatches := 0;
              CPUTime := 0;
              GPUTime := 0;
            end;
          end;
        end
        else
        begin
          { Caminho CPU Multi-Thread paralelo }
          SliceSize := (BatchLen + NumWorkers - 1) div NumWorkers;
          for WIdx := 0 to NumWorkers - 1 do
          begin
            SliceStart := BatchStart + WIdx * SliceSize;
            SliceEnd := Min(BatchEnd, SliceStart + SliceSize - 1);
            if SliceStart <= SliceEnd then
              Workers[WIdx].RunSlice(SliceStart, SliceEnd);
          end;

          BatchWeightSum := 0.0;
          for WIdx := 0 to NumWorkers - 1 do
          begin
            SliceStart := BatchStart + WIdx * SliceSize;
            SliceEnd := Min(BatchEnd, SliceStart + SliceSize - 1);
            if SliceStart > SliceEnd then Continue;
            Workers[WIdx].WaitDone;

            EpochLossSum := EpochLossSum + Workers[WIdx].LossSum;
            EpochAccSum := EpochAccSum + Workers[WIdx].AccCount;
            EpochWeightSum := EpochWeightSum + Workers[WIdx].WeightSum;
            BatchWeightSum := BatchWeightSum + Workers[WIdx].WeightSum;

            for J := 0 to NumToks - 1 do
              GradBOut[J] := GradBOut[J] + Workers[WIdx].LocalGradBOut[J];

            for K := 0 to BatchFeatCount - 1 do
            begin
              FID := ActiveFeatList[K];
              if EffUseGraph then
              begin
                EOff := LocalEdgeOff[K] - RowStart[FID];
                for EIdx := RowStart[FID] to RowStart[FID + 1] - 1 do
                  G_Sp[EIdx] := G_Sp[EIdx] + Workers[WIdx].LocalG_Sp[EOff + EIdx];
              end;
              if EffUseDeep and (not FeatIsWithPrev[FID]) then
              begin
                RowOff := FID * H1;
                LFID := K * H1;
                for J := 0 to H1 - 1 do
                  GradW1[RowOff + J] := GradW1[RowOff + J] + Workers[WIdx].LocalGradW1[LFID + J];
              end;
            end;

            if EffUseDeep then
            begin
              for I := 0 to H1 - 1 do GradB1[I] := GradB1[I] + Workers[WIdx].LocalGradB1[I];
              for I := 0 to High(FW2) do GradW2[I] := GradW2[I] + Workers[WIdx].LocalGradW2[I];
              for I := 0 to H2 - 1 do GradB2[I] := GradB2[I] + Workers[WIdx].LocalGradB2[I];
              for I := 0 to High(FWOut) do GradWOut[I] := GradWOut[I] + Workers[WIdx].LocalGradWOut[I];
            end;
          end;
        end;

        { 5. Atualizacao AdamW (Warmup + Cosine Decay por passo + Global Grad Clip + Decoupled Decay) }
        Beta2 := EnsureRange(FAdamBeta2, 0.9, 0.9999);
        OneMinusBeta2 := 1.0 - Beta2;
        CurLR := ScheduledLR(EffBaseLR, StepNum, TotalSteps);
        BiasCorr1 := 1.0 - Power(0.9, StepNum);
        BiasCorr2 := Sqrt(1.0 - Power(Beta2, StepNum));
        StepScale := CurLR * (BiasCorr2 / BiasCorr1);
        Val := 1.0 / Max(1e-6, BatchWeightSum);

        { Global L2 Gradient Clipping }
        GradClipScale := 1.0;
        if FMaxGradNorm > 0.0 then
        begin
          GradNormSq := 0.0;
          for K := 0 to BatchFeatCount - 1 do
          begin
            FID := ActiveFeatList[K];
            for EIdx := RowStart[FID] to RowStart[FID + 1] - 1 do
            begin
              RawG := G_Sp[EIdx] * Val;
              GradNormSq := GradNormSq + RawG * RawG;
            end;
            if FUseHiddenLayers and (not FeatIsWithPrev[FID]) then
            begin
              RowOff := FID * H1;
              for J := 0 to H1 - 1 do
              begin
                RawG := GradW1[RowOff + J] * Val;
                GradNormSq := GradNormSq + RawG * RawG;
              end;
            end;
          end;
          for J := 0 to NumToks - 1 do begin RawG := GradBOut[J] * Val; GradNormSq := GradNormSq + RawG * RawG; end;
          if FUseHiddenLayers then
          begin
            for I := 0 to H1 - 1 do begin RawG := GradB1[I] * Val; GradNormSq := GradNormSq + RawG * RawG; end;
            for I := 0 to High(FW2) do begin RawG := GradW2[I] * Val; GradNormSq := GradNormSq + RawG * RawG; end;
            for I := 0 to H2 - 1 do begin RawG := GradB2[I] * Val; GradNormSq := GradNormSq + RawG * RawG; end;
            for I := 0 to High(FWOut) do begin RawG := GradWOut[I] * Val; GradNormSq := GradNormSq + RawG * RawG; end;
          end;
          GradNormSq := Sqrt(GradNormSq);
          if GradNormSq > FMaxGradNorm then
            GradClipScale := FMaxGradNorm / (GradNormSq + 1e-6);
        end;

        WDecay := Regularization;
        for K := 0 to BatchFeatCount - 1 do
        begin
          FID := ActiveFeatList[K];
          FeatToLocal[FID] := -1; { Reseta mapa para o proximo mini-batch }

          for EIdx := RowStart[FID] to RowStart[FID + 1] - 1 do
          begin
            RawG := G_Sp[EIdx] * Val * GradClipScale;
            if FUseDecoupledWeightDecay then
            begin
              M_Sp[EIdx] := 0.9 * M_Sp[EIdx] + 0.1 * RawG;
              V_Sp[EIdx] := Beta2 * V_Sp[EIdx] + OneMinusBeta2 * (RawG * RawG);
              W_Sp[EIdx] := W_Sp[EIdx] - StepScale * M_Sp[EIdx] / (Sqrt(V_Sp[EIdx]) + 1e-8) - CurLR * WDecay * W_Sp[EIdx];
            end
            else
            begin
              GVal := RawG + WDecay * W_Sp[EIdx];
              M_Sp[EIdx] := 0.9 * M_Sp[EIdx] + 0.1 * GVal;
              V_Sp[EIdx] := Beta2 * V_Sp[EIdx] + OneMinusBeta2 * (GVal * GVal);
              W_Sp[EIdx] := W_Sp[EIdx] - StepScale * M_Sp[EIdx] / (Sqrt(V_Sp[EIdx]) + 1e-8);
            end;
          end;

          if FUseHiddenLayers and (not FeatIsWithPrev[FID]) then
          begin
            RowOff := FID * H1;
            for J := 0 to H1 - 1 do
            begin
              RawG := GradW1[RowOff + J] * Val * GradClipScale;
              if FUseDecoupledWeightDecay then
              begin
                M_W1[RowOff + J] := 0.9 * M_W1[RowOff + J] + 0.1 * RawG;
                V_W1[RowOff + J] := Beta2 * V_W1[RowOff + J] + OneMinusBeta2 * (RawG * RawG);
                FW1[RowOff + J] := FW1[RowOff + J] -
                  StepScale * M_W1[RowOff + J] / (Sqrt(V_W1[RowOff + J]) + 1e-8) -
                  CurLR * (WDecay * 0.1) * FW1[RowOff + J];
              end
              else
              begin
                GVal := RawG + (WDecay * 0.1) * FW1[RowOff + J];
                M_W1[RowOff + J] := 0.9 * M_W1[RowOff + J] + 0.1 * GVal;
                V_W1[RowOff + J] := Beta2 * V_W1[RowOff + J] + OneMinusBeta2 * (GVal * GVal);
                FW1[RowOff + J] := FW1[RowOff + J] -
                  StepScale * M_W1[RowOff + J] / (Sqrt(V_W1[RowOff + J]) + 1e-8);
              end;
            end;
          end;
        end;

        { Bias global de saida FBOut (1D: sem weight decay) }
        for J := 0 to NumToks - 1 do
        begin
          GVal := GradBOut[J] * Val * GradClipScale;
          M_BOut[J] := 0.9 * M_BOut[J] + 0.1 * GVal;
          V_BOut[J] := Beta2 * V_BOut[J] + OneMinusBeta2 * (GVal * GVal);
          FBOut[J] := FBOut[J] - StepScale * M_BOut[J] / (Sqrt(V_BOut[J]) + 1e-8);
        end;

        if FUseHiddenLayers then
        begin
          for I := 0 to H1 - 1 do
          begin
            GVal := GradB1[I] * Val * GradClipScale;
            M_B1[I] := 0.9 * M_B1[I] + 0.1 * GVal;
            V_B1[I] := Beta2 * V_B1[I] + OneMinusBeta2 * (GVal * GVal);
            FB1[I] := FB1[I] - StepScale * M_B1[I] / (Sqrt(V_B1[I]) + 1e-8);
          end;
          for I := 0 to High(FW2) do
          begin
            RawG := GradW2[I] * Val * GradClipScale;
            if FUseDecoupledWeightDecay then
            begin
              M_W2[I] := 0.9 * M_W2[I] + 0.1 * RawG;
              V_W2[I] := Beta2 * V_W2[I] + OneMinusBeta2 * (RawG * RawG);
              FW2[I] := FW2[I] - StepScale * M_W2[I] / (Sqrt(V_W2[I]) + 1e-8) - CurLR * (WDecay * 0.1) * FW2[I];
            end
            else
            begin
              GVal := RawG + (WDecay * 0.1) * FW2[I];
              M_W2[I] := 0.9 * M_W2[I] + 0.1 * GVal;
              V_W2[I] := Beta2 * V_W2[I] + OneMinusBeta2 * (GVal * GVal);
              FW2[I] := FW2[I] - StepScale * M_W2[I] / (Sqrt(V_W2[I]) + 1e-8);
            end;
          end;
          for I := 0 to H2 - 1 do
          begin
            GVal := GradB2[I] * Val * GradClipScale;
            M_B2[I] := 0.9 * M_B2[I] + 0.1 * GVal;
            V_B2[I] := Beta2 * V_B2[I] + OneMinusBeta2 * (GVal * GVal);
            FB2[I] := FB2[I] - StepScale * M_B2[I] / (Sqrt(V_B2[I]) + 1e-8);
          end;
          for I := 0 to High(FWOut) do
          begin
            RawG := GradWOut[I] * Val * GradClipScale;
            if FUseDecoupledWeightDecay then
            begin
              M_WOut[I] := 0.9 * M_WOut[I] + 0.1 * RawG;
              V_WOut[I] := Beta2 * V_WOut[I] + OneMinusBeta2 * (RawG * RawG);
              FWOut[I] := FWOut[I] - StepScale * M_WOut[I] / (Sqrt(V_WOut[I]) + 1e-8) - CurLR * (WDecay * 0.1) * FWOut[I];
            end
            else
            begin
              GVal := RawG + (WDecay * 0.1) * FWOut[I];
              M_WOut[I] := 0.9 * M_WOut[I] + 0.1 * GVal;
              V_WOut[I] := Beta2 * V_WOut[I] + OneMinusBeta2 * (GVal * GVal);
              FWOut[I] := FWOut[I] - StepScale * M_WOut[I] / (Sqrt(V_WOut[I]) + 1e-8);
            end;
          end;
        end;

        Inc(BatchStart, EffBatchSize);
        FLastProcessedSteps := StepNum;

        if Assigned(FOnTelemetry) and ((GetTickCount64 - LastTelemetryTick) >= 180) then
        begin
          LastTelemetryTick := GetTickCount64;
          Telem.DeviceName := FLastOpenGLStatus;
          Telem.UsingGPU := CurUseGPU and Assigned(GLAcc) and GLAcc.Available;
          Telem.UsingCPU := CurUseCPU or not Telem.UsingGPU;
          if Assigned(GLAcc) then Telem.GPUDispatches := GLAcc.Dispatches else Telem.GPUDispatches := 0;
          Telem.InputTokens := FTotalInputTokens;
          Telem.OutputTokens := FTotalOutputTokens;
          Telem.InputFeatures := NumFeats;
          Telem.OutputVocab := NumToks;
          Telem.TotalDocs := FTotalDocsCount;
          Telem.ProcessedDocs := Min(FTotalDocsCount, Round((BatchEnd + 1) * FTotalDocsCount / Max(1, SampleCount)));
          Telem.TotalSteps := TotalSteps;
          Telem.ProcessedSteps := StepNum;
          Telem.Epoch := Epoch;
          Telem.TotalEpochs := Epochs;
          Telem.Loss := EpochLossSum / Max(1e-6, EpochWeightSum);
          Telem.ValLoss := -1.0;
          Telem.Accuracy := EpochAccSum / Max(1e-6, EpochWeightSum);
          Telem.ElapsedMs := GetTickCount64 - FitStartTime;
          FOnTelemetry(Telem, AbortFlag);
        end;

        if AbortFlag then
        begin
          AbortedMidEpoch := True;
          Break;
        end;
      end;

      if AbortedMidEpoch or AbortFlag then
      begin
        FWasInterrupted := True;
        FLastCompletedEpoch := Max(0, Epoch - 1);
        SaveFitCheckpoint(FLastCompletedEpoch);
        Break;
      end;

      FLastCompletedEpoch := Epoch;

      { Avaliacao de validacao + Best-Checkpoint + Early Stopping }
      CurValLoss := -1.0;
      if (ValSampleCount > 0) and ((Epoch = 1) or (Epoch = Epochs) or (Epoch mod EvalEvery = 0)) then
      begin
        CurValLoss := EvalValLoss(DeepScale);
        if CurValLoss < BestValLoss - 1e-4 then
        begin
          BestValLoss := CurValLoss;
          BestW_Sp := Copy(W_Sp);
          BestFBOut := Copy(FBOut);
          if FUseHiddenLayers then
          begin
            BestFW1 := Copy(FW1); BestFB1 := Copy(FB1);
            BestFW2 := Copy(FW2); BestFB2 := Copy(FB2);
            BestFWOut := Copy(FWOut);
          end;
          HasBestCheckpoint := True;
          NoImproveCount := 0;
        end
        else
          Inc(NoImproveCount);
      end;

      if (Epoch = 1) or (Epoch = Epochs) or (Epoch mod 15 = 0) or (CurValLoss >= 0.0) then
      begin
        K := Length(Result);
        SetLength(Result, K + 1);
        Result[K].Epoch := Epoch;
        Result[K].CrossEntropyLoss := EpochLossSum / Max(1e-6, EpochWeightSum);
        Result[K].TokenAccuracy := EpochAccSum / Max(1e-6, EpochWeightSum);
        Result[K].ElapsedMs := GetTickCount64 - EpochStartTime;
        Result[K].ValCrossEntropyLoss := CurValLoss;
      end;

      if Assigned(FOnTelemetry) then
      begin
        LastTelemetryTick := GetTickCount64;
        Telem.DeviceName := FLastOpenGLStatus;
        Telem.UsingGPU := CurUseGPU and Assigned(GLAcc) and GLAcc.Available;
        Telem.UsingCPU := CurUseCPU or not Telem.UsingGPU;
        if Assigned(GLAcc) then Telem.GPUDispatches := GLAcc.Dispatches else Telem.GPUDispatches := 0;
        Telem.InputTokens := FTotalInputTokens;
        Telem.OutputTokens := FTotalOutputTokens;
        Telem.InputFeatures := NumFeats;
        Telem.OutputVocab := NumToks;
        Telem.TotalDocs := FTotalDocsCount;
        Telem.ProcessedDocs := FTotalDocsCount;
        Telem.TotalSteps := TotalSteps;
        Telem.ProcessedSteps := StepNum;
        Telem.Epoch := Epoch;
        Telem.TotalEpochs := Epochs;
        Telem.Loss := EpochLossSum / Max(1e-6, EpochWeightSum);
        Telem.ValLoss := CurValLoss;
        Telem.Accuracy := EpochAccSum / Max(1e-6, EpochWeightSum);
        Telem.ElapsedMs := GetTickCount64 - FitStartTime;
        FOnTelemetry(Telem, AbortFlag);
      end;

      if Assigned(FOnProgress) then
      begin
        FOnProgress(Epoch, Epochs, EpochLossSum / Max(1e-6, EpochWeightSum),
          EpochAccSum / Max(1e-6, EpochWeightSum), AbortFlag);
      end;

      if AbortFlag then
      begin
        FWasInterrupted := True;
        SaveFitCheckpoint(Epoch);
        Break;
      end;

      if (ValSampleCount > 0) and (FEarlyStopPatience > 0) and (NoImproveCount >= FEarlyStopPatience) and (Epoch >= Max(20, FDeepWarmupEpochs)) then
        Break;
    end;
  finally
    if Assigned(GLAcc) then
    begin
      if GLAcc.Available and (GLAcc.Dispatches > 0) then
        FLastOpenGLStatus := Format('%s (%d dispatches GPU)', [FLastOpenGLStatus, GLAcc.Dispatches]);
      GLAcc.Free;
    end;
    for WIdx := 0 to NumWorkers - 1 do
      Workers[WIdx].Free;
  end;

  { Se concluiu sem interrupcao, limpa arquivo temporario de checkpoint bin }
  if (not FWasInterrupted) and (FCheckpointFile <> '') and FileExists(FCheckpointFile) then
    DeleteFile(FCheckpointFile);

  { Restaura o melhor checkpoint da validacao (somente se nao foi pausado para retomada) }
  if HasBestCheckpoint and (not FWasInterrupted) then
  begin
    W_Sp := BestW_Sp;
    FBOut := BestFBOut;
    if FUseHiddenLayers then
    begin
      FW1 := BestFW1; FB1 := BestFB1;
      FW2 := BestFW2; FB2 := BestFB2;
      FWOut := BestFWOut;
    end;
  end;

  { 6. Compacta Arestas Esparsas (Pruning de pesos despreziveis) }
  if NumToks > 200 then PruneThreshold := 0.025 else PruneThreshold := 0.005;
  SetLength(FSparseEdges, NumFeats);
  for FID := 0 to NumFeats - 1 do
  begin
    EdgeCnt := 0;
    for EIdx := RowStart[FID] to RowStart[FID + 1] - 1 do
      if Abs(W_Sp[EIdx]) >= PruneThreshold then
        Inc(EdgeCnt);
    SetLength(FSparseEdges[FID], EdgeCnt);
    EdgeCnt := 0;
    for EIdx := RowStart[FID] to RowStart[FID + 1] - 1 do
    begin
      Val := W_Sp[EIdx];
      if Abs(Val) >= PruneThreshold then
      begin
        FSparseEdges[FID][EdgeCnt].TargetID := EdgeTok[EIdx];
        FSparseEdges[FID][EdgeCnt].Weight := Val;
        Inc(EdgeCnt);
      end;
    end;
  end;
end;

function TNGDeepEngine.HasKnownConcept(const Question: string;
  const Context: array of string): Boolean;
var
  Words, CtxWords, Concepts: TNGStringArray;
  I, J, StartCtx, CCount, CharLen: Integer;
  W, Focus: string;
begin
  if FFeatures.Count = 0 then Exit(False);
  StartCtx := Max(0, Length(Context) - 3);
  for I := StartCtx to High(Context) do
  begin
    CtxWords := NGTokenize(Context[I]);
    for J := 0 to Min(63, High(CtxWords)) do
    begin
      W := CtxWords[J];
      if (not IsConnector(W)) and
         ((FindFeature('context'#9 + W) >= 0) or (FindFeature('q'#9 + W) >= 0)) then
        Exit(True);
    end;
  end;

  Words := NGTokenize(Question);
  if Length(Words) = 0 then Exit(False);
  if Length(Words) > 64 then SetLength(Words, 64);

  Focus := Words[High(Words)];
  if not IsQuestionFrame(Focus) then
  begin
    CharLen := UTF8LengthFast(Focus);
    if (FindFeature('q'#9 + Focus) < 0) and
       ((CharLen < 5) or (FindFeature('stem'#9 + UTF8Prefix(Focus, 5)) < 0)) and
       ((CharLen < 4) or (FindFeature('stem4'#9 + UTF8Prefix(Focus, 4)) < 0)) then
      Exit(False);
  end;

  CCount := 0;
  for I := 0 to High(Words) do
    if not IsQuestionFrame(Words[I]) then
    begin
      SetLength(Concepts, CCount + 1);
      Concepts[CCount] := Words[I];
      Inc(CCount);
    end;

  if CCount > 0 then
  begin
    for I := 0 to CCount - 1 do
    begin
      W := Concepts[I];
      CharLen := UTF8LengthFast(W);
      if (FindFeature('q'#9 + W) >= 0) or
         ((CharLen >= 5) and (FindFeature('stem'#9 + UTF8Prefix(W, 5)) >= 0)) or
         ((CharLen >= 4) and (FindFeature('stem4'#9 + UTF8Prefix(W, 4)) >= 0)) then
        Exit(True);
    end;
    Exit(False);
  end;

  for I := 0 to High(Words) do
    if FindFeature('q'#9 + Words[I]) >= 0 then
      Exit(True);
  Result := False;
end;

procedure TNGDeepEngine.PredictNext(const ActiveFeats: TNGFeatureVec;
  const Prefix: TNGStringArray; out BestToken: string; out BestProb: Single);
var
  Scores, H1Vec, H2Vec: array of Single;
  NumToks, H1, H2, I, J, FID, TID, RowOff, BestIdx: Integer;
  ActVal, BestScore, SumExp: Single;
  LastTok: string;
begin
  NumToks := FTokens.Count;
  if NumToks = 0 then
  begin
    BestToken := NG_REFUSE;
    BestProb := 1.0;
    Exit;
  end;

  SetLength(Scores, NumToks);
  if Length(FBOut) = NumToks then
    Move(FBOut[0], Scores[0], NumToks * SizeOf(Single))
  else
    for J := 0 to NumToks - 1 do Scores[J] := 0.0;

  { 1. Contribuição do Ramo Wide (Grafo Esparso — apenas quando FUseGraph = True) }
  if FUseGraph then
    for I := 0 to High(ActiveFeats) do
    begin
      FID := ActiveFeats[I].FeatureID;
      ActVal := ActiveFeats[I].Value;
      if (FID >= 0) and (FID < Length(FSparseEdges)) then
        for J := 0 to High(FSparseEdges[FID]) do
        begin
          TID := FSparseEdges[FID][J].TargetID;
          Scores[TID] := Scores[TID] + ActVal * FSparseEdges[FID][J].Weight;
        end;
    end;

  { 2. Contribuição do Ramo Deep (Camadas Ocultas Não-Lineares SiLU) }
  if FUseHiddenLayers and (Length(FW1) > 0) and (Length(FWOut) = FHiddenDim2 * NumToks) then
  begin
    H1 := FHiddenDim1;
    H2 := FHiddenDim2;
    SetLength(H1Vec, H1);
    SetLength(H2Vec, H2);

    for J := 0 to H1 - 1 do H1Vec[J] := FB1[J];
    for I := 0 to High(ActiveFeats) do
    begin
      FID := ActiveFeats[I].FeatureID;
      if (FID < 0) or (FID >= FFeatures.Count) then Continue;
      if Pos('with_prev'#9, FFeatures[FID]) = 1 then Continue;
      ActVal := ActiveFeats[I].Value;
      if (FID + 1) * H1 <= Length(FW1) then
      begin
        RowOff := FID * H1;
        for J := 0 to H1 - 1 do
          H1Vec[J] := H1Vec[J] + ActVal * FW1[RowOff + J];
      end;
    end;
    for J := 0 to H1 - 1 do H1Vec[J] := ActFn(H1Vec[J]);

    for J := 0 to H2 - 1 do H2Vec[J] := FB2[J];
    for I := 0 to H1 - 1 do
    begin
      ActVal := H1Vec[I];
      if Abs(ActVal) > 1e-9 then
      begin
        RowOff := I * H2;
        for J := 0 to H2 - 1 do
          H2Vec[J] := H2Vec[J] + ActVal * FW2[RowOff + J];
      end;
    end;
    for J := 0 to H2 - 1 do H2Vec[J] := ActFn(H2Vec[J]);

    for I := 0 to H2 - 1 do
    begin
      ActVal := H2Vec[I];
      if Abs(ActVal) > 1e-9 then
      begin
        RowOff := I * NumToks;
        for J := 0 to NumToks - 1 do
          Scores[J] := Scores[J] + ActVal * FWOut[RowOff + J];
      end;
    end;
  end;

  { 3. Penalidade de repetição imediata e de bigramas }
  if Length(Prefix) > 0 then
  begin
    LastTok := Prefix[High(Prefix)];
    TID := FindToken(LastTok);
    if TID >= 0 then
      Scores[TID] := Scores[TID] - 2.5;
    if Length(Prefix) >= 2 then
      for I := 0 to High(Prefix) - 1 do
        if Prefix[I] = LastTok then
        begin
          TID := FindToken(Prefix[I + 1]);
          if TID >= 0 then
            Scores[TID] := Scores[TID] - 1.5;
        end;
  end;

  { 4. Trava de palavras (estilo Machadinho) }
  if Length(FBlockedPrefixes) > 0 then
    for J := 0 to NumToks - 1 do
      if IsTokenBlocked(FTokens[J]) then
        Scores[J] := -1e9;

  BestIdx := 0;
  BestScore := Scores[0];
  for J := 1 to NumToks - 1 do
    if Scores[J] > BestScore then
    begin
      BestScore := Scores[J];
      BestIdx := J;
    end;

  { 5. Amostragem Nucleus Top-p + Temperatura (se FTemperature > 0) ou Greedy deterministico }
  if FTemperature > 0.001 then
  begin
    SumExp := 0.0;
    for J := 0 to NumToks - 1 do
    begin
      ActVal := (Scores[J] - BestScore) / FTemperature;
      if ActVal > -30.0 then
        Scores[J] := Exp(ActVal)
      else
        Scores[J] := 0.0;
      SumExp := SumExp + Scores[J];
    end;
    if SumExp > 0.0 then
    begin
      for J := 0 to NumToks - 1 do
        Scores[J] := Scores[J] / SumExp;

      { Seleciona Top-p (nucleus sampling) sobre os top candidatos }
      ActVal := 0.0;
      BestScore := Random;
      { Acumula ate atingir TopP }
      SumExp := 0.0;
      for I := 0 to Min(31, NumToks - 1) do
      begin
        TID := -1;
        for J := 0 to NumToks - 1 do
          if (Scores[J] > 0.0) and ((TID < 0) or (Scores[J] > Scores[TID])) then
            TID := J;
        if TID < 0 then Break;
        SumExp := SumExp + Scores[TID];
        if (I = 0) or (SumExp <= EnsureRange(FTopP, 0.1, 1.0)) then
        begin
          if BestScore * EnsureRange(FTopP, 0.1, 1.0) <= SumExp then
          begin
            BestIdx := TID;
            BestToken := FTokens[BestIdx];
            BestProb := Scores[BestIdx];
            Exit;
          end;
        end
        else
          Break;
        Scores[TID] := -1.0;
      end;
    end;
  end;

  SumExp := 0.0;
  for J := 0 to NumToks - 1 do
    if Scores[J] - BestScore > -30.0 then
      SumExp := SumExp + Exp(Scores[J] - BestScore);

  BestToken := FTokens[BestIdx];
  BestProb := 1.0 / Max(1.0, SumExp);
end;

function TNGDeepEngine.Generate(const Question: string;
  const Context: array of string; const MaxTokens: Integer): TNGGeneration;
var
  SourceFeats, StepFeats: TNGFeatureVec;
  Concepts, Prefix, MemKeys: TNGStringArray;
  MemVals: array[0..127] of Single;
  MemCount, Step: Integer;
  NextTok: string;
  Prob: Single;
  T0: QWord;
begin
  T0 := GetTickCount64;
  Result.Text := NG_ABSTAIN_MSG;
  Result.Tokens := nil;
  Result.Probabilities := nil;
  Result.Abstained := True;
  Result.Reason := 'empty_input';
  Result.LatencyMs := 0.0;

  if Length(NGTokenize(Question)) = 0 then Exit;
  if not HasKnownConcept(Question, Context) then
  begin
    Result.Reason := 'unknown_concept';
    Result.LatencyMs := GetTickCount64 - T0;
    Exit;
  end;

  ExtractInputFeatures(Question, Context, SourceFeats, Concepts, False);
  Prefix := nil;
  MemKeys := nil;
  MemCount := 0;

  for Step := 1 to Max(1, Min(256, MaxTokens)) do
  begin
    BuildStepFeatures(SourceFeats, Concepts, Prefix,
      Copy(MemKeys, 0, MemCount), MemVals, StepFeats, False);
    PredictNext(StepFeats, Prefix, NextTok, Prob);

    SetLength(Result.Probabilities, Length(Result.Probabilities) + 1);
    Result.Probabilities[High(Result.Probabilities)] := Prob;

    if (NextTok = NG_REFUSE) or (Prob < FConfidence) then
    begin
      Result.Reason := 'refused_or_low_confidence';
      Result.LatencyMs := GetTickCount64 - T0;
      Exit;
    end;

    if NextTok = NG_EOS then
    begin
      if Length(Prefix) = 0 then
      begin
        Result.Reason := 'empty_generation';
        Result.LatencyMs := GetTickCount64 - T0;
        Exit;
      end;
      Result.Text := NGJoinTokens(Prefix, ' ');
      Result.Tokens := Prefix;
      Result.Abstained := False;
      Result.Reason := 'eos';
      Result.LatencyMs := GetTickCount64 - T0;
      Exit;
    end;

    SetLength(Prefix, Length(Prefix) + 1);
    Prefix[High(Prefix)] := NextTok;
    AdvanceMemory(MemKeys, MemVals, MemCount, NextTok);
  end;

  Result.Reason := 'token_budget';
  Result.LatencyMs := GetTickCount64 - T0;
end;

function TNGDeepEngine.Generate(const Question: string; const MaxTokens: Integer): TNGGeneration;
var
  EmptyCtx: array of string;
begin
  EmptyCtx := nil;
  Result := Generate(Question, EmptyCtx, MaxTokens);
end;

function TNGDeepEngine.Respond(const Question: string; Session: TNGSession): TNGGeneration;
begin
  Result := Generate(Question, Session.ContextArray);
  Session.Remember(Question);
end;

procedure TNGDeepEngine.SaveToFile(const FileName: string);
var
  FS: TFileStream;
begin
  if SameText(ExtractFileExt(FileName), '.ngm') then
  begin
    SaveMatrixNGM(FileName);
    Exit;
  end;
  ForceDirectories(ExtractFileDir(ExpandFileName(FileName)));
  FS := TFileStream.Create(FileName, fmCreate);
  try
    WriteSnapshot(FS);
    if SameText(ExtractFileExt(FileName), '.ngs') then
    begin
      FS.Position := 0;
      WriteMatrix(ChangeFileExt(FileName, '.ngm'), FS);
    end;
  finally
    FS.Free;
  end;
end;

procedure TNGDeepEngine.WriteSnapshot(FS: TStream);
type
  TEdge = packed record
    Src, Tgt: LongWord;
    Weight: Single;
  end;
var
  Block: array of TEdge;
  Used: Integer;
  RootObj: TJSONObject;
  TokArr, FeatArr, SubArr: TJSONArray;
  MetaBytes: AnsiString;
  SchemaVer, MetaLen, TotalEdges, SrcID, TgtID: LongWord;
  I, J, P1: Integer;
  W: Single;
  FKey, Part: string;
  Digest: array[0..31] of Byte;
  MLPFlag, H1L, H2L, W1Len, W2Len, WOutLen: LongWord;
begin
  RootObj := TJSONObject.Create;
  try
    RootObj.Add('version', 7);
    RootObj.Add('architecture', 'recurrent-loglinear-token-graph');
    RootObj.Add('engine', 'pascal-deep-mlp-v8');
    RootObj.Add('decay', FDecay);
    RootObj.Add('confidence', FConfidence);
    RootObj.Add('use_graph', FUseGraph);
    RootObj.Add('use_hidden_layers', FUseHiddenLayers);
    RootObj.Add('hidden_dim1', FHiddenDim1);
    RootObj.Add('hidden_dim2', FHiddenDim2);

    TokArr := TJSONArray.Create;
    for I := 0 to FTokens.Count - 1 do
      TokArr.Add(FTokens[I]);
    RootObj.Add('tokens', TokArr);

    FeatArr := TJSONArray.Create;
    for I := 0 to FFeatures.Count - 1 do
    begin
      SubArr := TJSONArray.Create;
      FKey := FFeatures[I];
      while FKey <> '' do
      begin
        P1 := Pos(#9, FKey);
        if P1 > 0 then
        begin
          Part := Copy(FKey, 1, P1 - 1);
          Delete(FKey, 1, P1);
        end
        else
        begin
          Part := FKey;
          FKey := '';
        end;
        SubArr.Add(Part);
      end;
      FeatArr.Add(SubArr);
    end;
    RootObj.Add('features', FeatArr);

    MetaBytes := RootObj.AsJSON;
  finally
    RootObj.Free;
  end;

  TotalEdges := 0;
  for I := 0 to High(FSparseEdges) do
    Inc(TotalEdges, Length(FSparseEdges[I]));

  FS.WriteBuffer(MAGIC_V7[0], 8);
  SchemaVer := 1;
  MetaLen := Length(MetaBytes);
  FS.WriteBuffer(SchemaVer, 4);
  FS.WriteBuffer(MetaLen, 4);
  FS.WriteBuffer(TotalEdges, 4);
  if MetaLen > 0 then
    FS.WriteBuffer(MetaBytes[1], MetaLen);

  SetLength(Block, 8192);
  Used := 0;
  for I := 0 to High(FSparseEdges) do
  begin
    SrcID := LongWord(I);
    for J := 0 to High(FSparseEdges[I]) do
    begin
      TgtID := LongWord(FSparseEdges[I][J].TargetID);
      W := FSparseEdges[I][J].Weight;
      Block[Used].Src := SrcID;
      Block[Used].Tgt := TgtID;
      Block[Used].Weight := W;
      Inc(Used);
      if Used = Length(Block) then
      begin
        FS.WriteBuffer(Block[0], Used * SizeOf(TEdge));
        Used := 0;
      end;
    end;
  end;
  if Used > 0 then FS.WriteBuffer(Block[0], Used * SizeOf(TEdge));

  { Trailer opcional para Camadas Ocultas Nativas Pascal (NGMLP008) }
  if FUseHiddenLayers and (Length(FW1) > 0) then
  begin
    MLPFlag := $38504C4D; // 'MLP8'
    H1L := LongWord(FHiddenDim1);
    H2L := LongWord(FHiddenDim2);
    W1Len := LongWord(Length(FW1));
    W2Len := LongWord(Length(FW2));
    WOutLen := LongWord(Length(FWOut));
    FS.WriteBuffer(MLPFlag, 4);
    FS.WriteBuffer(H1L, 4);
    FS.WriteBuffer(H2L, 4);
    FS.WriteBuffer(W1Len, 4);
    FS.WriteBuffer(W2Len, 4);
    FS.WriteBuffer(WOutLen, 4);
    FS.WriteBuffer(FW1[0], W1Len * SizeOf(Single));
    FS.WriteBuffer(FB1[0], H1L * SizeOf(Single));
    FS.WriteBuffer(FW2[0], W2Len * SizeOf(Single));
    FS.WriteBuffer(FB2[0], H2L * SizeOf(Single));
    FS.WriteBuffer(FWOut[0], WOutLen * SizeOf(Single));
    FS.WriteBuffer(FBOut[0], LongWord(FTokens.Count) * SizeOf(Single));
  end;

  FillChar(Digest[0], 32, $A5);
  FS.WriteBuffer(Digest[0], 32);
end;

procedure TNGDeepEngine.SaveMatrixNGM(const FileName: string);
begin
  WriteMatrix(FileName, nil);
end;

procedure TNGDeepEngine.WriteMatrix(const FileName: string; Snapshot: TStream);
type
  TNGMTokenEdge = packed record
    SrcTok, TgtTok: LongWord;
    Weight: Single;
  end;
var
  FS: TFileStream;
  TokEdges: array of TNGMTokenEdge;
  TokEdgeCount, TokCount, L, SrcTokID, TgtTokID: LongWord;
  I, J, P1, TokIdx: Integer;
  FKey, PrefixType, TokStr: string;
  UTF8Tok: UTF8String;
  W: Single;
begin
  ForceDirectories(ExtractFileDir(ExpandFileName(FileName)));
  TokCount := LongWord(FTokens.Count);
  SetLength(TokEdges, 0);
  TokEdgeCount := 0;

  { Extrai arestas direcionadas Token -> Token a partir das features aprendidas (prev / q) }
  for I := 0 to High(FSparseEdges) do
  begin
    if I >= FFeatures.Count then Break;
    FKey := FFeatures[I];
    P1 := Pos(#9, FKey);
    if P1 <= 0 then Continue;
    PrefixType := Copy(FKey, 1, P1 - 1);
    if (PrefixType <> 'prev') and (PrefixType <> 'q') then Continue;
    TokStr := Copy(FKey, P1 + 1, Length(FKey));
    if Pos(#9, TokStr) > 0 then Continue;
    TokIdx := FindToken(TokStr);
    if TokIdx < 0 then Continue;
    SrcTokID := LongWord(TokIdx);

    for J := 0 to High(FSparseEdges[I]) do
    begin
      TgtTokID := LongWord(FSparseEdges[I][J].TargetID);
      if SrcTokID = TgtTokID then Continue;
      W := FSparseEdges[I][J].Weight;
      if Abs(W) < 0.005 then Continue;
      if TokEdgeCount >= LongWord(Length(TokEdges)) then
        SetLength(TokEdges, Max(1024, Length(TokEdges) * 2));
      TokEdges[TokEdgeCount].SrcTok := SrcTokID;
      TokEdges[TokEdgeCount].TgtTok := TgtTokID;
      TokEdges[TokEdgeCount].Weight := W;
      Inc(TokEdgeCount);
    end;
  end;

  FS := TFileStream.Create(FileName, fmCreate);
  try
    { 1. Bloco padrão NGMAP001 compatível com NeuroGraphStore.pas }
    FS.WriteBuffer(MAGIC_NGM[0], 8);
    FS.WriteBuffer(TokCount, 4);
    FS.WriteBuffer(TokEdgeCount, 4);
    for I := 0 to Integer(TokCount) - 1 do
    begin
      UTF8Tok := UTF8String(FTokens[I]);
      L := Length(UTF8Tok);
      FS.WriteBuffer(L, 4);
      if L > 0 then
        FS.WriteBuffer(UTF8Tok[1], L);
    end;
    if TokEdgeCount > 0 then
      FS.WriteBuffer(TokEdges[0], SizeInt(TokEdgeCount) * SizeOf(TNGMTokenEdge));
    SetLength(TokEdges, 0);
    { Mesmo trailer NGCTX007 nos dois formatos, sem arquivo temporário. }
    if Assigned(Snapshot) then
      FS.CopyFrom(Snapshot, Snapshot.Size)
    else
      WriteSnapshot(FS);
  finally
    FS.Free;
  end;
end;

procedure TNGDeepEngine.LoadMatrixNGM(const FileName: string);
type
  TNGRawEdge = packed record
    SrcTok: LongWord;
    TgtTok: LongWord;
    Weight: Single;
  end;
var
  FS, TmpNGS: TFileStream;
  HeaderMagic: array[0..7] of AnsiChar;
  N, M, L, A, B, I: LongWord;
  UTF8Tok: UTF8String;
  W: Single;
  TmpFile: string;
  NextMagic: array[0..7] of AnsiChar;
  SrcFeatID: Integer;
  RawEdges: array of TNGRawEdge;
  TokFeatMap: array of Integer;
begin
  Clear;
  FS := TFileStream.Create(FileName, fmOpenRead or fmShareDenyWrite);
  try
    if FS.Size < 16 then
      raise Exception.Create('Arquivo .ngm inválido ou truncado.');
    FS.ReadBuffer(HeaderMagic[0], 8);
    if CompareMem(@HeaderMagic[0], @MAGIC_V7[0], 8) then
    begin
      FS.Free;
      FS := nil;
      LoadFromFile(FileName);
      Exit;
    end;
    if not CompareMem(@HeaderMagic[0], @MAGIC_NGM[0], 8) then
      raise Exception.Create('Cabeçalho .ngm incompatível (esperado NGMAP001).');

    FS.ReadBuffer(N, 4);
    FS.ReadBuffer(M, 4);
    if (N = 1) and (M > 1) and (FS.Size - FS.Position > Int64(M) * 4) then
    begin
      N := M;
      FS.ReadBuffer(M, 4);
    end;

    FTokens.Clear;
    FTokenHash.Clear;
    for I := 1 to N do
    begin
      FS.ReadBuffer(L, 4);
      SetLength(UTF8Tok, L);
      if L > 0 then
        FS.ReadBuffer(UTF8Tok[1], L);
      EnsureToken(string(UTF8Tok));
    end;

    { Se houver bloco estendido NGCTX007 + NGMLP008 após as arestas NGMAP001, carrega-o }
    if FS.Position + Int64(M) * 12 + 52 <= FS.Size then
    begin
      FS.Seek(Int64(M) * 12, soCurrent);
      FS.ReadBuffer(NextMagic[0], 8);
      if CompareMem(@NextMagic[0], @MAGIC_V7[0], 8) then
      begin
        FS.Seek(-8, soCurrent);
        TmpFile := FileName + '.load_tmp.ngs';
        TmpNGS := TFileStream.Create(TmpFile, fmCreate);
        try
          TmpNGS.CopyFrom(FS, FS.Size - FS.Position);
        finally
          TmpNGS.Free;
        end;
        try
          LoadFromFile(TmpFile);
        finally
          if FileExists(TmpFile) then DeleteFile(TmpFile);
        end;
        Exit;
      end;
      FS.Seek(-(Int64(M) * 12 + 8), soCurrent);
    end;

    { Caso seja um arquivo .ngm puro (apenas arestas token -> token) }
    EnsureToken(NG_EOS);
    EnsureToken(NG_REFUSE);
    SetLength(TokFeatMap, FTokens.Count);
    for I := 0 to LongWord(FTokens.Count - 1) do
      TokFeatMap[I] := EnsureFeature('q'#9 + FTokens[I]);

    SetLength(FSparseEdges, FFeatures.Count + 16);
    if M > 0 then
    begin
      SetLength(RawEdges, M);
      FS.ReadBuffer(RawEdges[0], Int64(M) * SizeOf(TNGRawEdge));
      for I := 0 to M - 1 do
      begin
        A := RawEdges[I].SrcTok;
        B := RawEdges[I].TgtTok;
        W := RawEdges[I].Weight;
        if (Abs(W) >= 0.001) and (A < LongWord(Length(TokFeatMap))) and (B < LongWord(FTokens.Count)) then
        begin
          SrcFeatID := TokFeatMap[A];
          L := Length(FSparseEdges[SrcFeatID]);
          SetLength(FSparseEdges[SrcFeatID], L + 1);
          FSparseEdges[SrcFeatID][L].TargetID := Integer(B);
          FSparseEdges[SrcFeatID][L].Weight := W;
        end;
      end;
    end;
  finally
    if Assigned(FS) then FS.Free;
  end;
end;

procedure TNGDeepEngine.LoadFromFile(const FileName: string);
var
  FS: TFileStream;
  HeaderMagic: array[0..7] of AnsiChar;
  SchemaVer, MetaLen, TotalEdges, SrcID, TgtID: LongWord;
  MetaBytes: AnsiString;
  JData: TJSONData;
  RootObj: TJSONObject;
  TokArr, FeatArr, SubArr: TJSONArray;
  I, J, K: Integer;
  FKey: string;
  W: Single;
  MLPFlag, H1L, H2L, W1Len, W2Len, WOutLen: LongWord;
begin
  Clear;
  FS := TFileStream.Create(FileName, fmOpenRead or fmShareDenyWrite);
  try
    if FS.Size < 16 then
      raise Exception.Create('Arquivo de modelo inválido ou truncado.');
    FS.ReadBuffer(HeaderMagic[0], 8);
    if CompareMem(@HeaderMagic[0], @MAGIC_NGQ8[0], 8) then
    begin
      FS.Free;
      FS := nil;
      LoadQuantizedInt8(FileName);
      Exit;
    end;
    if CompareMem(@HeaderMagic[0], @MAGIC_NGM[0], 8) then
    begin
      FS.Free;
      FS := nil;
      LoadMatrixNGM(FileName);
      Exit;
    end;
    if FS.Size < 52 then
      raise Exception.Create('Arquivo .ngs inválido ou truncado.');
    if not CompareMem(@HeaderMagic[0], @MAGIC_V7[0], 8) then
    begin
      FS.Free;
      FS := nil;
      if FileExists(ChangeFileExt(FileName, '.ngm')) then
      begin
        LoadMatrixNGM(ChangeFileExt(FileName, '.ngm'));
        Exit;
      end;
      raise Exception.Create('Cabeçalho de modelo incompatível (esperado NGCTX007 ou NGMAP001).');
    end;
    FS.ReadBuffer(SchemaVer, 4);
    FS.ReadBuffer(MetaLen, 4);
    FS.ReadBuffer(TotalEdges, 4);

    SetLength(MetaBytes, MetaLen);
    if MetaLen > 0 then
      FS.ReadBuffer(MetaBytes[1], MetaLen);

    JData := GetJSON(MetaBytes);
    try
      RootObj := TJSONObject(JData);
      FDecay := RootObj.Get('decay', 0.65);
      FConfidence := RootObj.Get('confidence', 0.10);
      FUseGraph := RootObj.Get('use_graph', True);
      FUseHiddenLayers := RootObj.Get('use_hidden_layers', False);
      FHiddenDim1 := RootObj.Get('hidden_dim1', 96);
      FHiddenDim2 := RootObj.Get('hidden_dim2', 48);

      FTokens.Clear;
      FTokenHash.Clear;
      TokArr := RootObj.Arrays['tokens'];
      for I := 0 to TokArr.Count - 1 do
        EnsureToken(TokArr.Strings[I]);

      FFeatures.Clear;
      FFeatureHash.Clear;
      FeatArr := RootObj.Arrays['features'];
      for I := 0 to FeatArr.Count - 1 do
      begin
        SubArr := FeatArr.Arrays[I];
        FKey := '';
        for J := 0 to SubArr.Count - 1 do
        begin
          if J > 0 then FKey := FKey + #9;
          FKey := FKey + SubArr.Strings[J];
        end;
        EnsureFeature(FKey, (SubArr.Count > 0) and
          ((SubArr.Strings[0] = 'stem') or (SubArr.Strings[0] = 'stem4') or
           (SubArr.Strings[0] = 'cpair') or (SubArr.Strings[0] = 'pending')));
      end;
    finally
      JData.Free;
    end;

    SetLength(FSparseEdges, FFeatures.Count);
    for I := 0 to Integer(TotalEdges) - 1 do
    begin
      FS.ReadBuffer(SrcID, 4);
      FS.ReadBuffer(TgtID, 4);
      FS.ReadBuffer(W, 4);
      if (SrcID < LongWord(Length(FSparseEdges))) and (TgtID < LongWord(FTokens.Count)) then
      begin
        K := Length(FSparseEdges[SrcID]);
        SetLength(FSparseEdges[SrcID], K + 1);
        FSparseEdges[SrcID][K].TargetID := Integer(TgtID);
        FSparseEdges[SrcID][K].Weight := W;
      end;
    end;

    { Verifica se há Camadas Ocultas gravadas no trailer }
    if FS.Position + 24 + 32 <= FS.Size then
    begin
      FS.ReadBuffer(MLPFlag, 4);
      if MLPFlag = $38504C4D then
      begin
        FS.ReadBuffer(H1L, 4);
        FS.ReadBuffer(H2L, 4);
        FS.ReadBuffer(W1Len, 4);
        FS.ReadBuffer(W2Len, 4);
        FS.ReadBuffer(WOutLen, 4);
        FHiddenDim1 := Integer(H1L);
        FHiddenDim2 := Integer(H2L);
        FUseHiddenLayers := True;
        SetLength(FW1, W1Len);
        SetLength(FB1, H1L);
        SetLength(FW2, W2Len);
        SetLength(FB2, H2L);
        SetLength(FWOut, WOutLen);
        SetLength(FBOut, FTokens.Count);
        if W1Len > 0 then FS.ReadBuffer(FW1[0], W1Len * SizeOf(Single));
        if H1L > 0 then FS.ReadBuffer(FB1[0], H1L * SizeOf(Single));
        if W2Len > 0 then FS.ReadBuffer(FW2[0], W2Len * SizeOf(Single));
        if H2L > 0 then FS.ReadBuffer(FB2[0], H2L * SizeOf(Single));
        if WOutLen > 0 then FS.ReadBuffer(FWOut[0], WOutLen * SizeOf(Single));
        if FTokens.Count > 0 then FS.ReadBuffer(FBOut[0], FTokens.Count * SizeOf(Single));
      end;
    end;
  finally
    if Assigned(FS) then FS.Free;
  end;
end;

class function TNGDeepEngine.LoadExamplesFromJSONFile(const FileName: string;
  const Partition: string): TNGExampleArray;
var
  SL: TStringList;
  JData, ItemNode, AnsNode, CtxNode: TJSONData;
  Arr: TJSONArray;
  Obj: TJSONObject;
  I, J, Count: Integer;
begin
  Result := nil;
  if not FileExists(FileName) then Exit;
  SL := TStringList.Create;
  try
    SL.LoadFromFile(FileName);
    JData := GetJSON(SL.Text);
    try
      Arr := nil;
      if JData.JSONType = jtArray then
        Arr := TJSONArray(JData)
      else if (JData.JSONType = jtObject) and (TJSONObject(JData).Find(Partition) <> nil) then
        Arr := TJSONObject(JData).Arrays[Partition];

      if Arr = nil then Exit;
      SetLength(Result, Arr.Count);
      Count := 0;
      for I := 0 to Arr.Count - 1 do
      begin
        ItemNode := Arr.Items[I];
        if ItemNode.JSONType <> jtObject then Continue;
        Obj := TJSONObject(ItemNode);
        Result[Count].Question := Trim(Obj.Get('question', ''));
        if Result[Count].Question = '' then Continue;
        Result[Count].Category := Obj.Get('category', 'general');
        if Obj.Find('weight') <> nil then
          Result[Count].SampleWeight := Obj.Get('weight', 1.0)
        else if (Obj.Find('origem') <> nil) and (Pos('heuristica', LowerCase(Obj.Get('origem', ''))) > 0) then
          Result[Count].SampleWeight := 0.15
        else
          Result[Count].SampleWeight := 0.0; { 0 = automatico }

        AnsNode := Obj.Find('answer');
        if (AnsNode = nil) or (AnsNode.JSONType = jtNull) then
        begin
          Result[Count].Answer := '';
          Result[Count].IsRefusal := True;
        end
        else
        begin
          Result[Count].Answer := Trim(AnsNode.AsString);
          Result[Count].IsRefusal := (Result[Count].Answer = '');
        end;

        Result[Count].Context := nil;
        CtxNode := Obj.Find('context');
        if (CtxNode <> nil) and (CtxNode.JSONType = jtArray) then
        begin
          SetLength(Result[Count].Context, TJSONArray(CtxNode).Count);
          for J := 0 to TJSONArray(CtxNode).Count - 1 do
            Result[Count].Context[J] := TJSONArray(CtxNode).Strings[J];
        end;
        Inc(Count);
      end;
      SetLength(Result, Count);
    finally
      JData.Free;
    end;
  finally
    SL.Free;
  end;
end;

function TNGDeepEngine.CalibrateConfidence(const ValidationExamples: array of TNGExample): Single;
const
  CANDIDATES: array[0..6] of Single = (0.05, 0.10, 0.15, 0.20, 0.30, 0.40, 0.50);
var
  CIdx, I, BestCorrect, BestWrong, CurCorrect, CurWrong: Integer;
  BestConf, SavedConf: Single;
  Gen: TNGGeneration;
  TokPred, TokExp: TNGStringArray;
  IsOk: Boolean;
begin
  if Length(ValidationExamples) = 0 then Exit(FConfidence);
  SavedConf := FConfidence;
  BestConf := FConfidence;
  BestCorrect := -1;
  BestWrong := MaxInt;

  for CIdx := 0 to High(CANDIDATES) do
  begin
    FConfidence := CANDIDATES[CIdx];
    CurCorrect := 0;
    CurWrong := 0;
    for I := 0 to High(ValidationExamples) do
    begin
      Gen := Generate(ValidationExamples[I].Question, ValidationExamples[I].Context);
      if ValidationExamples[I].IsRefusal then
        IsOk := Gen.Abstained
      else
      begin
        TokPred := NGTokenize(Gen.Text);
        TokExp := NGTokenize(ValidationExamples[I].Answer);
        IsOk := (not Gen.Abstained) and (NGJoinTokens(TokPred) = NGJoinTokens(TokExp));
      end;
      if IsOk then Inc(CurCorrect)
      else if not Gen.Abstained then Inc(CurWrong);
    end;
    if (CurCorrect > BestCorrect) or
       ((CurCorrect = BestCorrect) and (CurWrong < BestWrong)) then
    begin
      BestCorrect := CurCorrect;
      BestWrong := CurWrong;
      BestConf := CANDIDATES[CIdx];
    end;
  end;
  FConfidence := BestConf;
  Result := BestConf;
end;

function TNGDeepEngine.EvaluateDataset(const TestExamples: array of TNGExample): TNGEvalSummary;
var
  I, J, K, Common: Integer;
  Gen: TNGGeneration;
  TokPred, TokExp: TNGStringArray;
  UsedExp: array of Boolean;
  Prec, Rec, F1Val, EMVal, SumEM, SumF1, SumPrec, SumRec, SumLat: Double;
begin
  Result.TotalQuestions := Length(TestExamples);
  Result.CorrectCount := 0;
  Result.AbstentionCount := 0;
  Result.WrongAnswers := 0;
  Result.ApprovalRatePct := 0;
  Result.ExactMatchPct := 0;
  Result.F1ScorePct := 0;
  Result.PrecisionPct := 0;
  Result.RecallPct := 0;
  Result.AvgLatencyMs := 0;
  SetLength(Result.Items, Result.TotalQuestions);
  if Result.TotalQuestions = 0 then Exit;

  SumEM := 0; SumF1 := 0; SumPrec := 0; SumRec := 0; SumLat := 0;

  for I := 0 to High(TestExamples) do
  begin
    Gen := Generate(TestExamples[I].Question, TestExamples[I].Context);
    Result.Items[I].ID := I + 1;
    Result.Items[I].Category := TestExamples[I].Category;
    Result.Items[I].Question := TestExamples[I].Question;
    if TestExamples[I].IsRefusal then
      Result.Items[I].Expected := '<abster-se>'
    else
      Result.Items[I].Expected := TestExamples[I].Answer;
    Result.Items[I].Predicted := Gen.Text;
    Result.Items[I].Abstained := Gen.Abstained;
    Result.Items[I].LatencyMs := Gen.LatencyMs;

    if Gen.Abstained then Inc(Result.AbstentionCount);

    if TestExamples[I].IsRefusal then
    begin
      if Gen.Abstained then
      begin
        EMVal := 1.0; Prec := 1.0; Rec := 1.0; F1Val := 1.0;
        Result.Items[I].Correct := True;
      end
      else
      begin
        EMVal := 0.0; Prec := 0.0; Rec := 0.0; F1Val := 0.0;
        Result.Items[I].Correct := False;
        Inc(Result.WrongAnswers);
      end;
    end
    else if Gen.Abstained then
    begin
      EMVal := 0.0; Prec := 0.0; Rec := 0.0; F1Val := 0.0;
      Result.Items[I].Correct := False;
    end
    else
    begin
      TokPred := NGTokenize(Gen.Text);
      TokExp := NGTokenize(TestExamples[I].Answer);
      if NGJoinTokens(TokPred) = NGJoinTokens(TokExp) then
        EMVal := 1.0
      else
        EMVal := 0.0;

      SetLength(UsedExp, Length(TokExp));
      for K := 0 to High(UsedExp) do UsedExp[K] := False;
      Common := 0;
      for J := 0 to High(TokPred) do
        for K := 0 to High(TokExp) do
          if (not UsedExp[K]) and (TokPred[J] = TokExp[K]) then
          begin
            UsedExp[K] := True;
            Inc(Common);
            Break;
          end;

      if Length(TokPred) > 0 then Prec := Common / Length(TokPred) else Prec := 0;
      if Length(TokExp) > 0 then Rec := Common / Length(TokExp) else Rec := 0;
      if (Prec + Rec) > 0 then F1Val := 2 * Prec * Rec / (Prec + Rec) else F1Val := 0;

      Result.Items[I].Correct := (EMVal >= 1.0) or (F1Val >= 0.75);
      if not Result.Items[I].Correct then
        Inc(Result.WrongAnswers);
    end;

    if Result.Items[I].Correct then Inc(Result.CorrectCount);
    Result.Items[I].ExactMatch := EMVal;
    Result.Items[I].Precision := Prec;
    Result.Items[I].Recall := Rec;
    Result.Items[I].F1 := F1Val;

    SumEM := SumEM + EMVal;
    SumPrec := SumPrec + Prec;
    SumRec := SumRec + Rec;
    SumF1 := SumF1 + F1Val;
    SumLat := SumLat + Gen.LatencyMs;
  end;

  Result.ApprovalRatePct := (Result.CorrectCount * 100.0) / Result.TotalQuestions;
  Result.ExactMatchPct := (SumEM * 100.0) / Result.TotalQuestions;
  Result.PrecisionPct := (SumPrec * 100.0) / Result.TotalQuestions;
  Result.RecallPct := (SumRec * 100.0) / Result.TotalQuestions;
  Result.F1ScorePct := (SumF1 * 100.0) / Result.TotalQuestions;
  Result.AvgLatencyMs := SumLat / Result.TotalQuestions;
end;

function TNGDeepEngine.TokenCount: Integer;
begin
  Result := FTokens.Count;
end;

function TNGDeepEngine.FeatureCount: Integer;
begin
  Result := FFeatures.Count;
end;

function TNGDeepEngine.EdgeCount: Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(FSparseEdges) do
    Inc(Result, Length(FSparseEdges[I]));
end;

function TNGDeepEngine.HiddenParamCount: Integer;
begin
  if not FUseHiddenLayers then Exit(0);
  Result := Length(FW1) + Length(FB1) + Length(FW2) + Length(FB2) + Length(FWOut) + Length(FBOut);
end;

{ Quantização Pós-Treinamento simétrica int8 por linha (estilo exportar.py do Machadinho) }
procedure TNGDeepEngine.SaveQuantizedInt8(const FileName: string);
var
  FS: TFileStream;
  RootObj: TJSONObject;
  TokArr, FeatArr, SubArr: TJSONArray;
  MetaBytes: AnsiString;
  MetaLen, TotalEdges, SrcID, TgtID, HasMLP, H1L, H2L, NFeatL, NTokL: LongWord;
  I, J, P1: Integer;
  FKey, Part: string;
  RowMax, Scale: Single;
  QByte: ShortInt;

  procedure WriteQuantizedMatrix(const W: array of Single; Rows, Cols: Integer);
  var
    R, C, Off: Integer;
    M, Sc: Single;
    QB: array of ShortInt;
  begin
    SetLength(QB, Cols);
    for R := 0 to Rows - 1 do
    begin
      Off := R * Cols;
      M := 1e-9;
      for C := 0 to Cols - 1 do
        if Abs(W[Off + C]) > M then M := Abs(W[Off + C]);
      Sc := M / 127.0;
      FS.WriteBuffer(Sc, SizeOf(Single));
      for C := 0 to Cols - 1 do
        QB[C] := ShortInt(Round(EnsureRange(W[Off + C] / Sc, -127.0, 127.0)));
      if Cols > 0 then
        FS.WriteBuffer(QB[0], Cols * SizeOf(ShortInt));
    end;
  end;

begin
  ForceDirectories(ExtractFileDir(ExpandFileName(FileName)));
  RootObj := TJSONObject.Create;
  try
    RootObj.Add('version', 8);
    RootObj.Add('quantization', 'int8-per-row');
    RootObj.Add('decay', FDecay);
    RootObj.Add('confidence', FConfidence);
    RootObj.Add('use_graph', FUseGraph);
    RootObj.Add('use_hidden_layers', FUseHiddenLayers);
    RootObj.Add('hidden_dim1', FHiddenDim1);
    RootObj.Add('hidden_dim2', FHiddenDim2);
    RootObj.Add('use_gelu', FUseGELU);

    TokArr := TJSONArray.Create;
    for I := 0 to FTokens.Count - 1 do
      TokArr.Add(FTokens[I]);
    RootObj.Add('tokens', TokArr);

    FeatArr := TJSONArray.Create;
    for I := 0 to FFeatures.Count - 1 do
    begin
      SubArr := TJSONArray.Create;
      FKey := FFeatures[I];
      while FKey <> '' do
      begin
        P1 := Pos(#9, FKey);
        if P1 > 0 then
        begin
          Part := Copy(FKey, 1, P1 - 1);
          Delete(FKey, 1, P1);
        end
        else
        begin
          Part := FKey;
          FKey := '';
        end;
        SubArr.Add(Part);
      end;
      FeatArr.Add(SubArr);
    end;
    RootObj.Add('features', FeatArr);
    MetaBytes := RootObj.AsJSON;
  finally
    RootObj.Free;
  end;

  TotalEdges := LongWord(EdgeCount);
  FS := TFileStream.Create(FileName, fmCreate);
  try
    FS.WriteBuffer(MAGIC_NGQ8[0], 8);
    MetaLen := Length(MetaBytes);
    FS.WriteBuffer(MetaLen, 4);
    FS.WriteBuffer(TotalEdges, 4);
    if MetaLen > 0 then
      FS.WriteBuffer(MetaBytes[1], MetaLen);

    { Ramo Wide quantizado por linha (escala float32 + int8 por aresta) }
    NFeatL := LongWord(Length(FSparseEdges));
    FS.WriteBuffer(NFeatL, 4);
    for I := 0 to High(FSparseEdges) do
    begin
      SrcID := LongWord(Length(FSparseEdges[I]));
      FS.WriteBuffer(SrcID, 4);
      if SrcID = 0 then Continue;
      RowMax := 1e-9;
      for J := 0 to High(FSparseEdges[I]) do
        if Abs(FSparseEdges[I][J].Weight) > RowMax then
          RowMax := Abs(FSparseEdges[I][J].Weight);
      Scale := RowMax / 127.0;
      FS.WriteBuffer(Scale, SizeOf(Single));
      for J := 0 to High(FSparseEdges[I]) do
      begin
        TgtID := LongWord(FSparseEdges[I][J].TargetID);
        QByte := ShortInt(Round(EnsureRange(FSparseEdges[I][J].Weight / Scale, -127.0, 127.0)));
        FS.WriteBuffer(TgtID, 4);
        FS.WriteBuffer(QByte, 1);
      end;
    end;

    { Ramo Deep quantizado em int8 por linha (biases permanecem float32) }
    if FUseHiddenLayers and (Length(FW1) > 0) then
    begin
      HasMLP := 1;
      H1L := LongWord(FHiddenDim1);
      H2L := LongWord(FHiddenDim2);
      NFeatL := LongWord(FFeatures.Count);
      NTokL := LongWord(FTokens.Count);
      FS.WriteBuffer(HasMLP, 4);
      FS.WriteBuffer(H1L, 4);
      FS.WriteBuffer(H2L, 4);
      FS.WriteBuffer(NFeatL, 4);
      FS.WriteBuffer(NTokL, 4);
      WriteQuantizedMatrix(FW1, FFeatures.Count, FHiddenDim1);
      FS.WriteBuffer(FB1[0], FHiddenDim1 * SizeOf(Single));
      WriteQuantizedMatrix(FW2, FHiddenDim1, FHiddenDim2);
      FS.WriteBuffer(FB2[0], FHiddenDim2 * SizeOf(Single));
      WriteQuantizedMatrix(FWOut, FHiddenDim2, FTokens.Count);
      FS.WriteBuffer(FBOut[0], FTokens.Count * SizeOf(Single));
    end
    else
    begin
      HasMLP := 0;
      FS.WriteBuffer(HasMLP, 4);
    end;
  finally
    FS.Free;
  end;
end;

procedure TNGDeepEngine.LoadQuantizedInt8(const FileName: string);
var
  FS: TFileStream;
  Magic: array[0..7] of AnsiChar;
  MetaLen, TotalEdges, NFeatL, RowCnt, TgtID, HasMLP, H1L, H2L, NTokL: LongWord;
  MetaBytes: AnsiString;
  Data: TJSONData;
  Obj: TJSONObject;
  TokArr, FeatArr, SubArr: TJSONArray;
  I, J: Integer;
  FKey: string;
  Scale: Single;
  QByte: ShortInt;

  procedure ReadQuantizedMatrix(var W: array of Single; Rows, Cols: Integer);
  var
    R, C, Off: Integer;
    Sc: Single;
    QB: array of ShortInt;
  begin
    SetLength(QB, Cols);
    for R := 0 to Rows - 1 do
    begin
      Off := R * Cols;
      FS.ReadBuffer(Sc, SizeOf(Single));
      if Cols > 0 then
        FS.ReadBuffer(QB[0], Cols * SizeOf(ShortInt));
      for C := 0 to Cols - 1 do
        W[Off + C] := QB[C] * Sc;
    end;
  end;

begin
  Clear;
  FS := TFileStream.Create(FileName, fmOpenRead or fmShareDenyWrite);
  try
    FS.ReadBuffer(Magic[0], 8);
    if CompareMem(@Magic[0], @MAGIC_NGQ8[0], 8) = False then
      raise Exception.Create('Arquivo não é um modelo NeuroGraph int8 válido (NGQ80001).');
    FS.ReadBuffer(MetaLen, 4);
    FS.ReadBuffer(TotalEdges, 4);
    SetLength(MetaBytes, MetaLen);
    if MetaLen > 0 then
      FS.ReadBuffer(MetaBytes[1], MetaLen);

    Data := GetJSON(MetaBytes);
    try
      Obj := Data as TJSONObject;
      FDecay := Obj.Get('decay', 0.65);
      FConfidence := Obj.Get('confidence', 0.10);
      FUseGraph := Obj.Get('use_graph', True);
      FUseHiddenLayers := Obj.Get('use_hidden_layers', True);
      FHiddenDim1 := Obj.Get('hidden_dim1', 96);
      FHiddenDim2 := Obj.Get('hidden_dim2', 48);
      FUseGELU := Obj.Get('use_gelu', False);

      FTokens.Clear;
      FTokenHash.Clear;
      TokArr := Obj.Arrays['tokens'];
      for I := 0 to TokArr.Count - 1 do
        EnsureToken(TokArr.Strings[I]);

      FeatArr := Obj.Arrays['features'];
      for I := 0 to FeatArr.Count - 1 do
      begin
        SubArr := FeatArr.Arrays[I];
        FKey := '';
        for J := 0 to SubArr.Count - 1 do
        begin
          if J > 0 then FKey := FKey + #9;
          FKey := FKey + SubArr.Strings[J];
        end;
        EnsureFeature(FKey, (SubArr.Count > 0) and ((SubArr.Strings[0] = 'stem') or (SubArr.Strings[0] = 'stem4')));
      end;
    finally
      Data.Free;
    end;

    FS.ReadBuffer(NFeatL, 4);
    SetLength(FSparseEdges, NFeatL);
    for I := 0 to Integer(NFeatL) - 1 do
    begin
      FS.ReadBuffer(RowCnt, 4);
      SetLength(FSparseEdges[I], RowCnt);
      if RowCnt = 0 then Continue;
      FS.ReadBuffer(Scale, SizeOf(Single));
      for J := 0 to Integer(RowCnt) - 1 do
      begin
        FS.ReadBuffer(TgtID, 4);
        FS.ReadBuffer(QByte, 1);
        FSparseEdges[I][J].TargetID := Integer(TgtID);
        FSparseEdges[I][J].Weight := QByte * Scale;
      end;
    end;

    FS.ReadBuffer(HasMLP, 4);
    if HasMLP = 1 then
    begin
      FS.ReadBuffer(H1L, 4);
      FS.ReadBuffer(H2L, 4);
      FS.ReadBuffer(NFeatL, 4);
      FS.ReadBuffer(NTokL, 4);
      FHiddenDim1 := Integer(H1L);
      FHiddenDim2 := Integer(H2L);
      SetLength(FW1, Integer(NFeatL) * FHiddenDim1);
      SetLength(FB1, FHiddenDim1);
      SetLength(FW2, FHiddenDim1 * FHiddenDim2);
      SetLength(FB2, FHiddenDim2);
      SetLength(FWOut, FHiddenDim2 * Integer(NTokL));
      SetLength(FBOut, Integer(NTokL));
      ReadQuantizedMatrix(FW1, Integer(NFeatL), FHiddenDim1);
      FS.ReadBuffer(FB1[0], FHiddenDim1 * SizeOf(Single));
      ReadQuantizedMatrix(FW2, FHiddenDim1, FHiddenDim2);
      FS.ReadBuffer(FB2[0], FHiddenDim2 * SizeOf(Single));
      ReadQuantizedMatrix(FWOut, FHiddenDim2, Integer(NTokL));
      FS.ReadBuffer(FBOut[0], Integer(NTokL) * SizeOf(Single));
    end;
  finally
    FS.Free;
  end;
end;

end.

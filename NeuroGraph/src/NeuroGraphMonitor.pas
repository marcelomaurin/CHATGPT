unit NeuroGraphMonitor;

{$mode objfpc}{$H+}
{$codepage utf8}

{ ============================================================================
  NeuroGraphMonitor — Monitor Visual em Tempo Real & Gerenciador de Checkpoints
  100% Free Pascal Nativo (LCL + Win32 GetSystemTimes + Windows PDH GPU)

  Exibe visualmente:
  - O que está sendo treinado (tarefa, item/documento atual, modo, rede alvo)
  - Uso real de CPU (%) e GPU (%) + histórico gráfico em tempo real (TPaintBox)
  - Quantidade de tokens de entrada e tokens de saída
  - Quantidade de documentos em treino e já treinados (+ barra visual)
  - Número total de etapas e etapas já processadas (+ barra visual)
  - Curva visual de Loss / Acurácia em tempo real (TPaintBox)
  - Controles de "Parar e Salvar Ponto (Checkpoint)" e "Retomar de Onde Parou"
  ============================================================================ }

interface

uses
  {$IFDEF MSWINDOWS}Windows, {$ENDIF}
  Classes, SysUtils, Math, Forms, Controls, Graphics, StdCtrls, ExtCtrls,
  ComCtrls, Dialogs, fpjson, jsonparser, NeuroGraphPaths;

type
  TNGMonitorState = record
    Status: string;            // 'parado', 'treinando', 'pausado', 'concluido', 'erro'
    TaskName: string;          // O que está sendo treinado
    CurrentItem: string;       // Documento / tópico / fase atual
    ModelPath: string;         // Rede alvo (.ngs)
    DatasetPath: string;       // Dataset / pasta de docs em treino
    Mode: string;              // 'com_grafo', 'sem_grafo', 'comparar', 'pretreino', 'pascal', 'continuo', 'topicos'
    DeviceName: string;        // 'CPU Multi-Thread', 'GPU OpenGL' ou 'Híbrido GPU + CPU'
    UsingGPU: Boolean;
    UsingCPU: Boolean;
    UseGraph: Boolean;
    GPUDispatches: QWord;
    InputTokens: Int64;
    OutputTokens: Int64;
    InputFeatures: Integer;
    OutputVocab: Integer;
    TotalDocs: Integer;
    ProcessedDocs: Integer;
    TotalSteps: Integer;
    ProcessedSteps: Integer;
    CurrentEpoch: Integer;
    TotalEpochs: Integer;
    Loss: Single;
    ValLoss: Single;
    TokenAccuracy: Single;
    ElapsedMs: QWord;
    CheckpointBinPath: string;
    CommandArgs: string;       // Args serializados (para retomada via Studio/CLI)
    UpdatedAt: string;
  end;

  { Coletor leve de uso real de CPU (GetSystemTimes) e GPU (Windows PDH GPU Engine) }
  TNGHardwareMonitor = class
  private
    {$IFDEF MSWINDOWS}
    FHasPrevCPU: Boolean;
    FPrevIdle, FPrevKernel, FPrevUser: UInt64;
    FPdhLib: HMODULE;
    FPdhQuery: Pointer;
    FPdhCounter: Pointer;
    FPdhReady: Boolean;
    FPdhRefreshTicks: Integer;
    {$ENDIF}
    FLastCPUPct: Single;
    FLastGPUPct: Single;
    {$IFDEF MSWINDOWS}
    procedure InitPdhGPU;
    procedure DonePdhGPU;
    procedure RefreshPdhQuery;
    {$ENDIF}
  public
    constructor Create;
    destructor Destroy; override;
    procedure ResetGPUSampling;
    function SampleCPU: Single;
    function SampleGPU(const AIsUsingGPU: Boolean; const ADeltaDispatches: QWord): Single;
    property LastCPUPct: Single read FLastCPUPct;
    property LastGPUPct: Single read FLastGPUPct;
  end;

  TNGHardwareModeChangedEvent = procedure(Sender: TObject; const AUseGPU, AUseCPU: Boolean) of object;

  { Painel visual completo para ser embutido na aba "Monitor de Treino" }
  TNGTrainingMonitorView = class(TWinControl)
  private
    FHwMon: TNGHardwareMonitor;
    FTimer: TTimer;
    FState: TNGMonitorState;
    FIsTraining: Boolean;
    FLiveHwSyncing: Boolean;
    FLastDispatches: QWord;
    FStartTick: QWord;
    FLastFeedKey: string;

    // Histórico circular para os gráficos visuais (últimos 60 pontos)
    FCPUHist: array[0..59] of Single;
    FGPUHist: array[0..59] of Single;
    FHwHistCount: Integer;

    FLossHist: array of Single;
    FAccHist: array of Single;

    // Cabeçalho + Ações (Parar & Salvar / Retomar / Salvar & Sair / Controle GPU+CPU ao vivo)
    FPnlTopActions: TPanel;
    FShapeStatus: TShape;
    FLblStatusBig: TLabel;
    FLblTarefaAtual: TLabel;
    FLblItemAtual: TLabel;
    FLblCheckpointInfo: TLabel;
    FBtnPararSalvar: TButton;
    FBtnRetomar: TButton;
    FBtnSalvarESair: TButton;
    FBtnLimparCheckpoint: TButton;

    // Controle ao vivo de GPU e CPU durante o treinamento
    FChkLiveGPU: TCheckBox;
    FChkLiveCPU: TCheckBox;
    FBtnLiveHybrid: TButton;
    FLblLiveHwHint: TLabel;

    // Cards Visuais de Métricas
    FPnlCards: TPanel;
    FLblValHardware: TLabel;
    FLblValCPU: TLabel;
    FBarCPU: TProgressBar;
    FLblValGPU: TLabel;
    FBarGPU: TProgressBar;

    FLblValTokIn: TLabel;
    FLblValTokInSub: TLabel;
    FLblValTokOut: TLabel;
    FLblValTokOutSub: TLabel;

    FLblValDocs: TLabel;
    FBarDocs: TProgressBar;
    FLblValEtapas: TLabel;
    FBarEtapas: TProgressBar;
    FLblValMetricas: TLabel;

    // Gráficos Visuais (CPU/GPU + Loss/Acurácia)
    FPnlCharts: TPanel;
    FPbHardware: TPaintBox;
    FPbLoss: TPaintBox;

    // Histórico / Feed ao vivo
    FPnlFeed: TPanel;
    FMemoFeed: TMemo;
    FBtnLimparFeed: TButton;

    FOnStopAndSave: TNotifyEvent;
    FOnResumeCheckpoint: TNotifyEvent;
    FOnClearCheckpoint: TNotifyEvent;
    FOnSaveAndExit: TNotifyEvent;
    FOnHardwareModeChanged: TNGHardwareModeChangedEvent;

    procedure BuildVisualLayout;
    procedure OnTimerTick(Sender: TObject);
    procedure OnPaintHardwareChart(Sender: TObject);
    procedure OnPaintLossChart(Sender: TObject);
    procedure OnBtnPararClick(Sender: TObject);
    procedure OnBtnRetomarClick(Sender: TObject);
    procedure OnBtnSalvarESairClick(Sender: TObject);
    procedure OnBtnLimparCkptClick(Sender: TObject);
    procedure OnBtnLimparFeedClick(Sender: TObject);
    procedure OnLiveHardwareToggle(Sender: TObject);
    procedure OnBtnLiveHybridClick(Sender: TObject);
    procedure RefreshVisualLabels;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure ResetForNewRun(const ATaskName, AModelPath, AMode, ADeviceName: string;
      const AUsingGPU, AUseGraph: Boolean; const ATotalDocs, ATotalEpochs, ATotalSteps: Integer;
      const AUsingCPU: Boolean = True);
    procedure SetHardwareToggles(const AUseGPU, AUseCPU: Boolean);
    procedure UpdateFromState(const AState: TNGMonitorState);
    function ApplyMonitorLine(const ALine: string): Boolean;
    procedure SetTrainingActive(const AActive: Boolean; const AFinalStatus: string = '');
    procedure RefreshCheckpointStatus;
    procedure AppendFeed(const AMsg: string);

    property State: TNGMonitorState read FState;
    property OnStopAndSave: TNotifyEvent read FOnStopAndSave write FOnStopAndSave;
    property OnResumeCheckpoint: TNotifyEvent read FOnResumeCheckpoint write FOnResumeCheckpoint;
    property OnClearCheckpoint: TNotifyEvent read FOnClearCheckpoint write FOnClearCheckpoint;
    property OnSaveAndExit: TNotifyEvent read FOnSaveAndExit write FOnSaveAndExit;
    property OnHardwareModeChanged: TNGHardwareModeChangedEvent read FOnHardwareModeChanged write FOnHardwareModeChanged;
  end;

function NGDefaultMonitorState: TNGMonitorState;
function NGCheckpointJSONPath: string;
function NGCheckpointBinPath: string;
function NGMonitorLiveJSONPath: string;
function NGMonitorStateToJSON(const AState: TNGMonitorState): string;
function NGMonitorStateFromJSON(const AJsonText: string; out AState: TNGMonitorState): Boolean;
procedure NGSaveCheckpointJSON(const AState: TNGMonitorState);
function NGLoadCheckpointJSON(out AState: TNGMonitorState): Boolean;
procedure NGClearCheckpointFiles;
function NGHasPendingCheckpoint(out AState: TNGMonitorState): Boolean;

implementation

{$IFDEF MSWINDOWS}
type
  TFileTime64 = record
    dwLowDateTime: DWORD;
    dwHighDateTime: DWORD;
  end;
  TGetSystemTimes = function(var lpIdleTime, lpKernelTime, lpUserTime: TFileTime64): BOOL; stdcall;

  TPDH_FMT_COUNTERVALUE = packed record
    CStatus: DWORD;
    case Integer of
      0: (longValue: LongInt);
      1: (doubleValue: Double);
      2: (largeValue: Int64);
  end;

  TPDH_FMT_COUNTERVALUE_ITEM_A = packed record
    szName: PAnsiChar;
    FmtValue: TPDH_FMT_COUNTERVALUE;
  end;
  PPDH_FMT_COUNTERVALUE_ITEM_A = ^TPDH_FMT_COUNTERVALUE_ITEM_A;

  TPdhOpenQueryA = function(szDataSource: PAnsiChar; dwUserData: PtrUInt; out phQuery: Pointer): LongInt; stdcall;
  TPdhAddEnglishCounterA = function(hQuery: Pointer; szFullCounterPath: PAnsiChar; dwUserData: PtrUInt; out phCounter: Pointer): LongInt; stdcall;
  TPdhCollectQueryData = function(hQuery: Pointer): LongInt; stdcall;
  TPdhGetFormattedCounterArrayA = function(hCounter: Pointer; dwFormat: DWORD; var lpdwBufferSize, lpdwItemCount: DWORD; ItemBuffer: Pointer): LongInt; stdcall;
  TPdhCloseQuery = function(hQuery: Pointer): LongInt; stdcall;

const
  PDH_FMT_DOUBLE = $00000200;
  PDH_MORE_DATA = LongInt($800007D2);

var
  p_GetSystemTimes: TGetSystemTimes = nil;
  p_PdhOpenQueryA: TPdhOpenQueryA = nil;
  p_PdhAddEnglishCounterA: TPdhAddEnglishCounterA = nil;
  p_PdhCollectQueryData: TPdhCollectQueryData = nil;
  p_PdhGetFormattedCounterArrayA: TPdhGetFormattedCounterArrayA = nil;
  p_PdhCloseQuery: TPdhCloseQuery = nil;

function FTToUInt64(const FT: TFileTime64): UInt64; inline;
begin
  Result := (UInt64(FT.dwHighDateTime) shl 32) or UInt64(FT.dwLowDateTime);
end;
{$ENDIF}

function NGDefaultMonitorState: TNGMonitorState;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.Status := 'parado';
  Result.TaskName := 'Aguardando início do treinamento';
  Result.CurrentItem := '-';
  Result.Mode := 'com_grafo';
  Result.DeviceName := 'CPU Multi-Thread';
  Result.UsingGPU := False;
  Result.UsingCPU := True;
  Result.UseGraph := True;
  Result.ValLoss := -1.0;
end;

function NGCheckpointJSONPath: string;
begin
  Result := NGPath('treino/dados/processados/treino_checkpoint.json');
end;

function NGCheckpointBinPath: string;
begin
  Result := NGPath('treino/dados/processados/treino_checkpoint.ngckpt');
end;

function NGMonitorLiveJSONPath: string;
begin
  Result := NGPath('treino/dados/processados/monitor_treino_live.json');
end;

function NGMonitorStateToJSON(const AState: TNGMonitorState): string;
var
  Obj: TJSONObject;
begin
  Obj := TJSONObject.Create;
  try
    Obj.Add('status', AState.Status);
    Obj.Add('task', AState.TaskName);
    Obj.Add('current_item', AState.CurrentItem);
    Obj.Add('model_path', AState.ModelPath);
    Obj.Add('dataset_path', AState.DatasetPath);
    Obj.Add('mode', AState.Mode);
    Obj.Add('device', AState.DeviceName);
    Obj.Add('using_gpu', AState.UsingGPU);
    Obj.Add('using_cpu', AState.UsingCPU);
    Obj.Add('use_graph', AState.UseGraph);
    Obj.Add('gpu_dispatches', Int64(AState.GPUDispatches));
    Obj.Add('input_tokens', AState.InputTokens);
    Obj.Add('output_tokens', AState.OutputTokens);
    Obj.Add('input_features', AState.InputFeatures);
    Obj.Add('output_vocab', AState.OutputVocab);
    Obj.Add('total_docs', AState.TotalDocs);
    Obj.Add('done_docs', AState.ProcessedDocs);
    Obj.Add('total_steps', AState.TotalSteps);
    Obj.Add('done_steps', AState.ProcessedSteps);
    Obj.Add('epoch', AState.CurrentEpoch);
    Obj.Add('total_epochs', AState.TotalEpochs);
    Obj.Add('loss', AState.Loss);
    Obj.Add('val_loss', AState.ValLoss);
    Obj.Add('acc', AState.TokenAccuracy);
    Obj.Add('elapsed_ms', Int64(AState.ElapsedMs));
    Obj.Add('checkpoint_bin', AState.CheckpointBinPath);
    Obj.Add('command_args', AState.CommandArgs);
    if AState.UpdatedAt <> '' then
      Obj.Add('updated_at', AState.UpdatedAt)
    else
      Obj.Add('updated_at', FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', Now));
    Result := Obj.AsJSON;
  finally
    Obj.Free;
  end;
end;

function NGMonitorStateFromJSON(const AJsonText: string; out AState: TNGMonitorState): Boolean;
var
  Data: TJSONData;
  Obj: TJSONObject;
begin
  Result := False;
  AState := NGDefaultMonitorState;
  if Trim(AJsonText) = '' then Exit;
  try
    Data := GetJSON(AJsonText);
    try
      if not (Data is TJSONObject) then Exit;
      Obj := TJSONObject(Data);
      AState.Status := Obj.Get('status', 'parado');
      AState.TaskName := Obj.Get('task', AState.TaskName);
      AState.CurrentItem := Obj.Get('current_item', '-');
      AState.ModelPath := Obj.Get('model_path', '');
      AState.DatasetPath := Obj.Get('dataset_path', '');
      AState.Mode := Obj.Get('mode', 'com_grafo');
      AState.DeviceName := Obj.Get('device', 'CPU Multi-Thread');
      AState.UsingGPU := Obj.Get('using_gpu', False);
      AState.UsingCPU := Obj.Get('using_cpu', not AState.UsingGPU);
      AState.UseGraph := Obj.Get('use_graph', True);
      AState.GPUDispatches := QWord(Max(Int64(0), Obj.Get('gpu_dispatches', Int64(0))));
      AState.InputTokens := Obj.Get('input_tokens', Int64(0));
      AState.OutputTokens := Obj.Get('output_tokens', Int64(0));
      AState.InputFeatures := Obj.Get('input_features', 0);
      AState.OutputVocab := Obj.Get('output_vocab', 0);
      AState.TotalDocs := Obj.Get('total_docs', 0);
      AState.ProcessedDocs := Obj.Get('done_docs', 0);
      AState.TotalSteps := Obj.Get('total_steps', 0);
      AState.ProcessedSteps := Obj.Get('done_steps', 0);
      AState.CurrentEpoch := Obj.Get('epoch', 0);
      AState.TotalEpochs := Obj.Get('total_epochs', 0);
      AState.Loss := Obj.Get('loss', 0.0);
      AState.ValLoss := Obj.Get('val_loss', -1.0);
      AState.TokenAccuracy := Obj.Get('acc', 0.0);
      AState.ElapsedMs := QWord(Max(Int64(0), Obj.Get('elapsed_ms', Int64(0))));
      AState.CheckpointBinPath := Obj.Get('checkpoint_bin', '');
      AState.CommandArgs := Obj.Get('command_args', '');
      AState.UpdatedAt := Obj.Get('updated_at', '');
      Result := True;
    finally
      Data.Free;
    end;
  except
    Result := False;
  end;
end;

procedure NGSaveCheckpointJSON(const AState: TNGMonitorState);
var
  SL: TStringList;
  P: string;
begin
  P := NGCheckpointJSONPath;
  ForceDirectories(ExtractFileDir(P));
  SL := TStringList.Create;
  try
    SL.Text := NGMonitorStateToJSON(AState);
    SL.SaveToFile(P);
  finally
    SL.Free;
  end;
end;

function NGLoadCheckpointJSON(out AState: TNGMonitorState): Boolean;
var
  SL: TStringList;
  P: string;
begin
  Result := False;
  AState := NGDefaultMonitorState;
  P := NGCheckpointJSONPath;
  if not FileExists(P) then Exit;
  SL := TStringList.Create;
  try
    try
      SL.LoadFromFile(P);
      Result := NGMonitorStateFromJSON(SL.Text, AState);
    except
      Result := False;
    end;
  finally
    SL.Free;
  end;
end;

procedure NGClearCheckpointFiles;
begin
  if FileExists(NGCheckpointJSONPath) then SysUtils.DeleteFile(NGCheckpointJSONPath);
  if FileExists(NGCheckpointBinPath) then SysUtils.DeleteFile(NGCheckpointBinPath);
end;

function NGHasPendingCheckpoint(out AState: TNGMonitorState): Boolean;
begin
  Result := NGLoadCheckpointJSON(AState) and SameText(AState.Status, 'pausado');
end;

{ ==================== TNGHardwareMonitor ==================== }

constructor TNGHardwareMonitor.Create;
{$IFDEF MSWINDOWS}
var
  K32: HMODULE;
{$ENDIF}
begin
  inherited Create;
  FLastCPUPct := 0.0;
  FLastGPUPct := 0.0;
  {$IFDEF MSWINDOWS}
  FHasPrevCPU := False;
  FPrevIdle := 0; FPrevKernel := 0; FPrevUser := 0;
  FPdhLib := 0;
  FPdhQuery := nil;
  FPdhCounter := nil;
  FPdhReady := False;
  FPdhRefreshTicks := 0;
  if not Assigned(p_GetSystemTimes) then
  begin
    K32 := GetModuleHandle('kernel32.dll');
    if K32 <> 0 then
      Pointer(p_GetSystemTimes) := GetProcAddress(K32, 'GetSystemTimes');
  end;
  SampleCPU;
  InitPdhGPU;
  {$ENDIF}
end;

destructor TNGHardwareMonitor.Destroy;
begin
  {$IFDEF MSWINDOWS}
  DonePdhGPU;
  {$ENDIF}
  inherited Destroy;
end;

{$IFDEF MSWINDOWS}
procedure TNGHardwareMonitor.InitPdhGPU;
begin
  try
    FPdhLib := LoadLibrary('pdh.dll');
    if FPdhLib = 0 then Exit;
    Pointer(p_PdhOpenQueryA) := GetProcAddress(FPdhLib, 'PdhOpenQueryA');
    Pointer(p_PdhAddEnglishCounterA) := GetProcAddress(FPdhLib, 'PdhAddEnglishCounterA');
    Pointer(p_PdhCollectQueryData) := GetProcAddress(FPdhLib, 'PdhCollectQueryData');
    Pointer(p_PdhGetFormattedCounterArrayA) := GetProcAddress(FPdhLib, 'PdhGetFormattedCounterArrayA');
    Pointer(p_PdhCloseQuery) := GetProcAddress(FPdhLib, 'PdhCloseQuery');

    if (not Assigned(p_PdhOpenQueryA)) or (not Assigned(p_PdhAddEnglishCounterA)) or
       (not Assigned(p_PdhCollectQueryData)) or (not Assigned(p_PdhGetFormattedCounterArrayA)) or
       (not Assigned(p_PdhCloseQuery)) then
      Exit;

    if p_PdhOpenQueryA(nil, 0, FPdhQuery) <> 0 then Exit;
    if p_PdhAddEnglishCounterA(FPdhQuery, '\GPU Engine(*)\Utilization Percentage', 0, FPdhCounter) <> 0 then
    begin
      p_PdhCloseQuery(FPdhQuery);
      FPdhQuery := nil;
      Exit;
    end;
    p_PdhCollectQueryData(FPdhQuery);
    FPdhReady := True;
  except
    FPdhReady := False;
  end;
end;

procedure TNGHardwareMonitor.DonePdhGPU;
begin
  if Assigned(p_PdhCloseQuery) and (FPdhQuery <> nil) then
  begin
    p_PdhCloseQuery(FPdhQuery);
    FPdhQuery := nil;
  end;
  FPdhCounter := nil;
  FPdhReady := False;
  if FPdhLib <> 0 then
  begin
    FreeLibrary(FPdhLib);
    FPdhLib := 0;
  end;
end;

procedure TNGHardwareMonitor.RefreshPdhQuery;
begin
  { No Windows PDH, wildcards (*) nao incluem novos PIDs criados depois de PdhAddEnglishCounterA.
    Reabrir a query captura processos filhos recem-criados (ex: neurograph_native.exe)! }
  if (FPdhLib = 0) or (not Assigned(p_PdhOpenQueryA)) or (not Assigned(p_PdhAddEnglishCounterA)) or
     (not Assigned(p_PdhCollectQueryData)) or (not Assigned(p_PdhCloseQuery)) then
    Exit;
  try
    if FPdhQuery <> nil then
    begin
      p_PdhCloseQuery(FPdhQuery);
      FPdhQuery := nil;
      FPdhCounter := nil;
    end;
    FPdhReady := False;
    if p_PdhOpenQueryA(nil, 0, FPdhQuery) <> 0 then Exit;
    if p_PdhAddEnglishCounterA(FPdhQuery, '\GPU Engine(*)\Utilization Percentage', 0, FPdhCounter) <> 0 then
    begin
      p_PdhCloseQuery(FPdhQuery);
      FPdhQuery := nil;
      Exit;
    end;
    p_PdhCollectQueryData(FPdhQuery);
    FPdhReady := True;
  except
    FPdhReady := False;
  end;
end;
{$ENDIF}

procedure TNGHardwareMonitor.ResetGPUSampling;
begin
  {$IFDEF MSWINDOWS}
  FPdhRefreshTicks := 0;
  RefreshPdhQuery;
  {$ENDIF}
end;

function TNGHardwareMonitor.SampleCPU: Single;
{$IFDEF MSWINDOWS}
var
  FTIdle, FTKernel, FTUser: TFileTime64;
  CurIdle, CurKernel, CurUser, DIdle, DTotal: UInt64;
{$ENDIF}
begin
  Result := FLastCPUPct;
  {$IFDEF MSWINDOWS}
  if not Assigned(p_GetSystemTimes) then Exit;
  if not p_GetSystemTimes(FTIdle, FTKernel, FTUser) then Exit;
  CurIdle := FTToUInt64(FTIdle);
  CurKernel := FTToUInt64(FTKernel);
  CurUser := FTToUInt64(FTUser);
  if FHasPrevCPU then
  begin
    DIdle := CurIdle - FPrevIdle;
    DTotal := (CurKernel - FPrevKernel) + (CurUser - FPrevUser);
    if DTotal > 0 then
      Result := EnsureRange(((DTotal - DIdle) * 100.0) / DTotal, 0.0, 100.0);
  end;
  FPrevIdle := CurIdle;
  FPrevKernel := CurKernel;
  FPrevUser := CurUser;
  FHasPrevCPU := True;
  {$ENDIF}
  FLastCPUPct := Result;
end;

function TNGHardwareMonitor.SampleGPU(const AIsUsingGPU: Boolean; const ADeltaDispatches: QWord): Single;
{$IFDEF MSWINDOWS}
var
  BufSize, ItemCount, I: DWORD;
  Status: LongInt;
  Buf: array of Byte;
  Items: PPDH_FMT_COUNTERVALUE_ITEM_A;
  Sum3D, SumComp, Val: Double;
  NameStr: string;
{$ENDIF}
begin
  Result := 0.0;
  {$IFDEF MSWINDOWS}
  Inc(FPdhRefreshTicks);
  if FPdhRefreshTicks >= 5 then
  begin
    FPdhRefreshTicks := 0;
    RefreshPdhQuery;
    Exit(FLastGPUPct); { Proximo tick de 1s coleta o delta completo incluindo novos PIDs }
  end;
  if FPdhReady and (FPdhQuery <> nil) and (FPdhCounter <> nil) then
  begin
    try
      if p_PdhCollectQueryData(FPdhQuery) = 0 then
      begin
        BufSize := 0;
        ItemCount := 0;
        Status := p_PdhGetFormattedCounterArrayA(FPdhCounter, PDH_FMT_DOUBLE, BufSize, ItemCount, nil);
        if (Status = PDH_MORE_DATA) and (BufSize > 0) then
        begin
          SetLength(Buf, BufSize);
          if p_PdhGetFormattedCounterArrayA(FPdhCounter, PDH_FMT_DOUBLE, BufSize, ItemCount, @Buf[0]) = 0 then
          begin
            Items := PPDH_FMT_COUNTERVALUE_ITEM_A(@Buf[0]);
            Sum3D := 0.0;
            SumComp := 0.0;
            for I := 0 to ItemCount - 1 do
            begin
              if Items[I].FmtValue.CStatus = 0 then
              begin
                Val := Items[I].FmtValue.doubleValue;
                if (Val > 0.0) and (Val <= 100.0) then
                begin
                  NameStr := LowerCase(string(Items[I].szName));
                  if Pos('engtype_compute', NameStr) > 0 then
                    SumComp := SumComp + Val
                  else if Pos('engtype_3d', NameStr) > 0 then
                    Sum3D := Sum3D + Val;
                end;
              end;
            end;
            Result := EnsureRange(Max(Sum3D, SumComp), 0.0, 100.0);
          end;
        end;
      end;
    except
      Result := 0.0;
    end;
  end;
  {$ENDIF}
  { Se PDH retornar 0 em drivers antigos enquanto GPU OpenGL está disparando shaders ativamente, estima pela taxa de dispatches }
  if (Result < 1.0) and AIsUsingGPU and (ADeltaDispatches > 0) then
    Result := EnsureRange(Min(98.0, 15.0 + Sqrt(ADeltaDispatches) * 3.5), 0.0, 100.0);
  FLastGPUPct := Result;
end;

{ ==================== TNGTrainingMonitorView ==================== }

constructor TNGTrainingMonitorView.Create(AOwner: TComponent);
var
  I: Integer;
begin
  inherited Create(AOwner);
  Align := alClient;
  FState := NGDefaultMonitorState;
  FIsTraining := False;
  FLastDispatches := 0;
  FStartTick := 0;
  FHwHistCount := 0;
  for I := 0 to 59 do
  begin
    FCPUHist[I] := 0.0;
    FGPUHist[I] := 0.0;
  end;
  FLossHist := nil;
  FAccHist := nil;

  FHwMon := TNGHardwareMonitor.Create;
  BuildVisualLayout;
  RefreshCheckpointStatus;

  FTimer := TTimer.Create(Self);
  FTimer.Interval := 1000;
  FTimer.Enabled := True;
  FTimer.OnTimer := @OnTimerTick;
end;

destructor TNGTrainingMonitorView.Destroy;
begin
  if Assigned(FTimer) then FTimer.Enabled := False;
  FreeAndNil(FHwMon);
  inherited Destroy;
end;

procedure TNGTrainingMonitorView.BuildVisualLayout;
var
  PnlCardHW, PnlCardTok, PnlCardProg: TPanel;
  PnlChartL, PnlChartR: TPanel;
  Lbl: TLabel;
begin
  // 1. FAIXA SUPERIOR: Status, O que está sendo treinado, Controles GPU/CPU ao vivo e Botões Parar/Retomar/Salvar e Sair
  FPnlTopActions := TPanel.Create(Self);
  FPnlTopActions.Parent := Self;
  FPnlTopActions.Align := alTop;
  FPnlTopActions.Height := 136;
  FPnlTopActions.BevelOuter := bvLowered;
  FPnlTopActions.Color := $00F7F9FC;

  FShapeStatus := TShape.Create(Self);
  FShapeStatus.Parent := FPnlTopActions;
  FShapeStatus.Shape := stCircle;
  FShapeStatus.SetBounds(14, 14, 16, 16);
  FShapeStatus.Brush.Color := $00999999;
  FShapeStatus.Pen.Color := $00555555;

  FLblStatusBig := TLabel.Create(Self);
  FLblStatusBig.Parent := FPnlTopActions;
  FLblStatusBig.SetBounds(36, 11, 260, 22);
  FLblStatusBig.Font.Size := 11;
  FLblStatusBig.Font.Style := [fsBold];
  FLblStatusBig.Font.Color := $00444444;
  FLblStatusBig.Caption := 'PARADO';

  FLblTarefaAtual := TLabel.Create(Self);
  FLblTarefaAtual.Parent := FPnlTopActions;
  FLblTarefaAtual.SetBounds(14, 35, 560, 20);
  FLblTarefaAtual.Font.Style := [fsBold];
  FLblTarefaAtual.Font.Color := clNavy;
  FLblTarefaAtual.Caption := 'Treinando: Aguardando início do treinamento';

  FLblItemAtual := TLabel.Create(Self);
  FLblItemAtual.Parent := FPnlTopActions;
  FLblItemAtual.SetBounds(14, 56, 560, 18);
  FLblItemAtual.Font.Color := $00333333;
  FLblItemAtual.Caption := 'Item / Documento atual: -';

  FLblCheckpointInfo := TLabel.Create(Self);
  FLblCheckpointInfo.Parent := FPnlTopActions;
  FLblCheckpointInfo.SetBounds(14, 76, 590, 18);
  FLblCheckpointInfo.Font.Style := [fsBold];
  FLblCheckpointInfo.Font.Color := $00006699;
  FLblCheckpointInfo.Caption := 'Ponto de Retomada (Checkpoint): nenhum ponto pausado.';

  // Controle de GPU e CPU EM TEMPO REAL (pode ligar/desligar a qualquer momento)
  FChkLiveGPU := TCheckBox.Create(Self);
  FChkLiveGPU.Parent := FPnlTopActions;
  FChkLiveGPU.SetBounds(14, 104, 170, 22);
  FChkLiveGPU.Caption := '🎮 Usar GPU (OpenGL)';
  FChkLiveGPU.Font.Style := [fsBold];
  FChkLiveGPU.Checked := False;
  FChkLiveGPU.OnClick := @OnLiveHardwareToggle;

  FChkLiveCPU := TCheckBox.Create(Self);
  FChkLiveCPU.Parent := FPnlTopActions;
  FChkLiveCPU.SetBounds(190, 104, 195, 22);
  FChkLiveCPU.Caption := '💻 Usar CPU (Multi-Thread)';
  FChkLiveCPU.Font.Style := [fsBold];
  FChkLiveCPU.Checked := True;
  FChkLiveCPU.OnClick := @OnLiveHardwareToggle;

  FBtnLiveHybrid := TButton.Create(Self);
  FBtnLiveHybrid.Parent := FPnlTopActions;
  FBtnLiveHybrid.SetBounds(390, 100, 185, 27);
  FBtnLiveHybrid.Caption := '⚡ Usar Tudo (GPU + CPU)';
  FBtnLiveHybrid.Font.Style := [fsBold];
  FBtnLiveHybrid.OnClick := @OnBtnLiveHybridClick;

  FLblLiveHwHint := TLabel.Create(Self);
  FLblLiveHwHint.Parent := FPnlTopActions;
  FLblLiveHwHint.SetBounds(585, 106, 445, 18);
  FLblLiveHwHint.Font.Color := $00555555;
  FLblLiveHwHint.Caption := 'Troca GPU/CPU aplica AO VIVO! Desmarcar ambos pausa e salva ponto.';

  FBtnPararSalvar := TButton.Create(Self);
  FBtnPararSalvar.Parent := FPnlTopActions;
  FBtnPararSalvar.Caption := '⏸️ Pausar e Salvar';
  FBtnPararSalvar.SetBounds(590, 10, 145, 36);
  FBtnPararSalvar.Anchors := [akTop, akRight];
  FBtnPararSalvar.Font.Style := [fsBold];
  FBtnPararSalvar.Enabled := False;
  FBtnPararSalvar.OnClick := @OnBtnPararClick;

  FBtnRetomar := TButton.Create(Self);
  FBtnRetomar.Parent := FPnlTopActions;
  FBtnRetomar.Caption := '▶️ Retomar Ponto';
  FBtnRetomar.SetBounds(740, 10, 145, 36);
  FBtnRetomar.Anchors := [akTop, akRight];
  FBtnRetomar.Font.Style := [fsBold];
  FBtnRetomar.Enabled := False;
  FBtnRetomar.OnClick := @OnBtnRetomarClick;

  FBtnSalvarESair := TButton.Create(Self);
  FBtnSalvarESair.Parent := FPnlTopActions;
  FBtnSalvarESair.Caption := '🚪 Salvar e Sair';
  FBtnSalvarESair.SetBounds(890, 10, 136, 36);
  FBtnSalvarESair.Anchors := [akTop, akRight];
  FBtnSalvarESair.Font.Style := [fsBold];
  FBtnSalvarESair.OnClick := @OnBtnSalvarESairClick;

  FBtnLimparCheckpoint := TButton.Create(Self);
  FBtnLimparCheckpoint.Parent := FPnlTopActions;
  FBtnLimparCheckpoint.Caption := '🗑️ Limpar Ponto Salvo';
  FBtnLimparCheckpoint.SetBounds(740, 52, 286, 26);
  FBtnLimparCheckpoint.Anchors := [akTop, akRight];
  FBtnLimparCheckpoint.Enabled := False;
  FBtnLimparCheckpoint.OnClick := @OnBtnLimparCkptClick;

  // 2. CARDS VISUAIS: Hardware (CPU/GPU) | Tokens (Entrada/Saída) | Documentos & Etapas
  FPnlCards := TPanel.Create(Self);
  FPnlCards.Parent := Self;
  FPnlCards.Align := alTop;
  FPnlCards.Height := 134;
  FPnlCards.BevelOuter := bvNone;

  // Card 1: Hardware CPU / GPU
  PnlCardHW := TPanel.Create(Self);
  PnlCardHW.Parent := FPnlCards;
  PnlCardHW.Align := alLeft;
  PnlCardHW.Width := 320;
  PnlCardHW.BorderSpacing.Around := 4;
  PnlCardHW.BevelOuter := bvLowered;
  PnlCardHW.Color := clWhite;

  Lbl := TLabel.Create(Self);
  Lbl.Parent := PnlCardHW;
  Lbl.SetBounds(10, 6, 295, 18);
  Lbl.Caption := '⚡ Hardware de Treinamento (CPU / GPU)';
  Lbl.Font.Style := [fsBold];

  FLblValHardware := TLabel.Create(Self);
  FLblValHardware.Parent := PnlCardHW;
  FLblValHardware.SetBounds(10, 26, 298, 18);
  FLblValHardware.Font.Color := $00006600;
  FLblValHardware.Font.Style := [fsBold];
  FLblValHardware.Caption := 'Modo: CPU Multi-Thread';

  FLblValCPU := TLabel.Create(Self);
  FLblValCPU.Parent := PnlCardHW;
  FLblValCPU.SetBounds(10, 48, 298, 16);
  FLblValCPU.Caption := 'Uso CPU: 0,0%';

  FBarCPU := TProgressBar.Create(Self);
  FBarCPU.Parent := PnlCardHW;
  FBarCPU.SetBounds(10, 65, 296, 14);
  FBarCPU.Min := 0;
  FBarCPU.Max := 100;

  FLblValGPU := TLabel.Create(Self);
  FLblValGPU.Parent := PnlCardHW;
  FLblValGPU.SetBounds(10, 84, 298, 16);
  FLblValGPU.Caption := 'Uso GPU: 0,0% | Dispatches: 0';

  FBarGPU := TProgressBar.Create(Self);
  FBarGPU.Parent := PnlCardHW;
  FBarGPU.SetBounds(10, 102, 296, 14);
  FBarGPU.Min := 0;
  FBarGPU.Max := 100;

  // Card 2: Tokens de Entrada & Saída
  PnlCardTok := TPanel.Create(Self);
  PnlCardTok.Parent := FPnlCards;
  PnlCardTok.Align := alLeft;
  PnlCardTok.Width := 285;
  PnlCardTok.BorderSpacing.Around := 4;
  PnlCardTok.BevelOuter := bvLowered;
  PnlCardTok.Color := clWhite;

  Lbl := TLabel.Create(Self);
  Lbl.Parent := PnlCardTok;
  Lbl.SetBounds(10, 6, 265, 18);
  Lbl.Caption := '🔤 Tokens (Entrada vs. Saída)';
  Lbl.Font.Style := [fsBold];

  Lbl := TLabel.Create(Self);
  Lbl.Parent := PnlCardTok;
  Lbl.SetBounds(10, 28, 140, 16);
  Lbl.Caption := 'Tokens de Entrada:';
  Lbl.Font.Color := clGray;

  FLblValTokIn := TLabel.Create(Self);
  FLblValTokIn.Parent := PnlCardTok;
  FLblValTokIn.SetBounds(10, 44, 265, 22);
  FLblValTokIn.Font.Size := 12;
  FLblValTokIn.Font.Style := [fsBold];
  FLblValTokIn.Font.Color := $00AA5500;
  FLblValTokIn.Caption := '0';

  FLblValTokInSub := TLabel.Create(Self);
  FLblValTokInSub.Parent := PnlCardTok;
  FLblValTokInSub.SetBounds(145, 48, 130, 16);
  FLblValTokInSub.Font.Color := clGray;
  FLblValTokInSub.Caption := '(Features: 0)';

  Lbl := TLabel.Create(Self);
  Lbl.Parent := PnlCardTok;
  Lbl.SetBounds(10, 74, 140, 16);
  Lbl.Caption := 'Tokens de Saída:';
  Lbl.Font.Color := clGray;

  FLblValTokOut := TLabel.Create(Self);
  FLblValTokOut.Parent := PnlCardTok;
  FLblValTokOut.SetBounds(10, 90, 265, 22);
  FLblValTokOut.Font.Size := 12;
  FLblValTokOut.Font.Style := [fsBold];
  FLblValTokOut.Font.Color := $00007700;
  FLblValTokOut.Caption := '0';

  FLblValTokOutSub := TLabel.Create(Self);
  FLblValTokOutSub.Parent := PnlCardTok;
  FLblValTokOutSub.SetBounds(145, 94, 130, 16);
  FLblValTokOutSub.Font.Color := clGray;
  FLblValTokOutSub.Caption := '(Vocab: 0)';

  // Card 3: Documentos & Etapas
  PnlCardProg := TPanel.Create(Self);
  PnlCardProg.Parent := FPnlCards;
  PnlCardProg.Align := alClient;
  PnlCardProg.BorderSpacing.Around := 4;
  PnlCardProg.BevelOuter := bvLowered;
  PnlCardProg.Color := clWhite;

  Lbl := TLabel.Create(Self);
  Lbl.Parent := PnlCardProg;
  Lbl.SetBounds(10, 6, 380, 18);
  Lbl.Caption := '📚 Documentos & Etapas de Treinamento';
  Lbl.Font.Style := [fsBold];

  FLblValDocs := TLabel.Create(Self);
  FLblValDocs.Parent := PnlCardProg;
  FLblValDocs.SetBounds(10, 28, 390, 18);
  FLblValDocs.Font.Style := [fsBold];
  FLblValDocs.Caption := 'Documentos treinados: 0 / 0 (0,0%)';

  FBarDocs := TProgressBar.Create(Self);
  FBarDocs.Parent := PnlCardProg;
  FBarDocs.SetBounds(10, 47, 380, 15);
  FBarDocs.Anchors := [akTop, akLeft, akRight];
  FBarDocs.Min := 0;
  FBarDocs.Max := 1000;

  FLblValEtapas := TLabel.Create(Self);
  FLblValEtapas.Parent := PnlCardProg;
  FLblValEtapas.SetBounds(10, 68, 390, 18);
  FLblValEtapas.Font.Style := [fsBold];
  FLblValEtapas.Caption := 'Etapas processadas: 0 / 0  |  Época: 0 / 0 (0,0%)';

  FBarEtapas := TProgressBar.Create(Self);
  FBarEtapas.Parent := PnlCardProg;
  FBarEtapas.SetBounds(10, 87, 380, 15);
  FBarEtapas.Anchors := [akTop, akLeft, akRight];
  FBarEtapas.Min := 0;
  FBarEtapas.Max := 1000;

  FLblValMetricas := TLabel.Create(Self);
  FLblValMetricas.Parent := PnlCardProg;
  FLblValMetricas.SetBounds(10, 106, 390, 16);
  FLblValMetricas.Font.Color := clNavy;
  FLblValMetricas.Caption := 'Loss: -  |  Val Loss: -  |  Acurácia: -  |  Tempo: 00:00';

  // 3. GRÁFICOS VISUAIS EM TEMPO REAL (CPU/GPU % à esquerda | Loss/Acurácia à direita)
  FPnlCharts := TPanel.Create(Self);
  FPnlCharts.Parent := Self;
  FPnlCharts.Align := alTop;
  FPnlCharts.Height := 128;
  FPnlCharts.BevelOuter := bvNone;

  PnlChartL := TPanel.Create(Self);
  PnlChartL.Parent := FPnlCharts;
  PnlChartL.Align := alLeft;
  PnlChartL.Width := 490;
  PnlChartL.BorderSpacing.Around := 4;
  PnlChartL.BevelOuter := bvLowered;
  PnlChartL.Color := $001E1E1E;

  FPbHardware := TPaintBox.Create(Self);
  FPbHardware.Parent := PnlChartL;
  FPbHardware.Align := alClient;
  FPbHardware.OnPaint := @OnPaintHardwareChart;

  PnlChartR := TPanel.Create(Self);
  PnlChartR.Parent := FPnlCharts;
  PnlChartR.Align := alClient;
  PnlChartR.BorderSpacing.Around := 4;
  PnlChartR.BevelOuter := bvLowered;
  PnlChartR.Color := $001E1E1E;

  FPbLoss := TPaintBox.Create(Self);
  FPbLoss.Parent := PnlChartR;
  FPbLoss.Align := alClient;
  FPbLoss.OnPaint := @OnPaintLossChart;

  // 4. FEED AO VIVO DE DOCUMENTOS / ETAPAS
  FPnlFeed := TPanel.Create(Self);
  FPnlFeed.Parent := Self;
  FPnlFeed.Align := alClient;
  FPnlFeed.BevelOuter := bvNone;

  FBtnLimparFeed := TButton.Create(Self);
  FBtnLimparFeed.Parent := FPnlFeed;
  FBtnLimparFeed.Caption := 'Limpar Histórico Visual';
  FBtnLimparFeed.Align := alBottom;
  FBtnLimparFeed.Height := 24;
  FBtnLimparFeed.OnClick := @OnBtnLimparFeedClick;

  FMemoFeed := TMemo.Create(Self);
  FMemoFeed.Parent := FPnlFeed;
  FMemoFeed.Align := alClient;
  FMemoFeed.ReadOnly := True;
  FMemoFeed.ScrollBars := ssVertical;
  FMemoFeed.Font.Name := 'Consolas';
  FMemoFeed.Font.Size := 9;
  FMemoFeed.Color := $00FAFAFA;
  FMemoFeed.Lines.Add('Monitor visual pronto. Inicie qualquer treinamento ou retome de um checkpoint salvo.');
end;

procedure TNGTrainingMonitorView.OnTimerTick(Sender: TObject);
var
  CpuVal, GpuVal: Single;
  DeltaDisp: QWord;
  I: Integer;
begin
  CpuVal := FHwMon.SampleCPU;
  if FState.GPUDispatches >= FLastDispatches then
    DeltaDisp := FState.GPUDispatches - FLastDispatches
  else
    DeltaDisp := 0;
  FLastDispatches := FState.GPUDispatches;
  GpuVal := FHwMon.SampleGPU(FIsTraining and FState.UsingGPU, DeltaDisp);

  if FHwHistCount < 60 then
  begin
    FCPUHist[FHwHistCount] := CpuVal;
    FGPUHist[FHwHistCount] := GpuVal;
    Inc(FHwHistCount);
  end
  else
  begin
    for I := 0 to 58 do
    begin
      FCPUHist[I] := FCPUHist[I + 1];
      FGPUHist[I] := FGPUHist[I + 1];
    end;
    FCPUHist[59] := CpuVal;
    FGPUHist[59] := GpuVal;
  end;

  if FIsTraining and (FStartTick > 0) then
    FState.ElapsedMs := GetTickCount64 - FStartTick;

  FLblValCPU.Caption := Format('Uso CPU: %.1f%%', [CpuVal]);
  FBarCPU.Position := Round(CpuVal);
  FLblValGPU.Caption := Format('Uso GPU: %.1f%% | Dispatches OpenGL: %d', [GpuVal, FState.GPUDispatches]);
  FBarGPU.Position := Round(GpuVal);

  if Assigned(FPbHardware) then FPbHardware.Invalidate;
  if FIsTraining then RefreshVisualLabels;
end;

procedure TNGTrainingMonitorView.OnPaintHardwareChart(Sender: TObject);
var
  C: TCanvas;
  W, H, I, X, Y, PrevX, PrevY: Integer;
begin
  C := FPbHardware.Canvas;
  W := FPbHardware.Width;
  H := FPbHardware.Height;

  C.Brush.Color := $00201C18;
  C.FillRect(0, 0, W, H);

  // Grade horizontal 25 / 50 / 75%
  C.Pen.Color := $00383838;
  C.Pen.Style := psDot;
  for I := 1 to 3 do
  begin
    Y := 22 + ((H - 28) * I) div 4;
    C.Line(6, Y, W - 6, Y);
  end;
  C.Pen.Style := psSolid;

  // Legenda
  C.Font.Name := 'Segoe UI';
  C.Font.Size := 8;
  C.Font.Style := [fsBold];
  C.Font.Color := clWhite;
  C.TextOut(8, 3, 'Uso em Tempo Real (60s):');
  C.Font.Color := $00FFB040;
  C.TextOut(165, 3, Format('■ CPU %.0f%%', [FHwMon.LastCPUPct]));
  C.Font.Color := $0055EE55;
  C.TextOut(255, 3, Format('■ GPU %.0f%%', [FHwMon.LastGPUPct]));

  if FHwHistCount < 2 then Exit;

  // Linha CPU (azul/ciano)
  C.Pen.Color := $00FFB040;
  C.Pen.Width := 2;
  PrevX := 8;
  PrevY := H - 6 - Round((FCPUHist[0] / 100.0) * (H - 30));
  for I := 1 to FHwHistCount - 1 do
  begin
    X := 8 + Round((I / 59.0) * (W - 16));
    Y := H - 6 - Round((FCPUHist[I] / 100.0) * (H - 30));
    C.Line(PrevX, PrevY, X, Y);
    PrevX := X; PrevY := Y;
  end;

  // Linha GPU (verde vibrante)
  C.Pen.Color := $0055EE55;
  C.Pen.Width := 2;
  PrevX := 8;
  PrevY := H - 6 - Round((FGPUHist[0] / 100.0) * (H - 30));
  for I := 1 to FHwHistCount - 1 do
  begin
    X := 8 + Round((I / 59.0) * (W - 16));
    Y := H - 6 - Round((FGPUHist[I] / 100.0) * (H - 30));
    C.Line(PrevX, PrevY, X, Y);
    PrevX := X; PrevY := Y;
  end;
  C.Pen.Width := 1;
end;

procedure TNGTrainingMonitorView.OnPaintLossChart(Sender: TObject);
var
  C: TCanvas;
  W, H, N, I, X, Y, PrevX, PrevY: Integer;
  MaxLoss: Single;
begin
  C := FPbLoss.Canvas;
  W := FPbLoss.Width;
  H := FPbLoss.Height;

  C.Brush.Color := $00201C18;
  C.FillRect(0, 0, W, H);

  C.Pen.Color := $00383838;
  C.Pen.Style := psDot;
  for I := 1 to 3 do
  begin
    Y := 22 + ((H - 28) * I) div 4;
    C.Line(6, Y, W - 6, Y);
  end;
  C.Pen.Style := psSolid;

  C.Font.Name := 'Segoe UI';
  C.Font.Size := 8;
  C.Font.Style := [fsBold];
  C.Font.Color := clWhite;
  C.TextOut(8, 3, 'Convergência:');
  C.Font.Color := $006699FF;
  C.TextOut(100, 3, Format('■ Loss %.3f', [FState.Loss]));
  C.Font.Color := $0055EEAA;
  C.TextOut(190, 3, Format('■ Acurácia %.1f%%', [FState.TokenAccuracy * 100.0]));

  N := Length(FLossHist);
  if N < 2 then
  begin
    C.Font.Style := [];
    C.Font.Color := clSilver;
    C.TextOut(12, H div 2, 'Aguardando pontos de etapas / épocas...');
    Exit;
  end;

  MaxLoss := 0.5;
  for I := 0 to N - 1 do
    if FLossHist[I] > MaxLoss then MaxLoss := FLossHist[I];

  // Curva Loss (laranja)
  C.Pen.Color := $006699FF;
  C.Pen.Width := 2;
  PrevX := 8;
  PrevY := H - 6 - Round((FLossHist[0] / MaxLoss) * (H - 30));
  for I := 1 to N - 1 do
  begin
    X := 8 + Round((I / Max(1, N - 1)) * (W - 16));
    Y := H - 6 - Round((FLossHist[I] / MaxLoss) * (H - 30));
    C.Line(PrevX, PrevY, X, Y);
    PrevX := X; PrevY := Y;
  end;

  // Curva Acurácia (verde-água, 0..1)
  C.Pen.Color := $0055EEAA;
  C.Pen.Width := 2;
  PrevX := 8;
  PrevY := H - 6 - Round(EnsureRange(FAccHist[0], 0.0, 1.0) * (H - 30));
  for I := 1 to N - 1 do
  begin
    X := 8 + Round((I / Max(1, N - 1)) * (W - 16));
    Y := H - 6 - Round(EnsureRange(FAccHist[I], 0.0, 1.0) * (H - 30));
    C.Line(PrevX, PrevY, X, Y);
    PrevX := X; PrevY := Y;
  end;
  C.Pen.Width := 1;
end;

procedure TNGTrainingMonitorView.OnBtnPararClick(Sender: TObject);
begin
  if Assigned(FOnStopAndSave) then FOnStopAndSave(Self);
end;

procedure TNGTrainingMonitorView.OnBtnRetomarClick(Sender: TObject);
begin
  if Assigned(FOnResumeCheckpoint) then FOnResumeCheckpoint(Self);
end;

procedure TNGTrainingMonitorView.OnBtnSalvarESairClick(Sender: TObject);
begin
  if Assigned(FOnSaveAndExit) then FOnSaveAndExit(Self);
end;

procedure TNGTrainingMonitorView.OnLiveHardwareToggle(Sender: TObject);
var
  UseG, UseC: Boolean;
begin
  if FLiveHwSyncing then Exit;
  UseG := FChkLiveGPU.Checked;
  UseC := FChkLiveCPU.Checked;
  FState.UsingGPU := UseG;
  FState.UsingCPU := UseC;
  if UseG and UseC then
    FState.DeviceName := 'Híbrido — GPU (OpenGL) + CPU (Usar Tudo)'
  else if UseG then
    FState.DeviceName := 'Placa Gráfica — GPU (OpenGL 4.3+)'
  else if UseC then
    FState.DeviceName := 'CPU (Processador Multi-Thread)'
  else
    FState.DeviceName := 'Pausando (GPU e CPU desativados)';

  AppendFeed(Format('[HARDWARE AO VIVO] GPU=%s | CPU=%s -> %s',
    [BoolToStr(UseG, 'ON', 'OFF'), BoolToStr(UseC, 'ON', 'OFF'), FState.DeviceName]));
  RefreshVisualLabels;

  if Assigned(FOnHardwareModeChanged) then
    FOnHardwareModeChanged(Self, UseG, UseC);

  if (not UseG) and (not UseC) and FIsTraining then
  begin
    AppendFeed('[HARDWARE AO VIVO] GPU e CPU desligados -> Pausando e salvando checkpoint...');
    if Assigned(FOnStopAndSave) then FOnStopAndSave(Self);
  end;
end;

procedure TNGTrainingMonitorView.OnBtnLiveHybridClick(Sender: TObject);
begin
  FLiveHwSyncing := True;
  try
    FChkLiveGPU.Checked := True;
    FChkLiveCPU.Checked := True;
  finally
    FLiveHwSyncing := False;
  end;
  OnLiveHardwareToggle(Self);
end;

procedure TNGTrainingMonitorView.SetHardwareToggles(const AUseGPU, AUseCPU: Boolean);
begin
  FLiveHwSyncing := True;
  try
    if Assigned(FChkLiveGPU) then FChkLiveGPU.Checked := AUseGPU;
    if Assigned(FChkLiveCPU) then FChkLiveCPU.Checked := AUseCPU;
    FState.UsingGPU := AUseGPU;
    FState.UsingCPU := AUseCPU;
    if AUseGPU and AUseCPU then
      FState.DeviceName := 'Híbrido — GPU (OpenGL) + CPU (Usar Tudo)'
    else if AUseGPU then
      FState.DeviceName := 'Placa Gráfica — GPU (OpenGL 4.3+)'
    else if AUseCPU then
      FState.DeviceName := 'CPU (Processador Multi-Thread)'
    else
      FState.DeviceName := 'Pausado (GPU e CPU desativados)';
  finally
    FLiveHwSyncing := False;
  end;
  RefreshVisualLabels;
end;

procedure TNGTrainingMonitorView.OnBtnLimparCkptClick(Sender: TObject);
begin
  NGClearCheckpointFiles;
  RefreshCheckpointStatus;
  AppendFeed('[CHECKPOINT] Ponto salvo descartado.');
  if Assigned(FOnClearCheckpoint) then FOnClearCheckpoint(Self);
end;

procedure TNGTrainingMonitorView.OnBtnLimparFeedClick(Sender: TObject);
begin
  FMemoFeed.Clear;
end;

procedure TNGTrainingMonitorView.RefreshVisualLabels;
var
  DocPct, StepPct: Double;
  SecTot, MinPart, SecPart: Integer;
  ValTxt: string;
begin
  if SameText(FState.Status, 'treinando') then
  begin
    FShapeStatus.Brush.Color := $0000BB00;
    FLblStatusBig.Font.Color := $00007700;
    FLblStatusBig.Caption := 'TREINANDO AO VIVO';
  end
  else if SameText(FState.Status, 'pausado') then
  begin
    FShapeStatus.Brush.Color := $000099FF;
    FLblStatusBig.Font.Color := $000066CC;
    FLblStatusBig.Caption := 'PAUSADO (CHECKPOINT SALVO)';
  end
  else if SameText(FState.Status, 'concluido') then
  begin
    FShapeStatus.Brush.Color := $00CC6600;
    FLblStatusBig.Font.Color := clNavy;
    FLblStatusBig.Caption := 'CONCLUÍDO';
  end
  else
  begin
    FShapeStatus.Brush.Color := $00999999;
    FLblStatusBig.Font.Color := $00444444;
    FLblStatusBig.Caption := 'PARADO';
  end;

  FLblTarefaAtual.Caption := Format('Treinando: %s  [%s | Grafo: %s]',
    [FState.TaskName, FState.Mode, BoolToStr(FState.UseGraph, 'SIM', 'NÃO')]);
  FLblItemAtual.Caption := Format('Item / Documento atual: %s  |  Rede: %s',
    [FState.CurrentItem, ExtractFileName(FState.ModelPath)]);

  if FState.UsingGPU and FState.UsingCPU then
  begin
    FLblValHardware.Font.Color := $000066CC;
    FLblValHardware.Caption := '⚡ ' + FState.DeviceName;
  end
  else if FState.UsingGPU then
  begin
    FLblValHardware.Font.Color := $00007700;
    FLblValHardware.Caption := '🎮 ' + FState.DeviceName;
  end
  else if FState.UsingCPU then
  begin
    FLblValHardware.Font.Color := clNavy;
    FLblValHardware.Caption := '💻 ' + FState.DeviceName;
  end
  else
  begin
    FLblValHardware.Font.Color := $000000AA;
    FLblValHardware.Caption := '⏸️ ' + FState.DeviceName;
  end;

  FLblValTokIn.Caption := FormatFloat('#,##0', FState.InputTokens);
  FLblValTokInSub.Caption := Format('(Features: %d)', [FState.InputFeatures]);
  FLblValTokOut.Caption := FormatFloat('#,##0', FState.OutputTokens);
  FLblValTokOutSub.Caption := Format('(Vocab: %d)', [FState.OutputVocab]);

  if FState.TotalDocs > 0 then
    DocPct := EnsureRange((FState.ProcessedDocs * 100.0) / FState.TotalDocs, 0.0, 100.0)
  else
    DocPct := 0.0;
  FLblValDocs.Caption := Format('Documentos: %d treinados de %d (%.1f%%)',
    [FState.ProcessedDocs, FState.TotalDocs, DocPct]);
  FBarDocs.Position := Round(DocPct * 10.0);

  if FState.TotalSteps > 0 then
    StepPct := EnsureRange((FState.ProcessedSteps * 100.0) / FState.TotalSteps, 0.0, 100.0)
  else if FState.TotalEpochs > 0 then
    StepPct := EnsureRange((FState.CurrentEpoch * 100.0) / FState.TotalEpochs, 0.0, 100.0)
  else
    StepPct := 0.0;
  FLblValEtapas.Caption := Format('Etapas: %d / %d  |  Época: %d / %d (%.1f%%)',
    [FState.ProcessedSteps, FState.TotalSteps, FState.CurrentEpoch, FState.TotalEpochs, StepPct]);
  FBarEtapas.Position := Round(StepPct * 10.0);

  SecTot := Integer(FState.ElapsedMs div 1000);
  MinPart := SecTot div 60;
  SecPart := SecTot mod 60;
  if FState.ValLoss >= 0.0 then
    ValTxt := Format('%.4f', [FState.ValLoss])
  else
    ValTxt := '-';
  FLblValMetricas.Caption := Format('Loss: %.4f  |  Val Loss: %s  |  Acurácia: %.1f%%  |  Tempo: %.2d:%.2d',
    [FState.Loss, ValTxt, FState.TokenAccuracy * 100.0, MinPart, SecPart]);

  FBtnPararSalvar.Enabled := FIsTraining;
end;

procedure TNGTrainingMonitorView.ResetForNewRun(const ATaskName, AModelPath, AMode, ADeviceName: string;
  const AUsingGPU, AUseGraph: Boolean; const ATotalDocs, ATotalEpochs, ATotalSteps: Integer;
  const AUsingCPU: Boolean = True);
begin
  FState := NGDefaultMonitorState;
  FState.Status := 'treinando';
  FState.TaskName := ATaskName;
  FState.ModelPath := AModelPath;
  FState.Mode := AMode;
  FState.DeviceName := ADeviceName;
  FState.UsingGPU := AUsingGPU;
  FState.UsingCPU := AUsingCPU;
  FState.UseGraph := AUseGraph;
  FState.TotalDocs := ATotalDocs;
  FState.TotalEpochs := ATotalEpochs;
  FState.TotalSteps := ATotalSteps;
  FLastDispatches := 0;
  FStartTick := GetTickCount64;
  FLastFeedKey := '';
  SetLength(FLossHist, 0);
  SetLength(FAccHist, 0);
  FIsTraining := True;
  FBtnPararSalvar.Enabled := True;
  FBtnRetomar.Enabled := False;
  FLiveHwSyncing := True;
  try
    if Assigned(FChkLiveGPU) then FChkLiveGPU.Checked := AUsingGPU;
    if Assigned(FChkLiveCPU) then FChkLiveCPU.Checked := AUsingCPU;
  finally
    FLiveHwSyncing := False;
  end;
  if Assigned(FHwMon) then FHwMon.ResetGPUSampling;
  RefreshVisualLabels;
  if Assigned(FPbLoss) then FPbLoss.Invalidate;
  AppendFeed(Format('=== INÍCIO: %s | %s | Docs=%d | Etapas=%d ===',
    [ATaskName, ADeviceName, ATotalDocs, ATotalSteps]));
end;

procedure TNGTrainingMonitorView.UpdateFromState(const AState: TNGMonitorState);
var
  N: Integer;
  FeedKey: string;
begin
  if AState.TaskName <> '' then FState.TaskName := AState.TaskName;
  if AState.CurrentItem <> '' then FState.CurrentItem := AState.CurrentItem;
  if AState.ModelPath <> '' then FState.ModelPath := AState.ModelPath;
  if AState.DatasetPath <> '' then FState.DatasetPath := AState.DatasetPath;
  if AState.Mode <> '' then FState.Mode := AState.Mode;
  if AState.DeviceName <> '' then FState.DeviceName := AState.DeviceName;
  if AState.Status <> '' then FState.Status := AState.Status;

  FState.UsingGPU := AState.UsingGPU;
  FState.UsingCPU := AState.UsingCPU;
  FState.UseGraph := AState.UseGraph;
  if AState.GPUDispatches > 0 then FState.GPUDispatches := AState.GPUDispatches;
  if AState.InputTokens > 0 then FState.InputTokens := AState.InputTokens;
  if AState.OutputTokens > 0 then FState.OutputTokens := AState.OutputTokens;
  if AState.InputFeatures > 0 then FState.InputFeatures := AState.InputFeatures;
  if AState.OutputVocab > 0 then FState.OutputVocab := AState.OutputVocab;
  if AState.TotalDocs > 0 then FState.TotalDocs := AState.TotalDocs;
  if AState.ProcessedDocs >= 0 then FState.ProcessedDocs := AState.ProcessedDocs;
  if AState.TotalSteps > 0 then FState.TotalSteps := AState.TotalSteps;
  if AState.ProcessedSteps >= 0 then FState.ProcessedSteps := AState.ProcessedSteps;
  if AState.TotalEpochs > 0 then FState.TotalEpochs := AState.TotalEpochs;
  if AState.CurrentEpoch >= 0 then FState.CurrentEpoch := AState.CurrentEpoch;
  if AState.Loss > 0.0 then FState.Loss := AState.Loss;
  if AState.ValLoss >= 0.0 then FState.ValLoss := AState.ValLoss;
  if AState.TokenAccuracy >= 0.0 then FState.TokenAccuracy := AState.TokenAccuracy;
  if AState.ElapsedMs > 0 then FState.ElapsedMs := AState.ElapsedMs;

  if (AState.Loss > 0.0) and (AState.ProcessedSteps > 0) then
  begin
    N := Length(FLossHist);
    if N >= 180 then
    begin
      Move(FLossHist[1], FLossHist[0], (N - 1) * SizeOf(Single));
      Move(FAccHist[1], FAccHist[0], (N - 1) * SizeOf(Single));
      FLossHist[N - 1] := AState.Loss;
      FAccHist[N - 1] := AState.TokenAccuracy;
    end
    else
    begin
      SetLength(FLossHist, N + 1);
      SetLength(FAccHist, N + 1);
      FLossHist[N] := AState.Loss;
      FAccHist[N] := AState.TokenAccuracy;
    end;
    if Assigned(FPbLoss) then FPbLoss.Invalidate;
  end;

  FeedKey := Format('%s|%d|%d', [FState.CurrentItem, FState.CurrentEpoch, FState.ProcessedDocs]);
  if FeedKey <> FLastFeedKey then
  begin
    FLastFeedKey := FeedKey;
    AppendFeed(Format('[%s] %s | Docs %d/%d | Etapas %d/%d (Ép %d/%d) | Tok In=%d Out=%d | Loss=%.4f Acc=%.1f%%',
      [FormatDateTime('hh:nn:ss', Now), FState.CurrentItem,
       FState.ProcessedDocs, FState.TotalDocs,
       FState.ProcessedSteps, FState.TotalSteps,
       FState.CurrentEpoch, FState.TotalEpochs,
       FState.InputTokens, FState.OutputTokens,
       FState.Loss, FState.TokenAccuracy * 100.0]));
  end;

  RefreshVisualLabels;
end;

function TNGTrainingMonitorView.ApplyMonitorLine(const ALine: string): Boolean;
const
  PREFIX = '@@MONITOR|';
var
  JsonPart: string;
  Parsed: TNGMonitorState;
begin
  Result := False;
  if Copy(ALine, 1, Length(PREFIX)) <> PREFIX then Exit;
  JsonPart := Copy(ALine, Length(PREFIX) + 1, MaxInt);
  if NGMonitorStateFromJSON(JsonPart, Parsed) then
  begin
    UpdateFromState(Parsed);
    Result := True;
  end;
end;

procedure TNGTrainingMonitorView.SetTrainingActive(const AActive: Boolean; const AFinalStatus: string);
begin
  FIsTraining := AActive;
  if AActive then
  begin
    FState.Status := 'treinando';
    if FStartTick = 0 then FStartTick := GetTickCount64;
  end
  else if AFinalStatus <> '' then
    FState.Status := AFinalStatus
  else if SameText(FState.Status, 'treinando') then
    FState.Status := 'concluido';

  RefreshVisualLabels;
  RefreshCheckpointStatus;
end;

procedure TNGTrainingMonitorView.RefreshCheckpointStatus;
var
  Ckpt: TNGMonitorState;
begin
  if NGHasPendingCheckpoint(Ckpt) then
  begin
    FLblCheckpointInfo.Font.Color := $000055CC;
    FLblCheckpointInfo.Caption := Format(
      '💾 Ponto salvo (%s): %s | Docs %d/%d | Etapas %d/%d (Ép %d/%d) — Pronto para retomar!',
      [Ckpt.UpdatedAt, Ckpt.TaskName, Ckpt.ProcessedDocs, Ckpt.TotalDocs,
       Ckpt.ProcessedSteps, Ckpt.TotalSteps, Ckpt.CurrentEpoch, Ckpt.TotalEpochs]);
    FBtnRetomar.Enabled := not FIsTraining;
    FBtnLimparCheckpoint.Enabled := not FIsTraining;
    if not FIsTraining then
    begin
      FState := Ckpt;
      RefreshVisualLabels;
    end;
  end
  else
  begin
    FLblCheckpointInfo.Font.Color := clGray;
    FLblCheckpointInfo.Caption := 'Ponto de Retomada (Checkpoint): nenhum treinamento pausado pendente.';
    FBtnRetomar.Enabled := False;
    FBtnLimparCheckpoint.Enabled := False;
  end;
end;

procedure TNGTrainingMonitorView.AppendFeed(const AMsg: string);
begin
  if not Assigned(FMemoFeed) then Exit;
  FMemoFeed.Lines.Add(AMsg);
  if FMemoFeed.Lines.Count > 300 then
    FMemoFeed.Lines.Delete(0);
  FMemoFeed.SelStart := Length(FMemoFeed.Text);
end;

end.

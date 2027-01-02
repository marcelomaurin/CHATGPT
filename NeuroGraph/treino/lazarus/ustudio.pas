unit ustudio;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, Graphics, Forms, Controls, StdCtrls, ExtCtrls, ComCtrls,
  CheckLst, Dialogs, Spin, Menus, Process, fpjson, jsonparser, IniFiles, LazUTF8,
  ngperfil, airuntimepaths, chatgpt, aillmmodelcatalog, NeuroGraphPaths, NeuroGraphOpenGL, fsetmain, NeuroGraphMonitor;

type
  { TfrmStudio - Interface Desktop Lazarus para Treinamento do NeuroGraph & Provedores ChatGPT }
  TfrmStudio = class(TForm)
  private
    FPlano: TCheckListBox;
    FOpc: TPageControl;
    FRun: TButton;
    FComandoOK, FEmPlano: Boolean;
    procedure AlterouURL(Sender:TObject);
    procedure SalvarPerfil(Sender:TObject);
    procedure ChaveTreino;
    procedure LerPerfil;
    function ConfigurarIA(cliente:TCHATGPT):Boolean;
    procedure MontarPlano;
    procedure SelecionarEtapa(Sender: TObject);
    procedure RodarPlano(Sender: TObject);
    private
    FPageControl: TPageControl;
    FTabTreinoContinuo, FTabYouTube, FTabPDF, FTab10Topicos, FTabChatGPT, FTabChat, FTabDataset, FTabSetup, FTabMonitor: TTabSheet;
    FMonitorView: TNGTrainingMonitorView;

    // Aba Setup (CPU vs. Placa Gráfica OpenGL — persistido via fsetmain.pas)
    FSetMain: TSetMain;
    FSyncingSetup: Boolean;
    FRgDeviceTreino: TRadioGroup;
    FSpinSetupThreads: TSpinEdit;
    FChkSetupUseGraph: TCheckBox;
    FEditSetupDocsRef: TEdit;
    FBtnTestarGPU: TButton;
    FLblGPUInfo: TLabel;
    FLblSetupResumo: TLabel;
    FLblSetupCfgPath: TLabel;
    FBtnSalvarSetup: TButton;
    FBtnResetSetup: TButton;
    FMemoSetupPreview: TMemo;

    FTabProfessora: TTabSheet;
    FEditTemaProfessora: TEdit;
    FSpinParesProfessora, FSpinEpocasProfessora: TSpinEdit;
    FMemoProfessora: TMemo;
    FBtnGerarProfessora, FBtnTreinarProfessora, FBtnCancelarProfessora: TButton;
    FLblProfessora: TLabel;
    FProfessora: TCHATGPT;
    FProfessoraGerando: Boolean;

    // Top Bar (Configuração / Status Geral)
    FEditApiKey: TEdit;
    FLblApiStatus, FLblModelStatus: TLabel;
    FBtnSalvarConfig: TButton;

    // Seleção da Rede Alvo em Treinamento
    FCmbRedeAlvo: TComboBox;
    FBtnProcurarRedeAlvo: TButton;
    FBtnRegerarNGMTopo: TButton;
    FOpenDialogRede: TOpenDialog;

    // Aba Treino Contínuo (IA + YouTube em Português)
    FMemoAssuntosContinuo: TMemo;
    FMemoMonitorContinuo: TMemo;
    FLblStatusContinuo: TLabel;
    FEditNovoAssuntoContinuo: TEdit;
    FBtnAddAssuntoContinuo: TButton;
    FBtnPadraoAssuntosContinuo: TButton;
    FBtnLimparAssuntosContinuo: TButton;
    FSpinVideosPorCiclo: TSpinEdit;
    FSpinPaginasWebPorCiclo: TSpinEdit;
    FSpinParesPorCiclo: TSpinEdit;
    FSpinIntervaloCiclo: TSpinEdit;
    FSpinMaxCiclosContinuo: TSpinEdit;
    FChkApenasPortugues: TCheckBox;
    FBtnIniciarContinuo: TButton;
    FBtnPararContinuo: TButton;
    FBtnRegerarNGM: TButton;

    // Aba YouTube
    FEditTema: TEdit;
    FSpinQtdVideos: TSpinEdit;
    FBtnBuscarYouTube: TButton;
    FEditVideoUrl: TEdit;
    FBtnProcessarVideo: TButton;

    // Aba PDF
    FEditCaminhoPDF: TEdit;
    FBtnProcurarPDF: TButton;
    FSpinMaxParesPDF: TSpinEdit;
    FBtnProcessarPDF: TButton;
    FOpenDialogPDF: TOpenDialog;

    // Aba Treinamento 10 Tópicos (Mínimo 1000 pares)
    FMemoTopicos: TMemo;
    FMemoResultadoTopicos: TMemo;
    FLblResumoTopicos: TLabel;
    FEditNovoTopico: TEdit;
    FBtnAdicionarTopico: TButton;
    FBtnLimparTopicos: TButton;
    FBtnTopicosPadrao: TButton;
    FSpinMinParesTopicos: TSpinEdit;
    FBtnGerar10Topicos: TButton;
    FBtnPararTreinoTopicos: TButton;

    // Aba TCHATGPT (Provedores, Modelos, URL e Teste)
    FCmbProvider: TComboBox;
    FCmbModel: TComboBox;
    FEditEndpoint: TEdit;
    FEditToken: TEdit;
    FEditTemperature: TEdit;
    FSpinMaxTokens: TSpinEdit;
    FLblChatState: TLabel;
    FBtnTestarConexao: TButton;
    FBtnEnviarChat: TButton;
    FBtnCancelarChat: TButton;
    FBtnAdicionarAoDataset: TButton;
    FMemoPromptChat: TMemo;
    FMemoRespChat: TMemo;
    FChatGPT: TCHATGPT;
    FTestStartTime: QWord;
    FIsTestingConnection: Boolean;

    // Aba Chat / Teste do NeuroGraph
    FEditPergunta: TEdit;
    FBtnPerguntar: TButton;
    FMemoChat: TMemo;

    // Aba Dataset
    FMemoDataset: TMemo;
    FBtnAtualizarDataset: TButton;
    FBtnRetreinarTudo: TButton;
    FBtnZerarDataset: TButton;
    FBtnCarregarPreTreino: TButton;
    FBtnExecutarPreTreino: TButton;
    FEditDocsRefPreTreino: TEdit;
    FBtnEscolherDocsRef: TButton;
    FSelectDirDocsRef: TSelectDirectoryDialog;
    FChkUsarGrafo: TCheckBox;
    FChkUsarOpenGL: TCheckBox;
    FBtnTreinarTodosDocs: TButton;
    FBtnCompararGrafo: TButton;
    FLblTotalDataset: TLabel;

    // Painel Inferior (Log e Progresso)
    FMemoLog: TMemo;
    FProgressBar: TProgressBar;
    FBtnLimparLog: TButton;
    FBtnAbortar: TButton;
    FBtnMinimizarRelogio: TButton;
    FShapeStatusTreino: TShape;
    FLblStatusTreinoBarra: TLabel;

    // Bandeja do Sistema (Perto do Relógio do Windows) & Ícones de Estado
    FTrayIcon: TTrayIcon;
    FTrayPopup: TPopupMenu;
    FMnuRestaurar: TMenuItem;
    FMnuStatusTray: TMenuItem;
    FMnuIniciarContinuoTray: TMenuItem;
    FMnuIniciarTopicosTray: TMenuItem;
    FMnuPararTray: TMenuItem;
    FMnuSairTray: TMenuItem;
    FTrayTimer: TTimer;
    FIconIdle: TIcon;
    FIconTrainA: TIcon;
    FIconTrainB: TIcon;
    FTrayPulseToggle: Boolean;
    FLastTrayStepText: string;

    // Controle de Processo
    FCurrentProcess: TProcess;
    FIsBusy: Boolean;
    FAbortRequested: Boolean;
    FExitAfterSave: Boolean;
    FConfigLoaded: Boolean;

    procedure ConstruirAbaProfessora;
    procedure ConstruirAbaSetup;
    procedure ConstruirAbaMonitor;
    procedure OnMonitorStopAndSaveClick(Sender: TObject);
    procedure OnMonitorResumeClick(Sender: TObject);
    procedure OnMonitorSaveAndExitClick(Sender: TObject);
    procedure OnMonitorHardwareModeChanged(Sender: TObject; const AUseGPU, AUseCPU: Boolean);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure TerminateProcessTree(APid: Integer);
    procedure AplicarSetupNaUI;
    procedure SincronizarUIParaFSetMain(const ASalvarArquivo: Boolean);
    procedure AtualizarPreviewSetupCfg;
    procedure OnSetupDeviceChange(Sender: TObject);
    procedure OnSetupOptionChange(Sender: TObject);
    procedure OnDatasetHardwareToggle(Sender: TObject);
    procedure OnTestarGPUClick(Sender: TObject);
    procedure OnSalvarSetupClick(Sender: TObject);
    procedure OnResetSetupClick(Sender: TObject);
    procedure OnGerarProfessoraClick(Sender: TObject);
    procedure OnTreinarProfessoraClick(Sender: TObject);
    procedure OnCancelarProfessoraClick(Sender: TObject);
    procedure OnProfessoraCompleta(Sender: TObject; ASuccess: Boolean);
    procedure BuildUI;
    procedure BuildTraySystem;
    procedure GerarIconesEstado;
    procedure AtualizarIconeRelogio;
    procedure OnTrayIconClick(Sender: TObject);
    procedure OnTrayTimerTick(Sender: TObject);
    procedure OnMinimizarParaRelogioClick(Sender: TObject);
    procedure OnRestaurarDoRelogioClick(Sender: TObject);
    procedure OnSairPeloRelogioClick(Sender: TObject);
    procedure OnFormWindowStateChange(Sender: TObject);
    function CriarAba(const ATitulo: string): TTabSheet;
    procedure LogMsg(const AMsg: string);
    procedure SetBusy(const ABusy: Boolean);
    function ObterCaminhoAppTreino: string;
    function ObterPythonExe: string;
    procedure ExecutarComandoTreino(const AParametros: array of string);

    // Eventos Aba Treino Contínuo & Regeneração NGM
    procedure ConstruirAbaTreinoContinuo;
    procedure OnIniciarContinuoClick(Sender: TObject);
    procedure OnRegerarNGMClick(Sender: TObject);
    procedure OnAddAssuntoContinuoClick(Sender: TObject);
    procedure OnPadraoAssuntosContinuoClick(Sender: TObject);
    procedure OnLimparAssuntosContinuoClick(Sender: TObject);

    // Eventos Aba YouTube & PDF
    procedure OnBuscarYouTubeClick(Sender: TObject);
    procedure OnProcessarVideoClick(Sender: TObject);
    procedure OnProcurarPDFClick(Sender: TObject);
    procedure OnProcessarPDFClick(Sender: TObject);
    procedure OnGerar10TopicosClick(Sender: TObject);
    procedure OnAdicionarTopicoClick(Sender: TObject);
    procedure OnLimparTopicosClick(Sender: TObject);
    procedure OnTopicosPadraoClick(Sender: TObject);
    procedure OnProcurarRedeAlvoClick(Sender: TObject);
    procedure OnCmbRedeAlvoChange(Sender: TObject);
    procedure PopularRedesDisponiveis;
    procedure AtualizarResultadoTopicos;

    // Eventos Aba TCHATGPT
    procedure ConstruirAbaChatGPT;
    procedure PopularProvedores;
    procedure OnProviderChange(Sender: TObject);
    procedure OnModelChange(Sender: TObject);
    procedure OnTestarConexaoClick(Sender: TObject);
    procedure OnEnviarChatClick(Sender: TObject);
    procedure OnCancelarChatClick(Sender: TObject);
    procedure OnAdicionarAoDatasetClick(Sender: TObject);
    procedure OnChatStreamStart(Sender: TObject);
    procedure OnChatStreamData(Sender: TObject; const AData: WideString);

    procedure OnChatStateChange(Sender: TObject; AState: TAILLMRequestState);
    procedure OnChatRequestComplete(Sender: TObject; ASuccess: Boolean);

    // Eventos Aba Chat NeuroGraph & Dataset
    procedure OnPerguntarClick(Sender: TObject);
    procedure OnPerguntaKeyPress(Sender: TObject; var Key: char);
    procedure OnAtualizarDatasetClick(Sender: TObject);
    procedure OnRetreinarTudoClick(Sender: TObject);
    procedure OnZerarDatasetClick(Sender: TObject);
    procedure OnCarregarPreTreinoClick(Sender: TObject);
    procedure OnExecutarPreTreinoClick(Sender: TObject);
    procedure OnEscolherDocsRefClick(Sender: TObject);
    procedure OnTreinarTodosDocsClick(Sender: TObject);
    procedure OnCompararGrafoClick(Sender: TObject);
    procedure SelecionarRedeAlvo(const ACaminho: string);
    procedure OnLimparLogClick(Sender: TObject);
    procedure OnAbortarClick(Sender: TObject);
    procedure OnApiKeyChange(Sender: TObject);
    procedure OnSalvarConfigClick(Sender: TObject);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);

    // Persistência de Configurações (INI)
    function ObterCaminhoIni: string;
    procedure SalvarConfiguracoes;
    procedure CarregarConfiguracoes;
    procedure OnListaMemoExit(Sender: TObject);
    procedure OnListaMemoChange(Sender: TObject);
    procedure OnNovoTopicoKeyPress(Sender: TObject; var Key: char);
    procedure OnNovoAssuntoContinuoKeyPress(Sender: TObject; var Key: char);

  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure AtualizarStatusGeral;
  end;

var
  frmStudio: TfrmStudio;

implementation

constructor TfrmStudio.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  Caption := 'NeuroGraph Studio — Treinador & Curador (Lazarus Desktop)';
  Width := 1020;
  Height := 750;
  Position := poScreenCenter;
  FIsBusy := False;
  FAbortRequested := False;
  FExitAfterSave := False;
  FConfigLoaded := False;
  FSyncingSetup := False;
  FCurrentProcess := nil;
  FIsTestingConnection := False;
  FSetMain := EnsureSetMain;

  // Instancia componente TCHATGPT
  FChatGPT := TCHATGPT.Create(Self);
  FChatGPT.Streaming := False;
  FChatGPT.OnStreamStart := @OnChatStreamStart;
  FChatGPT.OnStreamData := @OnChatStreamData;

  FChatGPT.OnStateChange := @OnChatStateChange;
  FChatGPT.OnRequestComplete := @OnChatRequestComplete;

  BuildUI;
  BuildTraySystem;
  PopularRedesDisponiveis;
  CarregarConfiguracoes;
  ChaveTreino;
  LerPerfil;
  FConfigLoaded := True;
  SalvarConfiguracoes;
  AtualizarStatusGeral;
  AtualizarIconeRelogio;
  OnCloseQuery := @FormCloseQuery;
  OnClose := @FormClose;
  OnWindowStateChange := @OnFormWindowStateChange;
end;

procedure TfrmStudio.TerminateProcessTree(APid: Integer);
{$IFDEF MSWINDOWS}
var
  KP: TProcess;
{$ENDIF}
begin
  if APid = 0 then Exit;
  {$IFDEF MSWINDOWS}
  KP := TProcess.Create(nil);
  try
    KP.Executable := 'taskkill.exe';
    KP.Parameters.Add('/F');
    KP.Parameters.Add('/T');
    KP.Parameters.Add('/PID');
    KP.Parameters.Add(IntToStr(APid));
    KP.Options := [poNoConsole, poWaitOnExit];
    try
      KP.Execute;
    except
    end;
  finally
    KP.Free;
  end;
  {$ENDIF}
end;

procedure TfrmStudio.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
var
  WaitStart: QWord;
begin
  if not FIsBusy then
  begin
    CanClose := True;
    Exit;
  end;

  if not FExitAfterSave then
  begin
    if MessageDlg('Salvar Treinamento Antes de Sair',
      'Há um treinamento em andamento.'#13#10 +
      'Deseja pausar agora, salvar o checkpoint do ponto atual (para continuar depois) e sair com segurança?',
      mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    begin
      CanClose := False;
      Exit;
    end;
    FExitAfterSave := True;
  end;

  if not FAbortRequested then
    OnMonitorStopAndSaveClick(Self);

  { Aguarda o processo finalizar o salvamento do checkpoint + modelo antes de fechar }
  WaitStart := GetTickCount64;
  while FIsBusy and ((GetTickCount64 - WaitStart) < 18000) do
  begin
    Sleep(30);
    Application.ProcessMessages;
  end;
  CanClose := True;
end;

procedure TfrmStudio.FormClose(Sender: TObject; var CloseAction: TCloseAction);
var
  StopFile: string;
  SL: TStringList;
  ChildPid: Integer;
begin
  if Assigned(FProfessora) then FProfessora.Cancel;
  SalvarConfiguracoes;
  if Assigned(FTrayTimer) then
    FTrayTimer.Enabled := False;
  if Assigned(FTrayIcon) then
    FTrayIcon.Visible := False;
  if Assigned(FCurrentProcess) and FCurrentProcess.Running then
  begin
    FAbortRequested := True;
    try
      StopFile := ExtractFilePath(ObterCaminhoAppTreino) + '.stop_training';
      SL := TStringList.Create;
      try
        SL.Text := 'stop';
        SL.SaveToFile(StopFile);
      finally
        SL.Free;
      end;
      ChildPid := Integer(FCurrentProcess.ProcessID);
      TerminateProcessTree(ChildPid);
      if FCurrentProcess.Running then
        FCurrentProcess.Terminate(1);
    except
    end;
  end;
  CloseAction := caFree;
end;

destructor TfrmStudio.Destroy;
begin
  SalvarConfiguracoes;
  if Assigned(FTrayIcon) then
    FTrayIcon.Visible := False;
  if Assigned(FIconIdle) then FIconIdle.Free;
  if Assigned(FIconTrainA) then FIconTrainA.Free;
  if Assigned(FIconTrainB) then FIconTrainB.Free;
  if Assigned(FCurrentProcess) then
  begin
    try
      if FCurrentProcess.Running then
        FCurrentProcess.Terminate(1);
    except
    end;
    FCurrentProcess.Free;
  end;
  inherited Destroy;
end;

procedure TfrmStudio.BuildUI;
var
  PnlTop, PnlBottom, PnlBtnsLog: TPanel;
  GrpBuscaYT, GrpVideoYT, GrpPDF: TGroupBox;
  PnlInputChat, PnlDatasetTop: TPanel;
  Lbl: TLabel;
begin
  // 1. Painel Superior de Configurações Gerais
  PnlTop := TPanel.Create(Self);
  PnlTop.Parent := Self;
  PnlTop.SetBounds(0, 0, ClientWidth, 102);
  PnlTop.Align := alTop;
  PnlTop.BevelOuter := bvNone;

  Lbl := TLabel.Create(Self);
  Lbl.Parent := PnlTop;
  Lbl.Caption := 'Chave OpenAI (Global):';
  Lbl.Left := 16;
  Lbl.Top := 14;

  FEditApiKey := TEdit.Create(Self);
  FEditApiKey.Parent := PnlTop;
  FEditApiKey.Left := 155;
  FEditApiKey.Top := 10;
  FEditApiKey.Width := 240;
  FEditApiKey.EchoMode := emPassword;
  FEditApiKey.Text := GetEnvironmentVariable('OPENAI_API_KEY');
  FEditApiKey.OnChange := @OnApiKeyChange;

  FLblApiStatus := TLabel.Create(Self);
  FLblApiStatus.Parent := PnlTop;
  FLblApiStatus.Left := 406;
  FLblApiStatus.Top := 14;
  FLblApiStatus.AutoSize := False;
  FLblApiStatus.Width := Max(200, PnlTop.Width - 590);
  FLblApiStatus.Height := 18;
  FLblApiStatus.Anchors := [akTop, akLeft, akRight];
  FLblApiStatus.Caption := '● OpenAI Ativa';
  FLblApiStatus.Font.Style := [fsBold];

  FBtnSalvarConfig := TButton.Create(Self);
  FBtnSalvarConfig.Parent := PnlTop;
  FBtnSalvarConfig.Caption := 'Salvar Configurações';
  FBtnSalvarConfig.Left := PnlTop.Width - 176;
  FBtnSalvarConfig.Top := 8;
  FBtnSalvarConfig.Width := 160;
  FBtnSalvarConfig.Height := 28;
  FBtnSalvarConfig.Anchors := [akTop, akRight];
  FBtnSalvarConfig.OnClick := @OnSalvarConfigClick;

  // Linha 2 do Painel Superior: Apontamento da Rede em Treinamento (.ngs / .ngm)
  Lbl := TLabel.Create(Self);
  Lbl.Parent := PnlTop;
  Lbl.Caption := 'Rede Alvo (.ngs / .ngm):';
  Lbl.Left := 16;
  Lbl.Top := 46;
  Lbl.Font.Style := [fsBold];

  FCmbRedeAlvo := TComboBox.Create(Self);
  FCmbRedeAlvo.Parent := PnlTop;
  FCmbRedeAlvo.Left := 180;
  FCmbRedeAlvo.Top := 42;
  FCmbRedeAlvo.Width := Max(240, PnlTop.Width - 525);
  FCmbRedeAlvo.Anchors := [akTop, akLeft, akRight];
  FCmbRedeAlvo.OnChange := @OnCmbRedeAlvoChange;

  FBtnProcurarRedeAlvo := TButton.Create(Self);
  FBtnProcurarRedeAlvo.Parent := PnlTop;
  FBtnProcurarRedeAlvo.Caption := 'Procurar Rede...';
  FBtnProcurarRedeAlvo.Left := PnlTop.Width - 338;
  FBtnProcurarRedeAlvo.Top := 40;
  FBtnProcurarRedeAlvo.Width := 130;
  FBtnProcurarRedeAlvo.Height := 28;
  FBtnProcurarRedeAlvo.Anchors := [akTop, akRight];
  FBtnProcurarRedeAlvo.OnClick := @OnProcurarRedeAlvoClick;

  FBtnRegerarNGMTopo := TButton.Create(Self);
  FBtnRegerarNGMTopo.Parent := PnlTop;
  FBtnRegerarNGMTopo.Caption := '🔄 Regerar Matrizes .NGM';
  FBtnRegerarNGMTopo.Left := PnlTop.Width - 202;
  FBtnRegerarNGMTopo.Top := 40;
  FBtnRegerarNGMTopo.Width := 186;
  FBtnRegerarNGMTopo.Height := 28;
  FBtnRegerarNGMTopo.Font.Style := [fsBold];
  FBtnRegerarNGMTopo.Anchors := [akTop, akRight];
  FBtnRegerarNGMTopo.OnClick := @OnRegerarNGMClick;

  // Linha 3 do Painel Superior: Status da Rede e do OpenSSL (32/64 bits)
  FLblModelStatus := TLabel.Create(Self);
  FLblModelStatus.Parent := PnlTop;
  FLblModelStatus.Left := 16;
  FLblModelStatus.Top := 76;
  FLblModelStatus.AutoSize := False;
  FLblModelStatus.Width := Max(300, PnlTop.Width - 32);
  FLblModelStatus.Height := 18;
  FLblModelStatus.Anchors := [akTop, akLeft, akRight];
  FLblModelStatus.Caption := 'Modelo: Verificando...';

  FOpenDialogRede := TOpenDialog.Create(Self);
  FOpenDialogRede.Title := 'Selecionar Rede Alvo (.ngs ou .ngm)';
  FOpenDialogRede.Filter := 'Redes e Matrizes NeuroGraph (*.ngs;*.ngm)|*.ngs;*.ngm|Matrizes NGM (*.ngm)|*.ngm|Modelos NGS (*.ngs)|*.ngs|Todos os Arquivos (*.*)|*.*';

  // 2. Painel Inferior (Log e Progresso)
  PnlBottom := TPanel.Create(Self);
  PnlBottom.Parent := Self;
  PnlBottom.Align := alBottom;
  PnlBottom.Height := 170;
  PnlBottom.BevelOuter := bvNone;

  FProgressBar := TProgressBar.Create(Self);
  FProgressBar.Parent := PnlBottom;
  FProgressBar.Align := alTop;
  FProgressBar.Height := 8;

  PnlBtnsLog := TPanel.Create(Self);
  PnlBtnsLog.Parent := PnlBottom;
  PnlBtnsLog.Align := alBottom;
  PnlBtnsLog.Height := 34;
  PnlBtnsLog.BevelOuter := bvNone;

  FBtnLimparLog := TButton.Create(Self);
  FBtnLimparLog.Parent := PnlBtnsLog;
  FBtnLimparLog.Caption := 'Limpar Log';
  FBtnLimparLog.Left := 8;
  FBtnLimparLog.Top := 4;
  FBtnLimparLog.Width := 90;
  FBtnLimparLog.OnClick := @OnLimparLogClick;

  FBtnAbortar := TButton.Create(Self);
  FBtnAbortar.Parent := PnlBtnsLog;
  FBtnAbortar.Caption := 'Interromper Execução';
  FBtnAbortar.Left := 106;
  FBtnAbortar.Top := 4;
  FBtnAbortar.Width := 150;
  FBtnAbortar.Enabled := False;
  FBtnAbortar.OnClick := @OnAbortarClick;

  FBtnMinimizarRelogio := TButton.Create(Self);
  FBtnMinimizarRelogio.Parent := PnlBtnsLog;
  FBtnMinimizarRelogio.Caption := '🕒 Enviar p/ Relógio (Bandeja)';
  FBtnMinimizarRelogio.Left := 264;
  FBtnMinimizarRelogio.Top := 4;
  FBtnMinimizarRelogio.Width := 205;
  FBtnMinimizarRelogio.OnClick := @OnMinimizarParaRelogioClick;

  FShapeStatusTreino := TShape.Create(Self);
  FShapeStatusTreino.Parent := PnlBtnsLog;
  FShapeStatusTreino.Shape := stCircle;
  FShapeStatusTreino.Left := 482;
  FShapeStatusTreino.Top := 9;
  FShapeStatusTreino.Width := 16;
  FShapeStatusTreino.Height := 16;
  FShapeStatusTreino.Brush.Color := $00AA5500;
  FShapeStatusTreino.Pen.Color := clWhite;

  FLblStatusTreinoBarra := TLabel.Create(Self);
  FLblStatusTreinoBarra.Parent := PnlBtnsLog;
  FLblStatusTreinoBarra.Left := 504;
  FLblStatusTreinoBarra.Top := 9;
  FLblStatusTreinoBarra.Caption := 'Ícone no Relógio Ativo — Estado: Pronto (Parado)';
  FLblStatusTreinoBarra.Font.Style := [fsBold];
  FLblStatusTreinoBarra.Font.Color := $00663300;

  FMemoLog := TMemo.Create(Self);
  FMemoLog.Parent := PnlBottom;
  FMemoLog.Align := alClient;
  FMemoLog.ReadOnly := True;
  FMemoLog.ScrollBars := ssAutoBoth;
  FMemoLog.Color := $1E1E1E;
  FMemoLog.Font.Color := $DCDCDC;
  FMemoLog.Font.Name := 'Consolas';
  FMemoLog.Font.Size := 9;

  // 3. PageControl Central
  FPageControl := TPageControl.Create(Self);
  FPageControl.Parent := Self;
  FPageControl.Align := alClient;

  // Aba Treino Contínuo (IA + YouTube estritamente em Português)
  FOpc := TPageControl.Create(Self);
  FOpc.Parent := CriarAba('Treinamento');
  FOpc.Align := alClient;
  FOpc.ShowTabs := False;
  ConstruirAbaTreinoContinuo;
  ConstruirAbaProfessora;

  // Aba YouTube
  FTabYouTube := CriarAba('  🎥 Treinar via YouTube  ');

  GrpBuscaYT := TGroupBox.Create(Self);
  GrpBuscaYT.Parent := FTabYouTube;
  GrpBuscaYT.Align := alTop;
  GrpBuscaYT.Height := 105;
  GrpBuscaYT.Caption := ' Busca por Tema Didático em Português ';

  Lbl := TLabel.Create(Self);
  Lbl.Parent := GrpBuscaYT;
  Lbl.Caption := 'Tema ou Conceito:';
  Lbl.Left := 16;
  Lbl.Top := 16;

  FEditTema := TEdit.Create(Self);
  FEditTema.Parent := GrpBuscaYT;
  FEditTema.Left := 140;
  FEditTema.Top := 12;
  FEditTema.Width := 340;
  FEditTema.Text := 'energia solar fotovoltaica';

  Lbl := TLabel.Create(Self);
  Lbl.Parent := GrpBuscaYT;
  Lbl.Caption := 'Qtd. Vídeos:';
  Lbl.Left := 495;
  Lbl.Top := 16;

  FSpinQtdVideos := TSpinEdit.Create(Self);
  FSpinQtdVideos.Parent := GrpBuscaYT;
  FSpinQtdVideos.Left := 575;
  FSpinQtdVideos.Top := 12;
  FSpinQtdVideos.Width := 55;
  FSpinQtdVideos.MinValue := 1;
  FSpinQtdVideos.MaxValue := 5;
  FSpinQtdVideos.Value := 2;

  FBtnBuscarYouTube := TButton.Create(Self);
  FBtnBuscarYouTube.Parent := GrpBuscaYT;
  FBtnBuscarYouTube.Caption := '🔍 Buscar no YouTube, Curar com IA e Treinar';
  FBtnBuscarYouTube.Left := 140;
  FBtnBuscarYouTube.Top := 48;
  FBtnBuscarYouTube.Width := 310;
  FBtnBuscarYouTube.Height := 30;
  FBtnBuscarYouTube.OnClick := @OnBuscarYouTubeClick;

  GrpVideoYT := TGroupBox.Create(Self);
  GrpVideoYT.Parent := FTabYouTube;
  GrpVideoYT.Align := alTop;
  GrpVideoYT.Height := 105;
  GrpVideoYT.Caption := ' Processar Vídeo Específico por URL ou ID ';

  Lbl := TLabel.Create(Self);
  Lbl.Parent := GrpVideoYT;
  Lbl.Caption := 'URL do Vídeo:';
  Lbl.Left := 16;
  Lbl.Top := 16;

  FEditVideoUrl := TEdit.Create(Self);
  FEditVideoUrl.Parent := GrpVideoYT;
  FEditVideoUrl.Left := 140;
  FEditVideoUrl.Top := 12;
  FEditVideoUrl.Width := 490;

  FBtnProcessarVideo := TButton.Create(Self);
  FBtnProcessarVideo.Parent := GrpVideoYT;
  FBtnProcessarVideo.Caption := '▶️ Processar Vídeo Único e Treinar';
  FBtnProcessarVideo.Left := 140;
  FBtnProcessarVideo.Top := 48;
  FBtnProcessarVideo.Width := 250;
  FBtnProcessarVideo.Height := 30;
  FBtnProcessarVideo.OnClick := @OnProcessarVideoClick;

  // Aba PDF
  FTabPDF := CriarAba('  📄 Treinar via PDF  ');

  GrpPDF := TGroupBox.Create(Self);
  GrpPDF.Parent := FTabPDF;
  GrpPDF.Align := alTop;
  GrpPDF.Height := 145;
  GrpPDF.Caption := ' Seleção de Documento PDF ';

  Lbl := TLabel.Create(Self);
  Lbl.Parent := GrpPDF;
  Lbl.Caption := 'Arquivo PDF:';
  Lbl.Left := 16;
  Lbl.Top := 20;

  FEditCaminhoPDF := TEdit.Create(Self);
  FEditCaminhoPDF.Parent := GrpPDF;
  FEditCaminhoPDF.Left := 110;
  FEditCaminhoPDF.Top := 16;
  FEditCaminhoPDF.Width := 480;

  FBtnProcurarPDF := TButton.Create(Self);
  FBtnProcurarPDF.Parent := GrpPDF;
  FBtnProcurarPDF.Caption := 'Procurar...';
  FBtnProcurarPDF.Left := 600;
  FBtnProcurarPDF.Top := 15;
  FBtnProcurarPDF.Width := 90;
  FBtnProcurarPDF.OnClick := @OnProcurarPDFClick;

  Lbl := TLabel.Create(Self);
  Lbl.Parent := GrpPDF;
  Lbl.Caption := 'Máx. Perguntas:';
  Lbl.Left := 16;
  Lbl.Top := 60;

  FSpinMaxParesPDF := TSpinEdit.Create(Self);
  FSpinMaxParesPDF.Parent := GrpPDF;
  FSpinMaxParesPDF.Left := 110;
  FSpinMaxParesPDF.Top := 56;
  FSpinMaxParesPDF.Width := 60;
  FSpinMaxParesPDF.MinValue := 5;
  FSpinMaxParesPDF.MaxValue := 60;
  FSpinMaxParesPDF.Value := 15;

  FBtnProcessarPDF := TButton.Create(Self);
  FBtnProcessarPDF.Parent := GrpPDF;
  FBtnProcessarPDF.Caption := '🚀 Extrair Texto do PDF, Gerar P&R e Treinar NeuroGraph';
  FBtnProcessarPDF.Left := 110;
  FBtnProcessarPDF.Top := 92;
  FBtnProcessarPDF.Width := 380;
  FBtnProcessarPDF.Height := 32;
  FBtnProcessarPDF.OnClick := @OnProcessarPDFClick;

  FOpenDialogPDF := TOpenDialog.Create(Self);
  FOpenDialogPDF.Title := 'Selecione um Arquivo PDF Educativo';
  FOpenDialogPDF.Filter := 'Documentos PDF (*.pdf)|*.pdf|Todos os Arquivos (*.*)|*.*';

  // Aba Treinamento por Tópicos (Incremental Item a Item)
  FTab10Topicos := CriarAba('  🎯 Treino por Tópicos  ');

  Lbl := TLabel.Create(Self);
  Lbl.Parent := FTab10Topicos;
  Lbl.Caption := 'Tópicos para Treinamento (1 por linha):';
  Lbl.Left := 14;
  Lbl.Top := 12;
  Lbl.Font.Style := [fsBold];

  FMemoTopicos := TMemo.Create(Self);
  FMemoTopicos.Parent := FTab10Topicos;
  FMemoTopicos.Left := 14;
  FMemoTopicos.Top := 32;
  FMemoTopicos.Width := 440;
  FMemoTopicos.Height := 165;
  FMemoTopicos.ScrollBars := ssVertical;
  FMemoTopicos.Font.Name := 'Segoe UI';
  FMemoTopicos.Font.Size := 9;
  FMemoTopicos.OnChange := @OnListaMemoChange;
  FMemoTopicos.OnExit := @OnListaMemoExit;
  FMemoTopicos.Lines.Add('Inteligência Artificial e Redes Neurais');
  FMemoTopicos.Lines.Add('Ciência da Computação e Algoritmos');
  FMemoTopicos.Lines.Add('Astronomia e Sistema Solar');
  FMemoTopicos.Lines.Add('Física Quântica e Eletromagnetismo');
  FMemoTopicos.Lines.Add('Biologia Celular e Genética');
  FMemoTopicos.Lines.Add('História do Brasil e do Mundo');
  FMemoTopicos.Lines.Add('Energias Renováveis e Sustentabilidade');
  FMemoTopicos.Lines.Add('Química Orgânica e Elementos da Tabela Periódica');
  FMemoTopicos.Lines.Add('Geografia Física e Climatologia');
  FMemoTopicos.Lines.Add('Lógica Matemática e Probabilidade');

  // Painel Direito da Aba: Visualização do que foi Treinado
  Lbl := TLabel.Create(Self);
  Lbl.Parent := FTab10Topicos;
  Lbl.Caption := '📋 O que foi Treinado nesta Sessão (Perguntas, Respostas e Rede Salva):';
  Lbl.Left := 468;
  Lbl.Top := 12;
  Lbl.Font.Style := [fsBold];

  FMemoResultadoTopicos := TMemo.Create(Self);
  FMemoResultadoTopicos.Parent := FTab10Topicos;
  FMemoResultadoTopicos.Left := 468;
  FMemoResultadoTopicos.Top := 32;
  FMemoResultadoTopicos.Width := 515;
  FMemoResultadoTopicos.Height := 295;
  FMemoResultadoTopicos.Anchors := [akTop, akLeft, akRight, akBottom];
  FMemoResultadoTopicos.ReadOnly := True;
  FMemoResultadoTopicos.ScrollBars := ssAutoBoth;
  FMemoResultadoTopicos.Font.Name := 'Consolas';
  FMemoResultadoTopicos.Font.Size := 9;
  FMemoResultadoTopicos.Color := $F8FBF8;

  FLblResumoTopicos := TLabel.Create(Self);
  FLblResumoTopicos.Parent := FTab10Topicos;
  FLblResumoTopicos.Left := 468;
  FLblResumoTopicos.Top := 334;
  FLblResumoTopicos.Anchors := [akLeft, akBottom];
  FLblResumoTopicos.Caption := 'Status do Último Treino: Carregando histórico...';
  FLblResumoTopicos.Font.Style := [fsBold];
  FLblResumoTopicos.Font.Color := $006600;

  // Controles para inclusão de novos tópicos (Coluna Esquerda)
  Lbl := TLabel.Create(Self);
  Lbl.Parent := FTab10Topicos;
  Lbl.Caption := 'Novo Tópico:';
  Lbl.Left := 14;
  Lbl.Top := 208;

  FEditNovoTopico := TEdit.Create(Self);
  FEditNovoTopico.Parent := FTab10Topicos;
  FEditNovoTopico.Left := 95;
  FEditNovoTopico.Top := 204;
  FEditNovoTopico.Width := 235;
  FEditNovoTopico.OnKeyPress := @OnNovoTopicoKeyPress;

  FBtnAdicionarTopico := TButton.Create(Self);
  FBtnAdicionarTopico.Parent := FTab10Topicos;
  FBtnAdicionarTopico.Caption := '➕ Incluir';
  FBtnAdicionarTopico.Left := 336;
  FBtnAdicionarTopico.Top := 202;
  FBtnAdicionarTopico.Width := 118;
  FBtnAdicionarTopico.Height := 27;
  FBtnAdicionarTopico.OnClick := @OnAdicionarTopicoClick;

  FBtnTopicosPadrao := TButton.Create(Self);
  FBtnTopicosPadrao.Parent := FTab10Topicos;
  FBtnTopicosPadrao.Caption := 'Restaurar 10 Padrão';
  FBtnTopicosPadrao.Left := 14;
  FBtnTopicosPadrao.Top := 236;
  FBtnTopicosPadrao.Width := 215;
  FBtnTopicosPadrao.Height := 26;
  FBtnTopicosPadrao.OnClick := @OnTopicosPadraoClick;

  FBtnLimparTopicos := TButton.Create(Self);
  FBtnLimparTopicos.Parent := FTab10Topicos;
  FBtnLimparTopicos.Caption := '🧹 Limpar Lista de Tópicos';
  FBtnLimparTopicos.Left := 238;
  FBtnLimparTopicos.Top := 236;
  FBtnLimparTopicos.Width := 216;
  FBtnLimparTopicos.Height := 26;
  FBtnLimparTopicos.OnClick := @OnLimparTopicosClick;

  Lbl := TLabel.Create(Self);
  Lbl.Parent := FTab10Topicos;
  Lbl.Caption := 'Quantidade de Pares (1+):';
  Lbl.Left := 14;
  Lbl.Top := 272;

  FSpinMinParesTopicos := TSpinEdit.Create(Self);
  FSpinMinParesTopicos.Parent := FTab10Topicos;
  FSpinMinParesTopicos.Left := 185;
  FSpinMinParesTopicos.Top := 268;
  FSpinMinParesTopicos.Width := 95;
  FSpinMinParesTopicos.MinValue := 1;
  FSpinMinParesTopicos.MaxValue := 50000;
  FSpinMinParesTopicos.Value := 20;

  FBtnGerar10Topicos := TButton.Create(Self);
  FBtnGerar10Topicos.Parent := FTab10Topicos;
  FBtnGerar10Topicos.Caption := '🚀 Gerar P&R e Treinar Rede';
  FBtnGerar10Topicos.Left := 14;
  FBtnGerar10Topicos.Top := 302;
  FBtnGerar10Topicos.Width := 265;
  FBtnGerar10Topicos.Height := 34;
  FBtnGerar10Topicos.OnClick := @OnGerar10TopicosClick;

  FBtnPararTreinoTopicos := TButton.Create(Self);
  FBtnPararTreinoTopicos.Parent := FTab10Topicos;
  FBtnPararTreinoTopicos.Caption := '⏹️ Parar e Salvar';
  FBtnPararTreinoTopicos.Left := 286;
  FBtnPararTreinoTopicos.Top := 302;
  FBtnPararTreinoTopicos.Width := 168;
  FBtnPararTreinoTopicos.Height := 34;
  FBtnPararTreinoTopicos.Enabled := False;
  FBtnPararTreinoTopicos.Font.Style := [fsBold];
  FBtnPararTreinoTopicos.OnClick := @OnAbortarClick;

  Lbl := TLabel.Create(Self);
  Lbl.Parent := FTab10Topicos;
  Lbl.Caption := 'ℹ️ Mesmo se interrompido, o modelo (.ngs) é salvo automaticamente.';
  Lbl.Left := 14;
  Lbl.Top := 342;
  Lbl.Font.Color := clGray;

  // Nova Aba: TCHATGPT (Provedores, Modelos, URL e Teste)
  ConstruirAbaChatGPT;

  // Aba Chat / Teste do NeuroGraph
  FTabChat := CriarAba('  🧠 Conversar com NeuroGraph  ');

  PnlInputChat := TPanel.Create(Self);
  PnlInputChat.Parent := FTabChat;
  PnlInputChat.Align := alTop;
  PnlInputChat.Height := 46;
  PnlInputChat.BevelOuter := bvNone;

  FEditPergunta := TEdit.Create(Self);
  FEditPergunta.Parent := PnlInputChat;
  FEditPergunta.Left := 8;
  FEditPergunta.Top := 8;
  FEditPergunta.Width := 680;
  FEditPergunta.Font.Size := 10;
  FEditPergunta.OnKeyPress := @OnPerguntaKeyPress;

  FBtnPerguntar := TButton.Create(Self);
  FBtnPerguntar.Parent := PnlInputChat;
  FBtnPerguntar.Caption := 'Perguntar';
  FBtnPerguntar.Left := 698;
  FBtnPerguntar.Top := 7;
  FBtnPerguntar.Width := 100;
  FBtnPerguntar.Height := 28;
  FBtnPerguntar.OnClick := @OnPerguntarClick;

  FMemoChat := TMemo.Create(Self);
  FMemoChat.Parent := FTabChat;
  FMemoChat.Align := alClient;
  FMemoChat.ReadOnly := True;
  FMemoChat.ScrollBars := ssAutoBoth;
  FMemoChat.Font.Size := 10;
  FMemoChat.Font.Name := 'Segoe UI';

  // Aba Dataset
  FTabDataset := CriarAba('  📊 Dataset Consolidado  ');

  PnlDatasetTop := TPanel.Create(Self);
  PnlDatasetTop.Parent := FTabDataset;
  PnlDatasetTop.Align := alTop;
  PnlDatasetTop.Height := 142;
  PnlDatasetTop.BevelOuter := bvNone;

  FBtnAtualizarDataset := TButton.Create(Self);
  FBtnAtualizarDataset.Parent := PnlDatasetTop;
  FBtnAtualizarDataset.Caption := 'Atualizar Visão';
  FBtnAtualizarDataset.Left := 8;
  FBtnAtualizarDataset.Top := 8;
  FBtnAtualizarDataset.Width := 120;
  FBtnAtualizarDataset.Height := 26;
  FBtnAtualizarDataset.OnClick := @OnAtualizarDatasetClick;

  FBtnRetreinarTudo := TButton.Create(Self);
  FBtnRetreinarTudo.Parent := PnlDatasetTop;
  FBtnRetreinarTudo.Caption := '⚡ Retreinar com Todo o Dataset';
  FBtnRetreinarTudo.Left := 136;
  FBtnRetreinarTudo.Top := 8;
  FBtnRetreinarTudo.Width := 210;
  FBtnRetreinarTudo.Height := 26;
  FBtnRetreinarTudo.OnClick := @OnRetreinarTudoClick;

  FLblTotalDataset := TLabel.Create(Self);
  FLblTotalDataset.Parent := PnlDatasetTop;
  FLblTotalDataset.Left := 360;
  FLblTotalDataset.Top := 13;
  FLblTotalDataset.Caption := 'Total de Fatos: 0';
  FLblTotalDataset.Font.Style := [fsBold];

  FBtnZerarDataset := TButton.Create(Self);
  FBtnZerarDataset.Parent := PnlDatasetTop;
  FBtnZerarDataset.Caption := '🆕 Nova Base (Zerar Dataset)';
  FBtnZerarDataset.Left := 8;
  FBtnZerarDataset.Top := 42;
  FBtnZerarDataset.Width := 205;
  FBtnZerarDataset.Height := 26;
  FBtnZerarDataset.OnClick := @OnZerarDatasetClick;

  FBtnCarregarPreTreino := TButton.Create(Self);
  FBtnCarregarPreTreino.Parent := PnlDatasetTop;
  FBtnCarregarPreTreino.Caption := '📚 Carregar Base Pré-Treino';
  FBtnCarregarPreTreino.Left := 221;
  FBtnCarregarPreTreino.Top := 42;
  FBtnCarregarPreTreino.Width := 205;
  FBtnCarregarPreTreino.Height := 26;
  FBtnCarregarPreTreino.OnClick := @OnCarregarPreTreinoClick;

  FBtnExecutarPreTreino := TButton.Create(Self);
  FBtnExecutarPreTreino.Parent := PnlDatasetTop;
  FBtnExecutarPreTreino.Caption := '🎓 Executar Pré-Treino Limpo';
  FBtnExecutarPreTreino.Left := 434;
  FBtnExecutarPreTreino.Top := 42;
  FBtnExecutarPreTreino.Width := 215;
  FBtnExecutarPreTreino.Height := 26;
  FBtnExecutarPreTreino.Font.Style := [fsBold];
  FBtnExecutarPreTreino.OnClick := @OnExecutarPreTreinoClick;

  Lbl := TLabel.Create(Self);
  Lbl.Parent := PnlDatasetTop;
  Lbl.Caption := 'Docs Referência (Pré-Treino):';
  Lbl.Left := 8;
  Lbl.Top := 78;

  FEditDocsRefPreTreino := TEdit.Create(Self);
  FEditDocsRefPreTreino.Parent := PnlDatasetTop;
  FEditDocsRefPreTreino.Left := 180;
  FEditDocsRefPreTreino.Top := 74;
  FEditDocsRefPreTreino.Width := 560;
  FEditDocsRefPreTreino.Text := NGPath('treino/bases/base_pretreino/documentos_referencia');

  FBtnEscolherDocsRef := TButton.Create(Self);
  FBtnEscolherDocsRef.Parent := PnlDatasetTop;
  FBtnEscolherDocsRef.Caption := '📁 Escolher Pasta...';
  FBtnEscolherDocsRef.Left := 748;
  FBtnEscolherDocsRef.Top := 73;
  FBtnEscolherDocsRef.Width := 140;
  FBtnEscolherDocsRef.Height := 26;
  FBtnEscolherDocsRef.OnClick := @OnEscolherDocsRefClick;

  FSelectDirDocsRef := TSelectDirectoryDialog.Create(Self);
  FSelectDirDocsRef.Title := 'Selecionar Pasta de Documentos de Referência (.txt, .md, .pdf)';

  FChkUsarGrafo := TCheckBox.Create(Self);
  FChkUsarGrafo.Parent := PnlDatasetTop;
  FChkUsarGrafo.Caption := 'Usar Grafo Associativo';
  FChkUsarGrafo.Left := 8;
  FChkUsarGrafo.Top := 110;
  FChkUsarGrafo.Width := 185;
  FChkUsarGrafo.Checked := True;
  FChkUsarGrafo.Font.Style := [fsBold];
  FChkUsarGrafo.OnClick := @OnDatasetHardwareToggle;

  FChkUsarOpenGL := TCheckBox.Create(Self);
  FChkUsarOpenGL.Parent := PnlDatasetTop;
  FChkUsarOpenGL.Caption := '🎮 Usar GPU (CUDA nativo / OpenGL)';
  FChkUsarOpenGL.Left := 200;
  FChkUsarOpenGL.Top := 110;
  FChkUsarOpenGL.Width := 165;
  FChkUsarOpenGL.Checked := False;
  FChkUsarOpenGL.Font.Style := [fsBold];
  FChkUsarOpenGL.OnClick := @OnDatasetHardwareToggle;

  FBtnTreinarTodosDocs := TButton.Create(Self);
  FBtnTreinarTodosDocs.Parent := PnlDatasetTop;
  FBtnTreinarTodosDocs.Caption := '📚 Treinar Todos os Docs';
  FBtnTreinarTodosDocs.Left := 374;
  FBtnTreinarTodosDocs.Top := 106;
  FBtnTreinarTodosDocs.Width := 190;
  FBtnTreinarTodosDocs.Height := 28;
  FBtnTreinarTodosDocs.OnClick := @OnTreinarTodosDocsClick;

  FBtnCompararGrafo := TButton.Create(Self);
  FBtnCompararGrafo.Parent := PnlDatasetTop;
  FBtnCompararGrafo.Caption := '⚖️ Comparar Com vs. Sem Grafo';
  FBtnCompararGrafo.Left := 572;
  FBtnCompararGrafo.Top := 106;
  FBtnCompararGrafo.Width := 230;
  FBtnCompararGrafo.Height := 28;
  FBtnCompararGrafo.Font.Style := [fsBold];
  FBtnCompararGrafo.OnClick := @OnCompararGrafoClick;

  FMemoDataset := TMemo.Create(Self);
  FMemoDataset.Parent := FTabDataset;
  FMemoDataset.Align := alClient;
  FMemoDataset.ReadOnly := True;
  FMemoDataset.ScrollBars := ssAutoBoth;
  FMemoDataset.Font.Name := 'Consolas';
  FMemoDataset.Font.Size := 9;

  MontarPlano;
  ConstruirAbaSetup;
  ConstruirAbaMonitor;
  FPageControl.ActivePageIndex := 0;
  OnAtualizarDatasetClick(nil);
end;

procedure TfrmStudio.MontarPlano;
var painel:TPanel;
begin
  FTabDataset.PageControl:=FOpc;
  FTabPDF.PageControl:=FOpc;
  FTabYouTube.PageControl:=FOpc;
  FTab10Topicos.PageControl:=FOpc;
  FTabProfessora.PageControl:=FOpc;
  FTabTreinoContinuo.PageControl:=FOpc;
  painel:=TPanel.Create(Self);
  painel.Parent:=FOpc.Parent;
  painel.Align:=alTop;
  painel.Height:=112;
  painel.BevelOuter:=bvNone;
  FRun:=TButton.Create(Self);
  FRun.Parent:=painel;
  FRun.Align:=alRight;
  FRun.Width:=190;
  FRun.BorderSpacing.Around:=10;
  FRun.Caption:='Executar selecionados';
  FRun.OnClick:=@RodarPlano;
  FPlano:=TCheckListBox.Create(Self);
  FPlano.Parent:=painel;
  FPlano.Align:=alClient;
  FPlano.BorderSpacing.Around:=6;
  FPlano.Columns:=3;
  FPlano.Items.Add('1. Pré-treino limpo');
  FPlano.Items.Add('2. Documentos');
  FPlano.Items.Add('3. PDF');
  FPlano.Items.Add('4. YouTube por tema');
  FPlano.Items.Add('5. Vídeo por URL');
  FPlano.Items.Add('6. Tópicos');
  FPlano.Items.Add('7. IA Professora (revisado)');
  FPlano.Items.Add('8. Retreinar base');
  FPlano.Items.Add('9. Contínuo');
  FPlano.OnClick:=@SelecionarEtapa;
  FPlano.ItemIndex:=1;
  SelecionarEtapa(nil);
end;

procedure TfrmStudio.SelecionarEtapa(Sender:TObject);
begin
  case FPlano.ItemIndex of
    0,1,7: FOpc.ActivePage:=FTabDataset;
    2: FOpc.ActivePage:=FTabPDF;
    3,4: FOpc.ActivePage:=FTabYouTube;
    5: FOpc.ActivePage:=FTab10Topicos;
    6: FOpc.ActivePage:=FTabProfessora;
    8: FOpc.ActivePage:=FTabTreinoContinuo;
  end;
end;

procedure TfrmStudio.RodarPlano(Sender:TObject);
var i,n:Integer; alvo,docs:string; dados:TJSONData;
  procedure Exigir(ok:Boolean; const msg:string);
  begin
    if ok then Exit;
    FPlano.ItemIndex:=i;
    SelecionarEtapa(nil);
    raise Exception.Create(msg);
  end;
begin
  if FIsBusy or FEmPlano or FProfessoraGerando then Exit;
  alvo:=Trim(FCmbRedeAlvo.Text);
  docs:=Trim(FEditDocsRefPreTreino.Text);
  n:=0;
  try
    for i:=0 to FPlano.Count-1 do if FPlano.Checked[i] then
    begin
      Inc(n);
      case i of
        0,1: Exigir(DirectoryExists(docs) or FileExists(docs),'Confira o caminho dos documentos.');
        2: Exigir(FileExists(Trim(FEditCaminhoPDF.Text)) and SameText(ExtractFileExt(Trim(FEditCaminhoPDF.Text)),'.pdf'),'Escolha um PDF válido.');
        3: Exigir(Trim(FEditTema.Text)<>'','Informe o tema do YouTube.');
        4: Exigir(Trim(FEditVideoUrl.Text)<>'','Informe o vídeo.');
        5: Exigir(Trim(FMemoTopicos.Text)<>'','Preencha os tópicos.');
        6: begin
          Exigir(FPlano.Checked[0] or SameText(ExtractFileExt(alvo),'.ngs'),'A Professora requer uma rede .ngs.');
          FPlano.ItemIndex:=i;
          SelecionarEtapa(nil);
          dados:=GetJSON(FMemoProfessora.Text);
          try
            Exigir((dados.JSONType=jtObject) and (dados.FindPath('train') is TJSONArray)
              and (dados.FindPath('train').Count>0) and (dados.FindPath('validation') is TJSONArray),
              'Revise os dados train e validation da Professora.');
          finally dados.Free end;
        end;
      end;
    end;
    if n=0 then raise Exception.Create('Marque ao menos um tipo de treino.');
    if FPlano.Checked[0] and (MessageDlg('O pré-treino recria a base de pré-treino e usa essa rede nas próximas etapas. Continuar?',mtConfirmation,[mbYes,mbNo],0)<>mrYes) then Exit;
    FEmPlano:=True;
    FOpc.Enabled:=False;
    FPlano.Enabled:=False;
    FRun.Enabled:=False;
    FTabSetup.Enabled:=False;
    FCmbRedeAlvo.Parent.Enabled:=False;
    try
      for i:=0 to FPlano.Count-1 do if FPlano.Checked[i] then
      begin
        LogMsg('[PLANO] '+FPlano.Items[i]);
        FComandoOK:=False;
        case i of
          0: OnExecutarPreTreinoClick(nil);
          1: OnTreinarTodosDocsClick(nil);
          2: OnProcessarPDFClick(nil);
          3: OnBuscarYouTubeClick(nil);
          4: OnProcessarVideoClick(nil);
          5: OnGerar10TopicosClick(nil);
          6: OnTreinarProfessoraClick(nil);
          7: OnRetreinarTudoClick(nil);
          8: OnIniciarContinuoClick(nil);
        end;
        if not FComandoOK or FAbortRequested or FExitAfterSave then
        begin
          LogMsg('[PLANO] Interrompido em '+FPlano.Items[i]);
          Exit;
        end;
        if i=0 then alvo:=FCmbRedeAlvo.Text;
        if FCmbRedeAlvo.Text<>alvo then SelecionarRedeAlvo(alvo);
      end;
      LogMsg('[PLANO] Todas as etapas concluídas.');
    finally
      FEmPlano:=False;
      FOpc.Enabled:=True;
      FPlano.Enabled:=True;
      FRun.Enabled:=True;
      FTabSetup.Enabled:=True;
      FCmbRedeAlvo.Parent.Enabled:=True;
    end;
  except on e:Exception do begin LogMsg('[PLANO] '+e.Message); ShowMessage(e.Message) end end;
end;

procedure TfrmStudio.ConstruirAbaMonitor;
begin
  FTabMonitor := CriarAba('  📈 Monitor de Treino  ');
  FMonitorView := TNGTrainingMonitorView.Create(Self);
  FMonitorView.Parent := FTabMonitor;
  FMonitorView.OnStopAndSave := @OnMonitorStopAndSaveClick;
  FMonitorView.OnResumeCheckpoint := @OnMonitorResumeClick;
  FMonitorView.OnSaveAndExit := @OnMonitorSaveAndExitClick;
  FMonitorView.OnHardwareModeChanged := @OnMonitorHardwareModeChanged;
end;

procedure TfrmStudio.OnMonitorStopAndSaveClick(Sender: TObject);
begin
  if not FIsBusy then Exit;
  if Assigned(FMonitorView) then
    FMonitorView.AppendFeed('[PAUSANDO] Solicitada parada segura — salvando checkpoint e modelo no fim da etapa atual...');
  OnAbortarClick(Sender);
end;

procedure TfrmStudio.OnMonitorSaveAndExitClick(Sender: TObject);
begin
  FExitAfterSave := True;
  if FIsBusy then
  begin
    if Assigned(FMonitorView) then
      FMonitorView.AppendFeed('[SALVAR E SAIR] Pausando, salvando checkpoint + modelo e encerrando o NeuroGraph Studio...');
    if not FAbortRequested then
      OnAbortarClick(Sender);
  end
  else
  begin
    SalvarConfiguracoes;
    Close;
  end;
end;

procedure TfrmStudio.OnMonitorHardwareModeChanged(Sender: TObject; const AUseGPU, AUseCPU: Boolean);
begin
  if not Assigned(FSetMain) then FSetMain := EnsureSetMain;
  FSetMain.SetHardwareModes(AUseGPU, AUseCPU);
  FSetMain.SalvaContexto(False);
  AplicarSetupNaUI;
  AtualizarStatusGeral;
  LogMsg(Format('[HARDWARE AO VIVO] Gravado em neurograph.cfg -> GPU=%s | CPU=%s (%s)',
    [BoolToStr(AUseGPU, 'ON', 'OFF'), BoolToStr(AUseCPU, 'ON', 'OFF'), FSetMain.DeviceDisplayName]));
end;

procedure TfrmStudio.OnMonitorResumeClick(Sender: TObject);
var
  Ckpt: TNGMonitorState;
begin
  if FIsBusy then Exit;
  if not NGHasPendingCheckpoint(Ckpt) then
  begin
    ShowMessage('Nenhum ponto salvo (checkpoint) encontrado para retomar.');
    Exit;
  end;
  if Ckpt.ModelPath <> '' then
    SelecionarRedeAlvo(Ckpt.ModelPath);
  if (not FSetMain.UseOpenGL) and (not FSetMain.UseCPU) then
    FSetMain.SetHardwareModes(Ckpt.UsingGPU, Ckpt.UsingCPU or (not Ckpt.UsingGPU));
  FSetMain.UseGraph := Ckpt.UseGraph;
  FSetMain.SalvaContexto(False);
  AplicarSetupNaUI;
  FPageControl.ActivePage := FTabMonitor;
  if Assigned(FMonitorView) then
    FMonitorView.AppendFeed(Format('=== RETOMANDO CHECKPOINT: %s (Época %d/%d | Etapa %d/%d) ===',
      [Ckpt.TaskName, Ckpt.CurrentEpoch + 1, Ckpt.TotalEpochs, Ckpt.ProcessedSteps, Ckpt.TotalSteps]));
  ExecutarComandoTreino(['--retomar-checkpoint']);
end;

procedure TfrmStudio.ConstruirAbaSetup;
var
  GrpHW, GrpArq, GrpPersist: TGroupBox;
  Lbl: TLabel;
begin
  FTabSetup := CriarAba('  ⚙️ Setup  ');

  GrpHW := TGroupBox.Create(Self);
  GrpHW.Parent := FTabSetup;
  GrpHW.Align := alTop;
  GrpHW.Height := 190;
  GrpHW.Caption := ' Hardware de Treinamento (CPU, Placa Gráfica ou Híbrido GPU + CPU) ';

  FRgDeviceTreino := TRadioGroup.Create(Self);
  FRgDeviceTreino.Parent := GrpHW;
  FRgDeviceTreino.Caption := ' Selecione o Processador de Treinamento (também alternável AO VIVO no Monitor) ';
  FRgDeviceTreino.SetBounds(14, 18, 548, 106);
  FRgDeviceTreino.Items.Add('💻 Somente CPU — Processador Multi-Thread (Compatibilidade Universal)');
  FRgDeviceTreino.Items.Add('🎮 Somente GPU — CUDA (motor nativo) ou OpenGL');
  FRgDeviceTreino.Items.Add('⚡ Híbrido — GPU + CPU (Usar tudo que tiver ao mesmo tempo)');
  FRgDeviceTreino.ItemIndex := NG_DEVICE_CPU;
  FRgDeviceTreino.OnClick := @OnSetupDeviceChange;

  Lbl := TLabel.Create(Self);
  Lbl.Parent := GrpHW;
  Lbl.Caption := 'Threads CPU (0 = Automático):';
  Lbl.SetBounds(576, 28, 185, 18);

  FSpinSetupThreads := TSpinEdit.Create(Self);
  FSpinSetupThreads.Parent := GrpHW;
  FSpinSetupThreads.SetBounds(766, 24, 72, 24);
  FSpinSetupThreads.MinValue := 0;
  FSpinSetupThreads.MaxValue := 64;
  FSpinSetupThreads.Value := 0;
  FSpinSetupThreads.OnChange := @OnSetupOptionChange;

  FBtnTestarGPU := TButton.Create(Self);
  FBtnTestarGPU.Parent := GrpHW;
  FBtnTestarGPU.Caption := '🧪 Testar Placa Gráfica (OpenGL)';
  FBtnTestarGPU.SetBounds(576, 62, 262, 34);
  FBtnTestarGPU.Font.Style := [fsBold];
  FBtnTestarGPU.OnClick := @OnTestarGPUClick;

  FLblGPUInfo := TLabel.Create(Self);
  FLblGPUInfo.Parent := GrpHW;
  FLblGPUInfo.SetBounds(14, 134, 960, 38);
  FLblGPUInfo.WordWrap := True;
  FLblGPUInfo.Font.Style := [fsBold];
  FLblGPUInfo.Font.Color := clNavy;
  FLblGPUInfo.Caption := 'Status GPU: Clique em "Testar Placa Gráfica (OpenGL)" para verificar sua GPU e medir o ganho sobre a CPU.';

  GrpArq := TGroupBox.Create(Self);
  GrpArq.Parent := FTabSetup;
  GrpArq.Align := alTop;
  GrpArq.Height := 102;
  GrpArq.Caption := ' Arquitetura & Preferências de Treinamento ';

  FChkSetupUseGraph := TCheckBox.Create(Self);
  FChkSetupUseGraph.Parent := GrpArq;
  FChkSetupUseGraph.Caption := 'Usar Grafo Associativo (Wide+Deep) — desmarque para treinar somente MLP Puro (Sem Grafo)';
  FChkSetupUseGraph.SetBounds(14, 18, 660, 22);
  FChkSetupUseGraph.Checked := True;
  FChkSetupUseGraph.Font.Style := [fsBold];
  FChkSetupUseGraph.OnClick := @OnSetupOptionChange;

  Lbl := TLabel.Create(Self);
  Lbl.Parent := GrpArq;
  Lbl.Caption := 'Pasta Docs Referência:';
  Lbl.SetBounds(14, 48, 140, 18);

  FEditSetupDocsRef := TEdit.Create(Self);
  FEditSetupDocsRef.Parent := GrpArq;
  FEditSetupDocsRef.SetBounds(158, 44, 620, 24);
  FEditSetupDocsRef.Text := NGPath('treino/bases/base_pretreino/documentos_referencia');
  FEditSetupDocsRef.OnExit := @OnSetupOptionChange;

  FLblSetupResumo := TLabel.Create(Self);
  FLblSetupResumo.Parent := GrpArq;
  FLblSetupResumo.SetBounds(14, 74, 960, 18);
  FLblSetupResumo.Font.Style := [fsBold];
  FLblSetupResumo.Font.Color := $00006600;
  FLblSetupResumo.Caption := 'Modo Ativo: CPU (Processador Multi-Thread) | Grafo Associativo: ATIVO';

  GrpPersist := TGroupBox.Create(Self);
  GrpPersist.Parent := FTabSetup;
  GrpPersist.Align := alClient;
  GrpPersist.Caption := ' Persistência via fsetmain.pas (Padrão MNote2 — neurograph.cfg) ';

  FLblSetupCfgPath := TLabel.Create(Self);
  FLblSetupCfgPath.Parent := GrpPersist;
  FLblSetupCfgPath.SetBounds(14, 18, 720, 20);
  FLblSetupCfgPath.Font.Style := [fsBold];
  FLblSetupCfgPath.Caption := 'Arquivo de Setup (fsetmain.pas): ' + FSetMain.ConfigFilePath;

  FBtnSalvarSetup := TButton.Create(Self);
  FBtnSalvarSetup.Parent := GrpPersist;
  FBtnSalvarSetup.Caption := '💾 Salvar Setup (fsetmain.pas)';
  FBtnSalvarSetup.SetBounds(14, 44, 235, 32);
  FBtnSalvarSetup.Font.Style := [fsBold];
  FBtnSalvarSetup.OnClick := @OnSalvarSetupClick;

  FBtnResetSetup := TButton.Create(Self);
  FBtnResetSetup.Parent := GrpPersist;
  FBtnResetSetup.Caption := '↩️ Restaurar Padrões';
  FBtnResetSetup.SetBounds(258, 44, 175, 32);
  FBtnResetSetup.OnClick := @OnResetSetupClick;

  FMemoSetupPreview := TMemo.Create(Self);
  FMemoSetupPreview.Parent := GrpPersist;
  FMemoSetupPreview.SetBounds(14, 84, 960, 110);
  FMemoSetupPreview.Anchors := [akTop, akLeft, akRight, akBottom];
  FMemoSetupPreview.ReadOnly := True;
  FMemoSetupPreview.ScrollBars := ssVertical;
  FMemoSetupPreview.Font.Name := 'Consolas';
  FMemoSetupPreview.Font.Size := 9;
  FMemoSetupPreview.Color := $00F7F9FB;
end;

procedure TfrmStudio.AplicarSetupNaUI;
var
  ThLabel: string;
begin
  if not Assigned(FSetMain) then FSetMain := EnsureSetMain;
  FSyncingSetup := True;
  try
    if Assigned(FRgDeviceTreino) then
    begin
      if FSetMain.UseOpenGL and FSetMain.UseCPU then
        FRgDeviceTreino.ItemIndex := NG_DEVICE_HYBRID_GPU_CPU
      else if FSetMain.UseOpenGL then
        FRgDeviceTreino.ItemIndex := NG_DEVICE_GPU_OPENGL
      else
        FRgDeviceTreino.ItemIndex := NG_DEVICE_CPU;
    end;
    if Assigned(FMonitorView) then
      FMonitorView.SetHardwareToggles(FSetMain.UseOpenGL, FSetMain.UseCPU);
    if Assigned(FChkUsarOpenGL) then
      FChkUsarOpenGL.Checked := FSetMain.UseOpenGL;
    if Assigned(FSpinSetupThreads) then
      FSpinSetupThreads.Value := FSetMain.CPUThreads;
    if Assigned(FChkSetupUseGraph) then
      FChkSetupUseGraph.Checked := FSetMain.UseGraph;
    if Assigned(FChkUsarGrafo) then
      FChkUsarGrafo.Checked := FSetMain.UseGraph;
    if FSetMain.DocsReferenciaDir <> '' then
    begin
      if Assigned(FEditSetupDocsRef) then
        FEditSetupDocsRef.Text := FSetMain.DocsReferenciaDir;
      if Assigned(FEditDocsRefPreTreino) then
        FEditDocsRefPreTreino.Text := FSetMain.DocsReferenciaDir;
    end;
    if Assigned(FLblSetupCfgPath) then
      FLblSetupCfgPath.Caption := 'Arquivo de Setup (fsetmain.pas): ' + FSetMain.ConfigFilePath;
    if Assigned(FLblSetupResumo) then
    begin
      if FSetMain.CPUThreads <= 0 then ThLabel := 'Auto' else ThLabel := IntToStr(FSetMain.CPUThreads);
      FLblSetupResumo.Caption := Format('Modo Ativo: %s | Grafo Associativo: %s | Threads CPU: %s',
        [FSetMain.DeviceDisplayName, BoolToStr(FSetMain.UseGraph, 'ATIVO', 'DESATIVADO (MLP Puro)'), ThLabel]);
    end;
  finally
    FSyncingSetup := False;
  end;
  AtualizarPreviewSetupCfg;
end;

procedure TfrmStudio.SincronizarUIParaFSetMain(const ASalvarArquivo: Boolean);
var
  ThLabel: string;
begin
  if not Assigned(FSetMain) then FSetMain := EnsureSetMain;
  if Assigned(FRgDeviceTreino) then
    FSetMain.TrainingDevice := FRgDeviceTreino.ItemIndex
  else if Assigned(FChkUsarOpenGL) then
    FSetMain.UseOpenGL := FChkUsarOpenGL.Checked;

  if Assigned(FSpinSetupThreads) then
    FSetMain.CPUThreads := FSpinSetupThreads.Value;
  if Assigned(FChkSetupUseGraph) then
    FSetMain.UseGraph := FChkSetupUseGraph.Checked
  else if Assigned(FChkUsarGrafo) then
    FSetMain.UseGraph := FChkUsarGrafo.Checked;

  if Assigned(FCmbRedeAlvo) then FSetMain.RedeAlvo := Trim(FCmbRedeAlvo.Text);
  if Assigned(FEditSetupDocsRef) and (Trim(FEditSetupDocsRef.Text) <> '') then
    FSetMain.DocsReferenciaDir := Trim(FEditSetupDocsRef.Text)
  else if Assigned(FEditDocsRefPreTreino) and (Trim(FEditDocsRefPreTreino.Text) <> '') then
    FSetMain.DocsReferenciaDir := Trim(FEditDocsRefPreTreino.Text);

  FSetMain.PosX := Left;
  FSetMain.PosY := Top;
  FSetMain.Width := Width;
  FSetMain.Height := Height;

  if Assigned(FLblSetupResumo) then
  begin
    if FSetMain.CPUThreads <= 0 then ThLabel := 'Auto' else ThLabel := IntToStr(FSetMain.CPUThreads);
    FLblSetupResumo.Caption := Format('Modo Ativo: %s | Grafo Associativo: %s | Threads CPU: %s',
      [FSetMain.DeviceDisplayName, BoolToStr(FSetMain.UseGraph, 'ATIVO', 'DESATIVADO (MLP Puro)'), ThLabel]);
  end;

  if ASalvarArquivo then
  begin
    FSetMain.SalvaContexto(False);
    AtualizarPreviewSetupCfg;
  end;
end;

procedure TfrmStudio.AtualizarPreviewSetupCfg;
begin
  if (not Assigned(FMemoSetupPreview)) or (not Assigned(FSetMain)) then Exit;
  if FileExists(FSetMain.ConfigFilePath) then
  begin
    try
      FMemoSetupPreview.Lines.LoadFromFile(FSetMain.ConfigFilePath);
    except
    end;
  end
  else
  begin
    FMemoSetupPreview.Clear;
    FMemoSetupPreview.Lines.Add('(Ainda não salvo — clique em "Salvar Setup (fsetmain.pas)" para gravar ' + FSetMain.ConfigFilePath + ')');
  end;
end;

procedure TfrmStudio.OnSetupDeviceChange(Sender: TObject);
begin
  if FSyncingSetup then Exit;
  FSyncingSetup := True;
  try
    if Assigned(FChkUsarOpenGL) and Assigned(FRgDeviceTreino) then
      FChkUsarOpenGL.Checked := (FRgDeviceTreino.ItemIndex in [NG_DEVICE_GPU_OPENGL, NG_DEVICE_HYBRID_GPU_CPU]);
  finally
    FSyncingSetup := False;
  end;
  SincronizarUIParaFSetMain(FConfigLoaded);
  if Assigned(FMonitorView) then
    FMonitorView.SetHardwareToggles(FSetMain.UseOpenGL, FSetMain.UseCPU);
  AtualizarStatusGeral;
  if FConfigLoaded then
    LogMsg('[SETUP fsetmain.pas] Dispositivo de treinamento salvo: ' + FSetMain.DeviceDisplayName);
end;

procedure TfrmStudio.OnSetupOptionChange(Sender: TObject);
begin
  if FSyncingSetup then Exit;
  FSyncingSetup := True;
  try
    if Assigned(FChkUsarGrafo) and Assigned(FChkSetupUseGraph) then
      FChkUsarGrafo.Checked := FChkSetupUseGraph.Checked;
    if Assigned(FEditDocsRefPreTreino) and Assigned(FEditSetupDocsRef) and (Trim(FEditSetupDocsRef.Text) <> '') then
      FEditDocsRefPreTreino.Text := FEditSetupDocsRef.Text;
  finally
    FSyncingSetup := False;
  end;
  SincronizarUIParaFSetMain(FConfigLoaded);
  AtualizarStatusGeral;
end;

procedure TfrmStudio.OnDatasetHardwareToggle(Sender: TObject);
begin
  if FSyncingSetup then Exit;
  FSyncingSetup := True;
  try
    if Assigned(FRgDeviceTreino) and Assigned(FChkUsarOpenGL) then
    begin
      if FChkUsarOpenGL.Checked then
        FRgDeviceTreino.ItemIndex := NG_DEVICE_GPU_OPENGL
      else
        FRgDeviceTreino.ItemIndex := NG_DEVICE_CPU;
    end;
    if Assigned(FChkSetupUseGraph) and Assigned(FChkUsarGrafo) then
      FChkSetupUseGraph.Checked := FChkUsarGrafo.Checked;
  finally
    FSyncingSetup := False;
  end;
  SincronizarUIParaFSetMain(FConfigLoaded);
  AtualizarStatusGeral;
  if FConfigLoaded then
    LogMsg(Format('[SETUP fsetmain.pas] Sincronizado: %s | Grafo=%s',
      [FSetMain.DeviceDisplayName, BoolToStr(FSetMain.UseGraph, 'ON', 'OFF')]));
end;

procedure TfrmStudio.OnTestarGPUClick(Sender: TObject);
var
  GLProbe: TNGOpenGLAccelerator;
  MaxErr: Single;
  GpuMs, CpuMs, Speedup: Double;
begin
  GLProbe := TNGOpenGLAccelerator.Create;
  try
    if GLProbe.RunSelfTest(MaxErr, GpuMs, CpuMs) then
    begin
      if GpuMs > 0.001 then Speedup := CpuMs / GpuMs else Speedup := 1.0;
      FLblGPUInfo.Font.Color := $00006600;
      FLblGPUInfo.Caption := Format('✔ %s | SelfTest OK (MaxErr=%.2e | GPU=%.2f ms vs CPU=%.2f ms -> %.2fx)',
        [GLProbe.SummaryText, MaxErr, GpuMs, CpuMs, Speedup]);
      LogMsg('[GPU OPENGL OK] ' + FLblGPUInfo.Caption);
    end
    else
    begin
      FLblGPUInfo.Font.Color := $000000B0;
      FLblGPUInfo.Caption := '⚠️ ' + GLProbe.SummaryText + ' — O teste é apenas OpenGL; CUDA nativo pode estar disponível.';
      LogMsg('[GPU OPENGL AVISO] ' + FLblGPUInfo.Caption);
    end;
  finally
    GLProbe.Free;
  end;
end;

procedure TfrmStudio.OnSalvarSetupClick(Sender: TObject);
begin
  FConfigLoaded := True;
  SincronizarUIParaFSetMain(True);
  SalvarConfiguracoes;
  AtualizarStatusGeral;
  LogMsg(Format('[SETUP SALVO via fsetmain.pas] %s | Dispositivo: %s | Grafo: %s',
    [FSetMain.ConfigFilePath, FSetMain.DeviceDisplayName, BoolToStr(FSetMain.UseGraph, 'SIM', 'NÃO')]));
  ShowMessage('Setup salvo via fsetmain.pas com sucesso!'#13#10 +
    'Dispositivo: ' + FSetMain.DeviceDisplayName + #13#10 +
    'Arquivo: ' + FSetMain.ConfigFilePath);
end;

procedure TfrmStudio.OnResetSetupClick(Sender: TObject);
begin
  FSetMain.Default;
  FSetMain.SalvaContexto(False);
  AplicarSetupNaUI;
  AtualizarStatusGeral;
  LogMsg('[SETUP fsetmain.pas] Padrões restaurados (CPU Multi-Thread + Grafo Ativo) e salvos em: ' + FSetMain.ConfigFilePath);
end;

procedure TfrmStudio.ConstruirAbaProfessora;
var
  Painel: TPanel;
  Lbl: TLabel;
begin
  FProfessoraGerando := False;
  FProfessora := TCHATGPT.Create(Self);
  FProfessora.Streaming := False;
  FProfessora.OnRequestComplete := @OnProfessoraCompleta;
  FTabProfessora := CriarAba('  IA Professora → Aluna  ');
  Painel := TPanel.Create(Self);
  Painel.Parent := FTabProfessora;
  Painel.Align := alTop;
  Painel.Height := 188;
  Painel.BevelOuter := bvNone;
  Lbl := TLabel.Create(Self);
  Lbl.Parent := Painel;
  Lbl.SetBounds(12, 8, 900, 20);
  Lbl.Caption := 'Professora: provedor/modelo da aba Provedores & Modelos. Aluna: rede .ngs selecionada no topo.';
  FEditTemaProfessora := TEdit.Create(Self);
  FEditTemaProfessora.Parent := Painel;
  FEditTemaProfessora.SetBounds(12, 34, 530, 28);
  FEditTemaProfessora.Text := 'Conceitos básicos de energia solar';
  Lbl := TLabel.Create(Self);
  Lbl.Parent := Painel;
  Lbl.SetBounds(12, 74, 80, 20);
  Lbl.Caption := 'Pares treino:';
  FSpinParesProfessora := TSpinEdit.Create(Self);
  FSpinParesProfessora.Parent := Painel;
  FSpinParesProfessora.SetBounds(100, 70, 72, 28);
  FSpinParesProfessora.MinValue := 2;
  FSpinParesProfessora.MaxValue := 100;
  FSpinParesProfessora.Value := 10;
  Lbl := TLabel.Create(Self);
  Lbl.Parent := Painel;
  Lbl.SetBounds(190, 74, 60, 20);
  Lbl.Caption := 'Épocas:';
  FSpinEpocasProfessora := TSpinEdit.Create(Self);
  FSpinEpocasProfessora.Parent := Painel;
  FSpinEpocasProfessora.SetBounds(254, 70, 72, 28);
  FSpinEpocasProfessora.MinValue := 1;
  FSpinEpocasProfessora.MaxValue := 1000;
  FSpinEpocasProfessora.Value := 60;
  FBtnGerarProfessora := TButton.Create(Self);
  FBtnGerarProfessora.Parent := Painel;
  FBtnGerarProfessora.SetBounds(12, 108, 170, 32);
  FBtnGerarProfessora.Caption := '1. Gerar exemplos';
  FBtnGerarProfessora.OnClick := @OnGerarProfessoraClick;
  FBtnTreinarProfessora := TButton.Create(Self);
  FBtnTreinarProfessora.Parent := Painel;
  FBtnTreinarProfessora.SetBounds(192, 108, 240, 32);
  FBtnTreinarProfessora.Caption := '2. Treinar com exemplos revisados';
  FBtnTreinarProfessora.OnClick := @OnTreinarProfessoraClick;
  FBtnCancelarProfessora := TButton.Create(Self);
  FBtnCancelarProfessora.Parent := Painel;
  FBtnCancelarProfessora.SetBounds(442, 108, 160, 32);
  FBtnCancelarProfessora.Caption := 'Cancelar geração';
  FBtnCancelarProfessora.Enabled := False;
  FBtnCancelarProfessora.OnClick := @OnCancelarProfessoraClick;
  FLblProfessora := TLabel.Create(Self);
  FLblProfessora.Parent := Painel;
  FLblProfessora.SetBounds(12, 148, 940, 36);
  FLblProfessora.WordWrap := True;
  FLblProfessora.Caption := 'Revise o JSON abaixo. Validação fica fora do treino. Só promove pesos com melhoria e sem regressão na base; mantém backup e relatório. Use Parar no console para interromper.';
  FMemoProfessora := TMemo.Create(Self);
  FMemoProfessora.Parent := FTabProfessora;
  FMemoProfessora.Align := alClient;
  FMemoProfessora.ScrollBars := ssBoth;
  FMemoProfessora.WordWrap := False;
  FMemoProfessora.Font.Name := 'Consolas';
end;

procedure TfrmStudio.OnGerarProfessoraClick(Sender: TObject);
var
  Prompt: string;
begin
  if FIsBusy or FProfessoraGerando then Exit;
  if (FCmbProvider.ItemIndex < 0) or (Trim(FEditTemaProfessora.Text) = '') then
  begin
    ShowMessage('Configure o provedor/modelo e informe um tema.');
    Exit;
  end;
  if not ConfigurarIA(FProfessora) then Exit;
  Prompt := 'Crie exemplos corretos em português para uma IA aluna sobre: ' + FEditTemaProfessora.Text +
    '. Retorne SOMENTE um objeto JSON, sem markdown, com train e validation. ' +
    'Cada item contém question e answer, textos não vazios, resposta de até 60 tokens. ' +
    'Gere ' + IntToStr(FSpinParesProfessora.Value) + ' pares em train e pelo menos 4 em validation. ' +
    'Use perguntas distintas; validation deve testar o mesmo tema com perguntas inéditas. ' +
    'Não invente fatos. Formato: {"train":[{"question":"...","answer":"..."}],"validation":[{"question":"...","answer":"..."}]}';
  FProfessoraGerando := True;
  FBtnGerarProfessora.Enabled := False;
  FBtnTreinarProfessora.Enabled := False;
  FBtnCancelarProfessora.Enabled := True;
  FLblProfessora.Caption := 'Gerando com ' + FCmbModel.Text + '. Aguarde e revise os exemplos antes de treinar.';
  if not FProfessora.SendQuestionAsync(UTF8ToUTF16(Prompt)) then
    OnProfessoraCompleta(FProfessora, False);
end;

procedure TfrmStudio.OnCancelarProfessoraClick(Sender: TObject);
begin
  FProfessora.Cancel;
end;

procedure TfrmStudio.OnProfessoraCompleta(Sender: TObject; ASuccess: Boolean);
begin
  FProfessoraGerando := False;
  FBtnGerarProfessora.Enabled := not FIsBusy;
  FBtnTreinarProfessora.Enabled := not FIsBusy;
  FBtnCancelarProfessora.Enabled := False;
  if ASuccess then
  begin
    FMemoProfessora.Text := UTF16ToUTF8(FProfessora.Response);
    FLblProfessora.Caption := 'Exemplos recebidos. Confira os fatos e o JSON antes de clicar em Treinar. Resultados aparecerão no console inferior.';
  end
  else
    FLblProfessora.Caption := 'Geração cancelada ou falhou: ' + UTF16ToUTF8(FProfessora.LastError);
end;

procedure TfrmStudio.OnTreinarProfessoraClick(Sender: TObject);
var
  Dados: TJSONData;
  Arquivo: string;
begin
  if FIsBusy or FProfessoraGerando then Exit;
  if not SameText(ExtractFileExt(Trim(FCmbRedeAlvo.Text)), '.ngs') then
  begin
    ShowMessage('Selecione uma rede TokenGraph .ngs no topo. Esta aba não treina matrizes .ngm.');
    Exit;
  end;
  try
    Dados := GetJSON(FMemoProfessora.Text);
    try
      if Dados.JSONType <> jtObject then
        raise Exception.Create('Informe um objeto com train e validation.');
    finally
      Dados.Free;
    end;
    Arquivo := ExtractFilePath(ObterCaminhoAppTreino) + 'dados' + PathDelim + 'processados' + PathDelim + 'professora_revisado.json';
    ForceDirectories(ExtractFilePath(Arquivo));
    FMemoProfessora.Lines.SaveToFile(Arquivo);
    ExecutarComandoTreino(['--professora-dataset', Arquivo, '--professora-epocas', IntToStr(FSpinEpocasProfessora.Value)]);
  except
    on E: Exception do ShowMessage('Não foi possível iniciar: ' + E.Message);
  end;
end;

procedure TfrmStudio.ConstruirAbaTreinoContinuo;
var
  Lbl: TLabel;
  GrpParams: TGroupBox;
begin
  FTabTreinoContinuo := CriarAba('  🔄 Treino Contínuo (PT-BR)  ');

  Lbl := TLabel.Create(Self);
  Lbl.Parent := FTabTreinoContinuo;
  Lbl.Caption := 'Assuntos-Semente em Português (1 por linha):';
  Lbl.Left := 14;
  Lbl.Top := 10;
  Lbl.Font.Style := [fsBold];

  FMemoAssuntosContinuo := TMemo.Create(Self);
  FMemoAssuntosContinuo.Parent := FTabTreinoContinuo;
  FMemoAssuntosContinuo.Left := 14;
  FMemoAssuntosContinuo.Top := 30;
  FMemoAssuntosContinuo.Width := 445;
  FMemoAssuntosContinuo.Height := 120;
  FMemoAssuntosContinuo.ScrollBars := ssVertical;
  FMemoAssuntosContinuo.Font.Name := 'Segoe UI';
  FMemoAssuntosContinuo.Font.Size := 9;
  FMemoAssuntosContinuo.OnChange := @OnListaMemoChange;
  FMemoAssuntosContinuo.OnExit := @OnListaMemoExit;
  OnPadraoAssuntosContinuoClick(nil);

  Lbl := TLabel.Create(Self);
  Lbl.Parent := FTabTreinoContinuo;
  Lbl.Caption := 'Novo Assunto (PT):';
  Lbl.Left := 14;
  Lbl.Top := 158;

  FEditNovoAssuntoContinuo := TEdit.Create(Self);
  FEditNovoAssuntoContinuo.Parent := FTabTreinoContinuo;
  FEditNovoAssuntoContinuo.Left := 125;
  FEditNovoAssuntoContinuo.Top := 154;
  FEditNovoAssuntoContinuo.Width := 215;
  FEditNovoAssuntoContinuo.OnKeyPress := @OnNovoAssuntoContinuoKeyPress;

  FBtnAddAssuntoContinuo := TButton.Create(Self);
  FBtnAddAssuntoContinuo.Parent := FTabTreinoContinuo;
  FBtnAddAssuntoContinuo.Caption := '➕ Incluir';
  FBtnAddAssuntoContinuo.Left := 346;
  FBtnAddAssuntoContinuo.Top := 152;
  FBtnAddAssuntoContinuo.Width := 113;
  FBtnAddAssuntoContinuo.Height := 26;
  FBtnAddAssuntoContinuo.OnClick := @OnAddAssuntoContinuoClick;

  FBtnPadraoAssuntosContinuo := TButton.Create(Self);
  FBtnPadraoAssuntosContinuo.Parent := FTabTreinoContinuo;
  FBtnPadraoAssuntosContinuo.Caption := 'Restaurar Assuntos PT-BR';
  FBtnPadraoAssuntosContinuo.Left := 14;
  FBtnPadraoAssuntosContinuo.Top := 182;
  FBtnPadraoAssuntosContinuo.Width := 218;
  FBtnPadraoAssuntosContinuo.Height := 25;
  FBtnPadraoAssuntosContinuo.OnClick := @OnPadraoAssuntosContinuoClick;

  FBtnLimparAssuntosContinuo := TButton.Create(Self);
  FBtnLimparAssuntosContinuo.Parent := FTabTreinoContinuo;
  FBtnLimparAssuntosContinuo.Caption := '🧹 Limpar Assuntos';
  FBtnLimparAssuntosContinuo.Left := 240;
  FBtnLimparAssuntosContinuo.Top := 182;
  FBtnLimparAssuntosContinuo.Width := 219;
  FBtnLimparAssuntosContinuo.Height := 25;
  FBtnLimparAssuntosContinuo.OnClick := @OnLimparAssuntosContinuoClick;

  GrpParams := TGroupBox.Create(Self);
  GrpParams.Parent := FTabTreinoContinuo;
  GrpParams.Left := 14;
  GrpParams.Top := 212;
  GrpParams.Width := 445;
  GrpParams.Height := 92;
  GrpParams.Caption := ' Parâmetros do Ciclo Contínuo (IA + YouTube + Internet -> .NGM) ';

  Lbl := TLabel.Create(Self);
  Lbl.Parent := GrpParams;
  Lbl.Caption := 'Vídeos YT/Ciclo:';
  Lbl.Left := 10;
  Lbl.Top := 10;

  FSpinVideosPorCiclo := TSpinEdit.Create(Self);
  FSpinVideosPorCiclo.Parent := GrpParams;
  FSpinVideosPorCiclo.Left := 108;
  FSpinVideosPorCiclo.Top := 6;
  FSpinVideosPorCiclo.Width := 52;
  FSpinVideosPorCiclo.MinValue := 0;
  FSpinVideosPorCiclo.MaxValue := 5;
  FSpinVideosPorCiclo.Value := 2;

  Lbl := TLabel.Create(Self);
  Lbl.Parent := GrpParams;
  Lbl.Caption := 'Pares IA/Ciclo:';
  Lbl.Left := 172;
  Lbl.Top := 10;

  FSpinParesPorCiclo := TSpinEdit.Create(Self);
  FSpinParesPorCiclo.Parent := GrpParams;
  FSpinParesPorCiclo.Left := 262;
  FSpinParesPorCiclo.Top := 6;
  FSpinParesPorCiclo.Width := 58;
  FSpinParesPorCiclo.MinValue := 4;
  FSpinParesPorCiclo.MaxValue := 100;
  FSpinParesPorCiclo.Value := 12;

  Lbl := TLabel.Create(Self);
  Lbl.Parent := GrpParams;
  Lbl.Caption := 'Pausa (s):';
  Lbl.Left := 328;
  Lbl.Top := 10;

  FSpinIntervaloCiclo := TSpinEdit.Create(Self);
  FSpinIntervaloCiclo.Parent := GrpParams;
  FSpinIntervaloCiclo.Left := 386;
  FSpinIntervaloCiclo.Top := 6;
  FSpinIntervaloCiclo.Width := 48;
  FSpinIntervaloCiclo.MinValue := 1;
  FSpinIntervaloCiclo.MaxValue := 300;
  FSpinIntervaloCiclo.Value := 3;

  Lbl := TLabel.Create(Self);
  Lbl.Parent := GrpParams;
  Lbl.Caption := 'Máx. Ciclos (0=∞):';
  Lbl.Left := 10;
  Lbl.Top := 42;

  FSpinMaxCiclosContinuo := TSpinEdit.Create(Self);
  FSpinMaxCiclosContinuo.Parent := GrpParams;
  FSpinMaxCiclosContinuo.Left := 118;
  FSpinMaxCiclosContinuo.Top := 38;
  FSpinMaxCiclosContinuo.Width := 58;
  FSpinMaxCiclosContinuo.MinValue := 0;
  FSpinMaxCiclosContinuo.MaxValue := 10000;
  FSpinMaxCiclosContinuo.Value := 0;

  Lbl := TLabel.Create(Self);
  Lbl.Parent := GrpParams;
  Lbl.Caption := 'Páginas Web/Ciclo:';
  Lbl.Left := 184;
  Lbl.Top := 42;

  { Textos da internet em português: Wikipédia PT e, se configurados em
    config.json, SearXNG ou Brave Search. 0 desliga a fonte. }
  FSpinPaginasWebPorCiclo := TSpinEdit.Create(Self);
  FSpinPaginasWebPorCiclo.Parent := GrpParams;
  FSpinPaginasWebPorCiclo.Left := 294;
  FSpinPaginasWebPorCiclo.Top := 38;
  FSpinPaginasWebPorCiclo.Width := 48;
  FSpinPaginasWebPorCiclo.MinValue := 0;
  FSpinPaginasWebPorCiclo.MaxValue := 10;
  FSpinPaginasWebPorCiclo.Value := 2;

  FChkApenasPortugues := TCheckBox.Create(Self);
  FChkApenasPortugues.Parent := GrpParams;
  FChkApenasPortugues.Left := 352;
  FChkApenasPortugues.Top := 40;
  FChkApenasPortugues.Caption := 'Só PT-BR';
  FChkApenasPortugues.Checked := True;
  FChkApenasPortugues.Font.Style := [fsBold];

  FBtnIniciarContinuo := TButton.Create(Self);
  FBtnIniciarContinuo.Parent := FTabTreinoContinuo;
  FBtnIniciarContinuo.Caption := '▶️ Iniciar Treino Contínuo (IA + YouTube + Web)';
  FBtnIniciarContinuo.Left := 14;
  FBtnIniciarContinuo.Top := 310;
  FBtnIniciarContinuo.Width := 285;
  FBtnIniciarContinuo.Height := 32;
  FBtnIniciarContinuo.Font.Style := [fsBold];
  FBtnIniciarContinuo.OnClick := @OnIniciarContinuoClick;

  FBtnPararContinuo := TButton.Create(Self);
  FBtnPararContinuo.Parent := FTabTreinoContinuo;
  FBtnPararContinuo.Caption := '⏹️ Parar e Salvar';
  FBtnPararContinuo.Left := 305;
  FBtnPararContinuo.Top := 310;
  FBtnPararContinuo.Width := 154;
  FBtnPararContinuo.Height := 32;
  FBtnPararContinuo.Enabled := False;
  FBtnPararContinuo.Font.Style := [fsBold];
  FBtnPararContinuo.OnClick := @OnAbortarClick;

  FBtnRegerarNGM := TButton.Create(Self);
  FBtnRegerarNGM.Parent := FTabTreinoContinuo;
  FBtnRegerarNGM.Caption := '🔄 Regerar Matriz da IA (.NGM) dos Arquivos Existentes';
  FBtnRegerarNGM.Left := 14;
  FBtnRegerarNGM.Top := 346;
  FBtnRegerarNGM.Width := 445;
  FBtnRegerarNGM.Height := 30;
  FBtnRegerarNGM.OnClick := @OnRegerarNGMClick;

  // Painel Direito: Monitor de Ciclos Contínuos e Matriz NGM do Equipamento
  Lbl := TLabel.Create(Self);
  Lbl.Parent := FTabTreinoContinuo;
  Lbl.Caption := '📡 Monitor de Treino Contínuo && Geração de Matriz (.NGM / .NGS) em Português:';
  Lbl.Left := 472;
  Lbl.Top := 10;
  Lbl.Font.Style := [fsBold];

  FMemoMonitorContinuo := TMemo.Create(Self);
  FMemoMonitorContinuo.Parent := FTabTreinoContinuo;
  FMemoMonitorContinuo.Left := 472;
  FMemoMonitorContinuo.Top := 30;
  FMemoMonitorContinuo.Width := 512;
  FMemoMonitorContinuo.Height := 312;
  FMemoMonitorContinuo.Anchors := [akTop, akLeft, akRight, akBottom];
  FMemoMonitorContinuo.ReadOnly := True;
  FMemoMonitorContinuo.ScrollBars := ssAutoBoth;
  FMemoMonitorContinuo.Font.Name := 'Consolas';
  FMemoMonitorContinuo.Font.Size := 9;
  FMemoMonitorContinuo.Color := $F5FAF5;
  FMemoMonitorContinuo.Lines.Add('=== MODO DE TREINO CONTÍNUO (IA + YOUTUBE PT-BR) ===');
  FMemoMonitorContinuo.Lines.Add('1. Pesquisa vídeos didáticos no YouTube em Português (hl=pt&gl=BR).');
  FMemoMonitorContinuo.Lines.Add('2. Filtra títulos, legendas e perguntas/respostas estritamente em Português.');
  FMemoMonitorContinuo.Lines.Add('3. Usa a IA para gerar pares conceituais e sugerir o próximo assunto.');
  FMemoMonitorContinuo.Lines.Add('4. Treina a rede e exporta automaticamente a Matriz .NGM para o equipamento.');

  FLblStatusContinuo := TLabel.Create(Self);
  FLblStatusContinuo.Parent := FTabTreinoContinuo;
  FLblStatusContinuo.Left := 472;
  FLblStatusContinuo.Top := 350;
  FLblStatusContinuo.Anchors := [akLeft, akBottom];
  FLblStatusContinuo.Caption := 'Status Contínuo: Pronto para pesquisar (Filtro PT-BR ativo)';
  FLblStatusContinuo.Font.Style := [fsBold];
  FLblStatusContinuo.Font.Color := $006600;
end;

procedure TfrmStudio.ConstruirAbaChatGPT;
var
  GrpConfig, GrpPrompt, GrpResp: TGroupBox;
  PnlBtns: TPanel;
  Lbl: TLabel;
begin
  FTabChatGPT := CriarAba('  🤖 Provedores && Modelos (TCHATGPT)  ');

  // 1. GroupBox Configurações do Provedor e Modelo
  GrpConfig := TGroupBox.Create(Self);
  GrpConfig.Parent := FTabChatGPT;
  GrpConfig.Align := alTop;
  GrpConfig.Height := 181;
  GrpConfig.Caption := ' Configuração do Provedor, Modelos e Conexão (Componente TCHATGPT) ';

  // Linha 1: Provedor, Modelo, MaxTokens, Temp
  Lbl := TLabel.Create(Self);
  Lbl.Parent := GrpConfig;
  Lbl.Caption := 'Provedor:';
  Lbl.Left := 12;
  Lbl.Top := 14;

  FCmbProvider := TComboBox.Create(Self);
  FCmbProvider.Parent := GrpConfig;
  FCmbProvider.Left := 75;
  FCmbProvider.Top := 10;
  FCmbProvider.Width := 190;
  FCmbProvider.Style := csDropDownList;
  FCmbProvider.OnChange := @OnProviderChange;

  Lbl := TLabel.Create(Self);
  Lbl.Parent := GrpConfig;
  Lbl.Caption := 'Modelo:';
  Lbl.Left := 275;
  Lbl.Top := 14;

  FCmbModel := TComboBox.Create(Self);
  FCmbModel.Parent := GrpConfig;
  FCmbModel.Left := 325;
  FCmbModel.Top := 10;
  FCmbModel.Width := 340;
  FCmbModel.OnChange := @OnModelChange;

  Lbl := TLabel.Create(Self);
  Lbl.Parent := GrpConfig;
  Lbl.Caption := 'Max Tokens:';
  Lbl.Left := 675;
  Lbl.Top := 14;

  FSpinMaxTokens := TSpinEdit.Create(Self);
  FSpinMaxTokens.Parent := GrpConfig;
  FSpinMaxTokens.Left := 748;
  FSpinMaxTokens.Top := 10;
  FSpinMaxTokens.Width := 75;
  FSpinMaxTokens.MinValue := 64;
  FSpinMaxTokens.MaxValue := 32768;
  FSpinMaxTokens.Value := 1024;

  Lbl := TLabel.Create(Self);
  Lbl.Parent := GrpConfig;
  Lbl.Caption := 'Temp:';
  Lbl.Left := 835;
  Lbl.Top := 14;

  FEditTemperature := TEdit.Create(Self);
  FEditTemperature.Parent := GrpConfig;
  FEditTemperature.Left := 875;
  FEditTemperature.Top := 10;
  FEditTemperature.Width := 50;
  FEditTemperature.Text := '0.7';

  // Linha 2: URL / Endpoint e Chave Token
  Lbl := TLabel.Create(Self);
  Lbl.Parent := GrpConfig;
  Lbl.Caption := 'URL / Endpoint:';
  Lbl.Left := 12;
  Lbl.Top := 46;

  FEditEndpoint := TEdit.Create(Self);
  FEditEndpoint.Parent := GrpConfig;
  FEditEndpoint.Left := 115;
  FEditEndpoint.Top := 42;
  FEditEndpoint.Width := 460;

  Lbl := TLabel.Create(Self);
  Lbl.Parent := GrpConfig;
  Lbl.Caption := 'Token / Key:';
  Lbl.Left := 585;
  Lbl.Top := 46;

  FEditToken := TEdit.Create(Self);
  FEditToken.Parent := GrpConfig;
  FEditToken.Left := 660;
  FEditToken.Top := 42;
  FEditToken.Width := 265;
  FEditToken.EchoMode := emPassword;
  FEditEndpoint.OnChange:=@AlterouURL;
  FCmbModel.Style:=csDropDown;

  // Linha 3: Barra de Ações do TCHATGPT
  PnlBtns := TPanel.Create(Self);
  PnlBtns.Parent := GrpConfig;
  PnlBtns.Left := 12;
  PnlBtns.Top := 76;
  PnlBtns.Width := 940;
  PnlBtns.Height := 38;
  PnlBtns.BevelOuter := bvNone;

  FBtnTestarConexao := TButton.Create(Self);
  FBtnTestarConexao.Parent := PnlBtns;
  FBtnTestarConexao.Caption := '🧪 Testar Conexão';
  FBtnTestarConexao.Left := 0;
  FBtnTestarConexao.Top := 4;
  FBtnTestarConexao.Width := 140;
  FBtnTestarConexao.Height := 30;
  FBtnTestarConexao.OnClick := @OnTestarConexaoClick;

  FBtnEnviarChat := TButton.Create(Self);
  FBtnEnviarChat.Parent := PnlBtns;
  FBtnEnviarChat.Caption := '▶️ Enviar Pergunta';
  FBtnEnviarChat.Left := 148;
  FBtnEnviarChat.Top := 4;
  FBtnEnviarChat.Width := 130;
  FBtnEnviarChat.Height := 30;
  FBtnEnviarChat.OnClick := @OnEnviarChatClick;

  FBtnCancelarChat := TButton.Create(Self);
  FBtnCancelarChat.Parent := PnlBtns;
  FBtnCancelarChat.Caption := '⏹️ Cancelar';
  FBtnCancelarChat.Left := 284;
  FBtnCancelarChat.Top := 4;
  FBtnCancelarChat.Width := 90;
  FBtnCancelarChat.Height := 30;
  FBtnCancelarChat.Enabled := False;
  FBtnCancelarChat.OnClick := @OnCancelarChatClick;

  FBtnAdicionarAoDataset := TButton.Create(Self);
  FBtnAdicionarAoDataset.Parent := PnlBtns;
  FBtnAdicionarAoDataset.Caption := '➕ Usar Resposta para Treino do NeuroGraph';
  FBtnAdicionarAoDataset.Left := 380;
  FBtnAdicionarAoDataset.Top := 4;
  FBtnAdicionarAoDataset.Width := 270;
  FBtnAdicionarAoDataset.Height := 30;
  FBtnAdicionarAoDataset.OnClick := @OnAdicionarAoDatasetClick;

  FLblChatState := TLabel.Create(Self);
  FLblChatState.Parent := PnlBtns;
  FLblChatState.Left := 665;
  FLblChatState.Top := 11;
  FLblChatState.Caption := 'Estado: Aguardando (Idle)';
  FLblChatState.Font.Style := [fsBold];

  // 2. GroupBox Prompt (Pergunta)
  GrpPrompt := TGroupBox.Create(Self);
  GrpPrompt.Parent := FTabChatGPT;
  GrpPrompt.Align := alTop;
  GrpPrompt.Height := 110;
  GrpPrompt.Caption := ' Prompt / Pergunta para o Modelo ';

  FMemoPromptChat := TMemo.Create(Self);
  FMemoPromptChat.Parent := GrpPrompt;
  FMemoPromptChat.Align := alClient;
  FMemoPromptChat.ScrollBars := ssAutoVertical;
  FMemoPromptChat.Text := 'Explique em duas frases: o que é energia solar fotovoltaica?';

  // 3. GroupBox Resposta
  GrpResp := TGroupBox.Create(Self);
  GrpResp.Parent := FTabChatGPT;
  GrpResp.Align := alClient;
  GrpResp.Caption := ' Resposta Retornada pela IA (Streaming / Direta) ';

  FMemoRespChat := TMemo.Create(Self);
  FMemoRespChat.Parent := GrpResp;
  FMemoRespChat.Align := alClient;
  FMemoRespChat.ReadOnly := True;
  FMemoRespChat.ScrollBars := ssAutoBoth;
  FMemoRespChat.Font.Name := 'Segoe UI';
  FMemoRespChat.Font.Size := 10;

  with TButton.Create(Self) do begin
    Parent:=GrpConfig;
    SetBounds(12,116,220,30);
    Caption:='Salvar perfil e chave';
    OnClick:=@SalvarPerfil;
  end;
  with TLabel.Create(Self) do begin
    Parent:=GrpConfig;
    SetBounds(244,123,640,22);
    Caption:='Windows · Para esquecer a chave, apague o campo e salve o perfil novamente.';
  end;
  PopularProvedores;
end;

procedure TfrmStudio.PopularProvedores;
var
  P: TAIProvider;
begin
  FCmbProvider.Items.Clear;
  for P := Low(TAIProvider) to High(TAIProvider) do
    FCmbProvider.Items.Add(GetAIProviderName(P));

  FCmbProvider.ItemIndex := 0; // OpenAI por padrão
  OnProviderChange(nil);
end;

procedure TfrmStudio.OnProviderChange(Sender: TObject);
var
  ProvIdx: Integer;
  Prov: TAIProvider;
  ProvCatalogName: string;
  ModelList: TStringList;
  DefModel: string;
begin
  ProvIdx := FCmbProvider.ItemIndex;
  if ProvIdx < 0 then Exit;

  Prov := GetAIProviderFromIndex(ProvIdx);
  FEditToken.Clear;
  ProvCatalogName := GetAIProviderCatalogName(Prov);

  // 1. Atualiza endpoint padrão do provedor
  FEditEndpoint.Text := GetDefaultEndpointForProvider(Prov);

  // 2. Carrega todos os modelos oficiais associados a este provedor pelo catálogo
  ModelList := TStringList.Create;
  try
    GetAILLMModelsForProvider(ProvCatalogName, ModelList, False);

    FCmbModel.Items.Clear;
    if Prov=AIP_OPENAI then begin
      ModelList.Clear;
      ModelList.Add('gpt-5-mini');
      ModelList.Add('gpt-5');
      ModelList.Add('gpt-5.1');
    end;
    FCmbModel.Items.Assign(ModelList);

    // Se o catálogo não listar modelos para provedores customizados, adiciona sugestões
    if FCmbModel.Items.Count = 0 then
    begin
      case Prov of
        AIP_OPENAI: FCmbModel.Items.Add('gpt-4o-mini');
        AIP_LOCAL: FCmbModel.Items.Add('llama3.2:3b');
        AIP_GEMINI: FCmbModel.Items.Add('gemini-2.0-flash');
        AIP_CLAUDE: FCmbModel.Items.Add('claude-3-5-haiku-20241022');
        AIP_DEEPSEEK: FCmbModel.Items.Add('deepseek-chat');
        AIP_GROQ: FCmbModel.Items.Add('llama-3.3-70b-versatile');
        else FCmbModel.Text:='';
      end;
    end;

    DefModel := GetAILLMDefaultModel(ProvCatalogName);
    if Prov=AIP_OPENAI then DefModel:='gpt-5-mini';
    if (DefModel <> '') and (FCmbModel.Items.IndexOf(DefModel) >= 0) then
      FCmbModel.Text := DefModel
    else if FCmbModel.Items.Count > 0 then
      FCmbModel.ItemIndex := 0;

  finally
    ModelList.Free;
  end;

  OnModelChange(nil);
  LerPerfil;
end;

procedure TfrmStudio.OnModelChange(Sender: TObject);
var
  Info: TAILLMModelInfo;
  Prov: TAIProvider;
  CatalogName: string;
begin
  if FCmbProvider.ItemIndex < 0 then Exit;
  Prov := GetAIProviderFromIndex(FCmbProvider.ItemIndex);
  CatalogName := GetAIProviderCatalogName(Prov);

  if FindAILLMModel(CatalogName, Trim(FCmbModel.Text), Info) then
  begin
    FSpinMaxTokens.Value := Info.MaxTokens;
    FEditTemperature.Text := FloatToStr(Info.DefaultTemperature);
  end;
end;

procedure TfrmStudio.AlterouURL(Sender:TObject);
begin
  if Assigned(FEditToken) then FEditToken.Clear;
end;

function PerfilID(p:TAIProvider):string;
begin
  Result:='provedor_'+IntToStr(Ord(p))+'_'+StringReplace(GetAIProviderName(p),'/','_',[rfReplaceAll]);
end;

procedure TfrmStudio.ChaveTreino;
var u,m,t:string;
begin
  try
    if Perfil(PerfilID(AIP_OPENAI),False,u,m,t) and (u=GetDefaultEndpointForProvider(AIP_OPENAI)) and (t<>'') then
      FEditApiKey.Text:=t;
  except on e:Exception do LogMsg('Não foi possível abrir o perfil OpenAI: '+e.Message) end;
end;

procedure TfrmStudio.LerPerfil;
var u,m,t:string; p:TAIProvider;
begin
  if FCmbProvider.ItemIndex<0 then Exit;
  p:=GetAIProviderFromIndex(FCmbProvider.ItemIndex);
  try
    if Perfil(PerfilID(p),False,u,m,t) then begin
      FEditEndpoint.Text:=u;
      FCmbModel.Text:=m;
      FEditToken.Text:=t;
      if (p=AIP_OPENAI) and (u=GetDefaultEndpointForProvider(p)) and (t<>'') then FEditApiKey.Text:=t;
    end else if (p=AIP_OPENAI) and (FEditEndpoint.Text=GetDefaultEndpointForProvider(p)) then
      FEditToken.Text:=FEditApiKey.Text;
  except on e:Exception do begin FEditToken.Clear; ShowMessage('Falha lendo perfil: '+e.Message) end end;
end;

procedure TfrmStudio.SalvarPerfil(Sender:TObject);
var u,m,t:string; p:TAIProvider; ini:TIniFile;
begin
  if FCmbProvider.ItemIndex<0 then Exit;
  p:=GetAIProviderFromIndex(FCmbProvider.ItemIndex);
  u:=Trim(FEditEndpoint.Text); m:=Trim(FCmbModel.Text); t:=Trim(FEditToken.Text);
  if p in [AIP_CODEX,AIP_ANTIGRAVITY] then t:='';
  Perfil(PerfilID(p),True,u,m,t);
  if (p=AIP_OPENAI) and (u=GetDefaultEndpointForProvider(p)) then FEditApiKey.Text:=t;
  ini:=TIniFile.Create(ObterCaminhoIni);
  try
    if SameText(ini.ReadString('ChatGPT','Provider',''),FCmbProvider.Text) then ini.DeleteKey('ChatGPT','Token');
    if (p=AIP_OPENAI) and (u=GetDefaultEndpointForProvider(p)) then ini.DeleteKey('Geral','ApiKey');
  finally ini.Free end;
  SalvarConfiguracoes;
  ShowMessage('Perfil salvo para este usuário do Windows.');
end;

function TfrmStudio.ConfigurarIA(cliente:TCHATGPT):Boolean;
var p:TAIProvider; u,m,t:string; temp:Double;
begin
  Result:=False;
  if FCmbProvider.ItemIndex<0 then Exit;
  p:=GetAIProviderFromIndex(FCmbProvider.ItemIndex);
  u:=Trim(FEditEndpoint.Text); m:=Trim(FCmbModel.Text); t:=Trim(FEditToken.Text);
  if p in [AIP_CODEX,AIP_ANTIGRAVITY] then begin
    t:='';
    if not FileExists(u) then begin ShowMessage('Informe o executável do CLI instalado.'); Exit end;
  end else begin
    if (m='') or (m='default-model') then begin ShowMessage('Informe o identificador do modelo.'); Exit end;
    if ((Pos('https://',LowerCase(u))<>1) and (Pos('http://',LowerCase(u))<>1))
      or (Pos('ENDPOINT_ID',u)>0) or (Pos('WORKSPACE_ID',u)>0)
      or (Pos('?',u)>0) or (Pos('@',u)>0) then begin ShowMessage('Confira a URL completa, sem credenciais ou parâmetros.'); Exit end;
    if (t='') and not (p in [AIP_LOCAL,AIP_LLAMA_CPP,AIP_OPENAI_COMPATIBLE,AIP_NEURAL_API]) then begin
      ShowMessage('Informe a chave deste provedor.'); Exit end;
    if (t<>'') and (Pos('http://',LowerCase(u))=1) and
      (Pos('http://localhost:',LowerCase(u))<>1) and (Pos('http://127.0.0.1:',u)<>1) then begin
      ShowMessage('Use HTTPS para enviar a chave a servidores remotos.'); Exit end;
    if (Pos('https://',LowerCase(u))=1) and not AIEnsureOpenSSLRuntimeLoaded then begin
      ShowMessage('OpenSSL indisponível. Confira libssl e libcrypto na pasta bin.'); Exit end;
  end;
  if not TryStrToFloat(StringReplace(StringReplace(Trim(FEditTemperature.Text),',','.',[rfReplaceAll]),'.',DefaultFormatSettings.DecimalSeparator,[rfReplaceAll]),temp)
     or (temp<0) or (temp>2) then begin ShowMessage('Temperatura válida de 0 a 2.'); Exit end;

  cliente.Provider:=p;
  cliente.URL:=UTF8ToUTF16(u);
  cliente.CustomModel:=UTF8ToUTF16(m);
  cliente.TOKEN:=UTF8ToUTF16(t);
  cliente.Temperature:=temp;
  cliente.MaxTokens:=FSpinMaxTokens.Value;
  Result:=True;
end;

procedure TfrmStudio.OnTestarConexaoClick(Sender: TObject);
var
  ProvIdx: Integer;
  Prov: TAIProvider;
  TestPrompt: string;
begin
  ProvIdx := FCmbProvider.ItemIndex;
  if ProvIdx < 0 then Exit;

  Prov := GetAIProviderFromIndex(ProvIdx);
  if not ConfigurarIA(FChatGPT) then Exit;

  FMemoRespChat.Clear;
  FMemoRespChat.Lines.Add('=== Testando Conexão com o Provedor: ' + GetAIProviderName(Prov) + ' ===');
  FMemoRespChat.Lines.Add('Modelo: ' + FCmbModel.Text);
  FMemoRespChat.Lines.Add('Endpoint: ' + FEditEndpoint.Text);
  FMemoRespChat.Lines.Add('Aguardando resposta...');

  FBtnTestarConexao.Enabled := False;
  FBtnEnviarChat.Enabled := False;
  FBtnCancelarChat.Enabled := True;
  FChatGPT.Streaming:=False;
  FIsTestingConnection := True;
  FTestStartTime := GetTickCount64;

  TestPrompt := 'Responda apenas: Conexão OK com ' + FCmbModel.Text + '!';
  if not FChatGPT.SendQuestionAsync(UTF8ToUTF16(TestPrompt)) then
  begin
    FMemoRespChat.Lines.Add('[ERRO] ' + UTF16ToUTF8(FChatGPT.LastError));
    FBtnTestarConexao.Enabled := True;
    FBtnEnviarChat.Enabled := True;
    FBtnCancelarChat.Enabled := False;
    FIsTestingConnection := False;
    FLblChatState.Caption := 'Estado: Erro na Conexão';
    FLblChatState.Font.Color := clRed;
  end;
end;

procedure TfrmStudio.OnEnviarChatClick(Sender: TObject);
var
  ProvIdx: Integer;
  Prov: TAIProvider;
  PromptStr: string;
begin
  ProvIdx := FCmbProvider.ItemIndex;
  if ProvIdx < 0 then Exit;

  PromptStr := Trim(FMemoPromptChat.Text);
  if PromptStr = '' then
  begin
    ShowMessage('Digite uma pergunta ou prompt para enviar.');
    Exit;
  end;

  Prov := GetAIProviderFromIndex(ProvIdx);
  if not ConfigurarIA(FChatGPT) then Exit;

  FMemoRespChat.Clear;
  FBtnTestarConexao.Enabled := False;
  FBtnEnviarChat.Enabled := False;
  FBtnCancelarChat.Enabled := True;
  FChatGPT.Streaming:=True;
  FIsTestingConnection := False;
  FTestStartTime := GetTickCount64;

  if not FChatGPT.SendQuestionAsync(UTF8ToUTF16(PromptStr)) then
  begin
    FMemoRespChat.Lines.Add('[ERRO] ' + UTF16ToUTF8(FChatGPT.LastError));
    FBtnTestarConexao.Enabled := True;
    FBtnEnviarChat.Enabled := True;
    FBtnCancelarChat.Enabled := False;
    FLblChatState.Caption := 'Estado: Erro no Envio';
    FLblChatState.Font.Color := clRed;
  end;
end;

procedure TfrmStudio.OnCancelarChatClick(Sender: TObject);
begin
  FChatGPT.Cancel;
  FBtnCancelarChat.Enabled := False;
  FLblChatState.Caption := 'Estado: Cancelado';
end;

procedure TfrmStudio.OnChatStreamStart(Sender: TObject);
begin
  if not FIsTestingConnection then
    FMemoRespChat.Clear;
end;

procedure TfrmStudio.OnChatStreamData(Sender: TObject; const AData: WideString);
begin
  FMemoRespChat.SelStart := Length(FMemoRespChat.Text);
  FMemoRespChat.SelText := UTF16ToUTF8(AData);
end;

procedure TfrmStudio.OnChatStateChange(Sender: TObject; AState: TAILLMRequestState);
begin
  case AState of
    lrsIdle:
    begin
      FLblChatState.Caption := 'Estado: Aguardando (Idle)';
      FLblChatState.Font.Color := clDefault;
    end;
    lrsConnecting:
    begin
      FLblChatState.Caption := 'Estado: Conectando ao Provedor...';
      FLblChatState.Font.Color := $000088DD;
    end;
    lrsReceiving:
    begin
      FLblChatState.Caption := 'Estado: Recebendo Resposta...';
      FLblChatState.Font.Color := clBlue;
    end;
    lrsCompleted:
    begin
      FLblChatState.Caption := 'Estado: Concluído com Sucesso!';
      FLblChatState.Font.Color := clGreen;
    end;
    lrsCancelled:
    begin
      FLblChatState.Caption := 'Estado: Cancelado';
      FLblChatState.Font.Color := clMaroon;
    end;
    lrsError:
    begin
      FLblChatState.Caption := 'Estado: Erro na Requisição';
      FLblChatState.Font.Color := clRed;
    end;
  end;
end;

procedure TfrmStudio.OnChatRequestComplete(Sender: TObject; ASuccess: Boolean);
begin
  FBtnTestarConexao.Enabled := True;
  FBtnEnviarChat.Enabled := True;
  FBtnCancelarChat.Enabled := False;

  if ASuccess and (Trim(FChatGPT.Response)<>'') then
  begin
    FMemoRespChat.Text:=UTF16ToUTF8(FChatGPT.Response);
    if FIsTestingConnection then FMemoRespChat.Lines.Add(Format('[OK] Resposta recebida em %d ms.',[GetTickCount64-FTestStartTime]));
  end
  else if ASuccess then begin
    FLblChatState.Caption:='Resposta vazia';
    FLblChatState.Font.Color:=clRed;
    FMemoRespChat.Lines.Add('[ERRO] Resposta vazia. Confira modelo e limite de tokens.');
  end
  else
  begin
    FMemoRespChat.Lines.Add('');
    FMemoRespChat.Lines.Add('[ERRO NA REQUISIÇÃO] ' + UTF16ToUTF8(FChatGPT.LastError));
  end;
end;

procedure TfrmStudio.OnAdicionarAoDatasetClick(Sender: TObject);
var
  Pergunta, Resposta: string;
  CaminhoJson: string;
  F: TFileStream;
  Parser: TJSONParser;
  Data: TJSONData;
  Arr: TJSONArray;
  NovoItem: TJSONObject;
begin
  Pergunta := Trim(FMemoPromptChat.Text);
  Resposta := Trim(FMemoRespChat.Text);

  if (Pergunta = '') or (Resposta = '') then
  begin
    ShowMessage('É necessário ter uma pergunta e uma resposta válidas para adicionar ao dataset.');
    Exit;
  end;

  CaminhoJson := ExtractFilePath(ObterCaminhoAppTreino) + 'dados\processados\dataset_curado.json';
  Arr := nil;

  if FileExists(CaminhoJson) then
  begin
    try
      F := TFileStream.Create(CaminhoJson, fmOpenReadWrite or fmShareDenyNone);
      try
        Data := GetJSON(F);
        if Assigned(Data) and (Data.JSONType = jtArray) then
          Arr := TJSONArray(Data)
        else if Assigned(Data) then
          Data.Free;
      finally
        F.Free;
      end;
    except
      Arr := nil;
    end;
  end;

  if not Assigned(Arr) then
    Arr := TJSONArray.Create;

  try
    NovoItem := TJSONObject.Create;
    NovoItem.Add('question', LowerCase(Pergunta));
    NovoItem.Add('answer', LowerCase(Resposta));
    NovoItem.Add('context', TJSONArray.Create);
    NovoItem.Add('category', 'chatgpt_direct');
    NovoItem.Add('origem', FCmbModel.Text);
    Arr.Add(NovoItem);

    ForceDirectories(ExtractFilePath(CaminhoJson));
    F := TFileStream.Create(CaminhoJson, fmCreate);
    try
      F.WriteBuffer(Arr.FormatJSON[1], Length(Arr.FormatJSON));
    finally
      F.Free;
    end;

    ShowMessage('Fato adicionado com sucesso ao dataset do NeuroGraph!');
    OnAtualizarDatasetClick(nil);

  finally
    Arr.Free;
  end;
end;

function TfrmStudio.CriarAba(const ATitulo: string): TTabSheet;
begin
  Result := TTabSheet.Create(FPageControl);
  Result.PageControl := FPageControl;
  Result.Caption := ATitulo;
end;

procedure TfrmStudio.GerarIconesEstado;
  procedure DesenharIcone(AIcon: TIcon; ACorFundo, ACorBorda, ACorNo, ACorPulso: TColor; AAtivo: Boolean);
  var
    Bmp: TBitmap;
  begin
    Bmp := TBitmap.Create;
    try
      Bmp.SetSize(32, 32);
      Bmp.PixelFormat := pf24bit;
      Bmp.Canvas.Brush.Color := ACorFundo;
      Bmp.Canvas.FillRect(0, 0, 32, 32);

      // Moldura circular / emblema da rede neural
      Bmp.Canvas.Pen.Color := ACorBorda;
      Bmp.Canvas.Pen.Width := 2;
      Bmp.Canvas.Brush.Color := ACorFundo;
      Bmp.Canvas.Ellipse(2, 2, 30, 30);

      // Sinapses (arestas do grafo)
      Bmp.Canvas.Pen.Color := ACorPulso;
      Bmp.Canvas.Pen.Width := 2;
      Bmp.Canvas.MoveTo(9, 10);
      Bmp.Canvas.LineTo(22, 9);
      Bmp.Canvas.MoveTo(9, 10);
      Bmp.Canvas.LineTo(16, 22);
      Bmp.Canvas.MoveTo(22, 9);
      Bmp.Canvas.LineTo(16, 22);

      // Neurônios (nós do grafo)
      Bmp.Canvas.Pen.Width := 1;
      Bmp.Canvas.Pen.Color := clWhite;
      Bmp.Canvas.Brush.Color := ACorNo;
      Bmp.Canvas.Ellipse(5, 6, 13, 14);
      Bmp.Canvas.Ellipse(18, 5, 26, 13);
      Bmp.Canvas.Brush.Color := ACorPulso;
      Bmp.Canvas.Ellipse(12, 18, 20, 26);

      // Indicador luminoso de atividade no canto inferior direito quando treinando
      if AAtivo then
      begin
        Bmp.Canvas.Pen.Color := clWhite;
        Bmp.Canvas.Brush.Color := ACorPulso;
        Bmp.Canvas.Ellipse(20, 20, 30, 30);
      end;

      AIcon.Assign(Bmp);
    finally
      Bmp.Free;
    end;
  end;
begin
  FIconIdle := TIcon.Create;
  FIconTrainA := TIcon.Create;
  FIconTrainB := TIcon.Create;

  // Estado Parado (Azul Escuro / Ciano)
  DesenharIcone(FIconIdle, $00662B00, $00CC8800, clWhite, $00FFCC44, False);
  // Estado Treinando Pulso A (Verde Vibrante + Amarelo)
  DesenharIcone(FIconTrainA, $00187A00, $0044FF00, clWhite, $0000FFFF, True);
  // Estado Treinando Pulso B (Laranja / Âmbar Vibrante + Branco)
  DesenharIcone(FIconTrainB, $000055CC, $0000A5FF, $0000FFFF, clWhite, True);
end;

procedure TfrmStudio.BuildTraySystem;
var
  Sep1, Sep2: TMenuItem;
begin
  GerarIconesEstado;

  FTrayPopup := TPopupMenu.Create(Self);

  FMnuRestaurar := TMenuItem.Create(Self);
  FMnuRestaurar.Caption := 'Abrir / Restaurar NeuroGraph Studio';
  FMnuRestaurar.Default := True;
  FMnuRestaurar.OnClick := @OnRestaurarDoRelogioClick;
  FTrayPopup.Items.Add(FMnuRestaurar);

  FMnuStatusTray := TMenuItem.Create(Self);
  FMnuStatusTray.Caption := 'Estado: Pronto (Parado)';
  FMnuStatusTray.Enabled := False;
  FTrayPopup.Items.Add(FMnuStatusTray);

  Sep1 := TMenuItem.Create(Self);
  Sep1.Caption := '-';
  FTrayPopup.Items.Add(Sep1);

  FMnuIniciarContinuoTray := TMenuItem.Create(Self);
  FMnuIniciarContinuoTray.Caption := '▶ Iniciar Treino Contínuo (IA + YouTube PT-BR)';
  FMnuIniciarContinuoTray.OnClick := @OnIniciarContinuoClick;
  FTrayPopup.Items.Add(FMnuIniciarContinuoTray);

  FMnuIniciarTopicosTray := TMenuItem.Create(Self);
  FMnuIniciarTopicosTray.Caption := '🚀 Iniciar Treino por Tópicos';
  FMnuIniciarTopicosTray.OnClick := @OnGerar10TopicosClick;
  FTrayPopup.Items.Add(FMnuIniciarTopicosTray);

  FMnuPararTray := TMenuItem.Create(Self);
  FMnuPararTray.Caption := '⏹ Parar Treino e Salvar Rede (.ngs/.ngm)';
  FMnuPararTray.Enabled := False;
  FMnuPararTray.OnClick := @OnAbortarClick;
  FTrayPopup.Items.Add(FMnuPararTray);

  Sep2 := TMenuItem.Create(Self);
  Sep2.Caption := '-';
  FTrayPopup.Items.Add(Sep2);

  FMnuSairTray := TMenuItem.Create(Self);
  FMnuSairTray.Caption := 'Sair';
  FMnuSairTray.OnClick := @OnSairPeloRelogioClick;
  FTrayPopup.Items.Add(FMnuSairTray);

  FTrayIcon := TTrayIcon.Create(Self);
  FTrayIcon.PopupMenu := FTrayPopup;
  FTrayIcon.Icon.Assign(FIconIdle);
  FTrayIcon.Hint := 'NeuroGraph Studio — Pronto (Parado)';
  FTrayIcon.OnClick := @OnTrayIconClick;
  FTrayIcon.OnDblClick := @OnRestaurarDoRelogioClick;
  FTrayIcon.Visible := True;

  Self.Icon.Assign(FIconIdle);
  Application.Icon.Assign(FIconIdle);

  FTrayTimer := TTimer.Create(Self);
  FTrayTimer.Interval := 550;
  FTrayTimer.Enabled := False;
  FTrayTimer.OnTimer := @OnTrayTimerTick;
end;

procedure TfrmStudio.AtualizarIconeRelogio;
var
  TextoStatus: string;
begin
  if not Assigned(FTrayIcon) then Exit;

  if FIsBusy then
  begin
    if FLastTrayStepText <> '' then
      TextoStatus := '⚡ TREINANDO: ' + Copy(FLastTrayStepText, 1, 90)
    else
      TextoStatus := '⚡ NeuroGraph Studio — TREINANDO REDE NEURAL...';

    FTrayIcon.Hint := Copy(TextoStatus, 1, 120);
    if Assigned(FMnuStatusTray) then
      FMnuStatusTray.Caption := TextoStatus;
    if Assigned(FMnuIniciarContinuoTray) then
      FMnuIniciarContinuoTray.Enabled := False;
    if Assigned(FMnuIniciarTopicosTray) then
      FMnuIniciarTopicosTray.Enabled := False;
    if Assigned(FMnuPararTray) then
      FMnuPararTray.Enabled := True;

    if FTrayPulseToggle then
    begin
      FTrayIcon.Icon.Assign(FIconTrainA);
      Self.Icon.Assign(FIconTrainA);
      if Assigned(FShapeStatusTreino) then
        FShapeStatusTreino.Brush.Color := $0000CC00;
    end
    else
    begin
      FTrayIcon.Icon.Assign(FIconTrainB);
      Self.Icon.Assign(FIconTrainB);
      if Assigned(FShapeStatusTreino) then
        FShapeStatusTreino.Brush.Color := $000088FF;
    end;

    if Assigned(FLblStatusTreinoBarra) then
    begin
      FLblStatusTreinoBarra.Caption := TextoStatus;
      FLblStatusTreinoBarra.Font.Color := $00007700;
    end;
    Caption := '⚡ [TREINANDO] NeuroGraph Studio — Treinador & Curador';
  end
  else
  begin
    FTrayIcon.Icon.Assign(FIconIdle);
    Self.Icon.Assign(FIconIdle);
    FTrayIcon.Hint := 'NeuroGraph Studio — Pronto (Parado)';
    if Assigned(FMnuStatusTray) then
      FMnuStatusTray.Caption := 'Estado: Pronto (Parado)';
    if Assigned(FMnuIniciarContinuoTray) then
      FMnuIniciarContinuoTray.Enabled := True;
    if Assigned(FMnuIniciarTopicosTray) then
      FMnuIniciarTopicosTray.Enabled := True;
    if Assigned(FMnuPararTray) then
      FMnuPararTray.Enabled := False;
    if Assigned(FShapeStatusTreino) then
      FShapeStatusTreino.Brush.Color := $00AA5500;
    if Assigned(FLblStatusTreinoBarra) then
    begin
      FLblStatusTreinoBarra.Caption := 'Ícone no Relógio Ativo — Estado: Pronto (Parado)';
      FLblStatusTreinoBarra.Font.Color := $00663300;
    end;
    Caption := 'NeuroGraph Studio — Treinador & Curador (Lazarus Desktop)';
  end;
end;

procedure TfrmStudio.OnTrayTimerTick(Sender: TObject);
begin
  FTrayPulseToggle := not FTrayPulseToggle;
  AtualizarIconeRelogio;
end;

procedure TfrmStudio.OnTrayIconClick(Sender: TObject);
begin
  OnRestaurarDoRelogioClick(Sender);
end;

procedure TfrmStudio.OnMinimizarParaRelogioClick(Sender: TObject);
begin
  Hide;
  if Assigned(FTrayIcon) then
  begin
    FTrayIcon.Visible := True;
    FTrayIcon.BalloonTitle := 'NeuroGraph Studio no Relógio';
    if FIsBusy then
      FTrayIcon.BalloonHint := 'O treinamento continua rodando em segundo plano! Clique no ícone perto do relógio para reabrir.'
    else
      FTrayIcon.BalloonHint := 'NeuroGraph Studio está na bandeja perto do relógio. Clique no ícone para reabrir.';
    FTrayIcon.ShowBalloonHint;
  end;
end;

procedure TfrmStudio.OnRestaurarDoRelogioClick(Sender: TObject);
begin
  Show;
  WindowState := wsNormal;
  BringToFront;
end;

procedure TfrmStudio.OnSairPeloRelogioClick(Sender: TObject);
begin
  OnMonitorSaveAndExitClick(Sender);
end;

procedure TfrmStudio.OnFormWindowStateChange(Sender: TObject);
begin
  if WindowState = wsMinimized then
    OnMinimizarParaRelogioClick(Sender);
end;

procedure TfrmStudio.LogMsg(const AMsg: string);
begin
  if Assigned(FMonitorView) and FMonitorView.ApplyMonitorLine(AMsg) then
    Exit;

  FMemoLog.Lines.Add(AMsg);
  FMemoLog.SelStart := Length(FMemoLog.Text);

  if FIsBusy and ((Pos('[TREINADO]', AMsg) > 0) or (Pos('[CICLO', AMsg) > 0) or
     (Pos('[Tópico', AMsg) > 0) or (Pos('[CONSOLIDAÇÃO', AMsg) > 0)) then
  begin
    FLastTrayStepText := Trim(AMsg);
    AtualizarIconeRelogio;
  end;

  if Assigned(FMemoResultadoTopicos) and FIsBusy then
  begin
    if (Pos('[Tópico', AMsg) > 0) or (Pos('[TREINADO]', AMsg) > 0) or
       (Pos('-> ', AMsg) > 0) or (Pos('[REDE SALVA', AMsg) > 0) or
       (Pos('[PARADA', AMsg) > 0) or (Pos('REDE ALVO', AMsg) > 0) or
       (Pos('CONSOLIDAÇÃO', AMsg) > 0) or (Pos('STATUS ', AMsg) > 0) then
    begin
      FMemoResultadoTopicos.Lines.Add(AMsg);
      FMemoResultadoTopicos.SelStart := Length(FMemoResultadoTopicos.Text);
    end;
    if Pos('[TREINADO]', AMsg) > 0 then
    begin
      FLblResumoTopicos.Caption := '⚡ ' + Trim(AMsg);
      AtualizarStatusGeral;
    end;
  end;

  if Assigned(FMemoMonitorContinuo) and FIsBusy then
  begin
    if (Pos('[CICLO', AMsg) > 0) or (Pos('[YOUTUBE-PT]', AMsg) > 0) or
       (Pos('[IA-PT]', AMsg) > 0) or (Pos('[MATRIZ NGM', AMsg) > 0) or
       (Pos('[REGERAÇÃO', AMsg) > 0) or (Pos('[TREINADO]', AMsg) > 0) or
       (Pos('-> [PT-BR]', AMsg) > 0) or (Pos('-> [YT]', AMsg) > 0) or
       (Pos('-> [IA]', AMsg) > 0) or (Pos('TREINO CONTÍNUO', AMsg) > 0) or
       (Pos('[CONSOLIDAÇÃO', AMsg) > 0) or (Pos('[CONCLUÍDO]', AMsg) > 0) then
    begin
      FMemoMonitorContinuo.Lines.Add(AMsg);
      FMemoMonitorContinuo.SelStart := Length(FMemoMonitorContinuo.Text);
    end;
    if (Pos('[CICLO', AMsg) > 0) or (Pos('[TREINADO]', AMsg) > 0) or (Pos('[MATRIZ NGM', AMsg) > 0) then
    begin
      FLblStatusContinuo.Caption := '⚡ ' + Trim(AMsg);
      AtualizarStatusGeral;
    end;
  end;

  Application.ProcessMessages;
end;

procedure TfrmStudio.SetBusy(const ABusy: Boolean);
begin
  FIsBusy := ABusy;
  if Assigned(FBtnGerarProfessora) then
    FBtnGerarProfessora.Enabled := not ABusy and not FProfessoraGerando;
  if Assigned(FBtnTreinarProfessora) then
    FBtnTreinarProfessora.Enabled := not ABusy and not FProfessoraGerando;
  FBtnBuscarYouTube.Enabled := not ABusy;
  FBtnProcessarVideo.Enabled := not ABusy;
  FBtnProcessarPDF.Enabled := not ABusy;
  FBtnGerar10Topicos.Enabled := not ABusy;
  FBtnAdicionarTopico.Enabled := True;
  FBtnPararTreinoTopicos.Enabled := ABusy;
  FBtnRetreinarTudo.Enabled := not ABusy;
  FBtnAbortar.Enabled := ABusy;
  if Assigned(FBtnIniciarContinuo) then FBtnIniciarContinuo.Enabled := not ABusy;
  if Assigned(FBtnPararContinuo) then FBtnPararContinuo.Enabled := ABusy;
  if Assigned(FBtnRegerarNGM) then FBtnRegerarNGM.Enabled := not ABusy;
  if Assigned(FBtnRegerarNGMTopo) then FBtnRegerarNGMTopo.Enabled := not ABusy;

  if ABusy then
  begin
    FLastTrayStepText := 'Iniciando treinamento da rede...';
    FTrayPulseToggle := True;
    if Assigned(FTrayTimer) then
      FTrayTimer.Enabled := True;
    AtualizarIconeRelogio;
    if Assigned(FTrayIcon) then
    begin
      FTrayIcon.BalloonTitle := '⚡ NeuroGraph: Treinamento Iniciado';
      FTrayIcon.BalloonHint := 'A rede neural está treinando. O ícone perto do relógio pisca em verde/laranja enquanto treina.';
      FTrayIcon.ShowBalloonHint;
    end;
    FProgressBar.Style := pbstMarquee;
    Screen.Cursor := crHourGlass;
  end
  else
  begin
    if Assigned(FTrayTimer) then
      FTrayTimer.Enabled := False;
    FLastTrayStepText := '';
    AtualizarIconeRelogio;
    if Assigned(FTrayIcon) then
    begin
      FTrayIcon.BalloonTitle := '✔ NeuroGraph: Treinamento Finalizado e Salvo';
      FTrayIcon.BalloonHint := 'Os pesos da rede neural foram atualizados e salvos com sucesso.';
      FTrayIcon.ShowBalloonHint;
    end;
    FProgressBar.Style := pbstNormal;
    FProgressBar.Position := 0;
    Screen.Cursor := crDefault;
    AtualizarStatusGeral;
  end;
  Application.ProcessMessages;
end;

function TfrmStudio.ObterCaminhoAppTreino: string;
var
  BaseDir: string;
begin
  BaseDir := ExtractFilePath(ParamStr(0));
  if FileExists(BaseDir + 'app_treino.py') then
    Exit(BaseDir + 'app_treino.py');
  if FileExists(BaseDir + '..\app_treino.py') then
    Exit(ExpandFileName(BaseDir + '..\app_treino.py'));
  if FileExists(BaseDir + '..\treino\app_treino.py') then
    Exit(ExpandFileName(BaseDir + '..\treino\app_treino.py'));
  Result := NGPath('treino/app_treino.py');
end;

function TfrmStudio.ObterPythonExe: string;
var pasta:string; sr:TSearchRec;
begin
  Result:=Trim(GetEnvironmentVariable('NEUROGRAPH_PYTHON'));
  if Result<>'' then begin
    if not FileExists(Result) then raise Exception.Create('Confira NEUROGRAPH_PYTHON.');
    Exit;
  end;
  {$IFDEF WINDOWS}
  pasta:=ExtractFilePath(ObterCaminhoAppTreino);
  Result:=pasta+'.venv\Scripts\python.exe';
  if FileExists(Result) then Exit;
  Result:=ExpandFileName(pasta+'..\.venv\Scripts\python.exe');
  if FileExists(Result) then Exit;
  Result:=FileSearch('python.exe',GetEnvironmentVariable('PATH'));
  if (Result<>'') and (Pos('\WINDOWSAPPS\',UpperCase(Result))=0) then Exit;
  pasta:=GetEnvironmentVariable('LOCALAPPDATA')+'\Programs\Python\';
  if FindFirst(pasta+'Python3*',faDirectory,sr)=0 then
  try
    repeat
      Result:=pasta+sr.Name+'\python.exe';
      if FileExists(Result) then Exit;
    until FindNext(sr)<>0;
  finally FindClose(sr) end;
  raise Exception.Create('Python não encontrado. Defina NEUROGRAPH_PYTHON com o caminho do python.exe.');
  {$ELSE}
  Result:='python3';
  {$ENDIF}
end;

procedure TfrmStudio.AtualizarStatusGeral;
var
  CaminhoModelo: string;
  Info: TSearchRec;
  TamMB: Double;
begin
  if Trim(FEditApiKey.Text) <> '' then
  begin
    FLblApiStatus.Caption := '● OpenAI Ativa';
    FLblApiStatus.Font.Color := clGreen;
  end
  else if Assigned(FEditEndpoint) and (Trim(FEditEndpoint.Text) <> '') and
          (Pos('api.openai.com', LowerCase(FEditEndpoint.Text)) = 0) then
  begin
    FLblApiStatus.Caption := '● IA Configurada (' + Trim(FCmbModel.Text) + ')';
    FLblApiStatus.Font.Color := clGreen;
  end
  else
  begin
    FLblApiStatus.Caption := '○ Modo Heurístico Local';
    FLblApiStatus.Font.Color := $000088DD;
  end;

  if Assigned(FCmbRedeAlvo) and (Trim(FCmbRedeAlvo.Text) <> '') then
    CaminhoModelo := Trim(FCmbRedeAlvo.Text)
  else
    CaminhoModelo := ExtractFilePath(ObterCaminhoAppTreino) + 'modelos\neurograph_youtube.ngs';

  if FileExists(CaminhoModelo) and (FindFirst(CaminhoModelo, faAnyFile, Info) = 0) then
  begin
    TamMB := Info.Size / (1024 * 1024);
    FLblModelStatus.Caption := Format('Rede Alvo: %s (%.2f MB)  |  Treino: %s  |  OpenSSL (%db): %s',
      [ExtractFileName(CaminhoModelo), TamMB,
       BoolToStr(EnsureSetMain.UseOpenGL, 'GPU OpenGL', 'CPU'),
       {$IFDEF CPU64}64{$ELSE}32{$ENDIF},
       BoolToStr(AIEnsureOpenSSLRuntimeLoaded, 'OK', 'AUSENTE')]);
    FLblModelStatus.Font.Color := $007000;
    FindClose(Info);
  end
  else
  begin
    FLblModelStatus.Caption := Format('Rede Alvo: Nova / Não compilada  |  Treino: %s  |  OpenSSL (%db): %s',
      [BoolToStr(EnsureSetMain.UseOpenGL, 'GPU OpenGL', 'CPU'),
       {$IFDEF CPU64}64{$ELSE}32{$ENDIF}, BoolToStr(AIEnsureOpenSSLRuntimeLoaded, 'OK', 'AUSENTE')]);
    FLblModelStatus.Font.Color := clNavy;
  end;
end;

procedure TfrmStudio.ExecutarComandoTreino(const AParametros: array of string);
var
  P: TProcess;
  Buffer: array[0..2047] of Byte;
  BytesRead: Integer;
  LinhaAcumulada, TaskLabel, ModeLabel: string;
  I: Integer;
  AppScript: string;
  IsResume: Boolean;
begin
  FComandoOK:=False;
  if FIsBusy then Exit;
  if FConfigLoaded then
    SincronizarUIParaFSetMain(True);
  AppScript := ObterCaminhoAppTreino;
  if not FileExists(AppScript) then
  begin
    ShowMessage('Arquivo de treinamento app_treino.py não encontrado em: ' + AppScript);
    Exit;
  end;

  TaskLabel := 'Treinamento NeuroGraph';
  ModeLabel := BoolToStr(EnsureSetMain.UseGraph, 'com_grafo', 'sem_grafo');
  IsResume := False;
  if Length(AParametros) > 0 then
  begin
    if AParametros[0] = '--treinar-todos-docs' then TaskLabel := 'Treino de Todos os Documentos'
    else if AParametros[0] = '--comparar-grafo' then begin TaskLabel := 'Comparativo A/B (Com vs. Sem Grafo)'; ModeLabel := 'comparar'; end
    else if AParametros[0] = '--pretreinar' then begin TaskLabel := 'Pré-Treino Limpo (Docs Referência)'; ModeLabel := 'pretreino'; end
    else if AParametros[0] = '--retomar-checkpoint' then begin TaskLabel := 'Retomando Treino do Checkpoint'; IsResume := True; end
    else if AParametros[0] = '--continuo' then begin TaskLabel := 'Treino Contínuo PT-BR'; ModeLabel := 'continuo'; end
    else if AParametros[0] = '--topicos-10' then begin TaskLabel := 'Treino por Tópicos'; ModeLabel := 'topicos'; end
    else if AParametros[0] = '--treinar' then TaskLabel := 'Retreino Completo do Dataset'
    else if AParametros[0] = '--regerar-ngm' then TaskLabel := 'Regeração de Matrizes (.NGM)';
  end;

  SetBusy(True);
  FAbortRequested := False;
  LinhaAcumulada := '';

  if Assigned(FMonitorView) and (Length(AParametros) > 0) and
     (AParametros[0] <> '--zerar-dataset') and (AParametros[0] <> '--criar-base-pretreino') then
  begin
    if IsResume then
      FMonitorView.SetTrainingActive(True)
    else
      FMonitorView.ResetForNewRun(TaskLabel, Trim(FCmbRedeAlvo.Text), ModeLabel,
        EnsureSetMain.DeviceDisplayName, EnsureSetMain.UseOpenGL, EnsureSetMain.UseGraph, 0, 0, 0, EnsureSetMain.UseCPU);
    if Assigned(FTabMonitor) then
      FPageControl.ActivePage := FTabMonitor;
  end;

  // Remove arquivo antigo de parada se existir antes de iniciar novo treino
  if FileExists(ExtractFilePath(AppScript) + '.stop_training') then
  begin
    try
      DeleteFile(ExtractFilePath(AppScript) + '.stop_training');
    except
    end;
  end;

  if Assigned(FMemoResultadoTopicos) then
  begin
    FMemoResultadoTopicos.Clear;
    FMemoResultadoTopicos.Lines.Add('=== TREINAMENTO EM EXECUÇÃO ===');
    if Assigned(FCmbRedeAlvo) then
      FMemoResultadoTopicos.Lines.Add('Rede Alvo: ' + FCmbRedeAlvo.Text);
    FMemoResultadoTopicos.Lines.Add('------------------------------------------------------------');
  end;

  P := TProcess.Create(nil);
  FCurrentProcess := P;
  try
    P.Executable := ObterPythonExe;
    P.Parameters.Add('-X');
    P.Parameters.Add('utf8');
    P.Parameters.Add('-u');
    P.Parameters.Add(AppScript);

    for I := Low(AParametros) to High(AParametros) do
      P.Parameters.Add(AParametros[I]);

    if Assigned(FCmbRedeAlvo) and (Trim(FCmbRedeAlvo.Text) <> '') then
    begin
      P.Parameters.Add('--modelo');
      P.Parameters.Add(Trim(FCmbRedeAlvo.Text));
    end;

    for I:=1 to GetEnvironmentVariableCount do
      if Pos('OPENAI_API_KEY=',UpperCase(GetEnvironmentString(I)))<>1 then
        P.Environment.Add(GetEnvironmentString(I));
    if Trim(FEditApiKey.Text)<>'' then
      P.Environment.Add('OPENAI_API_KEY='+Trim(FEditApiKey.Text));

    P.Options := [poUsePipes, poStderrToOutPut, poNoConsole];
    P.CurrentDirectory := ExtractFilePath(AppScript);

    LogMsg('------------------------------------------------------------');
    LogMsg('Iniciando: ' + P.Executable + ' ' + AppScript);
    P.Execute;

    while P.Running or (P.Output.NumBytesAvailable > 0) do
    begin
      while P.Output.NumBytesAvailable > 0 do
      begin
        BytesRead := P.Output.Read(Buffer, SizeOf(Buffer) - 1);
        if BytesRead > 0 then
        begin
          Buffer[BytesRead] := 0;
          LinhaAcumulada := LinhaAcumulada + StrPas(PChar(@Buffer[0]));
          while Pos(#10, LinhaAcumulada) > 0 do
          begin
            LogMsg(TrimRight(Copy(LinhaAcumulada, 1, Pos(#10, LinhaAcumulada) - 1)));
            Delete(LinhaAcumulada, 1, Pos(#10, LinhaAcumulada));
          end;
        end;
      end;
      Sleep(20);
      Application.ProcessMessages;
    end;

    if Trim(LinhaAcumulada) <> '' then
      LogMsg(TrimRight(LinhaAcumulada));

    FComandoOK:=(P.ExitStatus=0) and not FAbortRequested;
    LogMsg(Format('Processo concluído com código de saída: %d', [P.ExitStatus]));
    LogMsg('------------------------------------------------------------');

  finally
    FCurrentProcess := nil;
    P.Free;
    SetBusy(False);
    if Assigned(FMonitorView) then
    begin
      if FAbortRequested then
        FMonitorView.SetTrainingActive(False, 'pausado')
      else if not FComandoOK then FMonitorView.SetTrainingActive(False,'erro')
      else
        FMonitorView.SetTrainingActive(False, 'concluido');
    end;
    OnAtualizarDatasetClick(nil);
    AtualizarResultadoTopicos;
    if FExitAfterSave then
      Close;
  end;
end;

procedure TfrmStudio.OnBuscarYouTubeClick(Sender: TObject);
var
  Tema: string;
begin
  Tema := Trim(FEditTema.Text);
  if Tema = '' then
  begin
    ShowMessage('Informe um tema para busca.');
    Exit;
  end;
  ExecutarComandoTreino(['--tema', Tema, '--max-videos', IntToStr(FSpinQtdVideos.Value)]);
end;

procedure TfrmStudio.OnProcessarVideoClick(Sender: TObject);
var
  Url: string;
begin
  Url := Trim(FEditVideoUrl.Text);
  if Url = '' then
  begin
    ShowMessage('Informe a URL ou ID do vídeo.');
    Exit;
  end;
  ExecutarComandoTreino(['--video', Url]);
end;

procedure TfrmStudio.OnProcurarPDFClick(Sender: TObject);
begin
  if FOpenDialogPDF.Execute then
    FEditCaminhoPDF.Text := FOpenDialogPDF.FileName;
end;

procedure TfrmStudio.OnProcessarPDFClick(Sender: TObject);
var
  CaminhoPDF: string;
begin
  CaminhoPDF := Trim(FEditCaminhoPDF.Text);
  if (CaminhoPDF = '') or not FileExists(CaminhoPDF) then
  begin
    ShowMessage('Selecione um arquivo PDF válido.');
    Exit;
  end;
  ExecutarComandoTreino(['--pdf', CaminhoPDF, '--max-pares', IntToStr(FSpinMaxParesPDF.Value)]);
end;

procedure TfrmStudio.OnAdicionarTopicoClick(Sender: TObject);
var
  NovoT: string;
begin
  NovoT := Trim(FEditNovoTopico.Text);
  if NovoT = '' then
  begin
    ShowMessage('Por favor, digite o nome do tópico a ser incluído.');
    Exit;
  end;
  FMemoTopicos.Lines.Add(NovoT);
  FEditNovoTopico.Text := '';
  SalvarConfiguracoes;
  LogMsg('[INFO] Tópico adicionado e salvo na lista: ' + NovoT);
end;

procedure TfrmStudio.OnLimparTopicosClick(Sender: TObject);
begin
  FMemoTopicos.Clear;
  SalvarConfiguracoes;
  LogMsg('[INFO] Lista de tópicos limpa e salva.');
end;

procedure TfrmStudio.OnTopicosPadraoClick(Sender: TObject);
begin
  FMemoTopicos.Clear;
  FMemoTopicos.Lines.Add('Inteligência Artificial e Redes Neurais');
  FMemoTopicos.Lines.Add('Ciência da Computação e Algoritmos');
  FMemoTopicos.Lines.Add('Astronomia e Sistema Solar');
  FMemoTopicos.Lines.Add('Física Quântica e Eletromagnetismo');
  FMemoTopicos.Lines.Add('Biologia Celular e Genética');
  FMemoTopicos.Lines.Add('História do Brasil e do Mundo');
  FMemoTopicos.Lines.Add('Energias Renováveis e Sustentabilidade');
  FMemoTopicos.Lines.Add('Química Orgânica e Elementos da Tabela Periódica');
  FMemoTopicos.Lines.Add('Geografia Física e Climatologia');
  FMemoTopicos.Lines.Add('Lógica Matemática e Probabilidade');
  SalvarConfiguracoes;
  LogMsg('[INFO] 10 Tópicos padrão restaurados e salvos com sucesso.');
end;

procedure TfrmStudio.OnIniciarContinuoClick(Sender: TObject);
var
  Params: array of string;
  i, CountAssuntos: Integer;
  Linha: string;
begin
  SalvarConfiguracoes;
  CountAssuntos := 0;
  for i := 0 to FMemoAssuntosContinuo.Lines.Count - 1 do
    if Trim(FMemoAssuntosContinuo.Lines[i]) <> '' then
      Inc(CountAssuntos);

  if CountAssuntos = 0 then
    OnPadraoAssuntosContinuoClick(nil);

  SalvarConfiguracoes;

  CountAssuntos := 0;
  for i := 0 to FMemoAssuntosContinuo.Lines.Count - 1 do
    if Trim(FMemoAssuntosContinuo.Lines[i]) <> '' then
      Inc(CountAssuntos);

  if Assigned(FMemoMonitorContinuo) then
  begin
    FMemoMonitorContinuo.Clear;
    FMemoMonitorContinuo.Lines.Add('=== INICIANDO TREINO CONTÍNUO (IA + YOUTUBE + INTERNET PT-BR) ===');
    FMemoMonitorContinuo.Lines.Add('Rede Alvo (.ngs / .ngm): ' + FCmbRedeAlvo.Text);
    FMemoMonitorContinuo.Lines.Add('Filtro de Idioma: SOMENTE PORTUGUÊS (PT-BR / PT)');
    FMemoMonitorContinuo.Lines.Add('------------------------------------------------------------');
  end;

  SetLength(Params, 12 + CountAssuntos);
  Params[0] := '--continuo';
  Params[1] := '--videos-ciclo';
  Params[2] := IntToStr(FSpinVideosPorCiclo.Value);
  Params[3] := '--pares-ciclo';
  Params[4] := IntToStr(FSpinParesPorCiclo.Value);
  Params[5] := '--intervalo-ciclo';
  Params[6] := IntToStr(FSpinIntervaloCiclo.Value);
  Params[7] := '--max-ciclos';
  Params[8] := IntToStr(FSpinMaxCiclosContinuo.Value);
  Params[9] := '--paginas-ciclo';
  Params[10] := IntToStr(FSpinPaginasWebPorCiclo.Value);
  Params[11] := '--assuntos-continuo';

  CountAssuntos := 0;
  for i := 0 to FMemoAssuntosContinuo.Lines.Count - 1 do
  begin
    Linha := Trim(FMemoAssuntosContinuo.Lines[i]);
    if Linha <> '' then
    begin
      Params[12 + CountAssuntos] := Linha;
      Inc(CountAssuntos);
    end;
  end;

  LogMsg(Format('[TREINO CONTÍNUO] Iniciando com %d assuntos-semente em Português...', [CountAssuntos]));
  ExecutarComandoTreino(Params);
end;

procedure TfrmStudio.OnRegerarNGMClick(Sender: TObject);
begin
  if Assigned(FMemoMonitorContinuo) then
  begin
    FMemoMonitorContinuo.Clear;
    FMemoMonitorContinuo.Lines.Add('=== REGERANDO MATRIZES DA IA (.NGM E .NGS) ===');
    FMemoMonitorContinuo.Lines.Add('Consolidando todos os arquivos existentes em Português e adaptando à nova arquitetura...');
    FMemoMonitorContinuo.Lines.Add('------------------------------------------------------------');
  end;
  LogMsg('[REGERAR NGM] Consolidando arquivos existentes e regerando matrizes .NGM / .NGS...');
  ExecutarComandoTreino(['--regerar-ngm']);
  PopularRedesDisponiveis;
end;

procedure TfrmStudio.OnAddAssuntoContinuoClick(Sender: TObject);
var
  NovoA: string;
begin
  NovoA := Trim(FEditNovoAssuntoContinuo.Text);
  if NovoA = '' then
  begin
    ShowMessage('Digite um assunto em português para incluir no treino contínuo.');
    Exit;
  end;
  FMemoAssuntosContinuo.Lines.Add(NovoA);
  FEditNovoAssuntoContinuo.Text := '';
  SalvarConfiguracoes;
  LogMsg('[INFO] Assunto adicionado e salvo no Treino Contínuo: ' + NovoA);
end;

procedure TfrmStudio.OnPadraoAssuntosContinuoClick(Sender: TObject);
begin
  if not Assigned(FMemoAssuntosContinuo) then Exit;
  FMemoAssuntosContinuo.Clear;
  FMemoAssuntosContinuo.Lines.Add('Inteligência Artificial e Aprendizado de Máquina');
  FMemoAssuntosContinuo.Lines.Add('Eletrônica Embarcada e Microcontroladores');
  FMemoAssuntosContinuo.Lines.Add('Energia Solar Fotovoltaica e Inversores');
  FMemoAssuntosContinuo.Lines.Add('Automação Industrial e Sensores');
  FMemoAssuntosContinuo.Lines.Add('Ciência da Computação e Estruturas de Dados');
  FMemoAssuntosContinuo.Lines.Add('Física Eletromagnética e Circuitos Elétricos');
  FMemoAssuntosContinuo.Lines.Add('Biologia Celular, Genética e Biotecnologia');
  FMemoAssuntosContinuo.Lines.Add('Astronomia, Astrofísica e Exploração Espacial');
  FMemoAssuntosContinuo.Lines.Add('História e Geografia do Brasil');
  FMemoAssuntosContinuo.Lines.Add('Matemática Aplicada, Estatística e Probabilidade');
  FMemoAssuntosContinuo.Lines.Add('Redes de Computadores e Segurança da Informação');
  FMemoAssuntosContinuo.Lines.Add('Robótica, Controle e Sistemas Embarcados');
  if FConfigLoaded then
  begin
    SalvarConfiguracoes;
    LogMsg('[INFO] Assuntos PT-BR padrão restaurados e salvos.');
  end;
end;

procedure TfrmStudio.OnLimparAssuntosContinuoClick(Sender: TObject);
begin
  if Assigned(FMemoAssuntosContinuo) then
  begin
    FMemoAssuntosContinuo.Clear;
    SalvarConfiguracoes;
    LogMsg('[INFO] Lista de assuntos do Treino Contínuo limpa e salva.');
  end;
end;

procedure TfrmStudio.PopularRedesDisponiveis;
var
  Pastas: array[0..6] of string;
  i: Integer;
  SR, SRBase: TSearchRec;
  Pasta, BasesDir, SubMod, CaminhoPadrao: string;
begin
  FCmbRedeAlvo.Items.Clear;

  Pastas[0] := NGPath('treino/bases/base_pretreino/modelos');
  Pastas[1] := NGPath('treino/bases/base_zerada/modelos');
  Pastas[2] := NGPath('treino/modelos');
  Pastas[3] := ExcludeTrailingPathDelimiter(NeuroGraphRoot);
  Pastas[4] := NGPath('experiments/contextual_v7/results');
  Pastas[5] := NGPath('experiments/contextual_v7/baseline_v6');
  Pastas[6] := NGPath('history/2026-11-12');

  for i := 0 to High(Pastas) do
  begin
    Pasta := Pastas[i];
    if DirectoryExists(Pasta) then
    begin
      if FindFirst(Pasta + '\*.ngs', faAnyFile, SR) = 0 then
      begin
        repeat
          if (SR.Attr and faDirectory) = 0 then
            if FCmbRedeAlvo.Items.IndexOf(Pasta + '\' + SR.Name) < 0 then
              FCmbRedeAlvo.Items.Add(Pasta + '\' + SR.Name);
        until FindNext(SR) <> 0;
        FindClose(SR);
      end;
      if FindFirst(Pasta + '\*.ngm', faAnyFile, SR) = 0 then
      begin
        repeat
          if (SR.Attr and faDirectory) = 0 then
            if FCmbRedeAlvo.Items.IndexOf(Pasta + '\' + SR.Name) < 0 then
              FCmbRedeAlvo.Items.Add(Pasta + '\' + SR.Name);
        until FindNext(SR) <> 0;
        FindClose(SR);
      end;
    end;
  end;

  // Varre quaisquer outras bases customizadas em treino/bases/<nome>/modelos
  BasesDir := NGPath('treino/bases');
  if DirectoryExists(BasesDir) and (FindFirst(BasesDir + '\*', faDirectory, SRBase) = 0) then
  begin
    try
      repeat
        if ((SRBase.Attr and faDirectory) <> 0) and (SRBase.Name <> '.') and (SRBase.Name <> '..') then
        begin
          SubMod := BasesDir + '\' + SRBase.Name + '\modelos';
          if DirectoryExists(SubMod) and (FindFirst(SubMod + '\*.ngs', faAnyFile, SR) = 0) then
          begin
            repeat
              if (SR.Attr and faDirectory) = 0 then
                if FCmbRedeAlvo.Items.IndexOf(SubMod + '\' + SR.Name) < 0 then
                  FCmbRedeAlvo.Items.Add(SubMod + '\' + SR.Name);
            until FindNext(SR) <> 0;
            FindClose(SR);
          end;
        end;
      until FindNext(SRBase) <> 0;
    finally
      FindClose(SRBase);
    end;
  end;

  CaminhoPadrao := NGPath('treino/modelos/neurograph_youtube.ngs');
  if FCmbRedeAlvo.Items.IndexOf(CaminhoPadrao) < 0 then
    FCmbRedeAlvo.Items.Insert(0, CaminhoPadrao);

  if FCmbRedeAlvo.Items.Count > 0 then
  begin
    FCmbRedeAlvo.ItemIndex := 0;
    OnCmbRedeAlvoChange(FCmbRedeAlvo);
  end;
end;

procedure TfrmStudio.OnProcurarRedeAlvoClick(Sender: TObject);
begin
  if FOpenDialogRede.Execute then
  begin
    if FCmbRedeAlvo.Items.IndexOf(FOpenDialogRede.FileName) < 0 then
      FCmbRedeAlvo.Items.Insert(0, FOpenDialogRede.FileName);
    FCmbRedeAlvo.ItemIndex := FCmbRedeAlvo.Items.IndexOf(FOpenDialogRede.FileName);
    OnCmbRedeAlvoChange(FCmbRedeAlvo);
    SalvarConfiguracoes;
  end;
end;

procedure TfrmStudio.OnCmbRedeAlvoChange(Sender: TObject);
begin
  AtualizarStatusGeral;
  if FConfigLoaded then
    SalvarConfiguracoes;
end;

procedure TfrmStudio.OnGerar10TopicosClick(Sender: TObject);
var
  Params: array of string;
  i, TopicosCount: Integer;
  Linha: string;
begin
  SalvarConfiguracoes;
  // Filtra linhas não vazias
  TopicosCount := 0;
  for i := 0 to FMemoTopicos.Lines.Count - 1 do
    if Trim(FMemoTopicos.Lines[i]) <> '' then
      Inc(TopicosCount);

  if TopicosCount = 0 then
  begin
    ShowMessage('A lista de tópicos está vazia. Adicione ao menos um tópico ou restaure os 10 padrão.');
    Exit;
  end;

  SetLength(Params, 4 + TopicosCount);
  Params[0] := '--topicos-10';
  Params[1] := '--min-pares';
  Params[2] := IntToStr(FSpinMinParesTopicos.Value);
  Params[3] := '--lista-topicos';

  TopicosCount := 0;
  for i := 0 to FMemoTopicos.Lines.Count - 1 do
  begin
    Linha := Trim(FMemoTopicos.Lines[i]);
    if Linha <> '' then
    begin
      Params[4 + TopicosCount] := Linha;
      Inc(TopicosCount);
    end;
  end;

  LogMsg(Format('Iniciando geração para %d tópicos (meta mínima: %d pares)...', [TopicosCount, FSpinMinParesTopicos.Value]));
  ExecutarComandoTreino(Params);
end;

procedure TfrmStudio.OnPerguntarClick(Sender: TObject);
var
  Pergunta, AppScript, Saida: string;
  P: TProcess;
  Buffer: array[0..2047] of Byte;
  BytesRead: Integer;
begin
  Pergunta := Trim(FEditPergunta.Text);
  if Pergunta = '' then Exit;

  AppScript := ObterCaminhoAppTreino;
  if not FileExists(AppScript) then
  begin
    ShowMessage('app_treino.py não encontrado.');
    Exit;
  end;

  FMemoChat.Lines.Add('Você: ' + Pergunta);
  Application.ProcessMessages;

  Saida := '';
  P := TProcess.Create(nil);
  try
    P.Executable := ObterPythonExe;
    P.Parameters.Add('-X');
    P.Parameters.Add('utf8');
    P.Parameters.Add('-u');
    P.Parameters.Add(AppScript);
    P.Parameters.Add('--perguntar');
    P.Parameters.Add(Pergunta);
    P.Options := [poUsePipes, poStderrToOutPut, poNoConsole];
    P.CurrentDirectory := ExtractFilePath(AppScript);
    P.Execute;

    while P.Running or (P.Output.NumBytesAvailable > 0) do
    begin
      while P.Output.NumBytesAvailable > 0 do
      begin
        BytesRead := P.Output.Read(Buffer, SizeOf(Buffer) - 1);
        if BytesRead > 0 then
        begin
          Buffer[BytesRead] := 0;
          Saida := Saida + StrPas(PChar(@Buffer[0]));
        end;
      end;
      Sleep(10);
      Application.ProcessMessages;
    end;

    FMemoChat.Lines.Add(Trim(Saida));
    FMemoChat.Lines.Add('');
    FMemoChat.SelStart := Length(FMemoChat.Text);
    FEditPergunta.Text := '';

  finally
    P.Free;
  end;
end;

procedure TfrmStudio.OnPerguntaKeyPress(Sender: TObject; var Key: char);
begin
  if Key = #13 then
  begin
    Key := #0;
    OnPerguntarClick(Sender);
  end;
end;

procedure TfrmStudio.OnAtualizarDatasetClick(Sender: TObject);
var
  CaminhoJson, CaminhoBaseAtiva, NomeBaseAtiva, RespTxt: string;
  F, FBase: TFileStream;
  Data, BaseData: TJSONData;
  Arr: TJSONArray;
  Item: TJSONObject;
  I: Integer;
begin
  CaminhoJson := ExtractFilePath(ObterCaminhoAppTreino) + 'dados\processados\dataset_curado.json';
  CaminhoBaseAtiva := ExtractFilePath(ObterCaminhoAppTreino) + 'dados\processados\base_ativa.json';
  NomeBaseAtiva := 'padrão';
  if FileExists(CaminhoBaseAtiva) then
  begin
    try
      FBase := TFileStream.Create(CaminhoBaseAtiva, fmOpenRead or fmShareDenyNone);
      try
        BaseData := GetJSON(FBase);
        try
          if Assigned(BaseData) and (BaseData.JSONType = jtObject) then
            NomeBaseAtiva := TJSONObject(BaseData).Get('nome', 'padrão');
        finally
          if Assigned(BaseData) then BaseData.Free;
        end;
      finally
        FBase.Free;
      end;
    except
    end;
  end;

  FMemoDataset.Clear;

  if not FileExists(CaminhoJson) then
  begin
    FLblTotalDataset.Caption := Format('Total de Fatos: 0  |  Base Ativa: %s', [NomeBaseAtiva]);
    FMemoDataset.Lines.Add('Nenhum dataset curado encontrado ainda.');
    Exit;
  end;

  try
    F := TFileStream.Create(CaminhoJson, fmOpenRead or fmShareDenyNone);
    try
      Data := GetJSON(F);
      try
        if Assigned(Data) and (Data.JSONType = jtArray) then
        begin
          Arr := TJSONArray(Data);
          FLblTotalDataset.Caption := Format('Total de Fatos: %d  |  Base Ativa: %s', [Arr.Count, NomeBaseAtiva]);
          if Arr.Count = 0 then
            FMemoDataset.Lines.Add('Dataset zerado (0 fatos). Pronto para iniciar novo treinamento limpo.');
          for I := 0 to Arr.Count - 1 do
          begin
            Item := TJSONObject(Arr.Items[I]);
            if (Item.Find('answer') = nil) or (Item.Find('answer').JSONType = jtNull) then
              RespTxt := '<abster-se / calibração negativa>'
            else
              RespTxt := Item.Get('answer', '');
            FMemoDataset.Lines.Add(Format('[#%d] %s', [I + 1, Item.Get('question', '')]));
            FMemoDataset.Lines.Add('     -> ' + RespTxt);
            FMemoDataset.Lines.Add(Format('     (Origem: %s | Categoria: %s)', [Item.Get('origem', ''), Item.Get('category', '')]));
            FMemoDataset.Lines.Add('');
          end;
        end;
      finally
        if Assigned(Data) then Data.Free;
      end;
    finally
      F.Free;
    end;
  except
    on E: Exception do
      FMemoDataset.Lines.Add('Erro ao carregar dataset: ' + E.Message);
  end;
  AtualizarResultadoTopicos;
end;

procedure TfrmStudio.AtualizarResultadoTopicos;
var
  CaminhoJson: string;
  F: TFileStream;
  Parser: TJSONParser;
  Data: TJSONData;
  Arr: TJSONArray;
  Item: TJSONObject;
  I, Limite, Inicio: Integer;
  TopicoAtual, UltimoTopico: string;
begin
  if not Assigned(FMemoResultadoTopicos) then Exit;

  CaminhoJson := ExtractFilePath(ObterCaminhoAppTreino) + 'dados\processados\ultimo_treino_topicos.json';
  if not FileExists(CaminhoJson) then
    CaminhoJson := ExtractFilePath(ObterCaminhoAppTreino) + 'dados\processados\dataset_curado.json';

  if not FileExists(CaminhoJson) then
  begin
    FLblResumoTopicos.Caption := 'Status: Nenhum treinamento executado ainda.';
    Exit;
  end;

  try
    F := TFileStream.Create(CaminhoJson, fmOpenRead or fmShareDenyNone);
    try
      Data := GetJSON(F);
      try
        if Assigned(Data) and (Data.JSONType = jtArray) then
        begin
          Arr := TJSONArray(Data);
          FMemoResultadoTopicos.Lines.BeginUpdate;
          try
            FMemoResultadoTopicos.Clear;
            FMemoResultadoTopicos.Lines.Add('=== RESUMO DO CONTEÚDO TREINADO E SALVO NA REDE ===');
            if Assigned(FCmbRedeAlvo) then
              FMemoResultadoTopicos.Lines.Add('Rede Salva (.ngs): ' + ExtractFileName(FCmbRedeAlvo.Text));
            FMemoResultadoTopicos.Lines.Add(Format('Total de Pares Treinados no Lote: %d', [Arr.Count]));
            FMemoResultadoTopicos.Lines.Add('------------------------------------------------------------');

            UltimoTopico := '';
            // Exibe até os últimos 150 pares para manter fluidez da interface
            Limite := Arr.Count;
            Inicio := 0;
            if Limite > 150 then
            begin
              Inicio := Limite - 150;
              FMemoResultadoTopicos.Lines.Add(Format('... (Exibindo os %d últimos pares de %d)', [150, Limite]));
              FMemoResultadoTopicos.Lines.Add('');
            end;

            for I := Inicio to Limite - 1 do
            begin
              Item := TJSONObject(Arr.Items[I]);
              TopicoAtual := Item.Get('video_id', '');
              if (TopicoAtual <> '') and (TopicoAtual <> UltimoTopico) then
              begin
                UltimoTopico := TopicoAtual;
                FMemoResultadoTopicos.Lines.Add('>>> TÓPICO / FONTE: ' + UpperCase(TopicoAtual));
              end;
              FMemoResultadoTopicos.Lines.Add(Format('  [%d] P: %s', [I + 1, Item.Get('question', '')]));
              FMemoResultadoTopicos.Lines.Add(Format('       R: %s', [Item.Get('answer', '')]));
            end;
          finally
            FMemoResultadoTopicos.Lines.EndUpdate;
          end;

          FLblResumoTopicos.Caption := Format('✔ %d perguntas/respostas treinadas e salvas na rede!', [Arr.Count]);
        end;
      finally
        if Assigned(Data) then Data.Free;
      end;
    finally
      F.Free;
    end;
  except
  end;
end;

procedure TfrmStudio.OnRetreinarTudoClick(Sender: TObject);
begin
  ExecutarComandoTreino(['--treinar']);
end;

procedure TfrmStudio.SelecionarRedeAlvo(const ACaminho: string);
var
  Idx: Integer;
begin
  if (not Assigned(FCmbRedeAlvo)) or (Trim(ACaminho) = '') then Exit;
  Idx := FCmbRedeAlvo.Items.IndexOf(ACaminho);
  if Idx < 0 then
  begin
    FCmbRedeAlvo.Items.Insert(0, ACaminho);
    Idx := 0;
  end;
  FCmbRedeAlvo.ItemIndex := Idx;
  OnCmbRedeAlvoChange(FCmbRedeAlvo);
end;

procedure TfrmStudio.OnZerarDatasetClick(Sender: TObject);
var
  AlvoZero: string;
begin
  if FIsBusy then Exit;
  if MessageDlg(
    'Nova Base — Zerar Dataset',
    'Deseja ativar a base zerada (0 fatos) e criar um modelo limpo?'#13#10 +
    'Um backup automático do dataset anterior é preservado em treino\bases\base_legado_backup.',
    mtConfirmation, [mbYes, mbNo], 0
  ) <> mrYes then
    Exit;

  LogMsg('[BASE] Criando/ativando base_zerada (0 fatos) com backup automático...');
  ExecutarComandoTreino(['--zerar-dataset']);
  PopularRedesDisponiveis;
  AlvoZero := NGPath('treino/bases/base_zerada/modelos/neurograph_zerado.ngs');
  SelecionarRedeAlvo(AlvoZero);
  SalvarConfiguracoes;
  OnAtualizarDatasetClick(nil);
end;

procedure TfrmStudio.OnEscolherDocsRefClick(Sender: TObject);
begin
  if DirectoryExists(Trim(FEditDocsRefPreTreino.Text)) then
    FSelectDirDocsRef.InitialDir := Trim(FEditDocsRefPreTreino.Text);
  if FSelectDirDocsRef.Execute then
  begin
    FEditDocsRefPreTreino.Text := FSelectDirDocsRef.FileName;
    if Assigned(FEditSetupDocsRef) then
      FEditSetupDocsRef.Text := FSelectDirDocsRef.FileName;
    SincronizarUIParaFSetMain(FConfigLoaded);
    LogMsg('[BASE] Pasta de documentos de referência selecionada: ' + FEditDocsRefPreTreino.Text);
  end;
end;

procedure TfrmStudio.OnCarregarPreTreinoClick(Sender: TObject);
var
  AlvoPre, DocsRef: string;
begin
  if FIsBusy then Exit;
  DocsRef := Trim(FEditDocsRefPreTreino.Text);
  LogMsg('[BASE] Montando/ativando base_pretreino a partir dos documentos de referência: ' + DocsRef);
  if (DocsRef <> '') and (DirectoryExists(DocsRef) or FileExists(DocsRef)) then
    ExecutarComandoTreino(['--criar-base-pretreino', 'base_pretreino', '--docs-referencia', DocsRef, '--ativar-base', 'base_pretreino'])
  else
    ExecutarComandoTreino(['--criar-base-pretreino', 'base_pretreino', '--ativar-base', 'base_pretreino']);
  PopularRedesDisponiveis;
  AlvoPre := NGPath('treino/bases/base_pretreino/modelos/neurograph_pretreino.ngs');
  SelecionarRedeAlvo(AlvoPre);
  SalvarConfiguracoes;
  OnAtualizarDatasetClick(nil);
end;

procedure TfrmStudio.OnExecutarPreTreinoClick(Sender: TObject);
var
  AlvoPre, DocsRef: string;
begin
  if FIsBusy then Exit;
  AlvoPre := NGPath('treino/bases/base_pretreino/modelos/neurograph_pretreino.ngs');
  DocsRef := Trim(FEditDocsRefPreTreino.Text);
  SelecionarRedeAlvo(AlvoPre);
  LogMsg('[PRÉ-TREINO] Iniciando pré-treino limpo sobre documentos de referência: ' + DocsRef);
  if (DocsRef <> '') and (DirectoryExists(DocsRef) or FileExists(DocsRef)) then
    ExecutarComandoTreino(['--pretreinar', 'base_pretreino', '--docs-referencia', DocsRef, '--ativar-base', 'base_pretreino'])
  else
    ExecutarComandoTreino(['--pretreinar', 'base_pretreino', '--ativar-base', 'base_pretreino']);
  PopularRedesDisponiveis;
  SelecionarRedeAlvo(AlvoPre);
  SalvarConfiguracoes;
  OnAtualizarDatasetClick(nil);
end;

procedure TfrmStudio.OnTreinarTodosDocsClick(Sender: TObject);
var
  DocsRef, ModoFlag, DeviceFlag: string;
  Params: array of string;
  N: Integer;
begin
  if FIsBusy then Exit;
  SincronizarUIParaFSetMain(True);
  DocsRef := Trim(FEditDocsRefPreTreino.Text);
  if FSetMain.UseGraph then ModoFlag := '--com-grafo' else ModoFlag := '--sem-grafo';
  if FSetMain.UseHybrid then DeviceFlag := '--usar-hibrido'
  else if FSetMain.UseOpenGL then DeviceFlag := '--usar-opengl'
  else DeviceFlag := '--usar-cpu';

  N := 3;
  SetLength(Params, N);
  Params[0] := '--treinar-todos-docs';
  Params[1] := ModoFlag;
  Params[2] := DeviceFlag;
  if (DocsRef <> '') and (DirectoryExists(DocsRef) or FileExists(DocsRef)) then
  begin
    SetLength(Params, N + 2);
    Params[N] := '--docs-referencia';
    Params[N + 1] := DocsRef;
    Inc(N, 2);
  end;

  LogMsg(Format('[TODOS OS DOCS] Treinando todos os documentos (%s | Dispositivo: %s)...',
    [BoolToStr(FSetMain.UseGraph, 'COM GRAFO', 'SEM GRAFO'), FSetMain.DeviceDisplayName]));
  ExecutarComandoTreino(Params);
  PopularRedesDisponiveis;
  OnAtualizarDatasetClick(nil);
end;

procedure TfrmStudio.OnCompararGrafoClick(Sender: TObject);
var
  DocsRef, DeviceFlag: string;
  Params: array of string;
  N: Integer;
begin
  if FIsBusy then Exit;
  SincronizarUIParaFSetMain(True);
  DocsRef := Trim(FEditDocsRefPreTreino.Text);
  if FSetMain.UseHybrid then DeviceFlag := '--usar-hibrido'
  else if FSetMain.UseOpenGL then DeviceFlag := '--usar-opengl'
  else DeviceFlag := '--usar-cpu';

  N := 2;
  SetLength(Params, N);
  Params[0] := '--comparar-grafo';
  Params[1] := DeviceFlag;
  if (DocsRef <> '') and (DirectoryExists(DocsRef) or FileExists(DocsRef)) then
  begin
    SetLength(Params, N + 2);
    Params[N] := '--docs-referencia';
    Params[N + 1] := DocsRef;
    Inc(N, 2);
  end;

  LogMsg(Format('[COMPARATIVO A/B] Executando Com Grafo vs. Sem Grafo sobre todos os documentos (Dispositivo: %s)...',
    [FSetMain.DeviceDisplayName]));
  ExecutarComandoTreino(Params);
  PopularRedesDisponiveis;
  OnAtualizarDatasetClick(nil);
end;

procedure TfrmStudio.OnLimparLogClick(Sender: TObject);
begin
  FMemoLog.Clear;
end;

procedure TfrmStudio.OnAbortarClick(Sender: TObject);
var
  StopFile: string;
  F: TextFile;
begin
  if not FIsBusy then Exit;

  StopFile := ExtractFilePath(ObterCaminhoAppTreino) + '.stop_training';

  if not FAbortRequested then
  begin
    FAbortRequested := True;
    try
      AssignFile(F, StopFile);
      Rewrite(F);
      WriteLn(F, 'STOP');
      CloseFile(F);
    except
    end;
    LogMsg('[AVISO] Parada solicitada! Finalizando etapa atual e SALVANDO A REDE (.ngs)...');
    LogMsg('[DICA] Aguarde a compilação dos pesos ou clique novamente em Parar para forçar encerramento imediato.');
  end
  else
  begin
    LogMsg('[AVISO] Forçando encerramento imediato do processo...');
    if Assigned(FCurrentProcess) and FCurrentProcess.Running then
    begin
      try
        FCurrentProcess.Terminate(1);
        LogMsg('[AVISO] Processo encerrado imediatamente.');
      except
      end;
    end;
  end;
end;

procedure TfrmStudio.OnApiKeyChange(Sender: TObject);
begin
  AtualizarStatusGeral;
  if Assigned(FEditToken) and (FCmbProvider.ItemIndex=Ord(AIP_OPENAI)) and
     (FEditEndpoint.Text=GetDefaultEndpointForProvider(AIP_OPENAI)) then FEditToken.Text:=FEditApiKey.Text;
end;

function TfrmStudio.ObterCaminhoIni: string;
var
  ExeIni, LegacyIni: string;
begin
  ExeIni := ExtractFilePath(ParamStr(0)) + 'neurograph_studio.ini';
  LegacyIni := ExtractFilePath(ObterCaminhoAppTreino) + 'lazarus\neurograph_studio.ini';
  if (not FileExists(ExeIni)) and FileExists(LegacyIni) then
    Result := LegacyIni
  else
    Result := ExeIni;
end;

procedure TfrmStudio.OnListaMemoExit(Sender: TObject);
begin
  if FConfigLoaded then
    SalvarConfiguracoes;
end;

procedure TfrmStudio.OnListaMemoChange(Sender: TObject);
begin
  if FConfigLoaded then
    SalvarConfiguracoes;
end;

procedure TfrmStudio.OnNovoTopicoKeyPress(Sender: TObject; var Key: char);
begin
  if Key = #13 then
  begin
    Key := #0;
    OnAdicionarTopicoClick(Sender);
  end;
end;

procedure TfrmStudio.OnNovoAssuntoContinuoKeyPress(Sender: TObject; var Key: char);
begin
  if Key = #13 then
  begin
    Key := #0;
    OnAddAssuntoContinuoClick(Sender);
  end;
end;

procedure TfrmStudio.SalvarConfiguracoes;
var
  Ini: TIniFile;
  i, CountValid: Integer;
  ItemStr: string;
begin
  if not FConfigLoaded then
    Exit;

  try
    Ini := TIniFile.Create(ObterCaminhoIni);
    try
      // Seção Geral
      Ini.WriteString('Geral', 'RedeAlvo', FCmbRedeAlvo.Text);

      // Persistência de todas as Redes na Lista (FCmbRedeAlvo)
      Ini.EraseSection('RedesLista');
      CountValid := 0;
      if Assigned(FCmbRedeAlvo) then
      begin
        for i := 0 to FCmbRedeAlvo.Items.Count - 1 do
        begin
          ItemStr := Trim(FCmbRedeAlvo.Items[i]);
          if ItemStr <> '' then
          begin
            Ini.WriteString('RedesLista', 'Item_' + IntToStr(CountValid), ItemStr);
            Inc(CountValid);
          end;
        end;
      end;
      Ini.WriteInteger('RedesLista', 'Count', CountValid);

      // Seção ChatGPT
      Ini.WriteString('ChatGPT', 'Provider', FCmbProvider.Text);
      Ini.WriteInteger('ChatGPT', 'ProviderIndex', FCmbProvider.ItemIndex);
      Ini.WriteString('ChatGPT', 'Model', FCmbModel.Text);
      if (Pos('?',FEditEndpoint.Text)=0) and (Pos('@',FEditEndpoint.Text)=0) then Ini.WriteString('ChatGPT', 'Endpoint', FEditEndpoint.Text);
      Ini.WriteString('ChatGPT', 'Temperature', FEditTemperature.Text);
      Ini.WriteInteger('ChatGPT', 'MaxTokens', FSpinMaxTokens.Value);

      // Seção YouTube
      Ini.WriteString('YouTube', 'Tema', FEditTema.Text);
      Ini.WriteInteger('YouTube', 'QtdVideos', FSpinQtdVideos.Value);
      Ini.WriteString('YouTube', 'UltimaUrl', FEditVideoUrl.Text);

      // Seção PDF
      Ini.WriteString('PDF', 'UltimoArquivo', FEditCaminhoPDF.Text);
      Ini.WriteInteger('PDF', 'MaxPares', FSpinMaxParesPDF.Value);

      // Seção Tópicos de Treinamento (salva cada item individualmente sem perda de linhas)
      Ini.EraseSection('Topicos');
      Ini.WriteInteger('Topicos', 'MinPares', FSpinMinParesTopicos.Value);
      Ini.EraseSection('TopicosLista');
      CountValid := 0;
      if Assigned(FMemoTopicos) then
      begin
        for i := 0 to FMemoTopicos.Lines.Count - 1 do
        begin
          ItemStr := Trim(FMemoTopicos.Lines[i]);
          if ItemStr <> '' then
          begin
            Ini.WriteString('TopicosLista', 'Item_' + IntToStr(CountValid), ItemStr);
            Inc(CountValid);
          end;
        end;
      end;
      Ini.WriteInteger('TopicosLista', 'Count', CountValid);

      // Seção Treino Contínuo (salva cada assunto individualmente sem corromper o INI)
      Ini.EraseSection('TreinoContinuo');
      if Assigned(FSpinVideosPorCiclo) then
        Ini.WriteInteger('TreinoContinuo', 'VideosPorCiclo', FSpinVideosPorCiclo.Value);
      if Assigned(FSpinPaginasWebPorCiclo) then
        Ini.WriteInteger('TreinoContinuo', 'PaginasWebPorCiclo', FSpinPaginasWebPorCiclo.Value);
      if Assigned(FSpinParesPorCiclo) then
        Ini.WriteInteger('TreinoContinuo', 'ParesPorCiclo', FSpinParesPorCiclo.Value);
      if Assigned(FSpinIntervaloCiclo) then
        Ini.WriteInteger('TreinoContinuo', 'IntervaloCiclo', FSpinIntervaloCiclo.Value);
      if Assigned(FSpinMaxCiclosContinuo) then
        Ini.WriteInteger('TreinoContinuo', 'MaxCiclos', FSpinMaxCiclosContinuo.Value);
      if Assigned(FChkApenasPortugues) then
        Ini.WriteBool('TreinoContinuo', 'ApenasPortugues', FChkApenasPortugues.Checked);

      Ini.EraseSection('AssuntosContinuoLista');
      CountValid := 0;
      if Assigned(FMemoAssuntosContinuo) then
      begin
        for i := 0 to FMemoAssuntosContinuo.Lines.Count - 1 do
        begin
          ItemStr := Trim(FMemoAssuntosContinuo.Lines[i]);
          if ItemStr <> '' then
          begin
            Ini.WriteString('AssuntosContinuoLista', 'Item_' + IntToStr(CountValid), ItemStr);
            Inc(CountValid);
          end;
        end;
      end;
      Ini.WriteInteger('AssuntosContinuoLista', 'Count', CountValid);
    finally
      Ini.Free;
    end;
    SincronizarUIParaFSetMain(True);
  except
    on E: Exception do
      LogMsg('[AVISO] Erro ao salvar configurações no INI / fsetmain: ' + E.Message);
  end;
end;

procedure TfrmStudio.CarregarConfiguracoes;
var
  Ini: TIniFile;
  ProvName, ModName, KeyVal, EpVal, TokVal, TempVal, TemaVal, UrlVal, PdfVal, ItemStr: string;
  Idx, i, CountItems, MaxT, QtdV, MaxP: Integer;
begin
  // Carrega primeiro o Setup via fsetmain.pas (CPU vs GPU OpenGL, Grafo, Threads)
  if not Assigned(FSetMain) then FSetMain := EnsureSetMain;
  FSetMain.IdentificaArquivo(True);
  AplicarSetupNaUI;

  if not FileExists(ObterCaminhoIni) then
    Exit;

  try
    Ini := TIniFile.Create(ObterCaminhoIni);
    try
      // Seção Geral
      KeyVal := Ini.ReadString('Geral', 'ApiKey', '');
      if KeyVal <> '' then
        FEditApiKey.Text := KeyVal;

      // Restaura lista de redes customizadas antes de selecionar a RedeAlvo
      if Ini.SectionExists('RedesLista') and Ini.ValueExists('RedesLista', 'Count') then
      begin
        CountItems := Ini.ReadInteger('RedesLista', 'Count', 0);
        for i := CountItems - 1 downto 0 do
        begin
          ItemStr := Trim(Ini.ReadString('RedesLista', 'Item_' + IntToStr(i), ''));
          if (ItemStr <> '') and (FCmbRedeAlvo.Items.IndexOf(ItemStr) < 0) then
            FCmbRedeAlvo.Items.Insert(0, ItemStr);
        end;
      end;

      ModName := Ini.ReadString('Geral', 'RedeAlvo', '');
      if ModName <> '' then
      begin
        Idx := FCmbRedeAlvo.Items.IndexOf(ModName);
        if Idx >= 0 then
          FCmbRedeAlvo.ItemIndex := Idx
        else
        begin
          FCmbRedeAlvo.Items.Insert(0, ModName);
          FCmbRedeAlvo.ItemIndex := 0;
        end;
        OnCmbRedeAlvoChange(FCmbRedeAlvo);
      end;

      // Seção ChatGPT
      ProvName := Ini.ReadString('ChatGPT', 'Provider', '');
      if ProvName <> '' then
      begin
        Idx := FCmbProvider.Items.IndexOf(ProvName);
        if Idx >= 0 then
        begin
          FCmbProvider.ItemIndex := Idx;
          OnProviderChange(FCmbProvider);
        end;
      end;

      ModName := Ini.ReadString('ChatGPT', 'Model', '');
      if (FCmbProvider.ItemIndex=Ord(AIP_OPENAI)) and (Pos('gpt-6',ModName)=1) and
        (Ini.ReadString('ChatGPT','Endpoint','')=GetDefaultEndpointForProvider(AIP_OPENAI)) then ModName:='gpt-5-mini';
      if ModName <> '' then
      begin
        Idx := FCmbModel.Items.IndexOf(ModName);
        if Idx >= 0 then
          FCmbModel.ItemIndex := Idx
        else
        begin
          FCmbModel.Items.Add(ModName);
          FCmbModel.ItemIndex := FCmbModel.Items.Count - 1;
        end;
      end;

      EpVal := Ini.ReadString('ChatGPT', 'Endpoint', '');
      if EpVal <> '' then
        FEditEndpoint.Text := EpVal;

      FEditToken.Clear;
      TempVal := Ini.ReadString('ChatGPT', 'Temperature', '0.7');
      FEditTemperature.Text := TempVal;

      MaxT := Ini.ReadInteger('ChatGPT', 'MaxTokens', 1024);
      FSpinMaxTokens.Value := MaxT;

      // Seção YouTube
      TemaVal := Ini.ReadString('YouTube', 'Tema', '');
      if TemaVal <> '' then
        FEditTema.Text := TemaVal;

      QtdV := Ini.ReadInteger('YouTube', 'QtdVideos', 2);
      FSpinQtdVideos.Value := QtdV;

      UrlVal := Ini.ReadString('YouTube', 'UltimaUrl', '');
      if UrlVal <> '' then
        FEditVideoUrl.Text := UrlVal;

      // Seção PDF
      PdfVal := Ini.ReadString('PDF', 'UltimoArquivo', '');
      if PdfVal <> '' then
        FEditCaminhoPDF.Text := PdfVal;

      MaxP := Ini.ReadInteger('PDF', 'MaxPares', 5);
      FSpinMaxParesPDF.Value := MaxP;

      // Seção Tópicos de Treinamento (lê todos os itens salvos na lista)
      if Ini.SectionExists('TopicosLista') and Ini.ValueExists('TopicosLista', 'Count') then
      begin
        CountItems := Ini.ReadInteger('TopicosLista', 'Count', 0);
        FMemoTopicos.Lines.BeginUpdate;
        try
          FMemoTopicos.Clear;
          for i := 0 to CountItems - 1 do
          begin
            ItemStr := Trim(Ini.ReadString('TopicosLista', 'Item_' + IntToStr(i), ''));
            if ItemStr <> '' then
              FMemoTopicos.Lines.Add(ItemStr);
          end;
        finally
          FMemoTopicos.Lines.EndUpdate;
        end;
      end
      else if Ini.ValueExists('Topicos', 'Lista') then
      begin
        ItemStr := Trim(Ini.ReadString('Topicos', 'Lista', ''));
        if ItemStr <> '' then
          FMemoTopicos.Lines.Text := ItemStr;
      end;

      if Ini.ValueExists('Topicos', 'MinPares') then
        FSpinMinParesTopicos.Value := Ini.ReadInteger('Topicos', 'MinPares', 100);

      // Seção Treino Contínuo (lê todos os assuntos salvos na lista)
      if Assigned(FMemoAssuntosContinuo) then
      begin
        if Ini.SectionExists('AssuntosContinuoLista') and Ini.ValueExists('AssuntosContinuoLista', 'Count') then
        begin
          CountItems := Ini.ReadInteger('AssuntosContinuoLista', 'Count', 0);
          FMemoAssuntosContinuo.Lines.BeginUpdate;
          try
            FMemoAssuntosContinuo.Clear;
            for i := 0 to CountItems - 1 do
            begin
              ItemStr := Trim(Ini.ReadString('AssuntosContinuoLista', 'Item_' + IntToStr(i), ''));
              if ItemStr <> '' then
                FMemoAssuntosContinuo.Lines.Add(ItemStr);
            end;
          finally
            FMemoAssuntosContinuo.Lines.EndUpdate;
          end;
        end;
      end;

      if Assigned(FSpinVideosPorCiclo) and Ini.ValueExists('TreinoContinuo', 'VideosPorCiclo') then
        FSpinVideosPorCiclo.Value := Ini.ReadInteger('TreinoContinuo', 'VideosPorCiclo', 2);
      if Assigned(FSpinPaginasWebPorCiclo) and Ini.ValueExists('TreinoContinuo', 'PaginasWebPorCiclo') then
        FSpinPaginasWebPorCiclo.Value := Ini.ReadInteger('TreinoContinuo', 'PaginasWebPorCiclo', 2);
      if Assigned(FSpinParesPorCiclo) and Ini.ValueExists('TreinoContinuo', 'ParesPorCiclo') then
        FSpinParesPorCiclo.Value := Ini.ReadInteger('TreinoContinuo', 'ParesPorCiclo', 12);
      if Assigned(FSpinIntervaloCiclo) and Ini.ValueExists('TreinoContinuo', 'IntervaloCiclo') then
        FSpinIntervaloCiclo.Value := Ini.ReadInteger('TreinoContinuo', 'IntervaloCiclo', 3);
      if Assigned(FSpinMaxCiclosContinuo) and Ini.ValueExists('TreinoContinuo', 'MaxCiclos') then
        FSpinMaxCiclosContinuo.Value := Ini.ReadInteger('TreinoContinuo', 'MaxCiclos', 0);
      if Assigned(FChkApenasPortugues) and Ini.ValueExists('TreinoContinuo', 'ApenasPortugues') then
        FChkApenasPortugues.Checked := Ini.ReadBool('TreinoContinuo', 'ApenasPortugues', True);

      LogMsg('[INFO] Configurações e listas carregadas com sucesso de: ' + ObterCaminhoIni);
      LogMsg(Format('[INFO] Setup (fsetmain.pas): %s | Grafo=%s | Arquivo=%s',
        [FSetMain.DeviceDisplayName, BoolToStr(FSetMain.UseGraph, 'ON', 'OFF'), FSetMain.ConfigFilePath]));
    finally
      Ini.Free;
    end;
  except
    on E: Exception do
      LogMsg('[AVISO] Falha ao ler configurações do INI: ' + E.Message);
  end;
end;

procedure TfrmStudio.OnSalvarConfigClick(Sender: TObject);
begin
  FConfigLoaded := True;
  if (FCmbProvider.ItemIndex=Ord(AIP_OPENAI)) and (FEditEndpoint.Text=GetDefaultEndpointForProvider(AIP_OPENAI)) then begin
    if MessageDlg('Também salvar a chave OpenAI neste usuário do Windows?',mtConfirmation,[mbYes,mbNo],0)=mrYes then begin
      SalvarPerfil(nil);
      Exit;
    end;
  end;
  SalvarConfiguracoes;
  LogMsg('[SUCESSO] Configurações e listas salvas manualmente em: ' + ObterCaminhoIni);
  ShowMessage('Configurações e listas salvas com sucesso em:'#13#10 + ObterCaminhoIni);
end;

end.

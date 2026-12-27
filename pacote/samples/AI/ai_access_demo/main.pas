unit main;

{$mode objfpc}{$H+}

{ Testa a IA pelos tres jeitos que a biblioteca oferece: pela conta que a pessoa
  ja tem, por chave de API (cobra por uso) ou por um modelo na maquina.

  Nada e enviado sem clicar em Testar. A chave digitada fica so na memoria e nao
  entra no resultado copiado. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Graphics, Dialogs,
  Clipbrd, chatgpt, aillmproviders, aicodexbridge, aiantigravitybridge, aibase;

type

  { Pergunta ao Codex se ha conta, sem parar a janela }
  TLoginCheck = class(TThread)
  private
    FPath: string;
    FState: TAICodexLogin;
    FOnReady: TNotifyEvent;
    procedure Ready;
  protected
    procedure Execute; override;
  public
    constructor Create(const APath: string; AOnReady: TNotifyEvent);
    property State: TAICodexLogin read FState;
  end;

  { TAccessForm }

  TAccessForm = class(TForm)
  private
    FChat: TCHATGPT;
    FCheck: TLoginCheck;
    FCheckAgain: Boolean;
    FAccess: TRadioGroup;
    FProvider: TComboBox;
    FModel: TComboBox;
    FLblSecret, FLblState, FLblNote, FLblResult: TLabel;
    FSecret: TEdit;
    FQuestion, FAnswer: TMemo;
    FBtnLogin, FBtnCheck, FBtnTest, FBtnCancel, FBtnCopy: TButton;
    FStart: QWord;
    FReport: string;
    function AddLabel(const AText: string; X, Y: Integer): TLabel;
    function AddButton(const AText: string; X, Y, W: Integer; AClick: TNotifyEvent): TButton;
    function Selected: TAIProvider;
    procedure AccessChange(Sender: TObject);
    procedure ProviderChange(Sender: TObject);
    procedure CheckClick(Sender: TObject);
    procedure CheckReady(Sender: TObject);
    procedure LoginClick(Sender: TObject);
    procedure TestClick(Sender: TObject);
    procedure CancelClick(Sender: TObject);
    procedure CopyClick(Sender: TObject);
    procedure Finished(Sender: TObject; ASuccess: Boolean);
    procedure ShowBusy(ABusy: Boolean);
    procedure FormCloseAsk(Sender: TObject; var CanClose: Boolean);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  AccessForm: TAccessForm;

implementation

const
  STATE_TEXT: array[TAICodexLogin] of string = (
    'O Codex não foi encontrado. Instale o Codex da OpenAI, ou informe o caminho do codex.exe.',
    'O Codex está instalado, mas sem conta. Clique em "Entrar com o ChatGPT".',
    'Conta do ChatGPT conectada. Pode testar.',
    'O Codex está com uma chave de API, que cobra por uso. Saia com "codex logout" e entre com a conta.');

{ TLoginCheck }

constructor TLoginCheck.Create(const APath: string; AOnReady: TNotifyEvent);
begin
  FPath := APath;
  FOnReady := AOnReady;
  FreeOnTerminate := False;
  inherited Create(False);
end;

procedure TLoginCheck.Ready;
begin
  if Assigned(FOnReady) then FOnReady(Self);
end;

procedure TLoginCheck.Execute;
begin
  FState := CodexLoginState(FPath);
  if not Terminated then Queue(@Ready);
end;

{ TAccessForm }

function TAccessForm.AddLabel(const AText: string; X, Y: Integer): TLabel;
begin
  Result := TLabel.Create(Self);
  Result.Parent := Self;
  Result.SetBounds(X, Y, 200, 18);
  Result.Caption := AText;
end;

function TAccessForm.AddButton(const AText: string; X, Y, W: Integer; AClick: TNotifyEvent): TButton;
begin
  Result := TButton.Create(Self);
  Result.Parent := Self;
  Result.SetBounds(X, Y, W, 32);
  Result.Caption := AText;
  Result.OnClick := AClick;
end;

constructor TAccessForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  Caption := 'Testar a IA: conta, chave ou local';
  SetBounds(0, 0, 720, 640);
  Constraints.MinWidth := 640;
  Constraints.MinHeight := 600;
  Position := poScreenCenter;
  OnCloseQuery := @FormCloseAsk;
  FChat := TCHATGPT.Create(Self);
  FChat.OnRequestComplete := @Finished;

  FAccess := TRadioGroup.Create(Self);
  FAccess.Parent := Self;
  FAccess.SetBounds(16, 12, ClientWidth - 32, 62);
  FAccess.Anchors := [akLeft, akTop, akRight];
  FAccess.Caption := '1. Como você quer usar a IA?';
  FAccess.Columns := 3;
  FAccess.Items.Add('Com a conta que já tenho');
  FAccess.Items.Add('Chave de API (cobra por uso)');
  FAccess.Items.Add('Modelo na minha máquina');
  FAccess.ItemIndex := 0;
  FAccess.OnClick := @AccessChange;

  AddLabel('2. Provedor', 16, 86);
  FProvider := TComboBox.Create(Self);
  FProvider.Parent := Self;
  FProvider.SetBounds(16, 106, 220, 28);
  FProvider.Style := csDropDownList;
  FProvider.OnChange := @ProviderChange;
  AddLabel('Modelo', 252, 86);
  FModel := TComboBox.Create(Self);
  FModel.Parent := Self;
  FModel.SetBounds(252, 106, ClientWidth - 268, 28);
  FModel.Anchors := [akLeft, akTop, akRight];

  FLblSecret := AddLabel('', 16, 146);
  FSecret := TEdit.Create(Self);
  FSecret.Parent := Self;
  FSecret.SetBounds(16, 166, ClientWidth - 32, 28);
  FSecret.Anchors := [akLeft, akTop, akRight];

  FLblState := AddLabel('', 16, 204);
  FLblState.AutoSize := False;
  FLblState.WordWrap := True;
  FLblState.SetBounds(16, 204, ClientWidth - 32, 38);
  FLblState.Anchors := [akLeft, akTop, akRight];
  FBtnLogin := AddButton('Entrar com o ChatGPT', 16, 244, 190, @LoginClick);
  FBtnCheck := AddButton('Verificar de novo', 214, 244, 150, @CheckClick);
  FLblNote := AddLabel('', 16, 248);
  FLblNote.AutoSize := False;
  FLblNote.WordWrap := True;
  FLblNote.SetBounds(16, 208, ClientWidth - 32, 64);
  FLblNote.Anchors := [akLeft, akTop, akRight];

  AddLabel('3. Pergunta', 16, 288);
  FQuestion := TMemo.Create(Self);
  FQuestion.Parent := Self;
  FQuestion.SetBounds(16, 308, ClientWidth - 32, 60);
  FQuestion.Anchors := [akLeft, akTop, akRight];
  FQuestion.Text := 'Responda em uma frase curta, em português: quanto é 6 x 7?';
  FBtnTest := AddButton('Testar', 16, 378, 130, @TestClick);
  FBtnCancel := AddButton('Cancelar', 154, 378, 110, @CancelClick);
  FBtnCopy := AddButton('Copiar resultado', 272, 378, 160, @CopyClick);
  FLblResult := AddLabel('', 16, 420);
  FLblResult.Font.Style := [fsBold];
  FAnswer := TMemo.Create(Self);
  FAnswer.Parent := Self;
  FAnswer.SetBounds(16, 442, ClientWidth - 32, ClientHeight - 458);
  FAnswer.Anchors := [akLeft, akTop, akRight, akBottom];
  FAnswer.ReadOnly := True;
  FAnswer.ScrollBars := ssAutoVertical;

  AccessChange(nil);
  ShowBusy(False);
  FBtnCopy.Enabled := False;
end;

destructor TAccessForm.Destroy;
begin
  if FCheck <> nil then
  begin
    FCheck.Terminate;
    FCheck.WaitFor;
    FreeAndNil(FCheck);
  end;
  inherited Destroy;
end;

procedure TAccessForm.FormCloseAsk(Sender: TObject; var CanClose: Boolean);
begin
  if FChat.Busy then FChat.Cancel;
  CanClose := not FChat.Busy;
  if not CanClose then
    FLblResult.Caption := 'Cancelando. Feche de novo em um instante.';
end;

function TAccessForm.Selected: TAIProvider;
begin
  if FProvider.ItemIndex < 0 then Exit(AIP_OPENAI);
  Result := TAIProvider(PtrInt(FProvider.Items.Objects[FProvider.ItemIndex]));
end;

procedure TAccessForm.AccessChange(Sender: TObject);
const
  KIND: array[0..2] of TAIProviderAccess = (paAccount, paKey, paLocal);
var
  P: TAIProvider;
begin
  FProvider.Items.Clear;
  { o ChatGPT vem primeiro na lista das contas }
  if FAccess.ItemIndex = 0 then
    FProvider.Items.AddObject(GetAIProviderName(AIP_CODEX), TObject(PtrInt(Ord(AIP_CODEX))));
  for P := Low(TAIProvider) to High(TAIProvider) do
    if (GetAIProviderAccess(P) = KIND[FAccess.ItemIndex]) and (P <> AIP_CODEX) then
      FProvider.Items.AddObject(GetAIProviderName(P), TObject(PtrInt(Ord(P))));
  FProvider.ItemIndex := 0;
  ProviderChange(nil);
end;

procedure TAccessForm.ProviderChange(Sender: TObject);
var
  P: TAIProvider;
  Access: TAIProviderAccess;
begin
  P := Selected;
  Access := GetAIProviderAccess(P);
  GetAIModelListForProvider(P, FModel.Items);
  FModel.Text := '';
  if FModel.Items.Count > 0 then FModel.ItemIndex := 0;
  FSecret.Text := '';
  FSecret.EchoMode := emNormal;
  { o resultado do provedor anterior nao vale para este }
  FAnswer.Clear;
  FLblResult.Caption := '';
  FLblResult.Font.Color := clDefault;
  FReport := '';
  FBtnCopy.Enabled := False;
  case Access of
    paAccount: FLblSecret.Caption := 'Caminho do programa (vazio = procurar sozinho)';
    paKey:
    begin
      FLblSecret.Caption := 'Chave da API (não é gravada)';
      FSecret.EchoMode := emPassword;
    end;
    paLocal:
    begin
      FLblSecret.Caption := 'Endereço do servidor';
      FSecret.Text := GetDefaultEndpointForProvider(P);
    end;
  end;
  FBtnLogin.Visible := P = AIP_CODEX;
  FBtnCheck.Visible := P = AIP_CODEX;
  FLblState.Visible := P = AIP_CODEX;
  FLblNote.Visible := P <> AIP_CODEX;
  FLblNote.Caption := '';
  case P of
    AIP_CODEX: CheckClick(nil);
    AIP_ANTIGRAVITY:
      FLblNote.Caption := 'Usa o programa agy, do Google Antigravity, com a sua conta. Os termos do Google não ' +
        'deixam claro se outro programa pode chamá-lo, e o risco de bloqueio é da sua conta.';
    AIP_DEEPSEEK, AIP_QWEN, AIP_KIMI, AIP_GLM:
      FLblNote.Caption := 'Cobra por uso. Não envie dado pessoal nem de trabalho sem autorização: vale para ' +
        'qualquer IA na nuvem, e os servidores desta empresa podem ficar na China.';
  else
    if Access = paKey then
      FLblNote.Caption := 'Cobra por uso, na conta da chave. Não envie dado pessoal nem de trabalho sem autorização.'
    else
      FLblNote.Caption := 'Nada sai da sua rede. O servidor precisa estar ligado.';
  end;
end;

procedure TAccessForm.CheckClick(Sender: TObject);
begin
  { uma consulta por vez; o pedido novo espera a que esta em andamento }
  if FCheck <> nil then
  begin
    FCheckAgain := True;
    Exit;
  end;
  FLblState.Caption := 'Procurando o Codex e a conta...';
  FCheck := TLoginCheck.Create(Trim(FSecret.Text), @CheckReady);
end;

procedure TAccessForm.CheckReady(Sender: TObject);
var
  State: TAICodexLogin;
begin
  if FCheck = nil then Exit;
  FCheck.WaitFor;
  State := FCheck.State;
  FreeAndNil(FCheck);
  FLblState.Caption := STATE_TEXT[State];
  FBtnLogin.Enabled := State in [cxlNotLoggedIn, cxlAPIKey];
  if FCheckAgain then
  begin
    FCheckAgain := False;
    if Selected = AIP_CODEX then CheckClick(nil);
  end;
end;

procedure TAccessForm.LoginClick(Sender: TObject);
var
  Err: string;
begin
  if StartCodexLogin(Err, Trim(FSecret.Text)) then
    FLblState.Caption := 'O navegador vai abrir na página da OpenAI. Depois de entrar, clique em "Verificar de novo".'
  else
    FLblState.Caption := 'Não consegui abrir o login: ' + Err;
end;

procedure TAccessForm.ShowBusy(ABusy: Boolean);
begin
  FBtnTest.Enabled := not ABusy;
  FBtnCancel.Enabled := ABusy;
  FAccess.Enabled := not ABusy;
  FProvider.Enabled := not ABusy;
end;

procedure TAccessForm.TestClick(Sender: TObject);
var
  P: TAIProvider;
begin
  P := Selected;
  if Trim(FQuestion.Text) = '' then
  begin
    FLblResult.Caption := 'Escreva uma pergunta.';
    Exit;
  end;
  if (GetAIProviderAccess(P) = paKey) and (Trim(FSecret.Text) = '') and (P <> AIP_OPENAI_COMPATIBLE) then
  begin
    FLblResult.Caption := 'Cole a chave da API.';
    FSecret.SetFocus;
    Exit;
  end;
  FChat.Provider := P;
  FChat.CustomModel := UTF8Decode(Trim(FModel.Text));
  FChat.URL := '';
  FChat.TOKEN := '';
  case GetAIProviderAccess(P) of
    paKey: FChat.TOKEN := UTF8Decode(Trim(FSecret.Text));
    paAccount, paLocal: FChat.URL := UTF8Decode(Trim(FSecret.Text));
  end;
  FChat.Timeout := 180000;
  FAnswer.Clear;
  FBtnCopy.Enabled := False;
  FLblResult.Caption := 'Esperando a resposta...';
  FStart := GetTickCount64;
  ShowBusy(True);
  if not FChat.SendQuestionAsync(UTF8Decode(FQuestion.Text)) then
  begin
    ShowBusy(False);
    FLblResult.Caption := 'Não enviou: ' + FChat.LastError;
  end;
end;

procedure TAccessForm.CancelClick(Sender: TObject);
begin
  FLblResult.Caption := 'Cancelando...';
  FChat.Cancel;
end;

procedure TAccessForm.Finished(Sender: TObject; ASuccess: Boolean);
var
  Seconds: Double;
begin
  Seconds := (GetTickCount64 - FStart) / 1000;
  if ASuccess then
  begin
    FLblResult.Caption := Format('Funcionou, em %.1f s.', [Seconds]);
    FLblResult.Font.Color := $00308018;
    FAnswer.Text := UTF8Encode(FChat.Response);
  end
  else
  begin
    FLblResult.Caption := Format('Não funcionou (%.1f s).', [Seconds]);
    FLblResult.Font.Color := $002020C0;
    FAnswer.Text := FChat.LastError;
  end;
  { sem a chave e sem o endereco do usuario }
  FReport := 'Teste de acesso da CHATGPT ' + AI_SUITE_VERSION + LineEnding +
    'Sistema: ' + {$I %FPCTARGETOS%} + ' ' + {$I %FPCTARGETCPU%} + LineEnding +
    'Provedor: ' + GetAIProviderName(Selected) + LineEnding +
    'Modelo: ' + FModel.Text + LineEnding +
    FLblResult.Caption + LineEnding + LineEnding + FAnswer.Text;
  FBtnCopy.Enabled := True;
  ShowBusy(False);
end;

procedure TAccessForm.CopyClick(Sender: TObject);
begin
  Clipboard.AsText := FReport;
  FLblResult.Caption := 'Resultado copiado, sem a chave.';
end;

end.

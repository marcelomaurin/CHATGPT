unit main;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, ExtCtrls, StdCtrls,
  ComCtrls, Process, fpjson, jsonparser,
  uCEFChromiumWindow, uCEFInterfaces, uCEFTypes, aichromecdp;

type

  { TfrmMain }

  TfrmMain = class(TForm)
    AIChromeCDP1: TAIChromeCDP;
    btnCaptureScreen: TButton;
    btnConnect: TButton;
    btnDisconnect: TButton;
    btnGo: TButton;
    btnStartChrome: TButton;
    chkAutoSync: TCheckBox;
    ChromiumWindow1: TChromiumWindow;
    edHost: TEdit;
    edPort: TEdit;
    edURL: TEdit;
    imgChrome: TImage;
    lblHost: TLabel;
    lblPort: TLabel;
    lblStatus: TLabel;
    memoLog: TMemo;
    PageControl1: TPageControl;
    pnlScreenTop: TPanel;
    pnlTop: TPanel;
    tmrSync: TTimer;
    tsChromeScreen: TTabSheet;
    tsChromium: TTabSheet;
    tsLog: TTabSheet;

    procedure AIChromeCDP1Connected(Sender: TObject);
    procedure AIChromeCDP1Disconnected(Sender: TObject);
    procedure AIChromeCDP1Log(Sender: TObject; const AMsg: string);
    procedure btnCaptureScreenClick(Sender: TObject);
    procedure btnConnectClick(Sender: TObject);
    procedure btnDisconnectClick(Sender: TObject);
    procedure btnGoClick(Sender: TObject);
    procedure btnStartChromeClick(Sender: TObject);
    procedure edURLKeyPress(Sender: TObject; var Key: Char);
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure tmrSyncTimer(Sender: TObject);
  private
    FLastSyncedURL: string;
    FBrowserReady: Boolean;
    FSyncingFromChrome: Boolean;
    FSyncingToChrome: Boolean;
    FPendingSyncJSON: TStringList;

    procedure Log(const AMsg: string);
    procedure UpdateStatusLabel;
    function NormalizeURL(const AURL: string): string;
    procedure SyncChromeToChromium;
    procedure InjectDOMSyncScript;
    procedure ProcessPendingSyncEvents;

    procedure ChromiumAfterCreated(Sender: TObject);
    procedure ChromiumLoadEnd(Sender: TObject; const browser: ICefBrowser;
      const frame: ICefFrame; httpStatusCode: Integer);
    procedure ChromiumConsoleMessage(Sender: TObject; const browser: ICefBrowser;
      level: TCefLogSeverity; const message_, source: ustring; line: Integer;
      out Result: Boolean);
  public

  end;

var
  frmMain: TfrmMain;

implementation

{$R *.lfm}

const
  SYNC_PREFIX = '__CDP_SYNC__:';

{ TfrmMain }

procedure TfrmMain.FormCreate(Sender: TObject);
begin
  FLastSyncedURL := '';
  FBrowserReady := False;
  FSyncingFromChrome := False;
  FSyncingToChrome := False;
  FPendingSyncJSON := TStringList.Create;

  ChromiumWindow1.OnAfterCreated := @ChromiumAfterCreated;
  ChromiumWindow1.ChromiumBrowser.OnLoadEnd := @ChromiumLoadEnd;
  ChromiumWindow1.ChromiumBrowser.OnConsoleMessage := @ChromiumConsoleMessage;

  UpdateStatusLabel;
  Log('Demo inicializado. Clique em "Iniciar Chrome (CDP)" ou "Conectar CDP".');
end;

procedure TfrmMain.FormShow(Sender: TObject);
begin
  if not ChromiumWindow1.Initialized then
    ChromiumWindow1.CreateBrowser;
end;

procedure TfrmMain.FormDestroy(Sender: TObject);
begin
  tmrSync.Enabled := False;
  if AIChromeCDP1.Connected then
    AIChromeCDP1.Disconnect;
  FreeAndNil(FPendingSyncJSON);
end;

procedure TfrmMain.Log(const AMsg: string);
begin
  memoLog.Lines.Add(FormatDateTime('hh:nn:ss', Now) + ' - ' + AMsg);
end;

procedure TfrmMain.UpdateStatusLabel;
begin
  if AIChromeCDP1.Connected then
    lblStatus.Caption := 'Status: Conectado ao Chrome (' + AIChromeCDP1.Host + ':' + IntToStr(AIChromeCDP1.Port) + ')'
  else
    lblStatus.Caption := 'Status: Desconectado';
end;

function TfrmMain.NormalizeURL(const AURL: string): string;
begin
  Result := Trim(AURL);
  while (Length(Result) > 1) and (Result[Length(Result)] = '/') do
    Delete(Result, Length(Result), 1);
end;

procedure TfrmMain.ChromiumAfterCreated(Sender: TObject);
begin
  FBrowserReady := True;
  Log('Chromium embutido pronto.');
  if AIChromeCDP1.Connected then
    SyncChromeToChromium;
end;

procedure TfrmMain.InjectDOMSyncScript;
const
  JS =
    '(function(){' +
    '  if (window.__cdpSyncInstalled) return;' +
    '  window.__cdpSyncInstalled = true;' +
    '  function getSel(el){' +
    '    if (!el || !el.tagName) return "";' +
    '    if (el.id) return "#" + el.id;' +
    '    var tag = el.tagName.toLowerCase();' +
    '    if (el.name) return tag + "[name=\"" + el.name + "\"]";' +
    '    var parts = [];' +
    '    var cur = el;' +
    '    while (cur && cur.nodeType === 1 && parts.length < 4){' +
    '      var s = cur.tagName.toLowerCase();' +
    '      if (cur.id){ s = "#" + cur.id; parts.unshift(s); break; }' +
    '      var p = cur.parentElement;' +
    '      if (p){' +
    '        var idx = 1, sib = cur.previousElementSibling;' +
    '        while (sib){ if (sib.tagName === cur.tagName) idx++; sib = sib.previousElementSibling; }' +
    '        s += ":nth-of-type(" + idx + ")";' +
    '      }' +
    '      parts.unshift(s);' +
    '      cur = p;' +
    '    }' +
    '    return parts.join(" > ");' +
    '  }' +
    '  document.addEventListener("click", function(e){' +
    '    var sel = getSel(e.target);' +
    '    if (sel) console.log("' + SYNC_PREFIX + '" + JSON.stringify({type:"click", selector:sel}));' +
    '  }, true);' +
    '  document.addEventListener("input", function(e){' +
    '    var el = e.target;' +
    '    var sel = getSel(el);' +
    '    if (sel && ("value" in el)) console.log("' + SYNC_PREFIX + '" + JSON.stringify({type:"input", selector:sel, value:el.value}));' +
    '  }, true);' +
    '  document.addEventListener("keydown", function(e){' +
    '    if (e.key === "Enter"){' +
    '      console.log("' + SYNC_PREFIX + '" + JSON.stringify({type:"enter", selector:getSel(e.target)}));' +
    '    }' +
    '  }, true);' +
    '})();';
begin
  if FBrowserReady then
    ChromiumWindow1.ChromiumBrowser.ExecuteJavaScript(ustring(JS), ustring('about:blank'), ustring(''), 0);
end;

procedure TfrmMain.ChromiumLoadEnd(Sender: TObject; const browser: ICefBrowser;
  const frame: ICefFrame; httpStatusCode: Integer);
var
  LoadedURL: string;
begin
  if (frame = nil) or (not frame.IsMain) then
    Exit;

  InjectDOMSyncScript;

  if (not AIChromeCDP1.Connected) or (not chkAutoSync.Checked) or FSyncingFromChrome then
    Exit;

  LoadedURL := string(frame.Url);
  if (LoadedURL <> '') and (LoadedURL <> 'about:blank') and
     (NormalizeURL(LoadedURL) <> NormalizeURL(FLastSyncedURL)) then
  begin
    FSyncingToChrome := True;
    try
      FLastSyncedURL := LoadedURL;
      edURL.Text := LoadedURL;
      Log('[Chromium -> Chrome] Navigate: ' + LoadedURL);
      AIChromeCDP1.Navigate(LoadedURL);
    finally
      FSyncingToChrome := False;
    end;
  end;
end;

procedure TfrmMain.ChromiumConsoleMessage(Sender: TObject;
  const browser: ICefBrowser; level: TCefLogSeverity;
  const message_, source: ustring; line: Integer; out Result: Boolean);
var
  MsgStr: string;
begin
  Result := False;
  MsgStr := string(message_);
  if Pos(SYNC_PREFIX, MsgStr) = 1 then
  begin
    Delete(MsgStr, 1, Length(SYNC_PREFIX));
    FPendingSyncJSON.Add(MsgStr);
    Result := True;
  end;
end;

procedure TfrmMain.ProcessPendingSyncEvents;
var
  JsonStr, EvtType, Sel, Val: string;
  Data: TJSONData;
  Obj: TJSONObject;
begin
  while FPendingSyncJSON.Count > 0 do
  begin
    JsonStr := FPendingSyncJSON[0];
    FPendingSyncJSON.Delete(0);

    if (not AIChromeCDP1.Connected) or (not chkAutoSync.Checked) then
      Continue;

    Data := nil;
    try
      Data := GetJSON(JsonStr);
      if Data is TJSONObject then
      begin
        Obj := TJSONObject(Data);
        EvtType := Obj.Get('type', '');
        Sel := Obj.Get('selector', '');
        if EvtType = 'click' then
        begin
          Log('[Chromium -> Chrome] Click: ' + Sel);
          AIChromeCDP1.ClickSelector(Sel);
        end
        else if EvtType = 'input' then
        begin
          Val := Obj.Get('value', '');
          Log('[Chromium -> Chrome] Input ' + Sel + ' = "' + Val + '"');
          AIChromeCDP1.SetValueSelector(Sel, Val);
        end
        else if EvtType = 'enter' then
        begin
          Log('[Chromium -> Chrome] Enter');
          AIChromeCDP1.SendKey('Enter', 'Enter', 13);
        end;
      end;
    except
      on E: Exception do
        Log('[ERRO] Ao processar evento DOM: ' + E.Message);
    end;
    Data.Free;
  end;
end;

procedure TfrmMain.SyncChromeToChromium;
var
  ChromeURL: string;
begin
  if (not AIChromeCDP1.Connected) or (not chkAutoSync.Checked) then
    Exit;
  if FSyncingToChrome then
    Exit;

  if AIChromeCDP1.GetCurrentURL(ChromeURL) then
  begin
    ChromeURL := Trim(ChromeURL);
    if (ChromeURL <> '') and (NormalizeURL(ChromeURL) <> NormalizeURL(FLastSyncedURL)) then
    begin
      FSyncingFromChrome := True;
      try
        FLastSyncedURL := ChromeURL;
        edURL.Text := ChromeURL;
        Log('[Chrome -> Chromium] Navegando espelho para: ' + ChromeURL);
        if FBrowserReady then
          ChromiumWindow1.LoadURL(ustring(ChromeURL));
      finally
        FSyncingFromChrome := False;
      end;
    end;
  end;
end;

procedure TfrmMain.btnStartChromeClick(Sender: TObject);
var
  Proc: TProcess;
  BatPath, ProfileDir: string;
begin
  BatPath := ExpandFileName(ExtractFilePath(Application.ExeName) + '..\..\..\..\runtime\chrome\start_chrome_cdp.bat');
  Proc := TProcess.Create(nil);
  try
    if FileExists(BatPath) then
    begin
      Proc.Executable := 'cmd.exe';
      Proc.Parameters.Add('/c');
      Proc.Parameters.Add(BatPath);
      Proc.Parameters.Add(Trim(edPort.Text));
      Proc.Options := [poNoConsole];
      Proc.Execute;
      Log('Executado script: ' + BatPath + ' (porta ' + Trim(edPort.Text) + ')');
    end
    else
    begin
      ProfileDir := GetTempDir + 'chrome-cdp';
      ForceDirectories(ProfileDir);
      Proc.Executable := 'chrome.exe';
      Proc.Parameters.Add('--remote-debugging-port=' + Trim(edPort.Text));
      Proc.Parameters.Add('--user-data-dir=' + ProfileDir);
      Proc.Execute;
      Log('Iniciado chrome.exe com CDP na porta ' + Trim(edPort.Text));
    end;
  except
    on E: Exception do
      Log('[ERRO] Nao foi possivel iniciar o Chrome: ' + E.Message);
  end;
  Proc.Free;
end;

procedure TfrmMain.btnConnectClick(Sender: TObject);
begin
  AIChromeCDP1.Host := Trim(edHost.Text);
  AIChromeCDP1.Port := StrToIntDef(Trim(edPort.Text), 9222);

  if AIChromeCDP1.Connect(0) then
  begin
    tmrSync.Enabled := True;
    SyncChromeToChromium;
  end
  else
    ShowMessage('Falha ao conectar ao Chrome CDP:' + LineEnding + AIChromeCDP1.LastError);
end;

procedure TfrmMain.btnDisconnectClick(Sender: TObject);
begin
  tmrSync.Enabled := False;
  AIChromeCDP1.Disconnect;
end;

procedure TfrmMain.btnGoClick(Sender: TObject);
var
  TargetURL: string;
begin
  TargetURL := Trim(edURL.Text);
  if TargetURL = '' then
    Exit;

  if (Pos('://', TargetURL) = 0) then
    TargetURL := 'https://' + TargetURL;

  FLastSyncedURL := TargetURL;
  edURL.Text := TargetURL;

  if FBrowserReady then
    ChromiumWindow1.LoadURL(ustring(TargetURL));

  if AIChromeCDP1.Connected then
  begin
    Log('[App -> Chrome] Navigate: ' + TargetURL);
    AIChromeCDP1.Navigate(TargetURL);
  end;
end;

procedure TfrmMain.edURLKeyPress(Sender: TObject; var Key: Char);
begin
  if Key = #13 then
  begin
    Key := #0;
    btnGoClick(Sender);
  end;
end;

procedure TfrmMain.btnCaptureScreenClick(Sender: TObject);
var
  MS: TMemoryStream;
begin
  if not AIChromeCDP1.Connected then
  begin
    ShowMessage('Conecte ao Chrome CDP primeiro.');
    Exit;
  end;

  MS := TMemoryStream.Create;
  try
    if AIChromeCDP1.CaptureScreenshot(MS, 'png') then
    begin
      MS.Position := 0;
      imgChrome.Picture.LoadFromStream(MS);
      Log('Screenshot do Chrome capturado (' + IntToStr(MS.Size) + ' bytes).');
    end
    else
      Log('Falha ao capturar screenshot: ' + AIChromeCDP1.LastError);
  finally
    MS.Free;
  end;
end;

procedure TfrmMain.tmrSyncTimer(Sender: TObject);
begin
  ProcessPendingSyncEvents;

  if not AIChromeCDP1.Connected then
  begin
    tmrSync.Enabled := False;
    Exit;
  end;

  AIChromeCDP1.PollEvents(5);
  SyncChromeToChromium;
end;

procedure TfrmMain.AIChromeCDP1Connected(Sender: TObject);
begin
  UpdateStatusLabel;
  Log('Conectado ao Chrome CDP: ' + AIChromeCDP1.WebSocketURL);
end;

procedure TfrmMain.AIChromeCDP1Disconnected(Sender: TObject);
begin
  tmrSync.Enabled := False;
  UpdateStatusLabel;
  Log('Desconectado do Chrome CDP.');
end;

procedure TfrmMain.AIChromeCDP1Log(Sender: TObject; const AMsg: string);
begin
  Log('[CDP] ' + AMsg);
end;

end.

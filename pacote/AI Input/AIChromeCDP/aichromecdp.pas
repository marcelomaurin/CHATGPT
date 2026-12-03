unit aichromecdp;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fphttpclient, fpjson, jsonparser, base64, aisockets;

type
  TAIChromeCDPLogEvent = procedure(Sender: TObject; const AMsg: string) of object;
  TAIChromeCDPEvent = procedure(Sender: TObject; const AMethod: string; AParams: TJSONObject) of object;

  { TAIChromeCDP }

  TAIChromeCDP = class(TComponent)
  private
    FHost: string;
    FPort: Integer;
    FTargetIndex: Integer;
    FConnected: Boolean;
    FActiveTargetID: string;
    FActiveURL: string;
    FActiveTitle: string;
    FWebSocketURL: string;
    FLastError: string;
    FConnectTimeoutMs: Integer;
    FCommandTimeoutMs: Integer;

    FTCP: TAISocketTCP;
    FRxBuffer: RawByteString;
    FNextCmdId: Integer;

    FOnLog: TAIChromeCDPLogEvent;
    FOnConnected: TNotifyEvent;
    FOnDisconnected: TNotifyEvent;
    FOnEvent: TAIChromeCDPEvent;

    procedure SetError(const AMsg: string);
    procedure LogMsg(const AMsg: string);
    function EscapeJSString(const S: string): string;
    function ParseWebSocketURL(const AWSUrl: string; out AHost: string; out APort: Integer; out APath: string): Boolean;
    function PerformWebSocketHandshake(const AHost: string; APort: Integer; const APath: string): Boolean;

    function SendWSFrame(AOpcode: Byte; const APayload: RawByteString): Boolean;
    function EnsureRxBytes(ANeeded: Integer; ATimeoutMs: Integer): Boolean;
    function ReadWSFrame(out AOpcode: Byte; out APayload: RawByteString; ATimeoutMs: Integer): Boolean;
    function ReadWSMessage(out APayload: RawByteString; ATimeoutMs: Integer): Boolean;
    procedure HandleIncomingMessage(const APayload: RawByteString; AExpectedId: Integer; out AMatchingResponse: TJSONObject);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    { Descobre alvos/abas abertas via HTTP GET http://Host:Port/json }
    function ListTargets(out ATargets: TJSONArray): Boolean;
    { Cria uma nova aba via CDP HTTP /json/new e conecta nela }
    function NewTab(const AURL: string = 'about:blank'): Boolean;

    { Conecta ao alvo/aba especificado (ou TargetIndex se ATargetIndex < 0) }
    function Connect(ATargetIndex: Integer = -1): Boolean;
    { Conecta diretamente usando uma URL ws://... }
    function ConnectToWebSocketURL(const AWSUrl: string): Boolean;
    procedure Disconnect;

    { Envia comando CDP JSON-RPC e aguarda resposta com mesmo id }
    function SendCommand(const AMethod: string; AParams: TJSONObject = nil;
      ATimeoutMs: Integer = -1): TJSONObject;
    { Envia comando CDP descartando a resposta (retorna True se sem erro) }
    function ExecuteCommand(const AMethod: string; AParams: TJSONObject = nil): Boolean;
    { Processa eventos pendentes no socket sem bloquear }
    function PollEvents(ATimeoutMs: Integer = 10): Integer;

    { Navegação }
    function Navigate(const AURL: string): Boolean;
    function Reload(AIgnoreCache: Boolean = False): Boolean;
    function GoBack: Boolean;
    function GoForward: Boolean;

    { Mouse e teclado via Input domain }
    function MouseMove(X, Y: Double): Boolean;
    function ClickAt(X, Y: Double; const AButton: string = 'left'; AClickCount: Integer = 1): Boolean;
    function MouseWheel(X, Y, DeltaX, DeltaY: Double): Boolean;
    function InsertText(const AText: string): Boolean;
    function SendKey(const AKey, ACode: string; AVirtualKeyCode: Integer): Boolean;

    { JavaScript e DOM }
    function EvaluateJS(const AExpression: string; out AResultValue: string;
      AAwaitPromise: Boolean = True): Boolean;
    function ClickSelector(const ACSSSelector: string): Boolean;
    function SetValueSelector(const ACSSSelector, AValue: string): Boolean;

    { Consulta de estado e captura }
    function GetCurrentURL(out AURL: string): Boolean;
    function GetPageTitle(out ATitle: string): Boolean;
    function GetPageHTML(out AHTML: string): Boolean;
    function CaptureScreenshot(AStream: TStream; const AFormat: string = 'png';
      AQuality: Integer = 85): Boolean;

    property Connected: Boolean read FConnected;
    property ActiveTargetID: string read FActiveTargetID;
    property ActiveURL: string read FActiveURL;
    property ActiveTitle: string read FActiveTitle;
    property WebSocketURL: string read FWebSocketURL;
    property LastError: string read FLastError;
  published
    property Host: string read FHost write FHost;
    property Port: Integer read FPort write FPort default 9222;
    property TargetIndex: Integer read FTargetIndex write FTargetIndex default 0;
    property ConnectTimeoutMs: Integer read FConnectTimeoutMs write FConnectTimeoutMs default 3000;
    property CommandTimeoutMs: Integer read FCommandTimeoutMs write FCommandTimeoutMs default 5000;

    property OnLog: TAIChromeCDPLogEvent read FOnLog write FOnLog;
    property OnConnected: TNotifyEvent read FOnConnected write FOnConnected;
    property OnDisconnected: TNotifyEvent read FOnDisconnected write FOnDisconnected;
    property OnEvent: TAIChromeCDPEvent read FOnEvent write FOnEvent;
  end;

procedure Register;

implementation

procedure Register;
begin
  RegisterComponents('AI Input', [TAIChromeCDP]);
end;

{ TAIChromeCDP }

constructor TAIChromeCDP.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FHost := '127.0.0.1';
  FPort := 9222;
  FTargetIndex := 0;
  FConnected := False;
  FConnectTimeoutMs := 3000;
  FCommandTimeoutMs := 5000;
  FNextCmdId := 0;
  FRxBuffer := '';

  FTCP := TAISocketTCP.Create(nil);
  FTCP.Mode := smClient;
end;

destructor TAIChromeCDP.Destroy;
begin
  Disconnect;
  FreeAndNil(FTCP);
  inherited Destroy;
end;

procedure TAIChromeCDP.SetError(const AMsg: string);
begin
  FLastError := AMsg;
  LogMsg('[ERRO] ' + AMsg);
end;

procedure TAIChromeCDP.LogMsg(const AMsg: string);
begin
  if Assigned(FOnLog) then
    FOnLog(Self, AMsg);
end;

function TAIChromeCDP.EscapeJSString(const S: string): string;
var
  I: Integer;
  Ch: Char;
begin
  Result := '';
  for I := 1 to Length(S) do
  begin
    Ch := S[I];
    case Ch of
      '\': Result := Result + '\\';
      '''': Result := Result + '\''';
      '"': Result := Result + '\"';
      #10: Result := Result + '\n';
      #13: Result := Result + '\r';
      #9: Result := Result + '\t';
    else
      Result := Result + Ch;
    end;
  end;
end;

function TAIChromeCDP.ParseWebSocketURL(const AWSUrl: string; out AHost: string;
  out APort: Integer; out APath: string): Boolean;
var
  S, HostPort: string;
  P, ColonPos: Integer;
begin
  Result := False;
  AHost := '';
  APort := FPort;
  APath := '/';

  S := Trim(AWSUrl);
  if Pos('ws://', LowerCase(S)) = 1 then
    Delete(S, 1, 5)
  else
  begin
    SetError('URL WebSocket invalida (esperado ws://): ' + AWSUrl);
    Exit;
  end;

  P := Pos('/', S);
  if P > 0 then
  begin
    HostPort := Copy(S, 1, P - 1);
    APath := Copy(S, P, Length(S) - P + 1);
  end
  else
    HostPort := S;

  ColonPos := Pos(':', HostPort);
  if ColonPos > 0 then
  begin
    AHost := Copy(HostPort, 1, ColonPos - 1);
    APort := StrToIntDef(Copy(HostPort, ColonPos + 1, Length(HostPort) - ColonPos), FPort);
  end
  else
    AHost := HostPort;

  Result := (AHost <> '');
  if not Result then
    SetError('Host vazio na URL WebSocket: ' + AWSUrl);
end;

function TAIChromeCDP.PerformWebSocketHandshake(const AHost: string; APort: Integer;
  const APath: string): Boolean;
var
  KeyBytes: RawByteString;
  I, EndPos, StatusEnd: Integer;
  WSKey, Req, HeaderPart, FirstLine: string;
  Buf: array[0..4095] of Byte;
  N: Integer;
  StartTick: QWord;
begin
  Result := False;
  FRxBuffer := '';

  Randomize;
  SetLength(KeyBytes, 16);
  for I := 1 to 16 do
    KeyBytes[I] := AnsiChar(Random(256));
  WSKey := EncodeStringBase64(KeyBytes);

  Req :=
    'GET ' + APath + ' HTTP/1.1' + #13#10 +
    'Host: ' + AHost + ':' + IntToStr(APort) + #13#10 +
    'Upgrade: websocket' + #13#10 +
    'Connection: Upgrade' + #13#10 +
    'Sec-WebSocket-Key: ' + WSKey + #13#10 +
    'Sec-WebSocket-Version: 13' + #13#10 +
    #13#10;

  if not FTCP.SendBuffer(Req[1], Length(Req)) then
  begin
    SetError('Falha ao enviar handshake WebSocket: ' + FTCP.LastError);
    Exit;
  end;

  StartTick := GetTickCount64;
  EndPos := 0;
  while (EndPos = 0) and ((GetTickCount64 - StartTick) < QWord(FConnectTimeoutMs)) do
  begin
    N := FTCP.ReceiveBuffer(Buf[0], SizeOf(Buf), 200);
    if N < 0 then
    begin
      SetError('Conexao encerrada durante handshake WebSocket.');
      Exit;
    end;
    if N > 0 then
    begin
      SetLength(KeyBytes, N);
      Move(Buf[0], KeyBytes[1], N);
      FRxBuffer := FRxBuffer + KeyBytes;
      EndPos := Pos(#13#10#13#10, FRxBuffer);
    end;
  end;

  if EndPos = 0 then
  begin
    SetError('Timeout aguardando resposta do handshake WebSocket.');
    Exit;
  end;

  HeaderPart := Copy(FRxBuffer, 1, EndPos - 1);
  Delete(FRxBuffer, 1, EndPos + 3);

  StatusEnd := Pos(#13#10, HeaderPart);
  if StatusEnd > 0 then
    FirstLine := Copy(HeaderPart, 1, StatusEnd - 1)
  else
    FirstLine := HeaderPart;

  if Pos('101', FirstLine) = 0 then
  begin
    SetError('Handshake WebSocket rejeitado pelo Chrome: ' + FirstLine);
    Exit;
  end;

  Result := True;
end;

function TAIChromeCDP.SendWSFrame(AOpcode: Byte; const APayload: RawByteString): Boolean;
var
  Frame: RawByteString;
  Len: QWord;
  HeaderLen, Offset, I: Integer;
  MaskKey: array[0..3] of Byte;
begin
  Result := False;
  if not FTCP.Active then
  begin
    SetError('Socket TCP nao esta conectado.');
    Exit;
  end;

  Len := Length(APayload);
  if Len <= 125 then
    HeaderLen := 2 + 4
  else if Len <= 65535 then
    HeaderLen := 4 + 4
  else
    HeaderLen := 10 + 4;

  SetLength(Frame, HeaderLen + Len);
  Frame[1] := AnsiChar($80 or (AOpcode and $0F));

  if Len <= 125 then
  begin
    Frame[2] := AnsiChar($80 or Byte(Len));
    Offset := 3;
  end
  else if Len <= 65535 then
  begin
    Frame[2] := AnsiChar($80 or 126);
    Frame[3] := AnsiChar((Len shr 8) and $FF);
    Frame[4] := AnsiChar(Len and $FF);
    Offset := 5;
  end
  else
  begin
    Frame[2] := AnsiChar($80 or 127);
    for I := 0 to 7 do
      Frame[3 + I] := AnsiChar((Len shr ((7 - I) * 8)) and $FF);
    Offset := 11;
  end;

  for I := 0 to 3 do
  begin
    MaskKey[I] := Byte(Random(256));
    Frame[Offset + I] := AnsiChar(MaskKey[I]);
  end;
  Inc(Offset, 4);

  for I := 1 to Len do
    Frame[Offset + I - 1] := AnsiChar(Byte(APayload[I]) xor MaskKey[(I - 1) mod 4]);

  Result := FTCP.SendBuffer(Frame[1], Length(Frame));
  if not Result then
  begin
    SetError('Erro ao enviar frame WebSocket: ' + FTCP.LastError);
    Disconnect;
  end;
end;

function TAIChromeCDP.EnsureRxBytes(ANeeded: Integer; ATimeoutMs: Integer): Boolean;
var
  Buf: array[0..8191] of Byte;
  Chunk: RawByteString;
  N: Integer;
  StartTick: QWord;
  WaitMs: Integer;
begin
  Result := Length(FRxBuffer) >= ANeeded;
  if Result then
    Exit;

  StartTick := GetTickCount64;
  while Length(FRxBuffer) < ANeeded do
  begin
    if ATimeoutMs <= 0 then
      WaitMs := 0
    else
    begin
      WaitMs := ATimeoutMs - Integer(GetTickCount64 - StartTick);
      if WaitMs <= 0 then
        Exit(False);
      if WaitMs > 200 then
        WaitMs := 200;
    end;

    N := FTCP.ReceiveBuffer(Buf[0], SizeOf(Buf), WaitMs);
    if N < 0 then
    begin
      SetError('Conexao WebSocket encerrada pelo Chrome.');
      Disconnect;
      Exit(False);
    end;
    if N > 0 then
    begin
      SetLength(Chunk, N);
      Move(Buf[0], Chunk[1], N);
      FRxBuffer := FRxBuffer + Chunk;
    end
    else if ATimeoutMs <= 0 then
      Exit(False);
  end;

  Result := True;
end;

function TAIChromeCDP.ReadWSFrame(out AOpcode: Byte; out APayload: RawByteString;
  ATimeoutMs: Integer): Boolean;
var
  B0, B1: Byte;
  IsMasked: Boolean;
  PayloadLen: QWord;
  Idx, I: Integer;
  MaskKey: array[0..3] of Byte;
begin
  Result := False;
  AOpcode := 0;
  APayload := '';

  if not EnsureRxBytes(2, ATimeoutMs) then
    Exit;

  B0 := Byte(FRxBuffer[1]);
  B1 := Byte(FRxBuffer[2]);
  AOpcode := B0 and $0F;
  IsMasked := (B1 and $80) <> 0;
  PayloadLen := B1 and $7F;
  Idx := 3;

  if PayloadLen = 126 then
  begin
    if not EnsureRxBytes(Idx + 1, ATimeoutMs) then
      Exit;
    PayloadLen := (QWord(Byte(FRxBuffer[Idx])) shl 8) or QWord(Byte(FRxBuffer[Idx + 1]));
    Inc(Idx, 2);
  end
  else if PayloadLen = 127 then
  begin
    if not EnsureRxBytes(Idx + 7, ATimeoutMs) then
      Exit;
    PayloadLen := 0;
    for I := 0 to 7 do
      PayloadLen := (PayloadLen shl 8) or QWord(Byte(FRxBuffer[Idx + I]));
    Inc(Idx, 8);
  end;

  if IsMasked then
  begin
    if not EnsureRxBytes(Idx + 3, ATimeoutMs) then
      Exit;
    for I := 0 to 3 do
      MaskKey[I] := Byte(FRxBuffer[Idx + I]);
    Inc(Idx, 4);
  end;

  if not EnsureRxBytes(Idx - 1 + Integer(PayloadLen), ATimeoutMs) then
    Exit;

  if PayloadLen > 0 then
  begin
    APayload := Copy(FRxBuffer, Idx, Integer(PayloadLen));
    if IsMasked then
      for I := 1 to Length(APayload) do
        APayload[I] := AnsiChar(Byte(APayload[I]) xor MaskKey[(I - 1) mod 4]);
  end
  else
    APayload := '';

  Delete(FRxBuffer, 1, Idx - 1 + Integer(PayloadLen));
  Result := True;
end;

function TAIChromeCDP.ReadWSMessage(out APayload: RawByteString; ATimeoutMs: Integer): Boolean;
var
  Opcode: Byte;
  Chunk: RawByteString;
  StartTick: QWord;
  RemMs: Integer;
begin
  Result := False;
  APayload := '';
  StartTick := GetTickCount64;

  while True do
  begin
    if ATimeoutMs <= 0 then
      RemMs := 0
    else
    begin
      RemMs := ATimeoutMs - Integer(GetTickCount64 - StartTick);
      if RemMs < 0 then
        RemMs := 0;
    end;

    if not ReadWSFrame(Opcode, Chunk, RemMs) then
      Exit;

    case Opcode of
      8: // Close
        begin
          Disconnect;
          Exit(False);
        end;
      9: // Ping -> Pong
        begin
          SendWSFrame(10, Chunk);
          Continue;
        end;
      10: // Pong
        Continue;
      1, 2, 0:
        begin
          APayload := APayload + Chunk;
          // Para simplificar e evitar espera indefinida em frames simples FIN=1,
          // retorna assim que o JSON estiver completo ou quando ReadWSFrame leu um frame.
          Result := True;
          Exit;
        end;
    end;
  end;
end;

procedure TAIChromeCDP.HandleIncomingMessage(const APayload: RawByteString;
  AExpectedId: Integer; out AMatchingResponse: TJSONObject);
var
  Data: TJSONData;
  Obj, ParamsObj, ErrObj: TJSONObject;
  MsgId: Integer;
  EvtMethod: string;
begin
  AMatchingResponse := nil;
  if Trim(string(APayload)) = '' then
    Exit;

  Data := nil;
  try
    Data := GetJSON(string(APayload));
  except
    on E: Exception do
    begin
      LogMsg('JSON invalido recebido do CDP: ' + E.Message);
      Exit;
    end;
  end;

  if not (Data is TJSONObject) then
  begin
    Data.Free;
    Exit;
  end;

  Obj := TJSONObject(Data);
  MsgId := Obj.Get('id', -1);

  if (AExpectedId >= 0) and (MsgId = AExpectedId) then
  begin
    ErrObj := Obj.Find('error') as TJSONObject;
    if ErrObj <> nil then
      SetError('CDP erro: ' + ErrObj.Get('message', 'Erro desconhecido'));
    AMatchingResponse := Obj; // caller owns
    Exit;
  end;

  EvtMethod := Obj.Get('method', '');
  if (EvtMethod <> '') and Assigned(FOnEvent) then
  begin
    ParamsObj := Obj.Find('params') as TJSONObject;
    FOnEvent(Self, EvtMethod, ParamsObj);
  end;

  Obj.Free;
end;

function TAIChromeCDP.ListTargets(out ATargets: TJSONArray): Boolean;
var
  HTTP: TFPHTTPClient;
  RespStr: string;
  Data: TJSONData;
begin
  Result := False;
  ATargets := nil;
  HTTP := TFPHTTPClient.Create(nil);
  try
    HTTP.IOTimeout := FConnectTimeoutMs;
    try
      RespStr := HTTP.Get('http://' + FHost + ':' + IntToStr(FPort) + '/json');
      Data := GetJSON(RespStr);
      if Data is TJSONArray then
      begin
        ATargets := TJSONArray(Data);
        Result := True;
      end
      else
      begin
        Data.Free;
        SetError('Resposta inesperada de /json (esperado array).');
      end;
    except
      on E: Exception do
        SetError('Falha ao consultar /json do Chrome: ' + E.Message);
    end;
  finally
    HTTP.Free;
  end;
end;

function TAIChromeCDP.NewTab(const AURL: string): Boolean;
var
  HTTP: TFPHTTPClient;
  RespStr, WSUrl: string;
  Data: TJSONData;
  Obj: TJSONObject;
begin
  Result := False;
  HTTP := TFPHTTPClient.Create(nil);
  try
    HTTP.IOTimeout := FConnectTimeoutMs;
    try
      RespStr := HTTP.Put('http://' + FHost + ':' + IntToStr(FPort) + '/json/new?' + AURL);
      Data := GetJSON(RespStr);
      try
        if Data is TJSONObject then
        begin
          Obj := TJSONObject(Data);
          FActiveTargetID := Obj.Get('id', '');
          FActiveURL := Obj.Get('url', '');
          FActiveTitle := Obj.Get('title', '');
          WSUrl := Obj.Get('webSocketDebuggerUrl', '');
          if WSUrl <> '' then
            Result := ConnectToWebSocketURL(WSUrl)
          else
            SetError('Nova aba criada sem webSocketDebuggerUrl.');
        end;
      finally
        Data.Free;
      end;
    except
      on E: Exception do
        SetError('Falha ao criar nova aba via /json/new: ' + E.Message);
    end;
  finally
    HTTP.Free;
  end;
end;

function TAIChromeCDP.Connect(ATargetIndex: Integer): Boolean;
var
  Targets: TJSONArray;
  I, PageCount, DesiredIdx: Integer;
  Item: TJSONObject;
  WSUrl: string;
begin
  Result := False;
  if ATargetIndex >= 0 then
    DesiredIdx := ATargetIndex
  else
    DesiredIdx := FTargetIndex;

  if not ListTargets(Targets) then
    Exit;

  try
    PageCount := 0;
    WSUrl := '';
    for I := 0 to Targets.Count - 1 do
    begin
      if Targets.Items[I] is TJSONObject then
      begin
        Item := TJSONObject(Targets.Items[I]);
        if Item.Get('type', '') = 'page' then
        begin
          if PageCount = DesiredIdx then
          begin
            FActiveTargetID := Item.Get('id', '');
            FActiveURL := Item.Get('url', '');
            FActiveTitle := Item.Get('title', '');
            WSUrl := Item.Get('webSocketDebuggerUrl', '');
            Break;
          end;
          Inc(PageCount);
        end;
      end;
    end;
  finally
    Targets.Free;
  end;

  if WSUrl = '' then
  begin
    SetError('Nenhuma aba (type=page) com webSocketDebuggerUrl encontrada.');
    Exit;
  end;

  Result := ConnectToWebSocketURL(WSUrl);
end;

function TAIChromeCDP.ConnectToWebSocketURL(const AWSUrl: string): Boolean;
var
  LHost, LPath: string;
  LPort: Integer;
begin
  Result := False;
  Disconnect;

  if not ParseWebSocketURL(AWSUrl, LHost, LPort, LPath) then
    Exit;

  FTCP.Host := LHost;
  FTCP.Port := LPort;
  FTCP.ConnectTimeoutMs := FConnectTimeoutMs;
  if not FTCP.Connect then
  begin
    SetError('Falha na conexao TCP com o Chrome (' + LHost + ':' + IntToStr(LPort) + '): ' + FTCP.LastError);
    Exit;
  end;

  if not PerformWebSocketHandshake(LHost, LPort, LPath) then
  begin
    FTCP.Disconnect;
    Exit;
  end;

  FWebSocketURL := AWSUrl;
  FConnected := True;
  FLastError := '';
  LogMsg('Conectado ao Chrome CDP: ' + AWSUrl);

  ExecuteCommand('Page.enable');
  ExecuteCommand('Runtime.enable');
  ExecuteCommand('DOM.enable');

  if Assigned(FOnConnected) then
    FOnConnected(Self);

  Result := True;
end;

procedure TAIChromeCDP.Disconnect;
var
  WasConnected: Boolean;
begin
  WasConnected := FConnected;
  FConnected := False;
  FRxBuffer := '';
  if (FTCP <> nil) and FTCP.Active then
    FTCP.Disconnect;

  if WasConnected and Assigned(FOnDisconnected) then
    FOnDisconnected(Self);
end;

function TAIChromeCDP.SendCommand(const AMethod: string; AParams: TJSONObject;
  ATimeoutMs: Integer): TJSONObject;
var
  ReqObj, MatchObj: TJSONObject;
  PayloadStr: string;
  CmdId, WaitTotal, RemMs: Integer;
  StartTick: QWord;
  MsgPayload: RawByteString;
begin
  Result := nil;
  if not FConnected then
  begin
    SetError('Nao conectado ao Chrome CDP.');
    Exit;
  end;

  Inc(FNextCmdId);
  CmdId := FNextCmdId;

  ReqObj := TJSONObject.Create;
  try
    ReqObj.Add('id', CmdId);
    ReqObj.Add('method', AMethod);
    if AParams <> nil then
      ReqObj.Add('params', AParams.Clone)
    else
      ReqObj.Add('params', TJSONObject.Create);
    PayloadStr := ReqObj.AsJSON;
  finally
    ReqObj.Free;
  end;

  if not SendWSFrame(1, RawByteString(PayloadStr)) then
    Exit;

  if ATimeoutMs < 0 then
    WaitTotal := FCommandTimeoutMs
  else
    WaitTotal := ATimeoutMs;

  StartTick := GetTickCount64;
  while FConnected do
  begin
    RemMs := WaitTotal - Integer(GetTickCount64 - StartTick);
    if RemMs <= 0 then
    begin
      SetError('Timeout aguardando resposta CDP para: ' + AMethod);
      Exit;
    end;

    if not ReadWSMessage(MsgPayload, RemMs) then
    begin
      if FConnected then
        SetError('Timeout/erro lendo resposta CDP para: ' + AMethod);
      Exit;
    end;

    HandleIncomingMessage(MsgPayload, CmdId, MatchObj);
    if MatchObj <> nil then
    begin
      Result := MatchObj;
      Exit;
    end;
  end;
end;

function TAIChromeCDP.ExecuteCommand(const AMethod: string; AParams: TJSONObject): Boolean;
var
  Resp: TJSONObject;
begin
  Resp := SendCommand(AMethod, AParams);
  if Resp = nil then
    Exit(False);
  try
    Result := (Resp.Find('error') = nil);
  finally
    Resp.Free;
  end;
end;

function TAIChromeCDP.PollEvents(ATimeoutMs: Integer): Integer;
var
  MsgPayload: RawByteString;
  Dummy: TJSONObject;
begin
  Result := 0;
  if not FConnected then
    Exit;

  while FConnected and ((Length(FRxBuffer) > 0) or FTCP.WaitForData(ATimeoutMs)) do
  begin
    if not ReadWSMessage(MsgPayload, 50) then
      Break;
    HandleIncomingMessage(MsgPayload, -1, Dummy);
    Inc(Result);
    ATimeoutMs := 0;
  end;
end;

function TAIChromeCDP.Navigate(const AURL: string): Boolean;
var
  Params: TJSONObject;
begin
  Params := TJSONObject.Create;
  try
    Params.Add('url', AURL);
    Result := ExecuteCommand('Page.navigate', Params);
    if Result then
      FActiveURL := AURL;
  finally
    Params.Free;
  end;
end;

function TAIChromeCDP.Reload(AIgnoreCache: Boolean): Boolean;
var
  Params: TJSONObject;
begin
  Params := TJSONObject.Create;
  try
    Params.Add('ignoreCache', AIgnoreCache);
    Result := ExecuteCommand('Page.reload', Params);
  finally
    Params.Free;
  end;
end;

function TAIChromeCDP.GoBack: Boolean;
var
  Dummy: string;
begin
  Result := EvaluateJS('window.history.back()', Dummy, False);
end;

function TAIChromeCDP.GoForward: Boolean;
var
  Dummy: string;
begin
  Result := EvaluateJS('window.history.forward()', Dummy, False);
end;

function TAIChromeCDP.MouseMove(X, Y: Double): Boolean;
var
  Params: TJSONObject;
begin
  Params := TJSONObject.Create;
  try
    Params.Add('type', 'mouseMoved');
    Params.Add('x', X);
    Params.Add('y', Y);
    Result := ExecuteCommand('Input.dispatchMouseEvent', Params);
  finally
    Params.Free;
  end;
end;

function TAIChromeCDP.ClickAt(X, Y: Double; const AButton: string;
  AClickCount: Integer): Boolean;
var
  Params: TJSONObject;
begin
  Result := MouseMove(X, Y);
  if not Result then
    Exit;

  Params := TJSONObject.Create;
  try
    Params.Add('type', 'mousePressed');
    Params.Add('x', X);
    Params.Add('y', Y);
    Params.Add('button', AButton);
    Params.Add('clickCount', AClickCount);
    Result := ExecuteCommand('Input.dispatchMouseEvent', Params);
  finally
    Params.Free;
  end;

  if not Result then
    Exit;

  Params := TJSONObject.Create;
  try
    Params.Add('type', 'mouseReleased');
    Params.Add('x', X);
    Params.Add('y', Y);
    Params.Add('button', AButton);
    Params.Add('clickCount', AClickCount);
    Result := ExecuteCommand('Input.dispatchMouseEvent', Params);
  finally
    Params.Free;
  end;
end;

function TAIChromeCDP.MouseWheel(X, Y, DeltaX, DeltaY: Double): Boolean;
var
  Params: TJSONObject;
begin
  Params := TJSONObject.Create;
  try
    Params.Add('type', 'mouseWheel');
    Params.Add('x', X);
    Params.Add('y', Y);
    Params.Add('deltaX', DeltaX);
    Params.Add('deltaY', DeltaY);
    Result := ExecuteCommand('Input.dispatchMouseEvent', Params);
  finally
    Params.Free;
  end;
end;

function TAIChromeCDP.InsertText(const AText: string): Boolean;
var
  Params: TJSONObject;
begin
  Params := TJSONObject.Create;
  try
    Params.Add('text', AText);
    Result := ExecuteCommand('Input.insertText', Params);
  finally
    Params.Free;
  end;
end;

function TAIChromeCDP.SendKey(const AKey, ACode: string; AVirtualKeyCode: Integer): Boolean;
var
  Params: TJSONObject;
begin
  Params := TJSONObject.Create;
  try
    Params.Add('type', 'keyDown');
    Params.Add('key', AKey);
    Params.Add('code', ACode);
    Params.Add('windowsVirtualKeyCode', AVirtualKeyCode);
    Result := ExecuteCommand('Input.dispatchKeyEvent', Params);
  finally
    Params.Free;
  end;

  if not Result then
    Exit;

  Params := TJSONObject.Create;
  try
    Params.Add('type', 'keyUp');
    Params.Add('key', AKey);
    Params.Add('code', ACode);
    Params.Add('windowsVirtualKeyCode', AVirtualKeyCode);
    Result := ExecuteCommand('Input.dispatchKeyEvent', Params);
  finally
    Params.Free;
  end;
end;

function TAIChromeCDP.EvaluateJS(const AExpression: string; out AResultValue: string;
  AAwaitPromise: Boolean): Boolean;
var
  Params, Resp, ResObj, InnerRes: TJSONObject;
  ValData: TJSONData;
begin
  Result := False;
  AResultValue := '';

  Params := TJSONObject.Create;
  try
    Params.Add('expression', AExpression);
    Params.Add('awaitPromise', AAwaitPromise);
    Params.Add('returnByValue', True);
    Resp := SendCommand('Runtime.evaluate', Params);
  finally
    Params.Free;
  end;

  if Resp = nil then
    Exit;

  try
    if Resp.Find('error') <> nil then
      Exit;

    ResObj := Resp.Find('result') as TJSONObject;
    if ResObj = nil then
      Exit;

    if ResObj.Find('exceptionDetails') <> nil then
    begin
      SetError('Excecao JS no Chrome: ' + ResObj.AsJSON);
      Exit;
    end;

    InnerRes := ResObj.Find('result') as TJSONObject;
    if InnerRes <> nil then
    begin
      ValData := InnerRes.Find('value');
      if ValData <> nil then
      begin
        if ValData.JSONType in [jtString, jtNumber, jtBoolean] then
          AResultValue := ValData.AsString
        else
          AResultValue := ValData.AsJSON;
      end;
    end;
    Result := True;
  finally
    Resp.Free;
  end;
end;

function TAIChromeCDP.ClickSelector(const ACSSSelector: string): Boolean;
var
  JS, ResStr: string;
  Data: TJSONData;
  Obj: TJSONObject;
  CX, CY: Double;
begin
  Result := False;
  JS :=
    '(function(){' +
    '  var el = document.querySelector(''' + EscapeJSString(ACSSSelector) + ''');' +
    '  if (!el) return JSON.stringify({found:false});' +
    '  el.scrollIntoView({block:"center", inline:"center"});' +
    '  var r = el.getBoundingClientRect();' +
    '  return JSON.stringify({found:true, x:(r.left + r.width/2), y:(r.top + r.height/2)});' +
    '})()';

  if not EvaluateJS(JS, ResStr, False) then
    Exit;

  Data := nil;
  try
    Data := GetJSON(ResStr);
    if Data is TJSONObject then
    begin
      Obj := TJSONObject(Data);
      if not Obj.Get('found', False) then
      begin
        SetError('Elemento nao encontrado no Chrome: ' + ACSSSelector);
        Exit(False);
      end;
      CX := Obj.Get('x', 0.0);
      CY := Obj.Get('y', 0.0);
      Result := ClickAt(CX, CY, 'left', 1);
    end;
  finally
    Data.Free;
  end;
end;

function TAIChromeCDP.SetValueSelector(const ACSSSelector, AValue: string): Boolean;
var
  JS, ResStr: string;
begin
  JS :=
    '(function(){' +
    '  var el = document.querySelector(''' + EscapeJSString(ACSSSelector) + ''');' +
    '  if (!el) return "NOT_FOUND";' +
    '  el.focus();' +
    '  var val = ''' + EscapeJSString(AValue) + ''';' +
    '  if ("value" in el) {' +
    '    var desc = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(el), "value");' +
    '    if (desc && desc.set) desc.set.call(el, val); else el.value = val;' +
    '  } else {' +
    '    el.textContent = val;' +
    '  }' +
    '  el.dispatchEvent(new Event("input", {bubbles:true}));' +
    '  el.dispatchEvent(new Event("change", {bubbles:true}));' +
    '  return "OK";' +
    '})()';

  Result := EvaluateJS(JS, ResStr, False) and (ResStr = 'OK');
  if (not Result) and (ResStr = 'NOT_FOUND') then
    SetError('Elemento nao encontrado no Chrome: ' + ACSSSelector);
end;

function TAIChromeCDP.GetCurrentURL(out AURL: string): Boolean;
begin
  Result := EvaluateJS('window.location.href', AURL, False);
  if Result then
    FActiveURL := AURL;
end;

function TAIChromeCDP.GetPageTitle(out ATitle: string): Boolean;
begin
  Result := EvaluateJS('document.title', ATitle, False);
  if Result then
    FActiveTitle := ATitle;
end;

function TAIChromeCDP.GetPageHTML(out AHTML: string): Boolean;
begin
  Result := EvaluateJS('document.documentElement.outerHTML', AHTML, False);
end;

function TAIChromeCDP.CaptureScreenshot(AStream: TStream; const AFormat: string;
  AQuality: Integer): Boolean;
var
  Params, Resp, ResObj: TJSONObject;
  B64, Decoded: string;
begin
  Result := False;
  if AStream = nil then
    Exit;

  Params := TJSONObject.Create;
  try
    Params.Add('format', AFormat);
    if SameText(AFormat, 'jpeg') or SameText(AFormat, 'webp') then
      Params.Add('quality', AQuality);
    Resp := SendCommand('Page.captureScreenshot', Params);
  finally
    Params.Free;
  end;

  if Resp = nil then
    Exit;

  try
    if Resp.Find('error') <> nil then
      Exit;
    ResObj := Resp.Find('result') as TJSONObject;
    if ResObj = nil then
      Exit;
    B64 := ResObj.Get('data', '');
    if B64 = '' then
      Exit;
    Decoded := DecodeStringBase64(B64);
    if Length(Decoded) > 0 then
      AStream.WriteBuffer(Decoded[1], Length(Decoded));
    Result := True;
  finally
    Resp.Free;
  end;
end;

end.

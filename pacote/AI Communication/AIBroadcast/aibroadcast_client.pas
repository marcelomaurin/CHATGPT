unit aibroadcast_client;

{ TAIBroadcastClient — cliente nativo do protocolo do bcastd (versão 1),
  o servidor de transmissão "um orador por vez" do Sala Reunião
  (marcelomaurin/salareuniao, linuxsrv/broadcast/docs/PROTOCOL.md).

  Uma conexão WebSocket (ws:// ou wss://) leva:
    - controle: quadros de texto JSON  ( "v":1, "t":"<tipo>", ... );
    - mídia: quadros binários com cabeçalho fixo de 16 bytes (big-endian)
      seguido do pedaço WebM:
        0 magic 0xB5 | 1 tipo (1 inicialização, 2 dados) | 2 flags (bit 0 keyframe)
        3 geração | 4..7 seq | 8..15 timestamp em ms.

  O componente não decodifica nem codifica vídeo: entrega e envia os pedaços
  WebM. Os eventos chegam na thread principal (TThread.Queue); numa aplicação
  de console, chame CheckSynchronize no laço principal. }

{$mode objfpc}{$H+}

interface

uses
  {$IFDEF UNIX}BaseUnix,{$ENDIF}
  Classes, SysUtils, StrUtils, SyncObjs, sockets, ssockets, sslsockets, opensslsockets,
  fpjson, jsonparser, base64, sha1;

const
  BC_MAGIC = $B5;
  BC_FRAME_INIT = 1;
  BC_FRAME_DATA = 2;
  BC_FLAG_KEYFRAME = 1;

type
  TAIBroadcastStatus = (absDisconnected, absConnecting, absWaiting, absInRoom, absClosed);

  TAIBroadcastFrameHeader = record
    FrameType: Byte;     // BC_FRAME_INIT ou BC_FRAME_DATA
    Flags: Byte;         // BC_FLAG_KEYFRAME
    Generation: Byte;
    Seq: Cardinal;
    TimestampMs: QWord;
  end;

  TAIBroadcastJSONEvent = procedure(Sender: TObject; const AType, AJSON: string) of object;
  TAIBroadcastChatEvent = procedure(Sender: TObject; const AFromKey, AFromName, AText: string; APrivate: Boolean) of object;
  TAIBroadcastPeerEvent = procedure(Sender: TObject; const AKey, AName: string) of object;
  TAIBroadcastAckEvent = procedure(Sender: TObject; const ARef, ACommand, AStatus, AError: string) of object;
  TAIBroadcastErrorEvent = procedure(Sender: TObject; const ACode, AMessage: string) of object;
  TAIBroadcastGoodbyeEvent = procedure(Sender: TObject; const AState, AReason: string) of object;
  TAIBroadcastSpeakerEvent = procedure(Sender: TObject; const AKey, AName: string; ALive: Boolean;
    AGeneration: Integer; const AMime: string) of object;
  TAIBroadcastSpeakerYouEvent = procedure(Sender: TObject; AGeneration, AWidth, AHeight, AFps, AKbps: Integer) of object;
  TAIBroadcastFrameEvent = procedure(Sender: TObject; const AHeader: TAIBroadcastFrameHeader;
    const AData: RawByteString) of object;
  TAIBroadcastStatusEvent = procedure(Sender: TObject; AStatus: TAIBroadcastStatus; const AText: string) of object;

  TAIBroadcastClient = class;

  { Lê os quadros do WebSocket numa thread própria. }
  TAIBroadcastReader = class(TThread)
  private
    FOwner: TAIBroadcastClient;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TAIBroadcastClient);
  end;

  // Manda o comando ping de tempos em tempos (o servidor derruba conexão parada).
  TAIBroadcastKeepAlive = class(TThread)
  private
    FOwner: TAIBroadcastClient;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TAIBroadcastClient);
  end;

  { TAIBroadcastClient }
  TAIBroadcastClient = class(TComponent)
  private
    FUrl: string;
    FOrigin: string;
    FRoomToken: string;
    FInviteToken: string;
    FDisplayName: string;
    FClientName: string;
    FVerifyCertificate: Boolean;
    FPingIntervalMs: Integer;
    FConnectTimeoutMs: Integer;

    FSocket: TInetSocket;
    FReader: TAIBroadcastReader;
    FKeepAlive: TAIBroadcastKeepAlive;
    FSendLock: TCriticalSection;
    FStatus: TAIBroadcastStatus;
    FLastError: string;
    FSession: Integer;
    FParticipantKey: string;
    FAssignedName: string;
    FRole: string;
    FRoomName: string;
    FSpeakerKey: string;
    FGeneration: Integer;
    FSeq: Cardinal;
    FClosing: Boolean;

    FOnStatus: TAIBroadcastStatusEvent;
    FOnMessage: TAIBroadcastJSONEvent;
    FOnWelcome: TAIBroadcastJSONEvent;
    FOnStateSync: TAIBroadcastJSONEvent;
    FOnChat: TAIBroadcastChatEvent;
    FOnLobbyJoin: TAIBroadcastPeerEvent;
    FOnLobbyLeave: TAIBroadcastPeerEvent;
    FOnParticipantJoined: TAIBroadcastPeerEvent;
    FOnParticipantLeft: TAIBroadcastPeerEvent;
    FOnHandQueue: TAIBroadcastJSONEvent;
    FOnSpeakerChanged: TAIBroadcastSpeakerEvent;
    FOnSpeakerYou: TAIBroadcastSpeakerYouEvent;
    FOnMediaFrame: TAIBroadcastFrameEvent;
    FOnAck: TAIBroadcastAckEvent;
    FOnServerError: TAIBroadcastErrorEvent;
    FOnGoodbye: TAIBroadcastGoodbyeEvent;

    function ParseUrl(out AHost: string; out APort: Word; out APath: string; out ASecure: Boolean): Boolean;
    function Handshake(const AHost, APath: string; APort: Word): Boolean;
    function SendRawFrame(AOpcode: Byte; const APayload: RawByteString): Boolean;
    function ReadExact(var ABuf; ACount: Integer): Boolean;
    function ReadFrame(out AOpcode: Byte; out AFin: Boolean; out APayload: RawByteString): Boolean;
    procedure HandleText(const S: string);
    procedure HandleBinary(const S: RawByteString);
    procedure ReaderFinished(const AReason: string);
    procedure SetStatus(AStatus: TAIBroadcastStatus; const AText: string);
    procedure SetError(const S: string);
    procedure Post(AProc: TThreadMethod);
    procedure CloseSocket;
  protected
    { Fila de eventos para a thread principal. }
    FQueueLock: TCriticalSection;
    FQueue: TList;
    procedure DrainQueue;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    { Conecta, faz o handshake WebSocket e envia o hello. }
    function Connect: Boolean;
    { Envia bye e fecha. }
    procedure Disconnect;

    // Envia o JSON com "v":1, "t":AType e os campos de AFieldsJSON. Com AWithId,
    // inclui um "id" novo (UUID) e devolve esse id (o servidor responde "ack" com ref = id).
    function SendCommand(const AType: string; const AFieldsJSON: string = '{}'; AWithId: Boolean = True): string;

    // Participante
    function ChatSend(const AText: string): string;
    function ChatPrivate(const AText: string; const ATargetKey: string = ''): string;
    function HandRaise: string;
    function HandLower: string;
    function RequestStateSync: string;
    // Orador
    function MediaInit(const AMime: string; AGeneration, AWidth, AHeight: Integer): string;
    function MediaStop: string;
    { Envia um pedaço WebM (BC_FRAME_INIT no primeiro pedaço de cada geração). }
    function SendMediaFrame(AFrameType: Byte; AGeneration: Byte; const AData: RawByteString;
      ATimestampMs: QWord = 0): Boolean;
    // Organizador
    function AdminAdmit(const AKey: string): string;
    function AdminAdmitAll: string;
    function AdminDeny(const AKey: string; const AReason: string = ''): string;
    function AdminKick(const AKey: string; const AReason: string = ''): string;
    function AdminBan(const AKey, ABy: string; AMinutes: Integer = 0; const AReason: string = ''): string;
    function AdminBanWaiting(const AKey, ABy: string; AMinutes: Integer = 0; const AReason: string = ''): string;
    function AdminUnban(ABanId: Integer): string;
    function AdminBansList: string;
    function AdminInvite(const AEmail: string; const AName: string = ''): string;
    function AdminInviteRevoke(AInviteId: Integer): string;
    function AdminSpeakerSet(const AKey: string): string;
    function AdminSpeakerClear: string;
    function AdminHandAccept(const AKey: string): string;
    function AdminHandReject(const AKey: string): string;
    function AdminResolution(const AKey: string; AWidth, AHeight: Integer; AFps: Integer = 0; AKbps: Integer = 0): string;
    function AdminMute(const AKey: string; AMute: Boolean = True): string;
    function AdminLock(ALock: Boolean = True): string;
    function AdminClose: string;
    function AdminStats: string;

    { Cabeçalho binário de 16 bytes. }
    class function EncodeFrame(const AHeader: TAIBroadcastFrameHeader; const AData: RawByteString): RawByteString; static;
    class function DecodeFrame(const AFrame: RawByteString; out AHeader: TAIBroadcastFrameHeader;
      out AData: RawByteString): Boolean; static;

    property Status: TAIBroadcastStatus read FStatus;
    property LastError: string read FLastError;
    property Session: Integer read FSession;
    property ParticipantKey: string read FParticipantKey;
    property AssignedName: string read FAssignedName;
    property Role: string read FRole;
    property RoomName: string read FRoomName;
    property SpeakerKey: string read FSpeakerKey;
    property Generation: Integer read FGeneration;
    function IsAdmin: Boolean;
  published
    { wss://servidor/salareuniao/broadcast (ou ws:// em rede local). }
    property Url: string read FUrl write FUrl;
    { Origem enviada no handshake; precisa estar em allowed_origin do bcastd. }
    property Origin: string read FOrigin write FOrigin;
    property RoomToken: string read FRoomToken write FRoomToken;
    property InviteToken: string read FInviteToken write FInviteToken;
    property DisplayName: string read FDisplayName write FDisplayName;
    property ClientName: string read FClientName write FClientName;
    property VerifyCertificate: Boolean read FVerifyCertificate write FVerifyCertificate default True;
    property PingIntervalMs: Integer read FPingIntervalMs write FPingIntervalMs default 15000;
    property ConnectTimeoutMs: Integer read FConnectTimeoutMs write FConnectTimeoutMs default 8000;

    property OnStatus: TAIBroadcastStatusEvent read FOnStatus write FOnStatus;
    { Toda mensagem JSON recebida (antes dos eventos específicos). }
    property OnMessage: TAIBroadcastJSONEvent read FOnMessage write FOnMessage;
    property OnWelcome: TAIBroadcastJSONEvent read FOnWelcome write FOnWelcome;
    property OnStateSync: TAIBroadcastJSONEvent read FOnStateSync write FOnStateSync;
    property OnChat: TAIBroadcastChatEvent read FOnChat write FOnChat;
    property OnLobbyJoin: TAIBroadcastPeerEvent read FOnLobbyJoin write FOnLobbyJoin;
    property OnLobbyLeave: TAIBroadcastPeerEvent read FOnLobbyLeave write FOnLobbyLeave;
    property OnParticipantJoined: TAIBroadcastPeerEvent read FOnParticipantJoined write FOnParticipantJoined;
    property OnParticipantLeft: TAIBroadcastPeerEvent read FOnParticipantLeft write FOnParticipantLeft;
    property OnHandQueue: TAIBroadcastJSONEvent read FOnHandQueue write FOnHandQueue;
    property OnSpeakerChanged: TAIBroadcastSpeakerEvent read FOnSpeakerChanged write FOnSpeakerChanged;
    property OnSpeakerYou: TAIBroadcastSpeakerYouEvent read FOnSpeakerYou write FOnSpeakerYou;
    property OnMediaFrame: TAIBroadcastFrameEvent read FOnMediaFrame write FOnMediaFrame;
    property OnAck: TAIBroadcastAckEvent read FOnAck write FOnAck;
    property OnServerError: TAIBroadcastErrorEvent read FOnServerError write FOnServerError;
    property OnGoodbye: TAIBroadcastGoodbyeEvent read FOnGoodbye write FOnGoodbye;
  end;

procedure Register;

implementation

const
  WS_GUID = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11';
  OP_CONT = 0; OP_TEXT = 1; OP_BIN = 2; OP_CLOSE = 8; OP_PING = 9; OP_PONG = 10;
  MAX_FRAME = 4 * 1024 * 1024;

type
  { Um evento pendente para a thread principal. }
  TBCEvent = class
    Kind: Integer;          // 0 texto, 1 binário, 2 fim da conexão
    Text: string;
    Data: RawByteString;
  end;

procedure Register;
begin
  RegisterComponents('AI Communication', [TAIBroadcastClient]);
end;

function NewUUID: string;
var
  G: TGUID;
begin
  CreateGUID(G);
  Result := LowerCase(Copy(GUIDToString(G), 2, 36));
end;

function JStr(O: TJSONObject; const N: string; const D: string = ''): string;
var
  X: TJSONData;
begin
  Result := D;
  if O = nil then Exit;
  X := O.Find(N);
  if (X <> nil) and not (X.JSONType in [jtNull, jtObject, jtArray]) then
    Result := X.AsString;
end;

function JInt(O: TJSONObject; const N: string; D: Integer = 0): Integer;
var
  X: TJSONData;
begin
  Result := D;
  if O = nil then Exit;
  X := O.Find(N);
  if (X <> nil) and (X.JSONType = jtNumber) then
    Result := X.AsInteger;
end;

{ Objeto "participant" da mensagem, ou a própria mensagem se não houver. }
function Part(O: TJSONObject): TJSONObject;
begin
  Result := O;
  if (O <> nil) and (O.Find('participant') is TJSONObject) then
    Result := TJSONObject(O.Find('participant'));
end;

function JBool(O: TJSONObject; const N: string): Boolean;
var
  X: TJSONData;
begin
  Result := False;
  if O = nil then Exit;
  X := O.Find(N);
  if (X <> nil) and (X.JSONType = jtBoolean) then
    Result := X.AsBoolean;
end;

{ TAIBroadcastReader }

constructor TAIBroadcastReader.Create(AOwner: TAIBroadcastClient);
begin
  FOwner := AOwner;
  FreeOnTerminate := False;
  inherited Create(False);
end;

procedure TAIBroadcastReader.Execute;
var
  Op: Byte;
  Fin: Boolean;
  Payload, Msg: RawByteString;
  MsgOp: Byte;
  Reason: string;
begin
  Reason := 'conexão encerrada pelo servidor';
  Msg := '';
  MsgOp := 0;
  try
    while not Terminated do
    begin
      if not FOwner.ReadFrame(Op, Fin, Payload) then
        Break;
      case Op of
        OP_PING: FOwner.SendRawFrame(OP_PONG, Payload);
        OP_PONG: ;
        OP_CLOSE:
          begin
            if Length(Payload) > 2 then
              Reason := 'servidor fechou: ' + Copy(Payload, 3, MaxInt);
            FOwner.SendRawFrame(OP_CLOSE, Copy(Payload, 1, 2));
            Break;
          end;
        OP_TEXT, OP_BIN, OP_CONT:
          begin
            if Op <> OP_CONT then
            begin
              MsgOp := Op;
              Msg := Payload;
            end
            else
              Msg := Msg + Payload;
            if Length(Msg) > MAX_FRAME then
            begin
              Reason := 'mensagem grande demais';
              Break;
            end;
            if Fin then
            begin
              if MsgOp = OP_TEXT then
              begin
                // bytes UTF-8 do protocolo, sem conversão (no Lazarus a página padrão é UTF-8)
                SetCodePage(Msg, DefaultSystemCodePage, False);
                FOwner.HandleText(Msg);
              end
              else
                FOwner.HandleBinary(Msg);
              Msg := '';
            end;
          end;
      end;
    end;
  except
    on E: Exception do
      Reason := E.Message;
  end;
  FOwner.ReaderFinished(Reason);
end;

{ TAIBroadcastKeepAlive }

constructor TAIBroadcastKeepAlive.Create(AOwner: TAIBroadcastClient);
begin
  FOwner := AOwner;
  FreeOnTerminate := False;
  inherited Create(False);
end;

procedure TAIBroadcastKeepAlive.Execute;
var
  Elapsed: Integer;
begin
  Elapsed := 0;
  while not Terminated do
  begin
    Sleep(200);
    Inc(Elapsed, 200);
    if (FOwner.FPingIntervalMs > 0) and (Elapsed >= FOwner.FPingIntervalMs) then
    begin
      Elapsed := 0;
      FOwner.SendCommand('ping', '{}', False);
    end;
  end;
end;

{ TAIBroadcastClient }

constructor TAIBroadcastClient.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FSendLock := TCriticalSection.Create;
  FQueueLock := TCriticalSection.Create;
  FQueue := TList.Create;
  FClientName := 'desktop';
  FVerifyCertificate := True;
  FPingIntervalMs := 15000;
  FConnectTimeoutMs := 8000;
  FStatus := absDisconnected;
end;

destructor TAIBroadcastClient.Destroy;
var
  I: Integer;
begin
  FOnStatus := nil;
  CloseSocket;
  for I := 0 to FQueue.Count - 1 do
    TObject(FQueue[I]).Free;
  FQueue.Free;
  FQueueLock.Free;
  FSendLock.Free;
  inherited Destroy;
end;

function TAIBroadcastClient.IsAdmin: Boolean;
begin
  Result := FRole = 'admin';
end;

procedure TAIBroadcastClient.SetError(const S: string);
begin
  FLastError := S;
end;

procedure TAIBroadcastClient.SetStatus(AStatus: TAIBroadcastStatus; const AText: string);
begin
  FStatus := AStatus;
  if Assigned(FOnStatus) then
    FOnStatus(Self, AStatus, AText);
end;

function TAIBroadcastClient.ParseUrl(out AHost: string; out APort: Word; out APath: string;
  out ASecure: Boolean): Boolean;
var
  S, HostPort: string;
  P: Integer;
begin
  Result := False;
  S := Trim(FUrl);
  ASecure := LowerCase(Copy(S, 1, 6)) = 'wss://';
  if ASecure then
    Delete(S, 1, 6)
  else if LowerCase(Copy(S, 1, 5)) = 'ws://' then
    Delete(S, 1, 5)
  else
    Exit;
  P := Pos('/', S);
  if P = 0 then
  begin
    HostPort := S;
    APath := '/';
  end
  else
  begin
    HostPort := Copy(S, 1, P - 1);
    APath := Copy(S, P, MaxInt);
  end;
  P := Pos(':', HostPort);
  if P > 0 then
  begin
    AHost := Copy(HostPort, 1, P - 1);
    APort := StrToIntDef(Copy(HostPort, P + 1, MaxInt), 0);
  end
  else
  begin
    AHost := HostPort;
    if ASecure then APort := 443 else APort := 80;
  end;
  Result := (AHost <> '') and (APort > 0);
end;

function TAIBroadcastClient.ReadExact(var ABuf; ACount: Integer): Boolean;
var
  Done, N: Integer;
  P: PByte;
begin
  Result := ACount = 0;
  P := @ABuf;
  Done := 0;
  while Done < ACount do
  begin
    if FSocket = nil then Exit(False);
    N := FSocket.Read(P[Done], ACount - Done);
    if N <= 0 then Exit(False);
    Inc(Done, N);
  end;
  Result := True;
end;

function TAIBroadcastClient.Handshake(const AHost, APath: string; APort: Word): Boolean;
var
  Key, Req, Head, Expect, HostHdr: string;
  Raw: array[0..15] of Byte;
  Digest: TSHA1Digest;
  I: Integer;
  C: Char;
begin
  Result := False;
  for I := 0 to 15 do Raw[I] := Random(256);
  SetLength(Key, 16);
  Move(Raw[0], Key[1], 16);
  Key := EncodeStringBase64(Key);
  if ((APort = 443) and (LowerCase(Copy(FUrl, 1, 3)) = 'wss')) or
     ((APort = 80) and (LowerCase(Copy(FUrl, 1, 3)) = 'ws:')) then
    HostHdr := AHost
  else
    HostHdr := AHost + ':' + IntToStr(APort);
  Req := 'GET ' + APath + ' HTTP/1.1'#13#10 +
         'Host: ' + HostHdr + #13#10 +
         'Upgrade: websocket'#13#10 +
         'Connection: Upgrade'#13#10 +
         'Sec-WebSocket-Key: ' + Key + #13#10 +
         'Sec-WebSocket-Version: 13'#13#10;
  if FOrigin <> '' then
    Req := Req + 'Origin: ' + FOrigin + #13#10;
  Req := Req + 'User-Agent: TAIBroadcastClient (CHATGPT)'#13#10#13#10;
  FSocket.WriteBuffer(Req[1], Length(Req));

  Head := '';
  while Pos(#13#10#13#10, Head) = 0 do
  begin
    if (Length(Head) > 16384) or not ReadExact(C, 1) then
    begin
      SetError('resposta do handshake incompleta');
      Exit;
    end;
    Head := Head + C;
  end;
  // Sec-WebSocket-Accept = base64 dos 20 bytes do SHA-1 de (chave + GUID)
  Digest := SHA1String(Key + WS_GUID);
  SetLength(Req, 20);
  Move(Digest[0], Req[1], 20);
  Expect := EncodeStringBase64(Req);
  if Pos(' 101 ', Copy(Head, 1, Pos(#13#10, Head))) = 0 then
  begin
    SetError('servidor recusou o WebSocket: ' + Copy(Head, 1, Pos(#13#10, Head) - 1) +
      IfThen(Pos(' 403 ', Head) > 0, ' (confira allowed_origin = ' + FOrigin + ' no broadcast.conf)', ''));
    Exit;
  end;
  if Pos(LowerCase('sec-websocket-accept: ' + Expect), LowerCase(Head)) = 0 then
  begin
    SetError('Sec-WebSocket-Accept inválido');
    Exit;
  end;
  Result := True;
end;

function TAIBroadcastClient.Connect: Boolean;
var
  Host, Path, Hello: string;
  Port: Word;
  Secure: Boolean;
  Handler: TSocketHandler;
  O: TJSONObject;
begin
  Result := False;
  FLastError := '';
  if FSocket <> nil then
    CloseSocket;
  if not ParseUrl(Host, Port, Path, Secure) then
  begin
    SetError('URL inválida: use ws://host/caminho ou wss://host/caminho');
    Exit;
  end;
  if (Length(FRoomToken) < 32) then
  begin
    SetError('RoomToken ausente');
    Exit;
  end;
  FClosing := False;
  FSession := 0; FParticipantKey := ''; FRole := ''; FAssignedName := ''; FSpeakerKey := '';
  SetStatus(absConnecting, 'conectando a ' + Host);
  try
    Handler := nil;
    if Secure then
    begin
      Handler := TOpenSSLSocketHandler.Create;
      TOpenSSLSocketHandler(Handler).SendHostAsSNI := True;
      TOpenSSLSocketHandler(Handler).VerifyPeerCert := FVerifyCertificate;
    end;
    FSocket := TInetSocket.Create(Host, Port, FConnectTimeoutMs, Handler);
    // Com tratador (TLS), o construtor do FPC não conecta: conecta aqui, o que
    // também faz o handshake TLS.
    if Handler <> nil then
      FSocket.Connect;
    // O FPC não levanta exceção quando o handshake TLS falha: confere aqui.
    if Secure and not TSSLSocketHandler(Handler).SSLActive then
    begin
      SetError('falha no TLS com ' + Host + ': ' +
        IfThen(TOpenSSLSocketHandler(Handler).SSLLastErrorString <> '',
          TOpenSSLSocketHandler(Handler).SSLLastErrorString,
          'handshake recusado (certificado não confiável ou OpenSSL incompatível)'));
      CloseSocket;
      SetStatus(absDisconnected, FLastError);
      Exit;
    end;
    {$IFDEF LINUX}
    FSocket.WriteFlags := MSG_NOSIGNAL;   // servidor fechou: erro em vez de SIGPIPE
    {$ENDIF}
    if not Handshake(Host, Path, Port) then
    begin
      CloseSocket;
      SetStatus(absDisconnected, FLastError);
      Exit;
    end;
  except
    on E: Exception do
    begin
      SetError('falha ao conectar: ' + E.Message);
      CloseSocket;
      SetStatus(absDisconnected, FLastError);
      Exit;
    end;
  end;

  FReader := TAIBroadcastReader.Create(Self);
  FKeepAlive := TAIBroadcastKeepAlive.Create(Self);

  O := TJSONObject.Create;
  try
    O.Add('v', 1);
    O.Add('t', 'hello');
    O.Add('room_token', FRoomToken);
    if FInviteToken <> '' then O.Add('invite_token', FInviteToken);
    if FDisplayName <> '' then O.Add('name', FDisplayName);
    O.Add('client', FClientName);
    Hello := O.AsJSON;
  finally
    O.Free;
  end;
  Result := SendRawFrame(OP_TEXT, Hello);
  if not Result then
    SetError('não foi possível enviar o hello');
end;

procedure TAIBroadcastClient.CloseSocket;
begin
  FClosing := True;
  if FKeepAlive <> nil then
  begin
    FKeepAlive.Terminate;
    FKeepAlive.WaitFor;
    FreeAndNil(FKeepAlive);
  end;
  if FSocket <> nil then
  begin
    try
      fpshutdown(FSocket.Handle, 2);   // desbloqueia a leitura da thread
    except
    end;
  end;
  if FReader <> nil then
  begin
    FReader.Terminate;
    FReader.WaitFor;
    FreeAndNil(FReader);
  end;
  FSendLock.Enter;
  try
    FreeAndNil(FSocket);
  finally
    FSendLock.Leave;
  end;
  TThread.RemoveQueuedEvents(@DrainQueue);
end;

procedure TAIBroadcastClient.Disconnect;
begin
  // Depois do goodbye o servidor já fechou: não escreve mais nada.
  if (FSocket <> nil) and (FStatus <> absClosed) then
  begin
    SendCommand('bye', '{}', False);
    SendRawFrame(OP_CLOSE, #3#232);
  end;
  CloseSocket;
  DrainQueue;
  if FStatus <> absClosed then
    SetStatus(absDisconnected, 'desconectado');
end;

function TAIBroadcastClient.SendRawFrame(AOpcode: Byte; const APayload: RawByteString): Boolean;
var
  Frame: array of Byte;
  Mask: array[0..3] of Byte;
  Len: QWord;
  HLen, I: Integer;
  Src: PByte;
begin
  // Monta o quadro byte a byte: concatenar strings faria o FPC converter a
  // página de código e estragaria o corpo mascarado.
  Result := False;
  Len := Length(APayload);
  if Len < 126 then HLen := 2 else if Len < 65536 then HLen := 4 else HLen := 10;
  SetLength(Frame, HLen + 4 + Len);
  Frame[0] := $80 or AOpcode;
  if Len < 126 then
    Frame[1] := $80 or Byte(Len)
  else if Len < 65536 then
  begin
    Frame[1] := $80 or 126;
    Frame[2] := Byte(Len shr 8);
    Frame[3] := Byte(Len);
  end
  else
  begin
    Frame[1] := $80 or 127;
    for I := 0 to 7 do
      Frame[2 + I] := Byte(Len shr ((7 - I) * 8));
  end;
  for I := 0 to 3 do
  begin
    Mask[I] := Random(256);
    Frame[HLen + I] := Mask[I];
  end;
  if Len > 0 then
  begin
    Src := PByte(Pointer(APayload));
    for I := 0 to Integer(Len) - 1 do
      Frame[HLen + 4 + I] := Src[I] xor Mask[I and 3];
  end;
  FSendLock.Enter;
  try
    if FSocket = nil then Exit;
    try
      FSocket.WriteBuffer(Frame[0], Length(Frame));
      Result := True;
    except
      on E: Exception do
        SetError('falha ao enviar: ' + E.Message);
    end;
  finally
    FSendLock.Leave;
  end;
end;

function TAIBroadcastClient.ReadFrame(out AOpcode: Byte; out AFin: Boolean; out APayload: RawByteString): Boolean;
var
  B: array[0..1] of Byte;
  Ext: array[0..7] of Byte;
  Len: QWord;
  I: Integer;
  Masked: Boolean;
  Mask: array[0..3] of Byte;
begin
  Result := False;
  APayload := '';
  if not ReadExact(B, 2) then Exit;
  AFin := (B[0] and $80) <> 0;
  AOpcode := B[0] and $0F;
  Masked := (B[1] and $80) <> 0;
  Len := B[1] and $7F;
  if Len = 126 then
  begin
    if not ReadExact(Ext, 2) then Exit;
    Len := (QWord(Ext[0]) shl 8) or Ext[1];
  end
  else if Len = 127 then
  begin
    if not ReadExact(Ext, 8) then Exit;
    Len := 0;
    for I := 0 to 7 do Len := (Len shl 8) or Ext[I];
  end;
  if Len > MAX_FRAME then Exit;
  if Masked and not ReadExact(Mask, 4) then Exit;
  SetLength(APayload, Len);
  SetCodePage(APayload, CP_NONE, False);
  if (Len > 0) and not ReadExact(APayload[1], Len) then Exit;
  if Masked then
    for I := 1 to Len do
      APayload[I] := Chr(Ord(APayload[I]) xor Mask[(I - 1) and 3]);
  Result := True;
end;

{ ---- fila de eventos: a thread do leitor só enfileira; a thread principal trata ---- }

procedure TAIBroadcastClient.Post(AProc: TThreadMethod);
begin
  TThread.Queue(nil, AProc);
end;

procedure TAIBroadcastClient.HandleText(const S: string);
var
  E: TBCEvent;
begin
  E := TBCEvent.Create;
  E.Kind := 0;
  E.Text := S;
  FQueueLock.Enter;
  try FQueue.Add(E); finally FQueueLock.Leave; end;
  Post(@DrainQueue);
end;

procedure TAIBroadcastClient.HandleBinary(const S: RawByteString);
var
  E: TBCEvent;
begin
  E := TBCEvent.Create;
  E.Kind := 1;
  E.Data := S;
  FQueueLock.Enter;
  try FQueue.Add(E); finally FQueueLock.Leave; end;
  Post(@DrainQueue);
end;

procedure TAIBroadcastClient.ReaderFinished(const AReason: string);
var
  E: TBCEvent;
begin
  E := TBCEvent.Create;
  E.Kind := 2;
  E.Text := AReason;
  FQueueLock.Enter;
  try FQueue.Add(E); finally FQueueLock.Leave; end;
  if not FClosing then
    Post(@DrainQueue);
end;

procedure TAIBroadcastClient.DrainQueue;
var
  E: TBCEvent;
  D: TJSONData;
  O: TJSONObject;
  T, Txt: string;
  H: TAIBroadcastFrameHeader;
  Payload: RawByteString;
  Prof: TJSONObject;
begin
  while True do
  begin
    FQueueLock.Enter;
    try
      if FQueue.Count = 0 then Exit;
      E := TBCEvent(FQueue[0]);
      FQueue.Delete(0);
    finally
      FQueueLock.Leave;
    end;
    try
      case E.Kind of
        1:
          if DecodeFrame(E.Data, H, Payload) and Assigned(FOnMediaFrame) then
            FOnMediaFrame(Self, H, Payload);
        2:
          if not FClosing and (FStatus <> absClosed) then
            SetStatus(absDisconnected, E.Text);
        0:
          begin
            D := nil;
            try
              D := GetJSON(E.Text);
            except
              D := nil;
            end;
            if not (D is TJSONObject) then
            begin
              D.Free;
              Continue;
            end;
            O := TJSONObject(D);
            try
              T := JStr(O, 't');
              if Assigned(FOnMessage) then FOnMessage(Self, T, E.Text);
              if T = 'welcome' then
              begin
                FSession := JInt(O, 'session');
                FParticipantKey := JStr(O, 'pkey');
                FAssignedName := JStr(O, 'name');
                FRole := JStr(O, 'role');
                FRoomName := JStr(O, 'room_name');
                if Assigned(FOnWelcome) then FOnWelcome(Self, T, E.Text);
                if JStr(O, 'state') = 'waiting' then
                  SetStatus(absWaiting, 'na sala de espera')
                else
                  SetStatus(absInRoom, 'na sala');
              end
              else if T = 'admitted' then
                SetStatus(absInRoom, 'admitido na sala')
              else if T = 'state.sync' then
              begin
                if FStatus = absWaiting then SetStatus(absInRoom, 'na sala');
                if Assigned(FOnStateSync) then FOnStateSync(Self, T, E.Text);
              end
              else if (T = 'chat.msg') or (T = 'chat.private') then
              begin
                // chat.msg: pkey/name; chat.private: from/from_name
                if Assigned(FOnChat) then
                  FOnChat(Self, JStr(O, 'pkey', JStr(O, 'from')), JStr(O, 'name', JStr(O, 'from_name')),
                    JStr(O, 'text'), T = 'chat.private');
              end
              else if T = 'lobby.join' then
              begin
                // os dados vêm em "participant"
                if Assigned(FOnLobbyJoin) then
                  FOnLobbyJoin(Self, JStr(Part(O), 'pkey'), JStr(Part(O), 'name'));
              end
              else if T = 'lobby.leave' then
              begin
                if Assigned(FOnLobbyLeave) then FOnLobbyLeave(Self, JStr(O, 'pkey'), JStr(O, 'name'));
              end
              else if T = 'participant.joined' then
              begin
                if Assigned(FOnParticipantJoined) then
                  FOnParticipantJoined(Self, JStr(Part(O), 'pkey'), JStr(Part(O), 'name'));
              end
              else if T = 'participant.left' then
              begin
                if Assigned(FOnParticipantLeft) then FOnParticipantLeft(Self, JStr(O, 'pkey'), JStr(O, 'name'));
              end
              else if T = 'hand.queue' then
              begin
                if Assigned(FOnHandQueue) then FOnHandQueue(Self, T, E.Text);
              end
              else if T = 'speaker.changed' then
              begin
                Txt := '';
                if O.Find('speaker') is TJSONObject then
                begin
                  FSpeakerKey := JStr(TJSONObject(O.Find('speaker')), 'pkey');
                  Txt := JStr(TJSONObject(O.Find('speaker')), 'name');
                end
                else
                  FSpeakerKey := '';
                if Assigned(FOnSpeakerChanged) then
                  FOnSpeakerChanged(Self, FSpeakerKey, Txt, JBool(O, 'live'), JInt(O, 'gen'), JStr(O, 'mime'));
              end
              else if (T = 'speaker.you') or (T = 'media.profile') then
              begin
                FGeneration := JInt(O, 'gen', FGeneration);
                Prof := nil;
                if O.Find('profile') is TJSONObject then Prof := TJSONObject(O.Find('profile'));
                if Assigned(FOnSpeakerYou) then
                  FOnSpeakerYou(Self, FGeneration, JInt(Prof, 'w', JInt(O, 'w')), JInt(Prof, 'h', JInt(O, 'h')),
                    JInt(Prof, 'fps', JInt(O, 'fps')), JInt(Prof, 'kbps', JInt(O, 'kbps')));
              end
              else if T = 'ack' then
              begin
                if Assigned(FOnAck) then
                  FOnAck(Self, JStr(O, 'ref'), JStr(O, 'cmd'), JStr(O, 'status'), JStr(O, 'error'));
              end
              else if T = 'error' then
              begin
                SetError(JStr(O, 'code') + ': ' + JStr(O, 'msg'));
                if Assigned(FOnServerError) then FOnServerError(Self, JStr(O, 'code'), JStr(O, 'msg'));
              end
              else if T = 'goodbye' then
              begin
                if Assigned(FOnGoodbye) then FOnGoodbye(Self, JStr(O, 'state'), JStr(O, 'reason'));
                SetStatus(absClosed, JStr(O, 'reason'));
              end;
            finally
              O.Free;
            end;
          end;
      end;
    finally
      E.Free;
    end;
  end;
end;

{ ---- comandos ---- }

function TAIBroadcastClient.SendCommand(const AType: string; const AFieldsJSON: string; AWithId: Boolean): string;
var
  D: TJSONData;
  O: TJSONObject;
begin
  Result := '';
  D := nil;
  try
    D := GetJSON(AFieldsJSON);
  except
    D := nil;
  end;
  if not (D is TJSONObject) then
  begin
    D.Free;
    O := TJSONObject.Create;
  end
  else
    O := TJSONObject(D);
  try
    O.Delete('v'); O.Delete('t'); O.Delete('id');
    O.Add('v', 1);
    O.Add('t', AType);
    if AWithId then
    begin
      Result := NewUUID;
      O.Add('id', Result);
    end;
    if not SendRawFrame(OP_TEXT, O.AsJSON) then
      Result := '';
  finally
    O.Free;
  end;
end;

function Fields1(const N, V: string): string;
var
  O: TJSONObject;
begin
  O := TJSONObject.Create;
  try
    O.Add(N, V);
    Result := O.AsJSON;
  finally
    O.Free;
  end;
end;

function TAIBroadcastClient.ChatSend(const AText: string): string;
begin
  Result := SendCommand('chat.send', Fields1('text', AText));
end;

function TAIBroadcastClient.ChatPrivate(const AText: string; const ATargetKey: string): string;
var
  O: TJSONObject;
begin
  O := TJSONObject.Create;
  try
    O.Add('text', AText);
    if ATargetKey <> '' then O.Add('pkey', ATargetKey);
    Result := SendCommand('chat.private', O.AsJSON);
  finally
    O.Free;
  end;
end;

function TAIBroadcastClient.HandRaise: string; begin Result := SendCommand('hand.raise'); end;
function TAIBroadcastClient.HandLower: string; begin Result := SendCommand('hand.lower'); end;
function TAIBroadcastClient.RequestStateSync: string; begin Result := SendCommand('state.sync.request', '{}', False); end;
function TAIBroadcastClient.MediaStop: string; begin Result := SendCommand('media.stop'); end;

function TAIBroadcastClient.MediaInit(const AMime: string; AGeneration, AWidth, AHeight: Integer): string;
var
  O: TJSONObject;
begin
  O := TJSONObject.Create;
  try
    O.Add('mime', AMime);
    O.Add('gen', AGeneration);
    O.Add('w', AWidth);
    O.Add('h', AHeight);
    FGeneration := AGeneration;
    FSeq := 0;
    Result := SendCommand('media.init', O.AsJSON);
  finally
    O.Free;
  end;
end;

function TAIBroadcastClient.SendMediaFrame(AFrameType: Byte; AGeneration: Byte; const AData: RawByteString;
  ATimestampMs: QWord): Boolean;
var
  H: TAIBroadcastFrameHeader;
begin
  H.FrameType := AFrameType;
  H.Flags := 0;                 // o servidor marca o keyframe
  H.Generation := AGeneration;
  Inc(FSeq);
  H.Seq := FSeq;
  if ATimestampMs = 0 then
    H.TimestampMs := QWord(Trunc((Now - UnixDateDelta) * 86400000.0))
  else
    H.TimestampMs := ATimestampMs;
  Result := SendRawFrame(OP_BIN, EncodeFrame(H, AData));
end;

function TAIBroadcastClient.AdminAdmit(const AKey: string): string; begin Result := SendCommand('admin.admit', Fields1('pkey', AKey)); end;
function TAIBroadcastClient.AdminAdmitAll: string; begin Result := SendCommand('admin.admit_all'); end;
function TAIBroadcastClient.AdminSpeakerSet(const AKey: string): string; begin Result := SendCommand('admin.speaker.set', Fields1('pkey', AKey)); end;
function TAIBroadcastClient.AdminSpeakerClear: string; begin Result := SendCommand('admin.speaker.clear'); end;
function TAIBroadcastClient.AdminHandAccept(const AKey: string): string; begin Result := SendCommand('admin.hand.accept', Fields1('pkey', AKey)); end;
function TAIBroadcastClient.AdminHandReject(const AKey: string): string; begin Result := SendCommand('admin.hand.reject', Fields1('pkey', AKey)); end;
function TAIBroadcastClient.AdminBansList: string; begin Result := SendCommand('admin.bans.list', '{}', False); end;
function TAIBroadcastClient.AdminClose: string; begin Result := SendCommand('admin.close'); end;
function TAIBroadcastClient.AdminStats: string; begin Result := SendCommand('admin.stats', '{}', False); end;

function TAIBroadcastClient.AdminLock(ALock: Boolean): string;
begin
  if ALock then Result := SendCommand('admin.lock') else Result := SendCommand('admin.unlock');
end;

function TAIBroadcastClient.AdminMute(const AKey: string; AMute: Boolean): string;
begin
  if AMute then Result := SendCommand('admin.mute', Fields1('pkey', AKey))
  else Result := SendCommand('admin.unmute', Fields1('pkey', AKey));
end;

function KeyReason(const AKey, AReason: string): string;
var
  O: TJSONObject;
begin
  O := TJSONObject.Create;
  try
    O.Add('pkey', AKey);
    if AReason <> '' then O.Add('reason', AReason);
    Result := O.AsJSON;
  finally
    O.Free;
  end;
end;

function BanFields(const AKey, ABy: string; AMinutes: Integer; const AReason: string): string;
var
  O: TJSONObject;
begin
  O := TJSONObject.Create;
  try
    O.Add('pkey', AKey);
    O.Add('by', ABy);
    if AMinutes > 0 then O.Add('minutes', AMinutes);
    if AReason <> '' then O.Add('reason', AReason);
    Result := O.AsJSON;
  finally
    O.Free;
  end;
end;

function TAIBroadcastClient.AdminDeny(const AKey, AReason: string): string; begin Result := SendCommand('admin.deny', KeyReason(AKey, AReason)); end;
function TAIBroadcastClient.AdminKick(const AKey, AReason: string): string; begin Result := SendCommand('admin.kick', KeyReason(AKey, AReason)); end;
function TAIBroadcastClient.AdminBan(const AKey, ABy: string; AMinutes: Integer; const AReason: string): string;
begin Result := SendCommand('admin.ban', BanFields(AKey, ABy, AMinutes, AReason)); end;
function TAIBroadcastClient.AdminBanWaiting(const AKey, ABy: string; AMinutes: Integer; const AReason: string): string;
begin Result := SendCommand('admin.ban_waiting', BanFields(AKey, ABy, AMinutes, AReason)); end;

function TAIBroadcastClient.AdminUnban(ABanId: Integer): string;
begin Result := SendCommand('admin.unban', '{"ban_id":' + IntToStr(ABanId) + '}'); end;
function TAIBroadcastClient.AdminInviteRevoke(AInviteId: Integer): string;
begin Result := SendCommand('admin.invite.revoke', '{"invite_id":' + IntToStr(AInviteId) + '}'); end;

function TAIBroadcastClient.AdminInvite(const AEmail, AName: string): string;
var
  O: TJSONObject;
begin
  O := TJSONObject.Create;
  try
    O.Add('email', AEmail);
    if AName <> '' then O.Add('name', AName);
    Result := SendCommand('admin.invite', O.AsJSON);
  finally
    O.Free;
  end;
end;

function TAIBroadcastClient.AdminResolution(const AKey: string; AWidth, AHeight, AFps, AKbps: Integer): string;
var
  O: TJSONObject;
begin
  O := TJSONObject.Create;
  try
    O.Add('pkey', AKey);
    O.Add('w', AWidth);
    O.Add('h', AHeight);
    if AFps > 0 then O.Add('fps', AFps);
    if AKbps > 0 then O.Add('kbps', AKbps);
    Result := SendCommand('admin.resolution.set', O.AsJSON);
  finally
    O.Free;
  end;
end;

{ ---- cabeçalho binário ---- }

class function TAIBroadcastClient.EncodeFrame(const AHeader: TAIBroadcastFrameHeader;
  const AData: RawByteString): RawByteString;
var
  I: Integer;
begin
  SetLength(Result, 16 + Length(AData));
  Result[1] := Chr(BC_MAGIC);
  Result[2] := Chr(AHeader.FrameType);
  Result[3] := Chr(AHeader.Flags);
  Result[4] := Chr(AHeader.Generation);
  for I := 0 to 3 do
    Result[5 + I] := Chr((AHeader.Seq shr ((3 - I) * 8)) and $FF);
  for I := 0 to 7 do
    Result[9 + I] := Chr((AHeader.TimestampMs shr ((7 - I) * 8)) and $FF);
  if Length(AData) > 0 then
    Move(AData[1], Result[17], Length(AData));
end;

class function TAIBroadcastClient.DecodeFrame(const AFrame: RawByteString;
  out AHeader: TAIBroadcastFrameHeader; out AData: RawByteString): Boolean;
var
  I: Integer;
begin
  Result := False;
  AData := '';
  FillChar(AHeader, SizeOf(AHeader), 0);
  if (Length(AFrame) < 16) or (Ord(AFrame[1]) <> BC_MAGIC) then Exit;
  AHeader.FrameType := Ord(AFrame[2]);
  AHeader.Flags := Ord(AFrame[3]);
  AHeader.Generation := Ord(AFrame[4]);
  AHeader.Seq := 0;
  for I := 0 to 3 do
    AHeader.Seq := (AHeader.Seq shl 8) or Ord(AFrame[5 + I]);
  AHeader.TimestampMs := 0;
  for I := 0 to 7 do
    AHeader.TimestampMs := (AHeader.TimestampMs shl 8) or Ord(AFrame[9 + I]);
  AData := Copy(AFrame, 17, MaxInt);
  Result := AHeader.FrameType in [BC_FRAME_INIT, BC_FRAME_DATA];
end;

initialization
  Randomize;
  {$IFDEF UNIX}
  // No TLS a escrita é da OpenSSL (sem MSG_NOSIGNAL): servidor que fechou
  // a conexão vira erro de escrita, não SIGPIPE derrubando o programa.
  fpSignal(SIGPIPE, SignalHandler(SIG_IGN));
  {$ENDIF}

end.

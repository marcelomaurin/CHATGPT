unit aitcpserver;
{$mode objfpc}{$H+}
interface
uses Classes, SysUtils{$IFDEF WINDOWS}, Winsock2{$ELSE}, BaseUnix, Sockets{$ENDIF};
{$IFNDEF WINDOWS}
type
  TSocket = LongInt;
const
  INVALID_SOCKET = -1;
  SOCKET_ERROR = -1;
{$ENDIF}
type
  TAIStreamEvent = procedure(Sender: TObject; const Data: string) of object;
  { TCP byte-stream server (Windows: Winsock; Linux/macOS: sockets BSD). Call Poll on the owning thread.
    One active client; bounded output queue; no LCL or firmware dependencies. }
  TAITCPServer = class(TComponent)
  private
    FListen, FClient: TSocket;
    FStarted: Boolean;
    FOutput, FLastError: string;
    FOnData: TAIStreamEvent;
    FOnConnect, FOnDisconnect: TNotifyEvent;
    procedure DropClient;
    procedure Flush;
    function GetActive: Boolean;
    function GetConnected: Boolean;
    procedure Fail(const Operation: string);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    function Start(const BindIP: string; Port: Integer): Boolean;
    procedure Stop;
    procedure Poll;
    function Send(const Data: string): Boolean;
    property Active: Boolean read GetActive;
    property Connected: Boolean read GetConnected;
    property LastError: string read FLastError;
    property OnData: TAIStreamEvent read FOnData write FOnData;
    property OnConnect: TNotifyEvent read FOnConnect write FOnConnect;
    property OnDisconnect: TNotifyEvent read FOnDisconnect write FOnDisconnect;
  end;
implementation
{$IFNDEF WINDOWS}
function closesocket(S: TSocket): LongInt; begin Result:=Sockets.CloseSocket(S); end;
function WouldBlock: Boolean;
var E: LongInt;
begin E:=SocketError; Result:=(E=ESysEAGAIN) or (E=ESysEWOULDBLOCK) or (E=ESysEINTR); end;
function SetNonBlocking(S: TSocket): Boolean;
var F: LongInt;
begin F:=FpFcntl(S,F_GETFL); Result:=(F>=0) and (FpFcntl(S,F_SETFL,F or O_NONBLOCK)>=0); end;
function ValidIPv4(const S: string): Boolean;
var Parts: TStringArray; I, V: Integer;
begin
  Parts:=S.Split(['.']); Result:=Length(Parts)=4;
  if Result then for I:=0 to 3 do
    if not TryStrToInt(Parts[I],V) or (V<0) or (V>255) then Exit(False);
end;
{$ELSE}
function WouldBlock: Boolean; begin Result:=WSAGetLastError=WSAEWOULDBLOCK; end;
function SetNonBlocking(S: TSocket): Boolean;
var Mode: u_long;
begin Mode:=1; Result:=ioctlsocket(S,LongInt(FIONBIO),Mode)<>SOCKET_ERROR; end;
{$ENDIF}
constructor TAITCPServer.Create(AOwner: TComponent);
{$IFDEF WINDOWS}var W: TWSAData;{$ENDIF}
begin
  inherited Create(AOwner);
  FListen:=INVALID_SOCKET; FClient:=INVALID_SOCKET;
  {$IFDEF WINDOWS}FStarted:=WSAStartup($0202,W)=0;{$ELSE}FStarted:=True;{$ENDIF}
end;
destructor TAITCPServer.Destroy;
begin
  FOnDisconnect:=nil; Stop;
  {$IFDEF WINDOWS}if FStarted then WSACleanup;{$ENDIF}
  inherited Destroy;
end;
function TAITCPServer.GetActive: Boolean;
begin Result:=FListen<>INVALID_SOCKET; end;
function TAITCPServer.GetConnected: Boolean;
begin Result:=FClient<>INVALID_SOCKET; end;
procedure TAITCPServer.Fail(const Operation: string);
begin
  {$IFDEF WINDOWS}FLastError:=Operation+' (Winsock '+IntToStr(WSAGetLastError)+')';
  {$ELSE}FLastError:=Operation+' (errno '+IntToStr(SocketError)+')';{$ENDIF}
end;
function TAITCPServer.Start(const BindIP: string; Port: Integer): Boolean;
var A: {$IFDEF WINDOWS}TSockAddrIn{$ELSE}TInetSockAddr{$ENDIF};{$IFNDEF WINDOWS} One: LongInt;{$ENDIF}
begin
  Stop; FLastError:=''; Result:=False;
  if not FStarted then begin FLastError:='Winsock unavailable'; Exit; end;
  if (Port<1) or (Port>65535) then begin FLastError:='Port must be 1..65535'; Exit; end;
  FillChar(A,SizeOf(A),0); A.sin_family:=AF_INET;
  {$IFDEF WINDOWS}
  A.sin_port:=htons(Port); A.sin_addr.s_addr:=inet_addr(PChar(BindIP));
  if A.sin_addr.s_addr=INADDR_NONE then begin FLastError:='Invalid IPv4 address'; Exit; end;
  FListen:=socket(AF_INET,SOCK_STREAM,IPPROTO_TCP);
  if FListen=INVALID_SOCKET then begin Fail('socket'); Exit; end;
  if (bind(FListen,A,SizeOf(A))=SOCKET_ERROR) or
     (listen(FListen,4)=SOCKET_ERROR) or
     not SetNonBlocking(FListen) then begin
  {$ELSE}
  if not ValidIPv4(BindIP) then begin FLastError:='Invalid IPv4 address'; Exit; end;
  A.sin_port:=htons(Port); A.sin_addr:=StrToNetAddr(BindIP);
  FListen:=fpSocket(AF_INET,SOCK_STREAM,0);
  if FListen<0 then begin FListen:=INVALID_SOCKET; Fail('socket'); Exit; end;
  One:=1; fpSetSockOpt(FListen,SOL_SOCKET,SO_REUSEADDR,@One,SizeOf(One));
  if (fpBind(FListen,@A,SizeOf(A))<0) or (fpListen(FListen,4)<0) or
     not SetNonBlocking(FListen) then begin
  {$ENDIF}
    Fail('listen'); Stop; Exit;
  end;
  Result:=True;
end;
procedure TAITCPServer.DropClient;
begin
  if Connected then begin
    closesocket(FClient); FClient:=INVALID_SOCKET; FOutput:='';
    if Assigned(FOnDisconnect) then FOnDisconnect(Self);
  end;
end;
procedure TAITCPServer.Stop;
begin
  DropClient;
  if Active then closesocket(FListen);
  FListen:=INVALID_SOCKET;
end;
procedure TAITCPServer.Flush;
var N: Integer;
begin
  if not Connected or (FOutput='') then Exit;
  {$IFDEF WINDOWS}N:=Winsock2.send(FClient,FOutput[1],Length(FOutput),0);
  {$ELSE}N:=fpSend(FClient,@FOutput[1],Length(FOutput),{$IFDEF LINUX}MSG_NOSIGNAL{$ELSE}0{$ENDIF});{$ENDIF}
  if N>0 then Delete(FOutput,1,N)
  else if (N=0) or not WouldBlock then begin
    Fail('send'); DropClient;
  end;
end;
function TAITCPServer.Send(const Data: string): Boolean;
begin
  Result:=False;
  if not Connected then Exit;
  if Length(FOutput)+Length(Data)>1048576 then begin
    FLastError:='Client output queue exceeded 1 MB'; DropClient; Exit;
  end;
  FOutput:=FOutput+Data; Flush; Result:=Connected;
end;
procedure TAITCPServer.Poll;
var C: TSocket; B: array[0..4095] of Char; N,I: Integer; S: string;
begin
  if not Active then Exit;
  {$IFDEF WINDOWS}C:=accept(FListen,nil,nil);
  {$ELSE}C:=fpAccept(FListen,nil,nil); if C<0 then C:=INVALID_SOCKET;{$ENDIF}
  if C<>INVALID_SOCKET then begin
    if Connected then closesocket(C)
    else begin
      if not SetNonBlocking(C) then closesocket(C)
      else begin FClient:=C; FOutput:=''; if Assigned(FOnConnect) then FOnConnect(Self); end;
    end;
  end;
  Flush;
  for I:=1 to 8 do begin
    if not Connected then Break;
    {$IFDEF WINDOWS}N:=recv(FClient,B,SizeOf(B),0);
    {$ELSE}N:=fpRecv(FClient,@B[0],SizeOf(B),0);{$ENDIF}
    if N>0 then begin
      SetString(S,PChar(@B[0]),N);
      if Assigned(FOnData) then FOnData(Self,S);
    end else begin
      if N=0 then DropClient
      else if not WouldBlock then begin Fail('recv'); DropClient; end;
      Break;
    end;
  end;
  Flush;
end;
end.


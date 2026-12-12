unit aitcpserver;
{$mode objfpc}{$H+}
interface
uses Classes, SysUtils, {$IFDEF MSWINDOWS}Winsock2{$ELSE}Sockets, BaseUnix{$ENDIF};
{$IFNDEF MSWINDOWS}
const INVALID_SOCKET = -1; SOCKET_ERROR = -1;
type TSocket = cint;
{$ENDIF}
type
  TAIStreamEvent = procedure(Sender: TObject; const Data: string) of object;
  { Cross-platform TCP byte-stream server. Call Poll on the owning thread.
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
{$IFNDEF MSWINDOWS}
function WSAGetLastError: Integer;
begin Result := fpgeterrno; end;
const WSAEWOULDBLOCK = ESysEAGAIN;
procedure closesocket(S: TSocket);
begin fpClose(S); end;
function SetNonBlocking(S: TSocket): Integer;
var Flags: cint;
begin
  Flags := fpFcntl(S, F_GETFL, 0);
  if Flags < 0 then Exit(-1);
  Result := fpFcntl(S, F_SETFL, Flags or O_NONBLOCK);
end;
{$ELSE}
function SetNonBlocking(S: TSocket): Integer;
var Mode: u_long;
begin Mode := 1; Result := ioctlsocket(S, LongInt(FIONBIO), Mode); end;
{$ENDIF}
constructor TAITCPServer.Create(AOwner: TComponent);
{$IFDEF MSWINDOWS}var W: TWSAData;{$ENDIF}
begin
  inherited Create(AOwner);
  FListen:=INVALID_SOCKET; FClient:=INVALID_SOCKET;
  {$IFDEF MSWINDOWS}FStarted:=WSAStartup($0202,W)=0;{$ELSE}FStarted:=True;{$ENDIF}
end;
destructor TAITCPServer.Destroy;
begin
  FOnDisconnect:=nil; Stop;
  {$IFDEF MSWINDOWS}if FStarted then WSACleanup;{$ENDIF}
  inherited Destroy;
end;
function TAITCPServer.GetActive: Boolean;
begin Result:=FListen<>INVALID_SOCKET; end;
function TAITCPServer.GetConnected: Boolean;
begin Result:=FClient<>INVALID_SOCKET; end;
procedure TAITCPServer.Fail(const Operation: string);
begin FLastError:=Operation+' (socket '+IntToStr(WSAGetLastError)+')'; end;
function TAITCPServer.Start(const BindIP: string; Port: Integer): Boolean;
var A: {$IFDEF MSWINDOWS}TSockAddrIn{$ELSE}TInetSockAddr{$ENDIF};
begin
  Stop; FLastError:=''; Result:=False;
  if not FStarted then begin FLastError:='Socket subsystem unavailable'; Exit; end;
  if (Port<1) or (Port>65535) then begin FLastError:='Port must be 1..65535'; Exit; end;
  FillChar(A,SizeOf(A),0); A.sin_family:=AF_INET;
  A.sin_port:=htons(Port); {$IFDEF MSWINDOWS}
  A.sin_addr.s_addr:=inet_addr(PChar(BindIP));
  {$ELSE}
  A.sin_addr:=StrToNetAddr(BindIP);
  if (NetAddrToStr(A.sin_addr)<>BindIP) then begin FLastError:='Invalid IPv4 address'; Exit; end;
  {$ENDIF}
  {$IFDEF MSWINDOWS}if A.sin_addr.s_addr=INADDR_NONE then begin FLastError:='Invalid IPv4 address'; Exit; end;{$ENDIF}
  FListen:={$IFDEF MSWINDOWS}socket{$ELSE}fpSocket{$ENDIF}(AF_INET,SOCK_STREAM,IPPROTO_TCP);
  if FListen=INVALID_SOCKET then begin Fail('socket'); Exit; end;
  if ({$IFDEF MSWINDOWS}bind(FListen,A,SizeOf(A)){$ELSE}fpBind(FListen,@A,SizeOf(A)){$ENDIF}=SOCKET_ERROR) or
     ({$IFDEF MSWINDOWS}listen{$ELSE}fpListen{$ENDIF}(FListen,4)=SOCKET_ERROR) or
     (SetNonBlocking(FListen)=SOCKET_ERROR) then begin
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
  {$IFDEF MSWINDOWS}
  N:=Winsock2.send(FClient,FOutput[1],Length(FOutput),0);
  {$ELSE}
  N:=fpSend(FClient,@FOutput[1],Length(FOutput),{$IFDEF LINUX}MSG_NOSIGNAL{$ELSE}0{$ENDIF});
  {$ENDIF}
  if N>0 then Delete(FOutput,1,N)
  else if (N=0) or (WSAGetLastError<>WSAEWOULDBLOCK) then begin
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
  C:={$IFDEF MSWINDOWS}accept{$ELSE}fpAccept{$ENDIF}(FListen,nil,nil);
  if C<>INVALID_SOCKET then begin
    if Connected then closesocket(C)
    else begin
      if SetNonBlocking(C)=SOCKET_ERROR then closesocket(C)
      else begin FClient:=C; FOutput:=''; if Assigned(FOnConnect) then FOnConnect(Self); end;
    end;
  end;
  Flush;
  for I:=1 to 8 do begin
    if not Connected then Break;
    {$IFDEF MSWINDOWS}N:=recv(FClient,B,SizeOf(B),0);{$ELSE}N:=fpRecv(FClient,@B[0],SizeOf(B),0);{$ENDIF}
    if N>0 then begin
      SetString(S,PChar(@B[0]),N);
      if Assigned(FOnData) then FOnData(Self,S);
    end else begin
      if N=0 then DropClient
      else if WSAGetLastError<>WSAEWOULDBLOCK then begin Fail('recv'); DropClient; end;
      Break;
    end;
  end;
  Flush;
end;
end.


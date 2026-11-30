program teste_broadcast;
{ Teste ponta a ponta do TAIBroadcastClient contra um bcastd real:
  organizador (convite) e visitante (link público) em Pascal.
  Uso: teste_broadcast <url ws/wss> <origem> <arquivo.webm> <saida.webm> [verificar-cert 0/1] }
{$mode objfpc}{$H+}
uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Classes, SysUtils, DateUtils, fpjson, jsonparser, aibroadcast_client;

type
  TLog = class
    Name: string;
    Events: TStringList;
    Frames: Integer;
    InitFrames: Integer;
    KeyFrames: Integer;
    Media: TMemoryStream;
    LobbyKey: string;
    HandKey: string;
    SpeakerGen: Integer;
    ProfileW: Integer;
    GotYou: Integer;
    constructor Create(const AName: string);
    destructor Destroy; override;
    procedure Add(const S: string);
    function Has(const S: string): Boolean;
    procedure OnStatus(Sender: TObject; AStatus: TAIBroadcastStatus; const AText: string);
    procedure OnMessage(Sender: TObject; const AType, AJSON: string);
    procedure OnChat(Sender: TObject; const AFromKey, AFromName, AText: string; APrivate: Boolean);
    procedure OnLobbyJoin(Sender: TObject; const AKey, AName: string);
    procedure OnHandQueue(Sender: TObject; const AType, AJSON: string);
    procedure OnSpeakerYou(Sender: TObject; AGeneration, AWidth, AHeight, AFps, AKbps: Integer);
    procedure OnFrame(Sender: TObject; const AHeader: TAIBroadcastFrameHeader; const AData: RawByteString);
    procedure OnAck(Sender: TObject; const ARef, ACommand, AStatus, AError: string);
    procedure OnError(Sender: TObject; const ACode, AMessage: string);
    procedure OnGoodbye(Sender: TObject; const AState, AReason: string);
  end;

var
  Falhas: Integer = 0;
  Oks: Integer = 0;

procedure Check(C: Boolean; const M: string);
begin
  if C then begin Inc(Oks); WriteLn('  ok    ', M); end
  else begin Inc(Falhas); WriteLn('  FALHA ', M); end;
end;

constructor TLog.Create(const AName: string);
begin
  Name := AName; Events := TStringList.Create; Media := TMemoryStream.Create;
end;
destructor TLog.Destroy; begin Events.Free; Media.Free; inherited; end;
procedure TLog.Add(const S: string); begin Events.Add(S); end;
function TLog.Has(const S: string): Boolean;
var I: Integer;
begin
  Result := False;
  for I := 0 to Events.Count - 1 do if Pos(S, Events[I]) = 1 then Exit(True);
end;
procedure TLog.OnStatus(Sender: TObject; AStatus: TAIBroadcastStatus; const AText: string);
begin Add('status:' + IntToStr(Ord(AStatus)) + ':' + AText); end;
procedure TLog.OnMessage(Sender: TObject; const AType, AJSON: string);
begin Add('msg:' + AType); end;
procedure TLog.OnChat(Sender: TObject; const AFromKey, AFromName, AText: string; APrivate: Boolean);
begin Add('chat:' + AFromName + ':' + AText); end;
procedure TLog.OnLobbyJoin(Sender: TObject; const AKey, AName: string);
begin LobbyKey := AKey; Add('lobby:' + AName); end;
procedure TLog.OnHandQueue(Sender: TObject; const AType, AJSON: string);
var D: TJSONData;
begin
  D := GetJSON(AJSON);
  try
    if (D.FindPath('list') is TJSONArray) and (TJSONArray(D.FindPath('list')).Count > 0) then
      HandKey := TJSONArray(D.FindPath('list')).Objects[0].Get('pkey', '');
  finally D.Free; end;
  Add('hand:' + HandKey);
end;
procedure TLog.OnSpeakerYou(Sender: TObject; AGeneration, AWidth, AHeight, AFps, AKbps: Integer);
begin SpeakerGen := AGeneration; ProfileW := AWidth; Inc(GotYou); Add('you:' + IntToStr(AGeneration) + ':' + IntToStr(AWidth)); end;
procedure TLog.OnFrame(Sender: TObject; const AHeader: TAIBroadcastFrameHeader; const AData: RawByteString);
begin
  Inc(Frames);
  if AHeader.FrameType = BC_FRAME_INIT then Inc(InitFrames);
  if (AHeader.Flags and BC_FLAG_KEYFRAME) <> 0 then Inc(KeyFrames);
  if Length(AData) > 0 then Media.WriteBuffer(AData[1], Length(AData));
end;
procedure TLog.OnAck(Sender: TObject; const ARef, ACommand, AStatus, AError: string);
begin Add('ack:' + ACommand + ':' + AStatus + ':' + AError); end;
procedure TLog.OnError(Sender: TObject; const ACode, AMessage: string);
begin Add('error:' + ACode); end;
procedure TLog.OnGoodbye(Sender: TObject; const AState, AReason: string);
begin Add('goodbye:' + AReason); end;

function NewClient(const AUrl, AOrigin: string; L: TLog; AVerify: Boolean): TAIBroadcastClient;
begin
  Result := TAIBroadcastClient.Create(nil);
  Result.Url := AUrl; Result.Origin := AOrigin; Result.VerifyCertificate := AVerify;
  Result.RoomToken := StringOfChar('a', 64);
  Result.OnStatus := @L.OnStatus; Result.OnMessage := @L.OnMessage; Result.OnChat := @L.OnChat;
  Result.OnLobbyJoin := @L.OnLobbyJoin; Result.OnHandQueue := @L.OnHandQueue;
  Result.OnSpeakerYou := @L.OnSpeakerYou; Result.OnMediaFrame := @L.OnFrame; Result.OnAck := @L.OnAck;
  Result.OnServerError := @L.OnError; Result.OnGoodbye := @L.OnGoodbye;
end;

function WaitFor(L: TLog; const Prefix: string; Ms: Integer = 5000): Boolean;
var T0: QWord;
begin
  T0 := GetTickCount64;
  repeat
    CheckSynchronize(20);
    if L.Has(Prefix) then Exit(True);
  until GetTickCount64 - T0 > QWord(Ms);
  Result := False;
end;

procedure Pump(Ms: Integer);
var T0: QWord;
begin
  T0 := GetTickCount64;
  repeat CheckSynchronize(20); until GetTickCount64 - T0 > QWord(Ms);
end;

var
  Url, Origin: string;
  A, G: TAIBroadcastClient;
  LA, LG: TLog;
  H, H2: TAIBroadcastFrameHeader;
  D, Web: RawByteString;
  FS: TFileStream;
  I, N, Off, Gen: Integer;
  Verify: Boolean;
begin
  DefaultSystemCodePage := CP_UTF8;   // como num aplicativo Lazarus (LazUTF8)
  Url := ParamStr(1); Origin := ParamStr(2);
  Verify := ParamStr(5) = '1';
  WriteLn('[cabeçalho binário]');
  H.FrameType := BC_FRAME_DATA; H.Flags := 1; H.Generation := 7; H.Seq := $01020304; H.TimestampMs := $0102030405060708;
  D := TAIBroadcastClient.EncodeFrame(H, 'abc');
  Check((Length(D) = 19) and (Ord(D[1]) = $B5) and (Ord(D[5]) = 1) and (Ord(D[8]) = 4) and (Ord(D[16]) = 8), 'codifica 16 bytes big-endian');
  Check(TAIBroadcastClient.DecodeFrame(D, H2, Web) and (H2.Seq = H.Seq) and (H2.TimestampMs = H.TimestampMs) and (Web = 'abc'), 'decodifica de volta');
  Check(not TAIBroadcastClient.DecodeFrame(#0 + Copy(D, 2, MaxInt), H2, Web), 'recusa magic errado');

  LA := TLog.Create('admin'); LG := TLog.Create('guest');
  A := NewClient(Url, Origin, LA, Verify); A.InviteToken := StringOfChar('b', 64);
  G := NewClient(Url, Origin, LG, Verify); G.DisplayName := 'Visitante Pascal';
  try
    WriteLn('[entrada] ', Url);
    Check(A.Connect, 'organizador conecta (' + A.LastError + ')');
    Check(WaitFor(LA, 'msg:welcome') and A.IsAdmin, 'organizador recebe welcome como admin (papel ' + A.Role + ')');
    Check(WaitFor(LA, 'msg:state.sync'), 'organizador recebe state.sync');
    Check(G.Connect, 'visitante conecta');
    Check(WaitFor(LG, 'msg:welcome') and (G.Status = absWaiting), 'visitante vai para a sala de espera');
    Check(WaitFor(LA, 'lobby:Visitante Pascal'), 'organizador vê o visitante na espera');
    A.AdminAdmit(LA.LobbyKey);
    Check(WaitFor(LA, 'ack:admin.admit:applied'), 'admin.admit aplicado');
    Check(WaitFor(LG, 'msg:admitted') and WaitFor(LG, 'msg:state.sync'), 'visitante entra e recebe state.sync');
    Check(G.Status = absInRoom, 'status do visitante: na sala');

    WriteLn('[chat]');
    G.ChatSend('olá do Pascal <b>');
    Check(WaitFor(LA, 'chat:Visitante Pascal:olá do Pascal <b>'), 'organizador recebe o chat (texto cru, com acento)');
    G.ChatPrivate('só para o organizador');
    Check(WaitFor(LA, 'chat:Visitante Pascal:só para o organizador'), 'chat privado chega ao organizador');

    WriteLn('[palavra e mídia]');
    G.HandRaise;
    Check(WaitFor(LA, 'hand:' + G.ParticipantKey), 'organizador vê a mão levantada');
    A.AdminHandAccept(LA.HandKey);
    Check(WaitFor(LG, 'you:'), 'visitante recebe speaker.you (geração ' + IntToStr(LG.SpeakerGen) + ')');
    Gen := LG.SpeakerGen;
    G.MediaInit('video/webm;codecs=vp8,opus', Gen, 320, 240);
    Check(WaitFor(LG, 'ack:media.init:applied'), 'media.init aplicado');
    FS := TFileStream.Create(ParamStr(3), fmOpenRead);
    try SetLength(Web, FS.Size); FS.ReadBuffer(Web[1], FS.Size); finally FS.Free; end;
    Off := 1; N := 0;
    while Off <= Length(Web) do
    begin
      if N = 0 then G.SendMediaFrame(BC_FRAME_INIT, Gen, Copy(Web, Off, 8192))
      else G.SendMediaFrame(BC_FRAME_DATA, Gen, Copy(Web, Off, 8192));
      Inc(Off, 8192); Inc(N);
      if N mod 4 = 0 then Pump(30);
    end;
    Pump(1500);
    Check(LA.Frames > 0, Format('organizador recebeu %d quadros de mídia (%d de inicialização, %d com keyframe)', [LA.Frames, LA.InitFrames, LA.KeyFrames]));
    Check(LA.KeyFrames > 0, 'servidor marcou keyframes');
    Check(LG.Frames = 0, 'orador não recebe a própria mídia');
    LA.Media.SaveToFile(ParamStr(4));

    WriteLn('[resolução]');
    A.AdminResolution(G.ParticipantKey, 640, 360);
    Check(WaitFor(LA, 'ack:admin.resolution.set:applied'), 'admin.resolution.set aplicado');
    I := LG.GotYou;
    Pump(500);
    Check((LG.GotYou > I - 1) and (LG.ProfileW = 640), 'orador recebe media.profile 640 de largura');

    WriteLn('[erros]');
    G.SendCommand('admin.kick', '{"pkey":"' + A.ParticipantKey + '"}');
    Check(WaitFor(LG, 'error:not_admin'), 'comando de admin pelo visitante: not_admin');
    G.SendCommand('tipo.inexistente');
    Check(WaitFor(LG, 'error:unknown_type'), 'tipo desconhecido: unknown_type');

    WriteLn('[retirar e encerrar]');
    A.AdminKick(G.ParticipantKey);
    Check(WaitFor(LG, 'goodbye:kicked'), 'visitante recebe goodbye kicked');
    Check(G.Status = absClosed, 'status do visitante: encerrado');
    A.AdminClose;
    Check(WaitFor(LA, 'goodbye:room_closed'), 'organizador encerra a sala: goodbye room_closed');
  finally
    if Falhas > 0 then begin WriteLn('--- eventos do visitante:'); WriteLn(LG.Events.Text); WriteLn('--- organizador:'); WriteLn(LA.Events.Text); end;
    G.Disconnect; A.Disconnect;
    G.Free; A.Free; LA.Free; LG.Free;
  end;
  WriteLn; WriteLn(Oks, ' ok, ', Falhas, ' falhas');
  if Falhas > 0 then Halt(1);
end.

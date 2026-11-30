program teste_midia;
{ Captura (TAIWebMCapture) -> bcastd real -> player (TAIWebMPlayer) e
  gravadores (TAIWebMRecorder) de video+audio e so audio.
  Uso: teste_midia <url ws/wss do bcastd> <pasta de saida> }
{$mode objfpc}{$H+}
uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms, Graphics, Classes, SysUtils, LazUTF8, aibroadcast_client, aiwebm_media;

type
  THarness = class
    A, G: TAIBroadcastClient;
    Cap: TAIWebMCapture;
    Player: TAIWebMPlayer;
    RecAV, RecA: TAIWebMRecorder;
    LobbyKey, HandKey: string;
    Gen: Integer; GotYou: Boolean; Sent, Recv: Integer;
    procedure ALobby(Sender: TObject; const AKey, AName: string);
    procedure AHand(Sender: TObject; const AType, AJSON: string);
    procedure AFrame(Sender: TObject; const AHeader: TAIBroadcastFrameHeader; const AData: RawByteString);
    procedure AMsg(Sender: TObject; const AType, AJSON: string);
    procedure GYou(Sender: TObject; AGeneration, AWidth, AHeight, AFps, AKbps: Integer);
    procedure CapChunk(Sender: TObject; const AData: RawByteString; AFirst: Boolean);
  end;

procedure THarness.ALobby(Sender: TObject; const AKey, AName: string); begin LobbyKey := AKey; end;
procedure THarness.AHand(Sender: TObject; const AType, AJSON: string);
var P: Integer;
begin
  P := Pos('"pkey" : "', AJSON); if P = 0 then P := Pos('"pkey":"', AJSON);
  if P > 0 then HandKey := G.ParticipantKey;
end;
procedure THarness.AFrame(Sender: TObject; const AHeader: TAIBroadcastFrameHeader; const AData: RawByteString);
begin
  Inc(Recv);
  Player.Feed(AData); RecAV.Feed(AData); RecA.Feed(AData);
end;
procedure THarness.AMsg(Sender: TObject; const AType, AJSON: string);
begin
  if AType = 'stream.reset' then begin Player.Reset; RecAV.NewStream; RecA.NewStream; end;
end;
procedure THarness.GYou(Sender: TObject; AGeneration, AWidth, AHeight, AFps, AKbps: Integer);
begin Gen := AGeneration; GotYou := True; end;
procedure THarness.CapChunk(Sender: TObject; const AData: RawByteString; AFirst: Boolean);
begin
  if AFirst then G.SendMediaFrame(BC_FRAME_INIT, Gen, AData) else G.SendMediaFrame(BC_FRAME_DATA, Gen, AData);
  Inc(Sent);
end;

var
  H: THarness; Falhas: Integer = 0; Oks: Integer = 0; Url, Out: string; T0: QWord;
  C: TColor; R, Gc, B: Byte; Colorful: Integer; X, Y: Integer;

procedure Check(Cond: Boolean; const M: string);
begin if Cond then begin Inc(Oks); WriteLn('  ok    ', M); end else begin Inc(Falhas); WriteLn('  FALHA ', M); end; end;
procedure Pump(Ms: Integer);
var T: QWord;
begin T := GetTickCount64; repeat Application.ProcessMessages; CheckSynchronize(10); Sleep(5); until GetTickCount64 - T > QWord(Ms); end;
function WaitFlag(var F: Boolean; Ms: Integer): Boolean;
var T: QWord;
begin T := GetTickCount64; repeat Pump(20); if F then Exit(True); until GetTickCount64 - T > QWord(Ms); Result := False; end;

begin
  Url := ParamStr(1); Out := ParamStr(2);
  Application.Initialize;
  H := THarness.Create;
  H.A := TAIBroadcastClient.Create(nil); H.G := TAIBroadcastClient.Create(nil);
  H.Cap := TAIWebMCapture.Create(nil); H.Player := TAIWebMPlayer.Create(nil);
  H.RecAV := TAIWebMRecorder.Create(nil); H.RecA := TAIWebMRecorder.Create(nil);
  try
    H.A.Url := Url; H.A.Origin := 'https://maurinsoft.com.br'; H.A.RoomToken := StringOfChar('a', 64); H.A.InviteToken := StringOfChar('b', 64);
    H.A.OnLobbyJoin := @H.ALobby; H.A.OnHandQueue := @H.AHand; H.A.OnMediaFrame := @H.AFrame; H.A.OnMessage := @H.AMsg;
    H.G.Url := Url; H.G.Origin := 'https://maurinsoft.com.br'; H.G.RoomToken := StringOfChar('a', 64); H.G.DisplayName := 'Orador Pascal';
    H.G.OnSpeakerYou := @H.GYou;
    H.Cap.InputArgs := '-re -f lavfi -i testsrc=size=640x360:rate=15 -re -f lavfi -i sine=frequency=440:sample_rate=48000';
    H.Cap.OnChunk := @H.CapChunk;
    H.Player.Width := 640; H.Player.Height := 360;
    WriteLn('[preparo]');
    Check(AIFindFFmpeg <> '', 'ffmpeg encontrado: ' + AIFindFFmpeg);
    Check(H.RecAV.Start(Out + '/gravacao_video', armVideoAudio), 'gravador de vídeo e áudio pronto');
    Check(H.RecA.Start(Out + '/gravacao_audio', armAudioOnly), 'gravador só de áudio pronto');
    Check(H.A.Connect and H.G.Connect, 'organizador e orador conectados');
    T0 := GetTickCount64; while (H.LobbyKey = '') and (GetTickCount64 - T0 < 5000) do Pump(20);
    H.A.AdminAdmit(H.LobbyKey); Pump(500);
    H.G.HandRaise; Pump(500);
    H.A.AdminHandAccept(H.G.ParticipantKey);
    Check(WaitFlag(H.GotYou, 5000), 'orador recebe a palavra (geração ' + IntToStr(H.Gen) + ')');

    WriteLn('[transmissão pela captura]');
    H.G.MediaInit('video/webm;codecs=vp8,opus', H.Gen, 640, 360); Pump(300);
    Check(H.Cap.Start, 'captura iniciada (' + H.Cap.LastError + ')');
    Pump(7000);
    Check(H.Sent > 5, Format('captura gerou %d pedaços WebM', [H.Sent]));
    Check(H.Recv > 5, Format('organizador recebeu %d pedaços', [H.Recv]));
    Check(H.Player.FramesShown > 40, Format('player mostrou %d imagens em ~7 s', [H.Player.FramesShown]));
    Colorful := 0;
    if H.Player.Bitmap.Width > 0 then
      for Y := 0 to 9 do for X := 0 to 9 do
      begin
        C := H.Player.Bitmap.Canvas.Pixels[20 + X * 60, 20 + Y * 32];
        R := Red(C); Gc := Green(C); B := Blue(C);
        if (Abs(R - Gc) > 40) or (Abs(Gc - B) > 40) then Inc(Colorful);
      end;
    Check(Colorful > 20, Format('imagem colorida (imagem de teste): %d de 100 pontos coloridos', [Colorful]));
    H.Player.Bitmap.SaveToFile(Out + '/quadro_recebido.bmp');

    WriteLn('[fim]');
    H.Cap.Stop; H.G.MediaStop; Pump(500);
    T0 := GetTickCount64; H.RecAV.Stop; H.RecA.Stop; WriteLn('  (gravadores pararam em ', GetTickCount64 - T0, ' ms; erro vídeo=, H.RecAV.LastError,  erro áudio=, H.RecA.LastError, )');
    Check((H.RecAV.Files.Count = 1) and FileExists(H.RecAV.Files[0]), 'arquivo de vídeo e áudio: ' + H.RecAV.Files.Text);
    Check((H.RecA.Files.Count = 1) and FileExists(H.RecA.Files[0]), 'arquivo só de áudio: ' + H.RecA.Files.Text);
  finally
    H.Cap.Free; H.Player.Free; H.RecAV.Free; H.RecA.Free;
    H.G.Disconnect; H.A.Disconnect; H.G.Free; H.A.Free; H.Free;
  end;
  WriteLn; WriteLn(Oks, ' ok, ', Falhas, ' falhas');
  if Falhas > 0 then Halt(1);
end.

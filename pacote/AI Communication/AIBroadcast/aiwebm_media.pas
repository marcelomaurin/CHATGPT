unit aiwebm_media;

{ Vídeo e áudio WebM (VP8 + Opus) por ffmpeg, para videoconferência.

  TAIWebMCapture  câmera + microfone (ou a tela) -> pedaços WebM "ao vivo"
                  (OnChunk), prontos para TAIBroadcastClient.SendMediaFrame.
  TAIWebMPlayer   pedaços WebM recebidos (Feed) -> imagens (OnFrame/Draw) e som.

  Portável: o ffmpeg roda como processo separado (Windows, Linux, Raspberry Pi,
  macOS); só os argumentos de captura mudam por sistema (dshow/gdigrab,
  v4l2/alsa/pulse/x11grab, avfoundation). O som de saída usa waveOut no Windows
  e aplay/paplay no Linux, porque o ffmpeg não toca áudio no Windows.

  O executável do ffmpeg é procurado em FFmpegPath, depois ao lado do programa,
  depois no PATH. }

{$mode objfpc}{$H+}

interface

uses
  // Windows antes de SysUtils/SyncObjs: senão TCriticalSection e
  // GetEnvironmentVariable da unidade Windows encobrem os do FPC.
  {$IFDEF WINDOWS}Windows, MMSystem,{$ENDIF}
  {$IFDEF UNIX}BaseUnix,{$ENDIF}
  Classes, SysUtils, StrUtils, process, Graphics, GraphType, IntfGraphics, FPImage, LCLType,
  SyncObjs;  // por último: LCLType também declara TCriticalSection

type
  TAIWebMChunkEvent = procedure(Sender: TObject; const AData: RawByteString; AFirst: Boolean) of object;
  TAIWebMLogEvent = procedure(Sender: TObject; const AText: string) of object;

  TAIFFProcess = class;

  { Lê stdout (e esvazia stderr) de um processo ffmpeg numa thread. }
  TAIFFReader = class(TThread)
  private
    FOwner: TAIFFProcess;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TAIFFProcess);
  end;

  TAIFFDataProc = procedure(const AData: RawByteString) of object;

  { Um processo ffmpeg com stdin/stdout em pipe. }
  TAIFFProcess = class
  private
    FProc: TProcess;
    FReader: TAIFFReader;
    FOnData: TAIFFDataProc;
    FLog: string;
    FLogLock: TCriticalSection;
    FWriteLock: TCriticalSection;
    FChunk: Integer;
  public
    constructor Create(const AExe: string; AArgs: TStrings; AOnData: TAIFFDataProc; AChunk: Integer = 65536);
    destructor Destroy; override;
    function Start: Boolean;
    procedure Stop;
    function Running: Boolean;
    function Write(const AData: RawByteString): Boolean;
    procedure CloseInput;
    { Fecha a entrada e espera o ffmpeg terminar de gravar (até ATimeoutMs). }
    procedure Finish(ATimeoutMs: Integer = 8000);
    function LogTail: string;
  end;

  { Saída de áudio PCM 16 bits, 48 kHz, estéreo. }
  TAIAudioSink = class
  private
    {$IFDEF WINDOWS}
    FWave: HWAVEOUT;
    FHeaders: array[0..7] of TWAVEHDR;
    FBuffers: array[0..7] of array of Byte;
    FPending: RawByteString;
    {$ELSE}
    FPlayer: TProcess;
    {$ENDIF}
    FLock: TCriticalSection;
    FOpen: Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    function Open: Boolean;
    procedure Close;
    procedure Write(const APCM: RawByteString);
    property IsOpen: Boolean read FOpen;
  end;

  { TAIWebMPlayer }
  TAIWebMPlayer = class(TComponent)
  private
    FFFmpegPath: string;
    FWidth, FHeight: Integer;
    FPlayAudio: Boolean;
    FVideo, FAudio: TAIFFProcess;
    FSink: TAIAudioSink;
    FFrameBytes: Integer;
    FBack: RawByteString;
    FFront: RawByteString;
    FFrameLock: TCriticalSection;
    FFramePending: Boolean;
    FBitmap: TBitmap;
    FFrames: Integer;
    FFed: Int64;
    FLastError: string;
    FOnFrame: TNotifyEvent;
    procedure VideoData(const AData: RawByteString);
    procedure AudioData(const AData: RawByteString);
    procedure DeliverFrame;
    function StartProcesses: Boolean;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    { Entrega um pedaço WebM (na ordem). Inicia o ffmpeg no primeiro pedaço. }
    procedure Feed(const AData: RawByteString);
    { Novo fluxo (troca de orador, nova geração, stream.reset): reinicia o decodificador. }
    procedure Reset;
    procedure Stop;
    { Desenha a imagem mais recente em ARect, mantendo a proporção. }
    procedure Draw(ACanvas: TCanvas; const ARect: TRect);
    property Bitmap: TBitmap read FBitmap;
    property FramesShown: Integer read FFrames;
    property BytesFed: Int64 read FFed;
    property LastError: string read FLastError;
    function Active: Boolean;
  published
    property FFmpegPath: string read FFFmpegPath write FFFmpegPath;
    { Tamanho das imagens entregues (o vídeo é ajustado com bordas). }
    property Width: Integer read FWidth write FWidth default 960;
    property Height: Integer read FHeight write FHeight default 540;
    property PlayAudio: Boolean read FPlayAudio write FPlayAudio default True;
    { Nova imagem pronta (thread principal): chame Draw/Invalidate. }
    property OnFrame: TNotifyEvent read FOnFrame write FOnFrame;
  end;

  { TAIWebMCapture }
  TAIWebMCapture = class(TComponent)
  private
    FFFmpegPath: string;
    FVideoDevice, FAudioDevice: string;
    FScreen: Boolean;
    FWidth, FHeight, FFps, FVideoKbps, FAudioKbps: Integer;
    FMuted, FNoAudio: Boolean;
    FInputArgs: string;
    FProc: TAIFFProcess;
    FFirst: Boolean;
    FQueue: TStringList;
    FQueueLock: TCriticalSection;
    FChunks: Integer;
    FLastError: string;
    FOnChunk: TAIWebMChunkEvent;
    procedure Data(const AData: RawByteString);
    procedure DeliverChunks;
    procedure BuildArgs(A: TStrings);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    function Start: Boolean;
    procedure Stop;
    function Active: Boolean;
    { Lista câmeras e microfones conhecidos pelo ffmpeg neste sistema. }
    class procedure ListDevices(const AFFmpegPath: string; AVideo, AAudio: TStrings); static;
    property Chunks: Integer read FChunks;
    property LastError: string read FLastError;
    function LogTail: string;
  published
    property FFmpegPath: string read FFFmpegPath write FFFmpegPath;
    { Windows: nome da câmera (dshow); Linux: /dev/video0; vazio: padrão. }
    property VideoDevice: string read FVideoDevice write FVideoDevice;
    { Windows: nome do microfone (dshow); Linux: default (pulse/alsa); vazio: padrão. }
    property AudioDevice: string read FAudioDevice write FAudioDevice;
    { Transmite a tela em vez da câmera. }
    property Screen: Boolean read FScreen write FScreen default False;
    property Width: Integer read FWidth write FWidth default 640;
    property Height: Integer read FHeight write FHeight default 360;
    property Fps: Integer read FFps write FFps default 15;
    property VideoKbps: Integer read FVideoKbps write FVideoKbps default 600;
    property AudioKbps: Integer read FAudioKbps write FAudioKbps default 48;
    property Muted: Boolean read FMuted write FMuted default False;
    property NoAudio: Boolean read FNoAudio write FNoAudio default False;
    { Avançado/testes: argumentos de entrada do ffmpeg no lugar dos dispositivos. }
    property InputArgs: string read FInputArgs write FInputArgs;
    property OnChunk: TAIWebMChunkEvent read FOnChunk write FOnChunk;
  end;

  TAIRecordMode = (armVideoAudio, armAudioOnly);

  { TAIWebMRecorder: grava os pedaços WebM sem recodificar (cópia).
    Vídeo e áudio: .webm. Só áudio: .ogg (Opus). Um fluxo novo (troca de
    orador, nova geração, stream.reset) fecha a parte atual e abre outra:
    arquivo.webm, arquivo_parte2.webm, ... cada parte toca sozinha. }
  TAIWebMRecorder = class(TComponent)
  private
    FFFmpegPath: string;
    FMode: TAIRecordMode;
    FBaseName: string;
    FProc: TAIFFProcess;
    FPart: Integer;
    FFiles: TStringList;
    FRecording: Boolean;
    FBytes: Int64;
    FLastError: string;
    function PartFileName(APart: Integer): string;
    procedure NoData(const AData: RawByteString);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    { Começa a gravar. AFileName sem extensão (ou com qualquer uma: é trocada). }
    function Start(const AFileName: string; AMode: TAIRecordMode): Boolean;
    procedure Feed(const AData: RawByteString);
    { O fluxo recomeçou: fecha a parte atual; a próxima Feed abre outra. }
    procedure NewStream;
    { Termina a gravação e fecha os arquivos. }
    procedure Stop;
    property Recording: Boolean read FRecording;
    property Mode: TAIRecordMode read FMode;
    property Files: TStringList read FFiles;
    property BytesRecorded: Int64 read FBytes;
    property LastError: string read FLastError;
  published
    property FFmpegPath: string read FFFmpegPath write FFFmpegPath;
  end;

{ Caminho do ffmpeg: AHint, ao lado do programa, ou no PATH. '' se não achar. }
function AIFindFFmpeg(const AHint: string = ''): string;

procedure Register;

implementation

{$IFDEF UNIX}
const
  FD_CLOEXEC = 1;   // fcntl.h (a BaseUnix do FPC não declara)
{$ENDIF}

procedure Register;
begin
  RegisterComponents('AI Communication', [TAIWebMCapture, TAIWebMPlayer, TAIWebMRecorder]);
end;

function AIFindFFmpeg(const AHint: string): string;
const
  Exe = 'ffmpeg' {$IFDEF WINDOWS} + '.exe'{$ENDIF};
begin
  if (AHint <> '') and FileExists(AHint) then Exit(AHint);
  Result := ExtractFilePath(ParamStr(0)) + Exe;
  if FileExists(Result) then Exit;
  Result := ExeSearch(Exe, GetEnvironmentVariable('PATH'));
end;

{ ---- TAIFFReader / TAIFFProcess ---- }

constructor TAIFFReader.Create(AOwner: TAIFFProcess);
begin
  FOwner := AOwner;
  FreeOnTerminate := False;
  inherited Create(False);
end;

procedure TAIFFReader.Execute;
var
  Buf: RawByteString;
  N: LongInt;
  Err: array[0..1023] of Char;
  Idle: Boolean;
begin
  SetLength(Buf, FOwner.FChunk);
  while not Terminated and FOwner.FProc.Running do
  begin
    Idle := True;
    // stderr: guarda o fim para mensagens de erro (e nunca deixa encher)
    if FOwner.FProc.Stderr.NumBytesAvailable > 0 then
    begin
      N := FOwner.FProc.Stderr.Read(Err, SizeOf(Err));
      if N > 0 then
      begin
        FOwner.FLogLock.Enter;
        try
          FOwner.FLog := Copy(FOwner.FLog + Copy(Err, 1, N), 1 + Length(FOwner.FLog) + N - 4096, 4096);
        finally
          FOwner.FLogLock.Leave;
        end;
        Idle := False;
      end;
    end;
    if FOwner.FProc.Output.NumBytesAvailable > 0 then
    begin
      N := FOwner.FProc.Output.Read(Buf[1], Length(Buf));
      if N > 0 then
      begin
        if Assigned(FOwner.FOnData) then FOwner.FOnData(Copy(Buf, 1, N));
        Idle := False;
      end;
    end;
    if Idle then Sleep(2);
  end;
  // o que sobrou depois que o processo terminou
  while FOwner.FProc.Output.NumBytesAvailable > 0 do
  begin
    N := FOwner.FProc.Output.Read(Buf[1], Length(Buf));
    if N <= 0 then Break;
    if Assigned(FOwner.FOnData) then FOwner.FOnData(Copy(Buf, 1, N));
  end;
end;

constructor TAIFFProcess.Create(const AExe: string; AArgs: TStrings; AOnData: TAIFFDataProc; AChunk: Integer);
begin
  FLogLock := TCriticalSection.Create;
  FWriteLock := TCriticalSection.Create;
  FOnData := AOnData;
  FChunk := AChunk;
  FProc := TProcess.Create(nil);
  FProc.Executable := AExe;
  FProc.Parameters.Assign(AArgs);
  FProc.Options := [poUsePipes, poNoConsole];
  FProc.ShowWindow := swoHIDE;
end;

destructor TAIFFProcess.Destroy;
begin
  Stop;
  FProc.Free;
  FLogLock.Free;
  FWriteLock.Free;
  inherited Destroy;
end;

function TAIFFProcess.Start: Boolean;
begin
  Result := False;
  try
    FProc.Execute;
    {$IFDEF UNIX}
    // As pontas do lado do programa não podem ser herdadas pelos próximos
    // ffmpeg: senão a entrada deste nunca fecha e ele não termina o arquivo.
    fpFcntl(FProc.Input.Handle, F_SETFD, FD_CLOEXEC);
    fpFcntl(FProc.Output.Handle, F_SETFD, FD_CLOEXEC);
    fpFcntl(FProc.Stderr.Handle, F_SETFD, FD_CLOEXEC);
    {$ENDIF}
    FReader := TAIFFReader.Create(Self);
    Result := True;
  except
    on E: Exception do
      FLog := 'não foi possível iniciar o ffmpeg: ' + E.Message;
  end;
end;

procedure TAIFFProcess.Stop;
begin
  if FProc.Running then
  begin
    try FProc.Terminate(0); except end;
  end;
  if FReader <> nil then
  begin
    FReader.Terminate;
    FReader.WaitFor;
    FreeAndNil(FReader);
  end;
end;

function TAIFFProcess.Running: Boolean;
begin
  Result := FProc.Running;
end;

function TAIFFProcess.Write(const AData: RawByteString): Boolean;
begin
  Result := False;
  if (Length(AData) = 0) or not FProc.Running or (FProc.Input = nil) then Exit;
  FWriteLock.Enter;
  try
    try
      FProc.Input.WriteBuffer(AData[1], Length(AData));
      Result := True;
    except
      Result := False;
    end;
  finally
    FWriteLock.Leave;
  end;
end;

procedure TAIFFProcess.CloseInput;
begin
  FWriteLock.Enter;
  try
    try FProc.CloseInput; except end;
  finally
    FWriteLock.Leave;
  end;
end;

procedure TAIFFProcess.Finish(ATimeoutMs: Integer);
var
  T0: QWord;
begin
  CloseInput;
  T0 := GetTickCount64;
  while FProc.Running and (GetTickCount64 - T0 < QWord(ATimeoutMs)) do
    Sleep(20);
  Stop;
end;

function TAIFFProcess.LogTail: string;
begin
  FLogLock.Enter;
  try
    Result := Trim(FLog);
  finally
    FLogLock.Leave;
  end;
end;

{ ---- TAIAudioSink ---- }

constructor TAIAudioSink.Create;
begin
  FLock := TCriticalSection.Create;
end;

destructor TAIAudioSink.Destroy;
begin
  Close;
  FLock.Free;
  inherited Destroy;
end;

{$IFDEF WINDOWS}
const
  WAVE_BUF = 9600;  // 50 ms de 48 kHz estéreo 16 bits

function TAIAudioSink.Open: Boolean;
var
  Fmt: TWAVEFORMATEX;
  I: Integer;
begin
  Close;
  FillChar(Fmt, SizeOf(Fmt), 0);
  Fmt.wFormatTag := WAVE_FORMAT_PCM;
  Fmt.nChannels := 2;
  Fmt.nSamplesPerSec := 48000;
  Fmt.wBitsPerSample := 16;
  Fmt.nBlockAlign := 4;
  Fmt.nAvgBytesPerSec := 48000 * 4;
  FOpen := waveOutOpen(@FWave, WAVE_MAPPER, @Fmt, 0, 0, CALLBACK_NULL) = MMSYSERR_NOERROR;
  if FOpen then
    for I := 0 to High(FHeaders) do
    begin
      SetLength(FBuffers[I], WAVE_BUF);
      FillChar(FHeaders[I], SizeOf(TWAVEHDR), 0);
      FHeaders[I].lpData := @FBuffers[I][0];
      FHeaders[I].dwBufferLength := WAVE_BUF;
      waveOutPrepareHeader(FWave, @FHeaders[I], SizeOf(TWAVEHDR));
      FHeaders[I].dwFlags := FHeaders[I].dwFlags or WHDR_DONE;   // livre
    end;
  Result := FOpen;
end;

procedure TAIAudioSink.Close;
var
  I: Integer;
begin
  if not FOpen then Exit;
  FOpen := False;
  waveOutReset(FWave);
  for I := 0 to High(FHeaders) do
    waveOutUnprepareHeader(FWave, @FHeaders[I], SizeOf(TWAVEHDR));
  waveOutClose(FWave);
  FPending := '';
end;

procedure TAIAudioSink.Write(const APCM: RawByteString);
var
  I: Integer;
  Sent: Boolean;
begin
  if not FOpen then Exit;
  FLock.Enter;
  try
    FPending := FPending + APCM;
    while Length(FPending) >= WAVE_BUF do
    begin
      Sent := False;
      for I := 0 to High(FHeaders) do
        if (FHeaders[I].dwFlags and WHDR_DONE) <> 0 then
        begin
          Move(FPending[1], FBuffers[I][0], WAVE_BUF);
          FHeaders[I].dwFlags := FHeaders[I].dwFlags and not WHDR_DONE;
          waveOutWrite(FWave, @FHeaders[I], SizeOf(TWAVEHDR));
          Sent := True;
          Break;
        end;
      // fila cheia: descarta para o atraso não crescer
      Delete(FPending, 1, WAVE_BUF);
      if not Sent then Continue;
    end;
  finally
    FLock.Leave;
  end;
end;
{$ELSE}
function TAIAudioSink.Open: Boolean;
var
  Exe: string;
begin
  Close;
  FPlayer := TProcess.Create(nil);
  Exe := ExeSearch('aplay', GetEnvironmentVariable('PATH'));
  if Exe <> '' then
  begin
    FPlayer.Executable := Exe;
    FPlayer.Parameters.CommaText := '-q,-t,raw,-f,S16_LE,-r,48000,-c,2';
  end
  else
  begin
    Exe := ExeSearch('paplay', GetEnvironmentVariable('PATH'));
    FPlayer.Executable := Exe;
    FPlayer.Parameters.CommaText := '--raw,--rate=48000,--channels=2,--format=s16le';
  end;
  FPlayer.Options := [poUsePipes];
  FOpen := False;
  if Exe <> '' then
    try
      FPlayer.Execute;
      FOpen := True;
    except
      FOpen := False;
    end;
  if not FOpen then FreeAndNil(FPlayer);
  Result := FOpen;
end;

procedure TAIAudioSink.Close;
begin
  FOpen := False;
  if FPlayer <> nil then
  begin
    try FPlayer.Terminate(0); except end;
    FreeAndNil(FPlayer);
  end;
end;

procedure TAIAudioSink.Write(const APCM: RawByteString);
begin
  if not FOpen or (Length(APCM) = 0) then Exit;
  FLock.Enter;
  try
    try
      FPlayer.Input.WriteBuffer(APCM[1], Length(APCM));
    except
      FOpen := False;
    end;
  finally
    FLock.Leave;
  end;
end;
{$ENDIF}

{ ---- TAIWebMPlayer ---- }

constructor TAIWebMPlayer.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FWidth := 960;
  FHeight := 540;
  FPlayAudio := True;
  FFrameLock := TCriticalSection.Create;
  FBitmap := TBitmap.Create;
end;

destructor TAIWebMPlayer.Destroy;
begin
  Stop;
  FBitmap.Free;
  FFrameLock.Free;
  inherited Destroy;
end;

function TAIWebMPlayer.Active: Boolean;
begin
  Result := (FVideo <> nil) and FVideo.Running;
end;

function TAIWebMPlayer.StartProcesses: Boolean;
var
  Exe, Vf: string;
  A: TStringList;
begin
  Result := False;
  Exe := AIFindFFmpeg(FFFmpegPath);
  if Exe = '' then
  begin
    FLastError := 'ffmpeg não encontrado (coloque o ffmpeg ao lado do programa ou no PATH)';
    Exit;
  end;
  FFrameBytes := FWidth * FHeight * 4;
  SetLength(FBack, 0);
  Vf := Format('scale=%d:%d:force_original_aspect_ratio=decrease,pad=%d:%d:(ow-iw)/2:(oh-ih)/2',
    [FWidth, FHeight, FWidth, FHeight]);
  A := TStringList.Create;
  try
    A.CommaText := '-hide_banner,-loglevel,error,-nostats,-fflags,nobuffer,-flags,low_delay,-probesize,65536,-f,webm,-i,pipe:0,-an';
    A.Add('-vf'); A.Add(Vf);
    A.CommaText := A.CommaText + ',-pix_fmt,bgra,-f,rawvideo,pipe:1';
    FVideo := TAIFFProcess.Create(Exe, A, @VideoData, 1024 * 1024);
    if not FVideo.Start then
    begin
      FLastError := FVideo.LogTail;
      FreeAndNil(FVideo);
      Exit;
    end;
    if FPlayAudio then
    begin
      A.CommaText := '-hide_banner,-loglevel,error,-nostats,-fflags,nobuffer,-probesize,65536,-f,webm,-i,pipe:0,-vn,-ac,2,-ar,48000,-f,s16le,pipe:1';
      FAudio := TAIFFProcess.Create(Exe, A, @AudioData, 16384);
      if FAudio.Start then
      begin
        FSink := TAIAudioSink.Create;
        FSink.Open;          // sem saída de som: segue só com o vídeo
      end
      else
        FreeAndNil(FAudio);
    end;
    Result := True;
  finally
    A.Free;
  end;
end;

procedure TAIWebMPlayer.Feed(const AData: RawByteString);
begin
  if Length(AData) = 0 then Exit;
  if (FVideo = nil) and not StartProcesses then Exit;
  Inc(FFed, Length(AData));
  FVideo.Write(AData);
  if FAudio <> nil then FAudio.Write(AData);
end;

procedure TAIWebMPlayer.VideoData(const AData: RawByteString);
var
  Need: Integer;
  P: Integer;
begin
  // thread do leitor: monta quadros inteiros de W*H*4 bytes
  P := 1;
  while P <= Length(AData) do
  begin
    Need := FFrameBytes - Length(FBack);
    if Length(AData) - P + 1 < Need then
    begin
      FBack := FBack + Copy(AData, P, MaxInt);
      Break;
    end;
    FBack := FBack + Copy(AData, P, Need);
    Inc(P, Need);
    FFrameLock.Enter;
    try
      FFront := FBack;            // só a imagem mais recente
      if not FFramePending then
      begin
        FFramePending := True;
        TThread.Queue(nil, @DeliverFrame);
      end;
    finally
      FFrameLock.Leave;
    end;
    FBack := '';
  end;
end;

procedure TAIWebMPlayer.AudioData(const AData: RawByteString);
begin
  if (FSink <> nil) and FSink.IsOpen then FSink.Write(AData);
end;

procedure TAIWebMPlayer.DeliverFrame;
var
  Img: TLazIntfImage;
  Frame: RawByteString;
  Y: Integer;
begin
  FFrameLock.Enter;
  try
    Frame := FFront;
    FFramePending := False;
  finally
    FFrameLock.Leave;
  end;
  if Length(Frame) <> FFrameBytes then Exit;
  Img := TLazIntfImage.Create(FWidth, FHeight, [riqfRGB, riqfAlpha]);
  try
    Img.DataDescription.Init_BPP32_B8G8R8A8_BIO_TTB(FWidth, FHeight);
    Img.CreateData;
    for Y := 0 to FHeight - 1 do
      Move(Frame[1 + Y * FWidth * 4], Img.GetDataLineStart(Y)^, FWidth * 4);
    FBitmap.LoadFromIntfImage(Img);
  finally
    Img.Free;
  end;
  Inc(FFrames);
  if Assigned(FOnFrame) then FOnFrame(Self);
end;

procedure TAIWebMPlayer.Draw(ACanvas: TCanvas; const ARect: TRect);
var
  W, H, DW, DH: Integer;
  R: TRect;
begin
  ACanvas.Brush.Color := clBlack;
  ACanvas.FillRect(ARect);
  if (FFrames = 0) or (FBitmap.Width = 0) then Exit;
  W := ARect.Right - ARect.Left;
  H := ARect.Bottom - ARect.Top;
  DW := W;
  DH := W * FBitmap.Height div FBitmap.Width;
  if DH > H then
  begin
    DH := H;
    DW := H * FBitmap.Width div FBitmap.Height;
  end;
  R.Left := ARect.Left + (W - DW) div 2;
  R.Top := ARect.Top + (H - DH) div 2;
  R.Right := R.Left + DW;
  R.Bottom := R.Top + DH;
  ACanvas.StretchDraw(R, FBitmap);
end;

procedure TAIWebMPlayer.Reset;
begin
  Stop;
end;

procedure TAIWebMPlayer.Stop;
begin
  if FVideo <> nil then FVideo.CloseInput;
  if FAudio <> nil then FAudio.CloseInput;
  FreeAndNil(FVideo);
  FreeAndNil(FAudio);
  FreeAndNil(FSink);
  TThread.RemoveQueuedEvents(@DeliverFrame);
  FFramePending := False;
  FBack := '';
end;

{ ---- TAIWebMCapture ---- }

constructor TAIWebMCapture.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FWidth := 640;
  FHeight := 360;
  FFps := 15;
  FVideoKbps := 600;
  FAudioKbps := 48;
  FQueue := TStringList.Create;
  FQueueLock := TCriticalSection.Create;
end;

destructor TAIWebMCapture.Destroy;
begin
  Stop;
  FQueue.Free;
  FQueueLock.Free;
  inherited Destroy;
end;

function TAIWebMCapture.Active: Boolean;
begin
  Result := (FProc <> nil) and FProc.Running;
end;

function TAIWebMCapture.LogTail: string;
begin
  if FProc <> nil then Result := FProc.LogTail else Result := FLastError;
end;

procedure SplitArgs(const S: string; A: TStrings);
var
  I: Integer;
  Cur: string;
  Q: Char;
begin
  Cur := '';
  Q := #0;
  for I := 1 to Length(S) do
  begin
    if Q <> #0 then
    begin
      if S[I] = Q then Q := #0 else Cur := Cur + S[I];
    end
    else if S[I] in ['"', ''''] then
      Q := S[I]
    else if S[I] = ' ' then
    begin
      if Cur <> '' then A.Add(Cur);
      Cur := '';
    end
    else
      Cur := Cur + S[I];
  end;
  if Cur <> '' then A.Add(Cur);
end;

procedure TAIWebMCapture.BuildArgs(A: TStrings);
var
  HasAudio: Boolean;
  Vf: string;
begin
  A.Clear;
  A.CommaText := '-hide_banner,-loglevel,error,-nostats';
  HasAudio := not FNoAudio;
  if FInputArgs <> '' then
    SplitArgs(FInputArgs, A)
  else
  begin
    {$IFDEF WINDOWS}
    if FScreen then
    begin
      A.CommaText := A.CommaText + ',-f,gdigrab,-framerate,' + IntToStr(FFps);
      A.Add('-i'); A.Add('desktop');
    end
    else
    begin
      A.CommaText := A.CommaText + ',-f,dshow,-rtbufsize,64M';
      A.Add('-i'); A.Add('video=' + FVideoDevice);
    end;
    if HasAudio then
    begin
      if FAudioDevice = '' then
        HasAudio := False          // dshow não tem microfone "padrão": precisa do nome
      else
      begin
        A.CommaText := A.CommaText + ',-f,dshow';
        A.Add('-i'); A.Add('audio=' + FAudioDevice);
      end;
    end;
    {$ELSE}
    {$IFDEF DARWIN}
    A.CommaText := A.CommaText + ',-f,avfoundation,-framerate,' + IntToStr(FFps);
    A.Add('-i');
    if FScreen then A.Add('Capture screen 0' + IfThen(HasAudio, ':' + IfThen(FAudioDevice <> '', FAudioDevice, '0'), ''))
    else A.Add(IfThen(FVideoDevice <> '', FVideoDevice, '0') + IfThen(HasAudio, ':' + IfThen(FAudioDevice <> '', FAudioDevice, '0'), ''));
    HasAudio := False;             // já veio no mesmo -i
    {$ELSE}
    if FScreen then
    begin
      A.CommaText := A.CommaText + ',-f,x11grab,-framerate,' + IntToStr(FFps);
      A.Add('-i'); A.Add(IfThen(GetEnvironmentVariable('DISPLAY') <> '', GetEnvironmentVariable('DISPLAY'), ':0'));
    end
    else
    begin
      A.CommaText := A.CommaText + ',-f,v4l2,-framerate,' + IntToStr(FFps);
      A.Add('-i'); A.Add(IfThen(FVideoDevice <> '', FVideoDevice, '/dev/video0'));
    end;
    if HasAudio then
    begin
      if ExeSearch('pactl', GetEnvironmentVariable('PATH')) <> '' then
        A.CommaText := A.CommaText + ',-f,pulse'
      else
        A.CommaText := A.CommaText + ',-f,alsa';
      A.Add('-i'); A.Add(IfThen(FAudioDevice <> '', FAudioDevice, 'default'));
    end;
    {$ENDIF}
    {$ENDIF}
  end;
  Vf := Format('scale=%d:%d:force_original_aspect_ratio=decrease,pad=%d:%d:(ow-iw)/2:(oh-ih)/2,fps=%d,format=yuv420p',
    [FWidth, FHeight, FWidth, FHeight, FFps]);
  A.Add('-map'); A.Add('0:v:0');
  if FInputArgs <> '' then
  begin
    // entrada manual: usa o áudio que houver (lavfi etc.)
    if HasAudio then begin A.Add('-map'); A.Add('1:a:0?'); end;
  end
  else if HasAudio then
  begin
    A.Add('-map'); A.Add('1:a:0');
  end;
  A.Add('-vf'); A.Add(Vf);
  A.CommaText := A.CommaText + Format(',-c:v,libvpx,-deadline,realtime,-cpu-used,8,-b:v,%dk,-g,%d,-keyint_min,%d,-auto-alt-ref,0',
    [FVideoKbps, FFps, FFps]);
  if HasAudio then
  begin
    A.CommaText := A.CommaText + Format(',-c:a,libopus,-b:a,%dk,-ar,48000,-ac,2', [FAudioKbps]);
    if FMuted then begin A.Add('-af'); A.Add('volume=0'); end;
  end
  else
    A.Add('-an');
  A.CommaText := A.CommaText + ',-f,webm,-live,1,-cluster_time_limit,1000,-cluster_size_limit,4000000,-flush_packets,1,pipe:1';
end;

function TAIWebMCapture.Start: Boolean;
var
  Exe: string;
  A{$IFDEF WINDOWS}, B{$ENDIF}: TStringList;
begin
  Result := False;
  Stop;
  FLastError := '';
  Exe := AIFindFFmpeg(FFFmpegPath);
  if Exe = '' then
  begin
    FLastError := 'ffmpeg não encontrado (coloque o ffmpeg ao lado do programa ou no PATH)';
    Exit;
  end;
  {$IFDEF WINDOWS}
  // dshow não tem dispositivo "padrão": sem nome escolhido, usa o primeiro da lista
  if (FInputArgs = '') and (((FVideoDevice = '') and not FScreen) or ((FAudioDevice = '') and not FNoAudio)) then
  begin
    A := TStringList.Create;
    B := TStringList.Create;
    try
      ListDevices(Exe, A, B);
      if (FVideoDevice = '') and (A.Count > 0) then FVideoDevice := A[0];
      if (FAudioDevice = '') and (B.Count > 0) then FAudioDevice := B[0];
    finally
      A.Free;
      B.Free;
    end;
    if (FVideoDevice = '') and not FScreen then
    begin
      FLastError := 'nenhuma câmera encontrada';
      Exit;
    end;
  end;
  {$ENDIF}
  A := TStringList.Create;
  try
    BuildArgs(A);
    FFirst := True;
    FChunks := 0;
    FProc := TAIFFProcess.Create(Exe, A, @Data, 65536);
    Result := FProc.Start;
    if not Result then
    begin
      FLastError := FProc.LogTail;
      FreeAndNil(FProc);
    end;
  finally
    A.Free;
  end;
end;

procedure TAIWebMCapture.Stop;
begin
  FreeAndNil(FProc);
  TThread.RemoveQueuedEvents(@DeliverChunks);
  FQueueLock.Enter;
  try FQueue.Clear; finally FQueueLock.Leave; end;
end;

procedure TAIWebMCapture.Data(const AData: RawByteString);
begin
  FQueueLock.Enter;
  try
    FQueue.Add(AData);
  finally
    FQueueLock.Leave;
  end;
  TThread.Queue(nil, @DeliverChunks);
end;

procedure TAIWebMCapture.DeliverChunks;
var
  D: RawByteString;
begin
  while True do
  begin
    FQueueLock.Enter;
    try
      if FQueue.Count = 0 then Exit;
      D := FQueue[0];
      FQueue.Delete(0);
    finally
      FQueueLock.Leave;
    end;
    Inc(FChunks);
    if Assigned(FOnChunk) then FOnChunk(Self, D, FFirst);
    FFirst := False;
  end;
end;

class procedure TAIWebMCapture.ListDevices(const AFFmpegPath: string; AVideo, AAudio: TStrings);
var
  {$IFDEF WINDOWS}
  P: TProcess;
  Lines: TStringList;
  S, DevName: string;
  I, Q1, Q2: Integer;
  Section: Integer;
  {$ELSE}
  SR: TSearchRec;
  {$ENDIF}
begin
  AVideo.Clear;
  AAudio.Clear;
  {$IFDEF WINDOWS}
  P := TProcess.Create(nil);
  Lines := TStringList.Create;
  try
    P.Executable := AIFindFFmpeg(AFFmpegPath);
    if P.Executable = '' then Exit;
    P.Parameters.CommaText := '-hide_banner,-list_devices,true,-f,dshow,-i,dummy';
    P.Options := [poUsePipes, poStderrToOutPut, poNoConsole, poWaitOnExit];
    P.ShowWindow := swoHIDE;
    try P.Execute; except Exit; end;
    Lines.LoadFromStream(P.Output);
    Section := 0;
    for I := 0 to Lines.Count - 1 do
    begin
      S := Lines[I];
      if Pos('DirectShow video devices', S) > 0 then Section := 1
      else if Pos('DirectShow audio devices', S) > 0 then Section := 2;
      if Pos('Alternative name', S) > 0 then Continue;
      Q1 := Pos('"', S);
      if Q1 = 0 then Continue;
      Q2 := Pos('"', Copy(S, Q1 + 1, MaxInt));
      if Q2 = 0 then Continue;
      DevName := Copy(S, Q1 + 1, Q2 - 1);
      // ffmpeg novo: "Nome" (video) / "Nome" (audio)
      if Pos('(video)', S) > 0 then AVideo.Add(DevName)
      else if Pos('(audio)', S) > 0 then AAudio.Add(DevName)
      else if Section = 1 then AVideo.Add(DevName)
      else if Section = 2 then AAudio.Add(DevName);
    end;
  finally
    Lines.Free;
    P.Free;
  end;
  {$ELSE}
  if FindFirst('/dev/video*', faAnyFile, SR) = 0 then
  begin
    repeat
      AVideo.Add('/dev/' + SR.Name);
    until FindNext(SR) <> 0;
    FindClose(SR);
  end;
  AAudio.Add('default');
  {$ENDIF}
end;

{ ---- TAIWebMRecorder ---- }

constructor TAIWebMRecorder.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FFiles := TStringList.Create;
end;

destructor TAIWebMRecorder.Destroy;
begin
  Stop;
  FFiles.Free;
  inherited Destroy;
end;

function TAIWebMRecorder.PartFileName(APart: Integer): string;
var
  Ext: string;
begin
  if FMode = armAudioOnly then Ext := '.ogg' else Ext := '.webm';
  if APart <= 1 then Result := FBaseName + Ext
  else Result := FBaseName + '_parte' + IntToStr(APart) + Ext;
end;

procedure TAIWebMRecorder.NoData(const AData: RawByteString);
begin
  // o ffmpeg grava no arquivo; stdout não é usado
end;

function TAIWebMRecorder.Start(const AFileName: string; AMode: TAIRecordMode): Boolean;
begin
  Stop;
  FLastError := '';
  if AIFindFFmpeg(FFFmpegPath) = '' then
  begin
    FLastError := 'ffmpeg não encontrado (coloque o ffmpeg ao lado do programa ou no PATH)';
    Exit(False);
  end;
  FMode := AMode;
  FBaseName := ChangeFileExt(AFileName, '');
  if not ForceDirectories(ExtractFileDir(ExpandFileName(FBaseName))) then
  begin
    FLastError := 'não foi possível criar a pasta de ' + FBaseName;
    Exit(False);
  end;
  FFiles.Clear;
  FPart := 0;
  FBytes := 0;
  FRecording := True;
  Result := True;
end;

procedure TAIWebMRecorder.Feed(const AData: RawByteString);
var
  A: TStringList;
  F: string;
begin
  if not FRecording or (Length(AData) = 0) then Exit;
  if FProc = nil then
  begin
    Inc(FPart);
    F := PartFileName(FPart);
    A := TStringList.Create;
    try
      A.CommaText := '-hide_banner,-loglevel,error,-nostats,-y,-f,webm,-i,pipe:0';
      if FMode = armAudioOnly then
        A.CommaText := A.CommaText + ',-vn,-c:a,copy,-f,ogg'
      else
        A.CommaText := A.CommaText + ',-c,copy,-f,webm';
      A.Add(F);
      FProc := TAIFFProcess.Create(AIFindFFmpeg(FFFmpegPath), A, @NoData, 4096);
      if not FProc.Start then
      begin
        FLastError := FProc.LogTail;
        FreeAndNil(FProc);
        Exit;
      end;
      FFiles.Add(F);
    finally
      A.Free;
    end;
  end;
  if FProc.Write(AData) then Inc(FBytes, Length(AData));
end;

procedure TAIWebMRecorder.NewStream;
begin
  if FProc <> nil then
  begin
    FProc.Finish;
    if FProc.LogTail <> '' then FLastError := FProc.LogTail;
    FreeAndNil(FProc);
  end;
end;

procedure TAIWebMRecorder.Stop;
begin
  NewStream;
  FRecording := False;
end;

end.

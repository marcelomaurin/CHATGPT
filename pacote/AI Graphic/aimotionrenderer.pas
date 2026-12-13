unit aimotionrenderer;

{$mode objfpc}{$H+}

interface

uses Classes, SysUtils, Math, FPImage, FPWritePNG, Process, aibase;

type
  TAIRenderVec3 = record
    X, Y, Z: Double;
  end;
  TAIRenderTriangle = record
    A, B, C: TAIRenderVec3;
    ColorRGB: LongWord;
  end;
  TAIRenderTriangles = array of TAIRenderTriangle;
  TAIRenderCamera = record
    Eye, Target: TAIRenderVec3;
    FOVDeg: Double;
  end;
  TAIRenderKeyframe = record
    TimeSec: Double;
    Camera: TAIRenderCamera;
  end;
  TAIRenderFrameEvent = procedure(Sender: TObject; TimeSec: Double) of object;
  TAIRenderProgressEvent = procedure(Sender: TObject; Completed, Total: Integer) of object;

  { Independent, CPU reference renderer. No dependency on any application UI.
    Coordinates use a consistent caller-selected unit, with Z up. }
  TAIMotionRenderer = class(TAIBaseComponent)
  private
    FTriangles: TAIRenderTriangles;
    FKeys: array of TAIRenderKeyframe;
    FWidth, FHeight, FFPS: Integer;
    FCamera: TAIRenderCamera;
    FCancelled, FBusy: Boolean;
    FOnFrame: TAIRenderFrameEvent;
    FOnProgress: TAIRenderProgressEvent;
    procedure ValidateSettings;
    procedure RenderFrame(const FileName: string; const Camera: TAIRenderCamera);
  public
    constructor Create(AOwner: TComponent); override;
    procedure SetTriangles(const Value: TAIRenderTriangles);
    procedure SetCamera(const Value: TAIRenderCamera);
    procedure ClearKeyframes;
    procedure AddKeyframe(const TimeSec: Double; const Camera: TAIRenderCamera);
    function CameraAt(const TimeSec: Double): TAIRenderCamera;
    procedure RenderPNG(const FileName: string; const TimeSec: Double = 0);
    { Output directory must be newly created by the caller and empty. }
    function RenderSequence(const Directory: string; const DurationSec: Double): Integer;
    { Encodes an already-rendered sequence. FFmpeg executable is supplied by caller. }
    procedure EncodeMP4(const FFmpegExe, Directory, FileName: string; FrameCount: Integer);
    procedure Cancel;
    property Busy: Boolean read FBusy;
  published
    property Width: Integer read FWidth write FWidth default 1920;
    property Height: Integer read FHeight write FHeight default 1080;
    property FPS: Integer read FFPS write FFPS default 30;
    property OnFrame: TAIRenderFrameEvent read FOnFrame write FOnFrame;
    property OnProgress: TAIRenderProgressEvent read FOnProgress write FOnProgress;
  end;

function AIRenderVec(const X,Y,Z: Double): TAIRenderVec3;
procedure Register;

implementation

function AIRenderVec(const X,Y,Z: Double): TAIRenderVec3;
begin
  Result.X:=X; Result.Y:=Y; Result.Z:=Z;
end;

function Sub(const A,B: TAIRenderVec3): TAIRenderVec3;
begin Result:=AIRenderVec(A.X-B.X,A.Y-B.Y,A.Z-B.Z); end;
function Add(const A,B: TAIRenderVec3): TAIRenderVec3;
begin Result:=AIRenderVec(A.X+B.X,A.Y+B.Y,A.Z+B.Z); end;
function Scale(const A: TAIRenderVec3; S: Double): TAIRenderVec3;
begin Result:=AIRenderVec(A.X*S,A.Y*S,A.Z*S); end;
function Dot(const A,B: TAIRenderVec3): Double;
begin Result:=A.X*B.X+A.Y*B.Y+A.Z*B.Z; end;
function Cross(const A,B: TAIRenderVec3): TAIRenderVec3;
begin Result:=AIRenderVec(A.Y*B.Z-A.Z*B.Y,A.Z*B.X-A.X*B.Z,A.X*B.Y-A.Y*B.X); end;
function Norm(const A: TAIRenderVec3): TAIRenderVec3;
var L: Double;
begin
  L:=Sqrt(Dot(A,A));
  if L<1e-12 then Result:=AIRenderVec(0,0,0) else Result:=Scale(A,1/L);
end;
function Lerp(const A,B: TAIRenderVec3; T: Double): TAIRenderVec3;
begin Result:=Add(Scale(A,1-T),Scale(B,T)); end;
function FiniteVec(const V: TAIRenderVec3): Boolean;
begin
  Result:=not (IsNan(V.X) or IsInfinite(V.X) or IsNan(V.Y) or IsInfinite(V.Y)
    or IsNan(V.Z) or IsInfinite(V.Z));
end;
procedure CheckCamera(const C: TAIRenderCamera);
begin
  if not FiniteVec(C.Eye) or not FiniteVec(C.Target) or
    IsNan(C.FOVDeg) or IsInfinite(C.FOVDeg) or (C.FOVDeg<=1) or
    (C.FOVDeg>=175) or (Dot(Sub(C.Target,C.Eye),Sub(C.Target,C.Eye))<1e-20) then
    raise Exception.Create('Invalid camera');
end;

procedure Register;
begin RegisterComponents('AI Graphic',[TAIMotionRenderer]); end;

constructor TAIMotionRenderer.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FCategory:=ccOther;
  FPrompt:='TAIMotionRenderer: render triangle meshes with camera keyframes to PNG frames and encode MP4 via FFmpeg.';
  FWidth:=1920; FHeight:=1080; FFPS:=30;
  FCamera.Eye:=AIRenderVec(4,-6,3);
  FCamera.Target:=AIRenderVec(0,0,0);
  FCamera.FOVDeg:=55;
end;

procedure TAIMotionRenderer.SetTriangles(const Value: TAIRenderTriangles);
begin FTriangles:=Copy(Value); end;
procedure TAIMotionRenderer.SetCamera(const Value: TAIRenderCamera);
begin CheckCamera(Value); FCamera:=Value; end;
procedure TAIMotionRenderer.ClearKeyframes;
begin SetLength(FKeys,0); end;

procedure TAIMotionRenderer.AddKeyframe(const TimeSec: Double; const Camera: TAIRenderCamera);
var I,J,N: Integer;
begin
  if IsNan(TimeSec) or IsInfinite(TimeSec) or (TimeSec<0) then
    raise Exception.Create('Invalid keyframe time');
  CheckCamera(Camera);
  N:=Length(FKeys); I:=0;
  while (I<N) and (FKeys[I].TimeSec<TimeSec) do Inc(I);
  if (I<N) and (FKeys[I].TimeSec=TimeSec) then
  begin FKeys[I].Camera:=Camera; Exit; end;
  SetLength(FKeys,N+1);
  for J:=N downto I+1 do FKeys[J]:=FKeys[J-1];
  FKeys[I].TimeSec:=TimeSec; FKeys[I].Camera:=Camera;
end;

function TAIMotionRenderer.CameraAt(const TimeSec: Double): TAIRenderCamera;
var I: Integer; T: Double;
begin
  if IsNan(TimeSec) or IsInfinite(TimeSec) then raise Exception.Create('Invalid time');
  Result:=FCamera;
  if Length(FKeys)=0 then Exit;
  Result:=FKeys[0].Camera;
  if TimeSec<=FKeys[0].TimeSec then Exit;
  for I:=1 to High(FKeys) do
    if TimeSec<=FKeys[I].TimeSec then
    begin
      T:=(TimeSec-FKeys[I-1].TimeSec)/(FKeys[I].TimeSec-FKeys[I-1].TimeSec);
      Result.Eye:=Lerp(FKeys[I-1].Camera.Eye,FKeys[I].Camera.Eye,T);
      Result.Target:=Lerp(FKeys[I-1].Camera.Target,FKeys[I].Camera.Target,T);
      Result.FOVDeg:=FKeys[I-1].Camera.FOVDeg*(1-T)+FKeys[I].Camera.FOVDeg*T;
      CheckCamera(Result); Exit;
    end;
  Result:=FKeys[High(FKeys)].Camera;
end;

procedure TAIMotionRenderer.ValidateSettings;
begin
  if (FWidth<8) or (FHeight<8) or (FWidth>8192) or (FHeight>8192) or
     (Int64(FWidth)*FHeight>33554432) or (FFPS<1) or (FFPS>120) then
    raise Exception.Create('Invalid render resolution or FPS');
end;

function Hit(const O,D: TAIRenderVec3; const Tri: TAIRenderTriangle; out T: Double): Boolean;
var E1,E2,P,Q,S: TAIRenderVec3; Det,U,V: Double;
begin
  Result:=False;
  E1:=Sub(Tri.B,Tri.A); E2:=Sub(Tri.C,Tri.A);
  P:=Cross(D,E2); Det:=Dot(E1,P);
  if Abs(Det)<1e-12 then Exit;
  S:=Sub(O,Tri.A); U:=Dot(S,P)/Det;
  if (U<0) or (U>1) then Exit;
  Q:=Cross(S,E1); V:=Dot(D,Q)/Det;
  if (V<0) or (U+V>1) then Exit;
  T:=Dot(E2,Q)/Det; Result:=T>1e-8;
end;

procedure TAIMotionRenderer.RenderFrame(const FileName: string; const Camera: TAIRenderCamera);
var Img: TFPMemoryImage; Writer: TFPWriterPNG;
    ForwardV,RightV,UpV,Dir,N,Light: TAIRenderVec3;
    X,Y,I,Best,W,H: Integer; HalfH,HalfW,T,NearT,Shade: Double;
    C: LongWord; P: TFPColor;
begin
  CheckCamera(Camera);
  W:=FWidth; H:=FHeight;
  ForwardV:=Norm(Sub(Camera.Target,Camera.Eye));
  RightV:=Norm(Cross(ForwardV,AIRenderVec(0,0,1)));
  if Dot(RightV,RightV)<0.5 then RightV:=Norm(Cross(ForwardV,AIRenderVec(0,1,0)));
  UpV:=Norm(Cross(RightV,ForwardV));
  HalfH:=Tan(DegToRad(Camera.FOVDeg)/2); HalfW:=HalfH*W/H;
  Light:=Norm(AIRenderVec(-1,-1,2));
  Img:=TFPMemoryImage.Create(W,H);
  try
    Writer:=TFPWriterPNG.Create;
    try
      for Y:=0 to H-1 do
      begin
        if FCancelled then raise EAbort.Create('Render cancelled');
        for X:=0 to W-1 do
        begin
          Dir:=Norm(Add(ForwardV,Add(Scale(RightV,(2*(X+0.5)/W-1)*HalfW),
            Scale(UpV,(1-2*(Y+0.5)/H)*HalfH))));
          NearT:=1e300; Best:=-1;
          for I:=0 to High(FTriangles) do
            if Hit(Camera.Eye,Dir,FTriangles[I],T) and (T<NearT) then
            begin NearT:=T; Best:=I; end;
          C:=$9DBCD4; Shade:=1;
          if Best>=0 then
          begin
            C:=FTriangles[Best].ColorRGB;
            N:=Norm(Cross(Sub(FTriangles[Best].B,FTriangles[Best].A),
                          Sub(FTriangles[Best].C,FTriangles[Best].A)));
            if Dot(N,Dir)>0 then N:=Scale(N,-1);
            Shade:=0.25+0.75*Max(0.0,Dot(N,Light));
          end;
          P.Red:=Round(((C shr 16) and 255)*257*Shade);
          P.Green:=Round(((C shr 8) and 255)*257*Shade);
          P.Blue:=Round((C and 255)*257*Shade); P.Alpha:=$FFFF;
          Img.Colors[X,Y]:=P;
        end;
      end;
      Img.SaveToFile(FileName,Writer);
    finally Writer.Free; end;
  finally Img.Free; end;
end;

procedure TAIMotionRenderer.RenderPNG(const FileName: string; const TimeSec: Double);
begin
  if FBusy then raise Exception.Create('Renderer busy');
  ValidateSettings;
  FBusy:=True; FCancelled:=False;
  try
    if Assigned(FOnFrame) then FOnFrame(Self,TimeSec);
    ValidateSettings;
    RenderFrame(FileName,CameraAt(TimeSec));
    if Assigned(FOnProgress) then FOnProgress(Self,1,1);
  finally FBusy:=False; end;
end;

function TAIMotionRenderer.RenderSequence(const Directory: string; const DurationSec: Double): Integer;
var I,N,Rate,W,H: Integer; Search: TSearchRec; Code: Integer; TimeSec: Double;
begin
  if FBusy then raise Exception.Create('Renderer busy');
  ValidateSettings;
  if IsNan(DurationSec) or IsInfinite(DurationSec) or (DurationSec<=0) or
     (DurationSec*FFPS>100000) then raise Exception.Create('Invalid duration');
  if not DirectoryExists(Directory) then raise Exception.Create('Output directory does not exist');
  Code:=FindFirst(IncludeTrailingPathDelimiter(Directory)+'*',faAnyFile,Search);
  if Code=0 then
  try
    repeat
      if (Search.Name<>'.') and (Search.Name<>'..') then
        raise Exception.Create('Output directory must be empty');
    until FindNext(Search)<>0;
  finally FindClose(Search); end;
  Rate:=FFPS; W:=FWidth; H:=FHeight; N:=Ceil(DurationSec*Rate);
  Result:=0; FBusy:=True; FCancelled:=False;
  try
    for I:=0 to N-1 do
    begin
      if FCancelled then raise EAbort.Create('Render cancelled');
      TimeSec:=I/Rate;
      if Assigned(FOnFrame) then FOnFrame(Self,TimeSec);
      if (W<>FWidth) or (H<>FHeight) or (Rate<>FFPS) then
        raise Exception.Create('Render settings changed during sequence');
      RenderFrame(IncludeTrailingPathDelimiter(Directory)+Format('frame_%.6d.png',[I]),CameraAt(TimeSec));
      Inc(Result);
      if Assigned(FOnProgress) then FOnProgress(Self,Result,N);
    end;
  finally FBusy:=False; end;
end;

procedure TAIMotionRenderer.EncodeMP4(const FFmpegExe, Directory, FileName: string; FrameCount: Integer);
var P: TProcess; I: Integer;
begin
  if FBusy then raise Exception.Create('Renderer busy');
  ValidateSettings;
  if (FrameCount<1) or (FrameCount>100000) then raise Exception.Create('Invalid frame count');
  for I:=0 to FrameCount-1 do
    if not FileExists(IncludeTrailingPathDelimiter(Directory)+Format('frame_%.6d.png',[I])) then
      raise Exception.Create('Missing frame');
  if FileExists(FileName) then raise Exception.Create('Video already exists');
  FBusy:=True; FCancelled:=False;
  try
    P:=TProcess.Create(nil);
    try
      P.Executable:=FFmpegExe;
      P.Parameters.Add('-nostdin'); P.Parameters.Add('-n');
      P.Parameters.Add('-framerate'); P.Parameters.Add(IntToStr(FFPS));
      P.Parameters.Add('-start_number'); P.Parameters.Add('0');
      P.Parameters.Add('-i'); P.Parameters.Add(IncludeTrailingPathDelimiter(ExpandFileName(Directory))+'frame_%06d.png');
      P.Parameters.Add('-frames:v'); P.Parameters.Add(IntToStr(FrameCount));
      P.Parameters.Add('-vf'); P.Parameters.Add('pad=ceil(iw/2)*2:ceil(ih/2)*2');
      P.Parameters.Add('-c:v'); P.Parameters.Add('libx264');
      P.Parameters.Add('-pix_fmt'); P.Parameters.Add('yuv420p');
      P.Parameters.Add(ExpandFileName(FileName));
      P.Options:=[poWaitOnExit];
      P.Execute;
      if (P.ExitStatus<>0) or not FileExists(FileName) then
        raise Exception.CreateFmt('FFmpeg failed (%d)',[P.ExitStatus]);
    finally P.Free; end;
  finally FBusy:=False; end;
end;

procedure TAIMotionRenderer.Cancel;
begin FCancelled:=True; end;

end.

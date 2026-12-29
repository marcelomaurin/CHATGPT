unit aikinect360;
{$mode objfpc}{$H+}
interface
uses Classes, SysUtils, Dynlibs, airgbdscan;
type
  TKinectSyncGet = function(out Data:Pointer; out Stamp:LongWord; Index, Format:LongInt):LongInt; cdecl;
  TKinectSyncStop = procedure; cdecl;
  TAIKinect360=class(TComponent)
  private
    FHandle:TLibHandle;
    FDepth,FVideo:TKinectSyncGet;
    FStop:TKinectSyncStop;
    FOpened:Boolean;
    procedure EnsureLibrary;
  public
    destructor Destroy; override;
    class function DeviceCount:Integer; static;
    function Capture(Index:Integer):TScanFrame;
    procedure Close;
  end;
implementation
class function TAIKinect360.DeviceCount:Integer;
type TInit=function(out Ctx:Pointer; USB:Pointer):LongInt; cdecl;
  TNum=function(Ctx:Pointer):LongInt; cdecl;
  TShutdown=function(Ctx:Pointer):LongInt; cdecl;
var H:TLibHandle; FN:string; Init:TInit; Num:TNum; Shut:TShutdown; Ctx:Pointer;
begin
  FN:=GetEnvironmentVariable('MULTISCAN3D_FREENECT_LIB');
  if FN='' then begin {$ifdef windows}FN:='freenect.dll';{$else}{$ifdef darwin}FN:='libfreenect.dylib';{$else}FN:='libfreenect.so.0.5';{$endif}{$endif} end;
  H:=LoadLibrary(FN);
  if (H=0) and (GetEnvironmentVariable('MULTISCAN3D_FREENECT_LIB')='') then
  begin {$ifdef windows}H:=LoadLibrary('libfreenect.dll');{$else}H:=LoadLibrary('libfreenect.so');{$endif} end;
  if H=0 then raise Exception.Create('Biblioteca freenect nao encontrada; configure MULTISCAN3D_FREENECT_LIB.');
  try
    Pointer(Init):=GetProcedureAddress(H,'freenect_init'); Pointer(Num):=GetProcedureAddress(H,'freenect_num_devices'); Pointer(Shut):=GetProcedureAddress(H,'freenect_shutdown');
    if not Assigned(Init) or not Assigned(Num) or not Assigned(Shut) then raise Exception.Create('API freenect incompativel');
    Ctx:=nil; if Init(Ctx,nil)<>0 then raise Exception.Create('Falha na inicializacao USB');
    try Result:=Num(Ctx); if Result<0 then raise Exception.Create('Falha ao enumerar Kinect'); finally Shut(Ctx); end;
  finally UnloadLibrary(H); end;
end;
procedure TAIKinect360.EnsureLibrary;
var FN:string;
begin
  if FHandle<>0 then Exit;
  FN:=GetEnvironmentVariable('MULTISCAN3D_FREENECT_SYNC_LIB');
  if FN='' then
  begin
    {$ifdef windows}FN:='freenect_sync.dll';{$else}{$ifdef darwin}FN:='libfreenect_sync.dylib';{$else}FN:='libfreenect_sync.so.0.5';{$endif}{$endif}
  end;
  FHandle:=LoadLibrary(FN);
  if FHandle=0 then
  begin
    if GetEnvironmentVariable('MULTISCAN3D_FREENECT_SYNC_LIB')='' then
    begin
      {$ifdef windows}FHandle:=LoadLibrary('libfreenect_sync.dll');{$else}FHandle:=LoadLibrary('libfreenect_sync.so');{$endif}
    end;
    if FHandle=0 then raise Exception.Create('libfreenect_sync nao encontrada. Instale driver/biblioteca compativel e configure MULTISCAN3D_FREENECT_SYNC_LIB.');
  end;
  Pointer(FDepth):=GetProcedureAddress(FHandle,'freenect_sync_get_depth');
  Pointer(FVideo):=GetProcedureAddress(FHandle,'freenect_sync_get_video');
  Pointer(FStop):=GetProcedureAddress(FHandle,'freenect_sync_stop');
  if not Assigned(FDepth) or not Assigned(FVideo) or not Assigned(FStop) then
  begin UnloadLibrary(FHandle); FHandle:=0; raise Exception.Create('API libfreenect_sync incompativel'); end;
end;
function TAIKinect360.Capture(Index:Integer):TScanFrame;
var P:Pointer; D,V:LongWord; I:Integer;
begin
  if (Index<0) or (Index>15) then raise Exception.Create('Indice Kinect invalido');
  EnsureLibrary; FOpened:=True; Result:=TScanFrame.Create(640,480);
  try
    for I:=0 to 4 do begin
      P:=nil; if (FDepth(P,D,Index,4)<>0) or (P=nil) then raise Exception.Create('Falha na profundidade registrada do Kinect');
      Move(P^,Result.Depth[0],640*480*2);
      P:=nil; if (FVideo(P,V,Index,0)<>0) or (P=nil) then raise Exception.Create('Falha na cor RGB do Kinect');
      Move(P^,Result.Color[0],640*480*3);
      if Abs(Int64(LongInt(D-V)))<=75 then begin
        Result.DepthStamp:=D; Result.ColorStamp:=V; Result.StampMS:=GetTickCount64; Exit;
      end;
    end;
    raise Exception.Create('RGB e profundidade nao sincronizados');
  except Result.Free; raise; end;
end;
procedure TAIKinect360.Close;
begin if FOpened and Assigned(FStop) then FStop(); FOpened:=False;
  if FHandle<>0 then UnloadLibrary(FHandle); FHandle:=0; FDepth:=nil; FVideo:=nil; FStop:=nil;
end;
destructor TAIKinect360.Destroy;
begin Close; inherited Destroy; end;
end.
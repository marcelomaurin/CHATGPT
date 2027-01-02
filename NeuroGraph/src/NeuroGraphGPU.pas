unit NeuroGraphGPU;
{$mode objfpc}{$H+}
interface
uses SysUtils, Dynlibs, NeuroGraphOpenGL;

type
  { A single training thread owns both queues and all device storage.
    Keep activations and weights on device until the corresponding backward. }
  TTrainingGPU = class
  private
    GL: TNGOpenGLAccelerator;
    RT, BL: TLibHandle;
    Stream, Handle: array[0..1] of Pointer;
    Ready: Pointer;
    Device: array[0..6] of Pointer;
    Capacity: array[0..6] of SizeUInt;
    Calls: QWord;
    CUDA: Boolean;
    Alloc: function(out P: Pointer; Size: SizeUInt): Integer; cdecl;
    ReleaseMem, StreamFree, Sync, DestroyBL, EventFree: function(P: Pointer): Integer; cdecl;
    NewStream, NewEvent: function(out P: Pointer; Flags: Cardinal): Integer; cdecl;
    NewBL: function(out P: Pointer): Integer; cdecl;
    SetStream, RecordEvent: function(A,B: Pointer): Integer; cdecl;
    WaitEvent: function(S,E: Pointer; Flags: Cardinal): Integer; cdecl;
    CopyAsync: function(D,S: Pointer; Bytes: SizeUInt; Kind: Integer; Queue: Pointer): Integer; cdecl;
    Gemm: function(H: Pointer; TA,TB,M,N,K: Integer; Alpha,A: Pointer; LDA: Integer;
      B: Pointer; LDB: Integer; Beta,C: Pointer; LDC: Integer): Integer; cdecl;
    function StartCUDA: Boolean;
    procedure StopCUDA;
    procedure Need(I: Integer; Count: SizeUInt);
    procedure Upload(I: Integer; const X: array of Single; Count: SizeUInt);
    procedure Download(I,Q: Integer; var X: array of Single; Count: SizeUInt);
    function GetCalls: QWord;
    function GetAvailable: Boolean;
  public
    destructor Destroy; override;
    procedure Initialize;
    function SummaryText: string;
    property Dispatches: QWord read GetCalls;
    property Available: Boolean read GetAvailable;
    procedure Forward(L: Integer; const A,W: array of Single; var Y: array of Single;
      Rows,Inputs,Outputs: Integer; Add: Boolean; Scale: Single);
    procedure Backward(L: Integer; const A,W,D: array of Single; var DW,DX: array of Single;
      Rows,Inputs,Outputs: Integer; Scale: Single);
  end;

implementation

procedure Check(Code: Integer);
begin
  if Code<>0 then raise Exception.CreateFmt('CUDA/cuBLAS status %d. Lote interrompido antes do AdamW.',[Code]);
end;

function TTrainingGPU.StartCUDA: Boolean;
var I,V: Integer; S: string;
begin
  Result:=False;
  if SizeOf(Pointer)<>8 then Exit;
  for V:=12 downto 11 do
  begin
    S:=IntToStr(V);
    {$ifdef windows}
    if V=12 then RT:=LoadLibrary('cudart64_12.dll')
    else RT:=LoadLibrary('cudart64_110.dll');
    if RT<>0 then BL:=LoadLibrary('cublas64_'+S+'.dll');
    {$else}
    if V=12 then RT:=LoadLibrary('libcudart.so.12')
    else RT:=LoadLibrary('libcudart.so.11.0');
    if RT<>0 then BL:=LoadLibrary('libcublas.so.'+S);
    {$endif}
    if (RT<>0) and (BL<>0) then Break;
    StopCUDA;
  end;
  if BL=0 then Exit;
  Pointer(Alloc):=GetProcedureAddress(RT,'cudaMalloc');
  Pointer(ReleaseMem):=GetProcedureAddress(RT,'cudaFree');
  Pointer(NewStream):=GetProcedureAddress(RT,'cudaStreamCreateWithFlags');
  Pointer(StreamFree):=GetProcedureAddress(RT,'cudaStreamDestroy');
  Pointer(Sync):=GetProcedureAddress(RT,'cudaStreamSynchronize');
  Pointer(CopyAsync):=GetProcedureAddress(RT,'cudaMemcpyAsync');
  Pointer(NewEvent):=GetProcedureAddress(RT,'cudaEventCreateWithFlags');
  Pointer(RecordEvent):=GetProcedureAddress(RT,'cudaEventRecord');
  Pointer(WaitEvent):=GetProcedureAddress(RT,'cudaStreamWaitEvent');
  Pointer(EventFree):=GetProcedureAddress(RT,'cudaEventDestroy');
  Pointer(NewBL):=GetProcedureAddress(BL,'cublasCreate_v2');
  Pointer(DestroyBL):=GetProcedureAddress(BL,'cublasDestroy_v2');
  Pointer(SetStream):=GetProcedureAddress(BL,'cublasSetStream_v2');
  Pointer(Gemm):=GetProcedureAddress(BL,'cublasSgemm_v2');
  if not (Assigned(Alloc) and Assigned(ReleaseMem) and Assigned(NewStream) and
    Assigned(StreamFree) and Assigned(Sync) and Assigned(CopyAsync) and
    Assigned(NewEvent) and Assigned(RecordEvent) and Assigned(WaitEvent) and
    Assigned(EventFree) and Assigned(NewBL) and Assigned(DestroyBL) and
    Assigned(SetStream) and Assigned(Gemm)) then Exit;
  for I:=0 to 1 do
  begin
    if NewStream(Stream[I],1)<>0 then Exit;
    if NewBL(Handle[I])<>0 then Exit;
    if SetStream(Handle[I],Stream[I])<>0 then Exit;
  end;
  Result:=NewEvent(Ready,2)=0;
end;

procedure TTrainingGPU.StopCUDA;
var I: Integer;
begin
  for I:=0 to 1 do if Stream[I]<>nil then Sync(Stream[I]);
  for I:=0 to High(Device) do if Device[I]<>nil then ReleaseMem(Device[I]);
  if Ready<>nil then EventFree(Ready);
  for I:=0 to 1 do begin
    if Handle[I]<>nil then DestroyBL(Handle[I]);
    if Stream[I]<>nil then StreamFree(Stream[I]);
  end;
  FillChar(Device,SizeOf(Device),0);
  FillChar(Capacity,SizeOf(Capacity),0);
  FillChar(Stream,SizeOf(Stream),0);
  FillChar(Handle,SizeOf(Handle),0);
  Ready:=nil;
  if BL<>0 then UnloadLibrary(BL);
  if RT<>0 then UnloadLibrary(RT);
  BL:=0; RT:=0;
  CUDA:=False;
end;

destructor TTrainingGPU.Destroy;
begin
  StopCUDA;
  GL.Free;
  inherited Destroy;
end;

procedure TTrainingGPU.Initialize;
begin
  if not SameText(GetEnvironmentVariable('NEUROGRAPH_GPU'),'opengl') then
    CUDA:=StartCUDA;
  if CUDA then Exit;
  StopCUDA;
  GL:=TNGOpenGLAccelerator.Create;
  GL.Initialize;
end;

function TTrainingGPU.GetAvailable: Boolean;
begin
  Result:=CUDA or (Assigned(GL) and GL.Available);
end;

function TTrainingGPU.GetCalls: QWord;
begin
  if CUDA then Result:=Calls else Result:=GL.Dispatches;
end;

function TTrainingGPU.SummaryText: string;
begin
  if CUDA then Result:='CUDA cuBLAS FP32 (2 streams)' else Result:=GL.SummaryText;
end;

procedure TTrainingGPU.Need(I: Integer; Count: SizeUInt);
begin
  if Count<=Capacity[I] then Exit;
  if Device[I]<>nil then Check(ReleaseMem(Device[I]));
  Device[I]:=nil;
  Capacity[I]:=0;
  Check(Alloc(Device[I],Count*SizeOf(Single)));
  Capacity[I]:=Count;
end;

procedure TTrainingGPU.Upload(I: Integer; const X: array of Single; Count: SizeUInt);
begin
  if Count>SizeUInt(Length(X)) then raise ERangeError.Create('CUDA input');
  Need(I,Count);
  Check(CopyAsync(Device[I],@X[0],Count*SizeOf(Single),1,Stream[0]));
end;

procedure TTrainingGPU.Download(I,Q: Integer; var X: array of Single; Count: SizeUInt);
begin
  if Count>SizeUInt(Length(X)) then raise ERangeError.Create('CUDA output');
  Check(CopyAsync(@X[0],Device[I],Count*SizeOf(Single),2,Stream[Q]));
end;

procedure TTrainingGPU.Forward(L: Integer; const A,W: array of Single; var Y: array of Single;
  Rows,Inputs,Outputs: Integer; Add: Boolean; Scale: Single);
var Beta: Single; Count: SizeUInt;
begin
  if not CUDA then begin
    if not GL.MatMul(A,W,Y,Rows,Inputs,Outputs,Add,Scale) then raise Exception.Create('OpenGL forward');
    Exit;
  end;
  Count:=SizeUInt(Rows)*Outputs;
  Upload(2*L,A,SizeUInt(Rows)*Inputs);
  Upload(2*L+1,W,SizeUInt(Inputs)*Outputs);
  Beta:=Ord(Add);
  if Add then Upload(4,Y,Count) else Need(4,Count);
  { Row-major Pascal: Y^T = W^T A^T in column-major cuBLAS. }
  Check(Gemm(Handle[0],0,0,Outputs,Rows,Inputs,@Scale,Device[2*L+1],Outputs,
    Device[2*L],Inputs,@Beta,Device[4],Outputs));
  Download(4,0,Y,Count);
  Check(Sync(Stream[0]));
  Inc(Calls);
end;

procedure TTrainingGPU.Backward(L: Integer; const A,W,D: array of Single; var DW,DX: array of Single;
  Rows,Inputs,Outputs: Integer; Scale: Single);
var Zero: Single;
begin
  if not CUDA then begin
    if not GL.MatMulATB(A,D,DW,Rows,Inputs,Outputs,False,Scale) then raise Exception.Create('OpenGL dW');
    if not GL.MatMulABT(D,W,DX,Rows,Outputs,Inputs,False,Scale) then raise Exception.Create('OpenGL dX');
    Exit;
  end;
  Zero:=0;
  Need(5,SizeUInt(Inputs)*Outputs);
  Need(6,SizeUInt(Rows)*Inputs);
  Upload(4,D,SizeUInt(Rows)*Outputs);
  Check(RecordEvent(Ready,Stream[0]));
  Check(WaitEvent(Stream[1],Ready,0));
  { dW = A^T D and dX = D W^T only share read-only inputs. }
  Check(Gemm(Handle[0],0,1,Outputs,Inputs,Rows,@Scale,Device[4],Outputs,
    Device[2*L],Inputs,@Zero,Device[5],Outputs));
  Check(Gemm(Handle[1],1,0,Inputs,Rows,Outputs,@Scale,Device[2*L+1],Outputs,
    Device[4],Outputs,@Zero,Device[6],Inputs));
  Download(6,1,DX,SizeUInt(Rows)*Inputs);
  Download(5,0,DW,SizeUInt(Inputs)*Outputs);
  Check(Sync(Stream[1]));
  Check(Sync(Stream[0]));
  Inc(Calls,2);
end;
end.

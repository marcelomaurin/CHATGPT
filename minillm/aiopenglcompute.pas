unit aiopenglcompute;
{$mode objfpc}{$H+}
interface
uses SysUtils, Math, aicompute;
type
  TGLActivate = function: Boolean of object;
  TGLRelease = procedure of object;
  TGLResolve = function(const Name: PChar): Pointer of object;
  TGLGetIntegerv = procedure(PName: Cardinal; Data: PInteger); {$ifdef windows}stdcall{$else}cdecl{$endif};
  TAIOpenGLCompute = class
  private
    FAvailable: Boolean;
    FMajor,FMinor: Integer;
    FResolve: TGLResolve;
    FMatrixProgram: Cardinal;
    FActivate: TGLActivate;
    FRelease: TGLRelease;
    function ContextMatMul(const A,B: array of Single; Rows, InnerSize, Cols: Integer; out C: TAIFloatVector): Boolean;
  public
    function Initialize(const Resolve: TGLResolve): Boolean;
    function CompileProgram(const Source: AnsiString): Cardinal;
    procedure DeleteProgram(ProgramID: Cardinal);
    function SelfTest: Boolean;
    function AttachTo(Compute: TAICompute; const ShaderSource: AnsiString): Boolean;
    procedure DetachFrom(Compute: TAICompute);
    procedure SetContextCallbacks(Activate: TGLActivate; Release: TGLRelease);
    property MatrixProgram: Cardinal read FMatrixProgram write FMatrixProgram;
    function MatMul(const A,B: array of Single; Rows, InnerSize, Cols: Integer; out C: TAIFloatVector): Boolean;
    property Available: Boolean read FAvailable;
    property Major: Integer read FMajor;
    property Minor: Integer read FMinor;
  end;
implementation
function TAIOpenGLCompute.Initialize(const Resolve: TGLResolve): Boolean;
const
  Required: array[0..21] of PChar = (
    'glCreateShader','glShaderSource','glCompileShader','glGetShaderiv',
    'glGetShaderInfoLog','glDeleteShader','glCreateProgram','glAttachShader',
    'glLinkProgram','glGetProgramiv','glGetProgramInfoLog','glDeleteProgram',
    'glUseProgram','glGenBuffers','glBindBuffer','glBufferData',
    'glBindBufferBase','glDeleteBuffers','glDispatchCompute','glMemoryBarrier',
    'glGetBufferSubData','glUniform1ui');
var GetInt: TGLGetIntegerv; I: Integer;
begin
  FResolve:=Resolve;
  Result:=False; FAvailable:=False; FMajor:=0; FMinor:=0;
  if not Assigned(Resolve) then Exit;
  Pointer(GetInt):=Resolve('glGetIntegerv');
  if not Assigned(GetInt) then Exit;
  GetInt($821B,@FMajor); GetInt($821C,@FMinor);
  if (FMajor<4) or ((FMajor=4) and (FMinor<3)) then Exit;
  for I:=Low(Required) to High(Required) do
    if Resolve(Required[I])=nil then Exit;
  if Resolve('glGetUniformLocation')=nil then Exit;
  FAvailable:=True; Result:=True;
end;

type
  TCreateShader = function(Kind: Cardinal): Cardinal; {$ifdef windows}stdcall{$else}cdecl{$endif};
  TCreateProgram = function: Cardinal; {$ifdef windows}stdcall{$else}cdecl{$endif};
  TShaderSource = procedure(Shader: Cardinal; Count: Integer; Strings: PPChar; Lengths: PInteger); {$ifdef windows}stdcall{$else}cdecl{$endif};
  TGLObjectProc = procedure(ID: Cardinal); {$ifdef windows}stdcall{$else}cdecl{$endif};
  TAttachShader = procedure(ProgramID, Shader: Cardinal); {$ifdef windows}stdcall{$else}cdecl{$endif};
  TGetObject = procedure(ID, Param: Cardinal; Value: PInteger); {$ifdef windows}stdcall{$else}cdecl{$endif};
  TGetLog = procedure(ID: Cardinal; Size: Integer; Written: PInteger; Log: PChar); {$ifdef windows}stdcall{$else}cdecl{$endif};

function TAIOpenGLCompute.CompileProgram(const Source: AnsiString): Cardinal;
var CreateShader: TCreateShader; CreateProg: TCreateProgram;
    SetSource: TShaderSource; Compile, Link, DeleteShader: TGLObjectProc;
    Attach: TAttachShader; GetShader, GetProgram: TGetObject;
    ShaderLog, ProgramLog: TGetLog;
    Shader, Prog: Cardinal; Status, N, Written: Integer; P: PChar; Log: AnsiString;
  procedure Check(ID: Cardinal; Getter: TGetObject; Logger: TGetLog; Param: Cardinal);
  begin
    Getter(ID,Param,@Status);
    if Status<>0 then Exit;
    Getter(ID,$8B84,@N);
    N:=Max(1,Min(N,65536)); SetLength(Log,N);
    Written:=0; Logger(ID,N,@Written,PChar(Log));
    SetLength(Log,Max(0,Min(Written,N)));
    raise Exception.Create('OpenGL compute: '+Log);
  end;
begin
  if not FAvailable then raise Exception.Create('OpenGL compute unavailable');
  Pointer(CreateShader):=FResolve('glCreateShader');
  Pointer(CreateProg):=FResolve('glCreateProgram');
  Pointer(SetSource):=FResolve('glShaderSource');
  Pointer(Compile):=FResolve('glCompileShader');
  Pointer(Link):=FResolve('glLinkProgram');
  Pointer(DeleteShader):=FResolve('glDeleteShader');
  Pointer(Attach):=FResolve('glAttachShader');
  Pointer(GetShader):=FResolve('glGetShaderiv');
  Pointer(GetProgram):=FResolve('glGetProgramiv');
  Pointer(ShaderLog):=FResolve('glGetShaderInfoLog');
  Pointer(ProgramLog):=FResolve('glGetProgramInfoLog');
  Shader:=CreateShader($91B9);
  if Shader=0 then raise Exception.Create('Cannot create compute shader');
  try
    P:=PChar(Source); N:=Length(Source);
    SetSource(Shader,1,@P,@N); Compile(Shader);
    Check(Shader,GetShader,ShaderLog,$8B81);
    Prog:=CreateProg();
    if Prog=0 then raise Exception.Create('Cannot create compute program');
    try
      Attach(Prog,Shader); Link(Prog);
      Check(Prog,GetProgram,ProgramLog,$8B82);
      Result:=Prog;
    except
      DeleteProgram(Prog); raise;
    end;
  finally DeleteShader(Shader); end;
end;

procedure TAIOpenGLCompute.DeleteProgram(ProgramID: Cardinal);
var DeleteProc: TGLObjectProc;
begin
  if ProgramID=0 then Exit;
  if not Assigned(FResolve) then Exit;
  Pointer(DeleteProc):=FResolve('glDeleteProgram');
  if Assigned(DeleteProc) then DeleteProc(ProgramID);
end;


type
  TBuffers = procedure(N: Integer; IDs: PCardinal); {$ifdef windows}stdcall{$else}cdecl{$endif};
  TBind = procedure(Target, ID: Cardinal); {$ifdef windows}stdcall{$else}cdecl{$endif};
  TData = procedure(Target: Cardinal; Size: PtrInt; Data: Pointer; Usage: Cardinal); {$ifdef windows}stdcall{$else}cdecl{$endif};
  TBase = procedure(Target, Index, ID: Cardinal); {$ifdef windows}stdcall{$else}cdecl{$endif};
  TLocation = function(ProgramID: Cardinal; Name: PChar): Integer; {$ifdef windows}stdcall{$else}cdecl{$endif};
  TUniform = procedure(Location: Integer; Value: Cardinal); {$ifdef windows}stdcall{$else}cdecl{$endif};
  TDispatch = procedure(X,Y,Z: Cardinal); {$ifdef windows}stdcall{$else}cdecl{$endif};
  TRead = procedure(Target: Cardinal; Offset,Size: PtrInt; Data: Pointer); {$ifdef windows}stdcall{$else}cdecl{$endif};
  TError = function: Cardinal; {$ifdef windows}stdcall{$else}cdecl{$endif};

function TAIOpenGLCompute.MatMul(const A,B: array of Single; Rows, InnerSize, Cols: Integer; out C: TAIFloatVector): Boolean;
const SSBO=$90D2;
var Gen,Del: TBuffers; Bind: TBind; Data: TData; Base: TBase;
    Use,Barrier: TGLObjectProc; Location: TLocation; Uniform: TUniform;
    Dispatch: TDispatch; ReadBuffer: TRead; GetError: TError;
    IDs: array[0..2] of Cardinal; I,L: Integer;
begin
  Result:=False; C:=nil;
  if not FAvailable or (FMatrixProgram=0) then Exit;
  if (Rows<1) or (InnerSize<1) or (Cols<1) then Exit;
  if (Int64(Rows)*InnerSize<>Length(A)) or (Int64(InnerSize)*Cols<>Length(B)) or
     (Int64(Rows)*Cols>High(Integer) div SizeOf(Single)) then Exit;
  Pointer(Gen):=FResolve('glGenBuffers'); Pointer(Del):=FResolve('glDeleteBuffers');
  Pointer(Bind):=FResolve('glBindBuffer'); Pointer(Data):=FResolve('glBufferData');
  Pointer(Base):=FResolve('glBindBufferBase'); Pointer(Use):=FResolve('glUseProgram');
  Pointer(Barrier):=FResolve('glMemoryBarrier'); Pointer(Location):=FResolve('glGetUniformLocation');
  Pointer(Uniform):=FResolve('glUniform1ui'); Pointer(Dispatch):=FResolve('glDispatchCompute');
  Pointer(ReadBuffer):=FResolve('glGetBufferSubData'); Pointer(GetError):=FResolve('glGetError');
  if not Assigned(GetError) then Exit;
  FillChar(IDs,SizeOf(IDs),0);
  Gen(3,@IDs[0]);
  try
    if (IDs[0]=0) or (IDs[1]=0) or (IDs[2]=0) then Exit;
    Bind(SSBO,IDs[0]); Data(SSBO,PtrInt(Length(A))*SizeOf(Single),@A[0],$88E4);
    Bind(SSBO,IDs[1]); Data(SSBO,PtrInt(Length(B))*SizeOf(Single),@B[0],$88E4);
    Bind(SSBO,IDs[2]); Data(SSBO,PtrInt(Rows)*Cols*SizeOf(Single),nil,$88E9);
    for I:=0 to 2 do Base(SSBO,I,IDs[I]);
    Use(FMatrixProgram);
    L:=Location(FMatrixProgram,'rows'); if L<0 then Exit; Uniform(L,Rows);
    L:=Location(FMatrixProgram,'innerSize'); if L<0 then Exit; Uniform(L,InnerSize);
    L:=Location(FMatrixProgram,'cols'); if L<0 then Exit; Uniform(L,Cols);
    Dispatch((Cardinal(Cols)+15) div 16,(Cardinal(Rows)+15) div 16,1);
    Barrier($2200);
    SetLength(C,Rows*Cols);
    Bind(SSBO,IDs[2]); ReadBuffer(SSBO,0,PtrInt(Length(C))*SizeOf(Single),@C[0]);
    Result:=GetError()=0;
    if not Result then C:=nil;
  finally
    Use(0);
    for I:=0 to 2 do Base(SSBO,I,0);
    Bind(SSBO,0); Del(3,@IDs[0]);
  end;
end;


function TAIOpenGLCompute.SelfTest: Boolean;
const A: array[0..5] of Single=(1,2,3,4,5,6);
      B: array[0..5] of Single=(7,8,9,10,11,12);
var CPU: TAICompute; Expected,Actual: TAIFloatVector; I: Integer;
begin
  Result:=False;
  CPU:=TAICompute.Create;
  try
    Expected:=CPU.MatMul(A,B,2,3,2);
    if not MatMul(A,B,2,3,2,Actual) then Exit;
    if Length(Actual)<>Length(Expected) then Exit;
    for I:=0 to High(Expected) do
      if IsNan(Actual[I]) or IsInfinite(Actual[I]) or
         (Abs(Actual[I]-Expected[I])>1E-4*Max(1.0,Abs(Expected[I]))) then Exit;
    Result:=True;
  finally CPU.Free; end;
end;


function TAIOpenGLCompute.AttachTo(Compute: TAICompute; const ShaderSource: AnsiString): Boolean;
begin
  Result:=False;
  if (Compute=nil) or not FAvailable or (FMatrixProgram<>0) then Exit;
  try
    FMatrixProgram:=CompileProgram(ShaderSource);
    if SelfTest then
    begin
      Compute.OpenGL:=@ContextMatMul;
      Result:=True;
    end;
  finally
    if not Result then
    begin
      DeleteProgram(FMatrixProgram);
      FMatrixProgram:=0;
    end;
  end;
end;

procedure TAIOpenGLCompute.DetachFrom(Compute: TAICompute);
var Backend: TAIMatMulBackend;
begin
  Backend:=@ContextMatMul;
  if Compute<>nil then
    if (TMethod(Compute.OpenGL).Data=TMethod(Backend).Data) and
       (TMethod(Compute.OpenGL).Code=TMethod(Backend).Code) then
      Compute.OpenGL:=nil;
  DeleteProgram(FMatrixProgram);
  FMatrixProgram:=0;
end;

procedure TAIOpenGLCompute.SetContextCallbacks(Activate: TGLActivate; Release: TGLRelease);
begin
  FActivate:=Activate;
  FRelease:=Release;
end;

function TAIOpenGLCompute.ContextMatMul(const A,B: array of Single; Rows, InnerSize, Cols: Integer; out C: TAIFloatVector): Boolean;
begin
  Result:=False;
  C:=nil;
  if Assigned(FActivate) then
    if not FActivate() then Exit;
  try
    Result:=MatMul(A,B,Rows,InnerSize,Cols,C);
  finally
    if Assigned(FRelease) then FRelease();
  end;
end;
end.

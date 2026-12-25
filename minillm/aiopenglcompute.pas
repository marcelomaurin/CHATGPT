unit aiopenglcompute;
{$mode objfpc}{$H+}
interface
uses SysUtils, Math;
type
  TGLResolve = function(const Name: PChar): Pointer of object;
  TGLGetIntegerv = procedure(PName: Cardinal; Data: PInteger); {$ifdef windows}stdcall{$else}cdecl{$endif};
  TAIOpenGLCompute = class
  private
    FAvailable: Boolean;
    FMajor,FMinor: Integer;
    FResolve: TGLResolve;
  public
    function Initialize(const Resolve: TGLResolve): Boolean;
    function CompileProgram(const Source: AnsiString): Cardinal;
    procedure DeleteProgram(ProgramID: Cardinal);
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

end.

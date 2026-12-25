unit aiopenglcompute;
{$mode objfpc}{$H+}
interface
uses SysUtils;
type
  TGLResolve = function(const Name: PChar): Pointer of object;
  TGLGetIntegerv = procedure(PName: Cardinal; Data: PInteger); {$ifdef windows}stdcall{$else}cdecl{$endif};
  TAIOpenGLCompute = class
  private
    FAvailable: Boolean;
    FMajor,FMinor: Integer;
  public
    function Initialize(const Resolve: TGLResolve): Boolean;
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
end.

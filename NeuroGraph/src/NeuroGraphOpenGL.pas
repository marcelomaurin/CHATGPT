unit NeuroGraphOpenGL;

{$mode objfpc}{$H+}
{$codepage utf8}

{ ============================================================================
  NeuroGraphOpenGL — Acelerador GPU via OpenGL 4.3+ Compute Shaders (SSBO)
  100% Free Pascal Nativo (usa apenas opengl32.dll/gdi32.dll/user32.dll no Windows).

  Permite usar qualquer placa gráfica compatível com OpenGL 4.3+ (NVIDIA, AMD,
  Intel — ex.: GeForce GT 730) para acelerar operações matriciais densas do
  treinamento do NeuroGraph (forward/backward de camadas ocultas e projeção de
  saída) sem depender de CUDA ou bibliotecas externas.

  Em ambientes sem GPU ou sem OpenGL 4.3+, faz fallback limpo para CPU.
  ============================================================================ }

interface

uses
  Classes, SysUtils, Math{$IFDEF MSWINDOWS}, Windows{$ENDIF};

type
  TNGGLSingleArray = array of Single;

  TNGOpenGLAccelerator = class
  private
    FAvailable: Boolean;
    FGPUVendor: string;
    FGPURenderer: string;
    FGLVersion: string;
    FLastError: string;
    FInitialized: Boolean;
    FDispatches: QWord;

    {$IFDEF MSWINDOWS}
    FHWnd: HWND;
    FHDC: HDC;
    FHRC: HGLRC;
    FProgMatMul: Cardinal;      // C = A[M,K] * B[K,N]  (+ opcional C_out += C)
    FProgMatMulATB: Cardinal;   // C = A^T[K,M] * B[K,N]  (A armazenada [K,M], B [K,N] -> C [M,N])
    FProgMatMulABT: Cardinal;   // C = A[M,K] * B^T[N,K]  (A [M,K], B [N,K] -> C [M,N])
    FLocMM_M, FLocMM_K, FLocMM_N, FLocMM_Accum, FLocMM_Scale: LongInt;
    FLocATB_K, FLocATB_M, FLocATB_N, FLocATB_Accum, FLocATB_Scale: LongInt;
    FLocABT_M, FLocABT_K, FLocABT_N, FLocABT_Accum, FLocABT_Scale: LongInt;
    FBufA, FBufB, FBufC: Cardinal;
    FCapA, FCapB, FCapC: SizeUInt;
    function LoadGLFunctions: Boolean;
    function CompileComputeProgram(const ASrc: AnsiString; out AProg: Cardinal): Boolean;
    procedure EnsureBufferCapacity(ABuf: Cardinal; var ACap: SizeUInt; ANeedBytes: SizeUInt);
    {$ENDIF}
  public
    constructor Create;
    destructor Destroy; override;

    function Initialize: Boolean;
    procedure Shutdown;

    { C[M, N] := A[M, K] * B[K, N]  (se AAccumulate=True, soma em C existente) }
    function MatMul(const A, B: array of Single; var C: array of Single;
      M, K, N: Integer; AAccumulate: Boolean = False; AScale: Single = 1.0): Boolean;

    { C[M, N] := A^T * B, onde A tem shape [K, M] e B tem shape [K, N] }
    function MatMulATB(const A, B: array of Single; var C: array of Single;
      K, M, N: Integer; AAccumulate: Boolean = False; AScale: Single = 1.0): Boolean;

    { C[M, N] := A * B^T, onde A tem shape [M, K] e B tem shape [N, K] }
    function MatMulABT(const A, B: array of Single; var C: array of Single;
      M, K, N: Integer; AAccumulate: Boolean = False; AScale: Single = 1.0): Boolean;

    { Auto-teste de precisão e velocidade GPU OpenGL vs CPU }
    function RunSelfTest(out AMaxErr: Single; out AGPUMs, ACPUMs: Double): Boolean;

    function SummaryText: string;

    property Available: Boolean read FAvailable;
    property GPUVendor: string read FGPUVendor;
    property GPURenderer: string read FGPURenderer;
    property GLVersion: string read FGLVersion;
    property LastError: string read FLastError;
    property Dispatches: QWord read FDispatches;
  end;

implementation

{$IFDEF MSWINDOWS}
const
  GL_VENDOR                   = $1F00;
  GL_RENDERER                 = $1F01;
  GL_VERSION                  = $1F02;
  GL_COMPUTE_SHADER           = $91B9;
  GL_COMPILE_STATUS           = $8B81;
  GL_LINK_STATUS              = $8B82;
  GL_SHADER_STORAGE_BUFFER    = $90D2;
  GL_DYNAMIC_DRAW             = $88E8;
  GL_SHADER_STORAGE_BARRIER_BIT = $00002000;

type
  TGLuint = Cardinal;
  TGLint = LongInt;
  TGLenum = Cardinal;
  TGLsizei = LongInt;
  TGLsizeiptr = PtrInt;
  TGLintptr = PtrInt;
  TGLbitfield = Cardinal;
  PGLchar = PAnsiChar;
  PPGLchar = ^PGLchar;
  PGLint = ^TGLint;
  PGLsizei = ^TGLsizei;

  TglGetString = function(name: TGLenum): PAnsiChar; stdcall;
  TglFinish = procedure; stdcall;
  TglCreateShader = function(shaderType: TGLenum): TGLuint; stdcall;
  TglShaderSource = procedure(shader: TGLuint; count: TGLsizei; const str: PPGLchar; const len: PGLint); stdcall;
  TglCompileShader = procedure(shader: TGLuint); stdcall;
  TglGetShaderiv = procedure(shader: TGLuint; pname: TGLenum; params: PGLint); stdcall;
  TglGetShaderInfoLog = procedure(shader: TGLuint; maxLength: TGLsizei; length: PGLsizei; infoLog: PGLchar); stdcall;
  TglDeleteShader = procedure(shader: TGLuint); stdcall;
  TglCreateProgram = function: TGLuint; stdcall;
  TglAttachShader = procedure(prog, shader: TGLuint); stdcall;
  TglLinkProgram = procedure(prog: TGLuint); stdcall;
  TglGetProgramiv = procedure(prog: TGLuint; pname: TGLenum; params: PGLint); stdcall;
  TglGetProgramInfoLog = procedure(prog: TGLuint; maxLength: TGLsizei; length: PGLsizei; infoLog: PGLchar); stdcall;
  TglUseProgram = procedure(prog: TGLuint); stdcall;
  TglDeleteProgram = procedure(prog: TGLuint); stdcall;
  TglGenBuffers = procedure(n: TGLsizei; buffers: PCardinal); stdcall;
  TglDeleteBuffers = procedure(n: TGLsizei; const buffers: PCardinal); stdcall;
  TglBindBuffer = procedure(target: TGLenum; buffer: TGLuint); stdcall;
  TglBufferData = procedure(target: TGLenum; size: TGLsizeiptr; const data: Pointer; usage: TGLenum); stdcall;
  TglBufferSubData = procedure(target: TGLenum; offset: TGLintptr; size: TGLsizeiptr; const data: Pointer); stdcall;
  TglGetBufferSubData = procedure(target: TGLenum; offset: TGLintptr; size: TGLsizeiptr; data: Pointer); stdcall;
  TglBindBufferBase = procedure(target: TGLenum; index: TGLuint; buffer: TGLuint); stdcall;
  TglDispatchCompute = procedure(num_groups_x, num_groups_y, num_groups_z: TGLuint); stdcall;
  TglMemoryBarrier = procedure(barriers: TGLbitfield); stdcall;
  TglGetUniformLocation = function(prog: TGLuint; const name: PGLchar): TGLint; stdcall;
  TglUniform1i = procedure(location: TGLint; v0: TGLint); stdcall;
  TglUniform1f = procedure(location: TGLint; v0: Single); stdcall;

  TwglCreateContext = function(dc: HDC): HGLRC; stdcall;
  TwglMakeCurrent = function(dc: HDC; rc: HGLRC): BOOL; stdcall;
  TwglGetCurrentContext = function: HGLRC; stdcall;
  TwglDeleteContext = function(rc: HGLRC): BOOL; stdcall;
  TwglGetProcAddress = function(name: PAnsiChar): Pointer; stdcall;

var
  GLLib: HMODULE = 0;
  p_wglCreateContext: TwglCreateContext = nil;
  p_wglMakeCurrent: TwglMakeCurrent = nil;
  p_wglGetCurrentContext: TwglGetCurrentContext = nil;
  p_wglDeleteContext: TwglDeleteContext = nil;
  p_wglGetProcAddress: TwglGetProcAddress = nil;
  p_glGetString: TglGetString = nil;
  p_glFinish: TglFinish = nil;
  p_glCreateShader: TglCreateShader = nil;
  p_glShaderSource: TglShaderSource = nil;
  p_glCompileShader: TglCompileShader = nil;
  p_glGetShaderiv: TglGetShaderiv = nil;
  p_glGetShaderInfoLog: TglGetShaderInfoLog = nil;
  p_glDeleteShader: TglDeleteShader = nil;
  p_glCreateProgram: TglCreateProgram = nil;
  p_glAttachShader: TglAttachShader = nil;
  p_glLinkProgram: TglLinkProgram = nil;
  p_glGetProgramiv: TglGetProgramiv = nil;
  p_glGetProgramInfoLog: TglGetProgramInfoLog = nil;
  p_glUseProgram: TglUseProgram = nil;
  p_glDeleteProgram: TglDeleteProgram = nil;
  p_glGenBuffers: TglGenBuffers = nil;
  p_glDeleteBuffers: TglDeleteBuffers = nil;
  p_glBindBuffer: TglBindBuffer = nil;
  p_glBufferData: TglBufferData = nil;
  p_glBufferSubData: TglBufferSubData = nil;
  p_glGetBufferSubData: TglGetBufferSubData = nil;
  p_glBindBufferBase: TglBindBufferBase = nil;
  p_glDispatchCompute: TglDispatchCompute = nil;
  p_glMemoryBarrier: TglMemoryBarrier = nil;
  p_glGetUniformLocation: TglGetUniformLocation = nil;
  p_glUniform1i: TglUniform1i = nil;
  p_glUniform1f: TglUniform1f = nil;

const
  SHADER_MATMUL_SRC: AnsiString =
    '#version 430 core' + #10 +
    'layout(local_size_x = 16, local_size_y = 16) in;' + #10 +
    'layout(std430, binding = 0) readonly buffer BufA { float A[]; };' + #10 +
    'layout(std430, binding = 1) readonly buffer BufB { float B[]; };' + #10 +
    'layout(std430, binding = 2) buffer BufC { float C[]; };' + #10 +
    'uniform int uM;' + #10 +
    'uniform int uK;' + #10 +
    'uniform int uN;' + #10 +
    'uniform int uAccum;' + #10 +
    'uniform float uScale;' + #10 +
    'shared float tileA[16][16];' + #10 +
    'shared float tileB[16][16];' + #10 +
    'void main() {' + #10 +
    '  int lx = int(gl_LocalInvocationID.x);' + #10 +
    '  int ly = int(gl_LocalInvocationID.y);' + #10 +
    '  int col = int(gl_GlobalInvocationID.x);' + #10 +
    '  int row = int(gl_GlobalInvocationID.y);' + #10 +
    '  float acc = 0.0;' + #10 +
    '  int numTiles = (uK + 15) / 16;' + #10 +
    '  for (int t = 0; t < numTiles; ++t) {' + #10 +
    '    int aCol = t * 16 + lx;' + #10 +
    '    int bRow = t * 16 + ly;' + #10 +
    '    tileA[ly][lx] = (row < uM && aCol < uK) ? A[row * uK + aCol] : 0.0;' + #10 +
    '    tileB[ly][lx] = (bRow < uK && col < uN) ? B[bRow * uN + col] : 0.0;' + #10 +
    '    barrier();' + #10 +
    '    for (int k = 0; k < 16; ++k) acc += tileA[ly][k] * tileB[k][lx];' + #10 +
    '    barrier();' + #10 +
    '  }' + #10 +
    '  if (row >= uM || col >= uN) return;' + #10 +
    '  acc *= uScale;' + #10 +
    '  int idx = row * uN + col;' + #10 +
    '  if (uAccum != 0) C[idx] += acc; else C[idx] = acc;' + #10 +
    '}' + #10;

  SHADER_MATMUL_ATB_SRC: AnsiString =
    '#version 430 core' + #10 +
    'layout(local_size_x = 16, local_size_y = 16) in;' + #10 +
    'layout(std430, binding = 0) readonly buffer BufA { float A[]; };' + #10 +
    'layout(std430, binding = 1) readonly buffer BufB { float B[]; };' + #10 +
    'layout(std430, binding = 2) buffer BufC { float C[]; };' + #10 +
    'uniform int uK;' + #10 +
    'uniform int uM;' + #10 +
    'uniform int uN;' + #10 +
    'uniform int uAccum;' + #10 +
    'uniform float uScale;' + #10 +
    'shared float tileA[16][16];' + #10 +
    'shared float tileB[16][16];' + #10 +
    'void main() {' + #10 +
    '  int lx = int(gl_LocalInvocationID.x);' + #10 +
    '  int ly = int(gl_LocalInvocationID.y);' + #10 +
    '  int col = int(gl_GlobalInvocationID.x);' + #10 +
    '  int row = int(gl_GlobalInvocationID.y);' + #10 +
    '  float acc = 0.0;' + #10 +
    '  int numTiles = (uK + 15) / 16;' + #10 +
    '  for (int t = 0; t < numTiles; ++t) {' + #10 +
    '    int kA = t * 16 + lx;' + #10 +
    '    int kB = t * 16 + ly;' + #10 +
    '    tileA[ly][lx] = (kA < uK && row < uM) ? A[kA * uM + row] : 0.0;' + #10 +
    '    tileB[ly][lx] = (kB < uK && col < uN) ? B[kB * uN + col] : 0.0;' + #10 +
    '    barrier();' + #10 +
    '    for (int k = 0; k < 16; ++k) acc += tileA[ly][k] * tileB[k][lx];' + #10 +
    '    barrier();' + #10 +
    '  }' + #10 +
    '  if (row >= uM || col >= uN) return;' + #10 +
    '  acc *= uScale;' + #10 +
    '  int idx = row * uN + col;' + #10 +
    '  if (uAccum != 0) C[idx] += acc; else C[idx] = acc;' + #10 +
    '}' + #10;

  SHADER_MATMUL_ABT_SRC: AnsiString =
    '#version 430 core' + #10 +
    'layout(local_size_x = 16, local_size_y = 16) in;' + #10 +
    'layout(std430, binding = 0) readonly buffer BufA { float A[]; };' + #10 +
    'layout(std430, binding = 1) readonly buffer BufB { float B[]; };' + #10 +
    'layout(std430, binding = 2) buffer BufC { float C[]; };' + #10 +
    'uniform int uM;' + #10 +
    'uniform int uK;' + #10 +
    'uniform int uN;' + #10 +
    'uniform int uAccum;' + #10 +
    'uniform float uScale;' + #10 +
    'shared float tileA[16][16];' + #10 +
    'shared float tileB[16][16];' + #10 +
    'void main() {' + #10 +
    '  int lx = int(gl_LocalInvocationID.x);' + #10 +
    '  int ly = int(gl_LocalInvocationID.y);' + #10 +
    '  int col = int(gl_GlobalInvocationID.x);' + #10 +
    '  int row = int(gl_GlobalInvocationID.y);' + #10 +
    '  float acc = 0.0;' + #10 +
    '  int numTiles = (uK + 15) / 16;' + #10 +
    '  for (int t = 0; t < numTiles; ++t) {' + #10 +
    '    int kA = t * 16 + lx;' + #10 +
    '    int kB = t * 16 + ly;' + #10 +
    '    tileA[ly][lx] = (row < uM && kA < uK) ? A[row * uK + kA] : 0.0;' + #10 +
    '    tileB[ly][lx] = (col < uN && kB < uK) ? B[col * uK + kB] : 0.0;' + #10 +
    '    barrier();' + #10 +
    '    for (int k = 0; k < 16; ++k) acc += tileA[ly][k] * tileB[k][lx];' + #10 +
    '    barrier();' + #10 +
    '  }' + #10 +
    '  if (row >= uM || col >= uN) return;' + #10 +
    '  acc *= uScale;' + #10 +
    '  int idx = row * uN + col;' + #10 +
    '  if (uAccum != 0) C[idx] += acc; else C[idx] = acc;' + #10 +
    '}' + #10;
{$ENDIF}

constructor TNGOpenGLAccelerator.Create;
begin
  inherited Create;
  FAvailable := False;
  FInitialized := False;
  FDispatches := 0;
  FGPUVendor := '';
  FGPURenderer := '';
  FGLVersion := '';
  FLastError := '';
  {$IFDEF MSWINDOWS}
  FHWnd := 0;
  FHDC := 0;
  FHRC := 0;
  FProgMatMul := 0;
  FProgMatMulATB := 0;
  FProgMatMulABT := 0;
  FBufA := 0; FBufB := 0; FBufC := 0;
  FCapA := 0; FCapB := 0; FCapC := 0;
  {$ENDIF}
end;

destructor TNGOpenGLAccelerator.Destroy;
begin
  Shutdown;
  inherited Destroy;
end;

{$IFDEF MSWINDOWS}
function TNGOpenGLAccelerator.LoadGLFunctions: Boolean;
  function GetGLProc(const Name: PAnsiChar): Pointer;
  begin
    Result := p_wglGetProcAddress(Name);
    if (Result = nil) or (PtrUInt(Result) <= 3) or (PtrInt(Result) = -1) then
      Result := GetProcAddress(GLLib, Name);
  end;
begin
  Pointer(p_glCreateShader) := GetGLProc('glCreateShader');
  Pointer(p_glShaderSource) := GetGLProc('glShaderSource');
  Pointer(p_glCompileShader) := GetGLProc('glCompileShader');
  Pointer(p_glGetShaderiv) := GetGLProc('glGetShaderiv');
  Pointer(p_glGetShaderInfoLog) := GetGLProc('glGetShaderInfoLog');
  Pointer(p_glDeleteShader) := GetGLProc('glDeleteShader');
  Pointer(p_glCreateProgram) := GetGLProc('glCreateProgram');
  Pointer(p_glAttachShader) := GetGLProc('glAttachShader');
  Pointer(p_glLinkProgram) := GetGLProc('glLinkProgram');
  Pointer(p_glGetProgramiv) := GetGLProc('glGetProgramiv');
  Pointer(p_glGetProgramInfoLog) := GetGLProc('glGetProgramInfoLog');
  Pointer(p_glUseProgram) := GetGLProc('glUseProgram');
  Pointer(p_glDeleteProgram) := GetGLProc('glDeleteProgram');
  Pointer(p_glGenBuffers) := GetGLProc('glGenBuffers');
  Pointer(p_glDeleteBuffers) := GetGLProc('glDeleteBuffers');
  Pointer(p_glBindBuffer) := GetGLProc('glBindBuffer');
  Pointer(p_glBufferData) := GetGLProc('glBufferData');
  Pointer(p_glBufferSubData) := GetGLProc('glBufferSubData');
  Pointer(p_glGetBufferSubData) := GetGLProc('glGetBufferSubData');
  Pointer(p_glBindBufferBase) := GetGLProc('glBindBufferBase');
  Pointer(p_glDispatchCompute) := GetGLProc('glDispatchCompute');
  Pointer(p_glMemoryBarrier) := GetGLProc('glMemoryBarrier');
  Pointer(p_glGetUniformLocation) := GetGLProc('glGetUniformLocation');
  Pointer(p_glUniform1i) := GetGLProc('glUniform1i');
  Pointer(p_glUniform1f) := GetGLProc('glUniform1f');

  Result := Assigned(p_glCreateShader) and Assigned(p_glDispatchCompute) and
            Assigned(p_glBindBufferBase) and Assigned(p_glMemoryBarrier) and
            Assigned(p_glGenBuffers) and Assigned(p_glBufferData) and
            Assigned(p_glBufferSubData) and Assigned(p_glGetBufferSubData) and
            Assigned(p_glCreateProgram) and Assigned(p_glLinkProgram) and
            Assigned(p_glUseProgram) and Assigned(p_glGetUniformLocation) and
            Assigned(p_glUniform1i) and Assigned(p_glUniform1f);
end;

function TNGOpenGLAccelerator.CompileComputeProgram(const ASrc: AnsiString; out AProg: Cardinal): Boolean;
var
  Sh: TGLuint;
  SrcPtr: PGLchar;
  Status, LogLen: TGLint;
  LogBuf: array[0..1023] of AnsiChar;
begin
  Result := False;
  AProg := 0;
  Sh := p_glCreateShader(GL_COMPUTE_SHADER);
  if Sh = 0 then
  begin
    FLastError := 'glCreateShader(GL_COMPUTE_SHADER) retornou 0.';
    Exit;
  end;
  try
    SrcPtr := PGLchar(ASrc);
    p_glShaderSource(Sh, 1, @SrcPtr, nil);
    p_glCompileShader(Sh);
    Status := 0;
    p_glGetShaderiv(Sh, GL_COMPILE_STATUS, @Status);
    if Status = 0 then
    begin
      FillChar(LogBuf[0], SizeOf(LogBuf), 0);
      LogLen := 0;
      if Assigned(p_glGetShaderInfoLog) then
        p_glGetShaderInfoLog(Sh, SizeOf(LogBuf) - 1, @LogLen, @LogBuf[0]);
      FLastError := 'Erro ao compilar Compute Shader GLSL: ' + string(PAnsiChar(@LogBuf[0]));
      Exit;
    end;

    AProg := p_glCreateProgram();
    p_glAttachShader(AProg, Sh);
    p_glLinkProgram(AProg);
    Status := 0;
    p_glGetProgramiv(AProg, GL_LINK_STATUS, @Status);
    if Status = 0 then
    begin
      FillChar(LogBuf[0], SizeOf(LogBuf), 0);
      LogLen := 0;
      if Assigned(p_glGetProgramInfoLog) then
        p_glGetProgramInfoLog(AProg, SizeOf(LogBuf) - 1, @LogLen, @LogBuf[0]);
      FLastError := 'Erro ao linkar Compute Program GLSL: ' + string(PAnsiChar(@LogBuf[0]));
      p_glDeleteProgram(AProg);
      AProg := 0;
      Exit;
    end;
    Result := True;
  finally
    p_glDeleteShader(Sh);
  end;
end;

procedure TNGOpenGLAccelerator.EnsureBufferCapacity(ABuf: Cardinal; var ACap: SizeUInt; ANeedBytes: SizeUInt);
begin
  p_glBindBuffer(GL_SHADER_STORAGE_BUFFER, ABuf);
  if ANeedBytes > ACap then
  begin
    ACap := Max(ANeedBytes, ACap * 2);
    p_glBufferData(GL_SHADER_STORAGE_BUFFER, TGLsizeiptr(ACap), nil, GL_DYNAMIC_DRAW);
  end;
end;
{$ENDIF}

function TNGOpenGLAccelerator.Initialize: Boolean;
{$IFDEF MSWINDOWS}
var
  PFD: TPixelFormatDescriptor;
  PF: Integer;
  S: PAnsiChar;
  Bufs: array[0..2] of Cardinal;
{$ENDIF}
begin
  if FInitialized then Exit(FAvailable);
  FInitialized := True;
  FAvailable := False;

  {$IFDEF MSWINDOWS}
  if GLLib = 0 then
    GLLib := LoadLibrary('opengl32.dll');
  if GLLib = 0 then
  begin
    FLastError := 'opengl32.dll não disponível neste sistema.';
    Exit(False);
  end;

  Pointer(p_wglCreateContext) := GetProcAddress(GLLib, 'wglCreateContext');
  Pointer(p_wglMakeCurrent) := GetProcAddress(GLLib, 'wglMakeCurrent');
  Pointer(p_wglGetCurrentContext) := GetProcAddress(GLLib, 'wglGetCurrentContext');
  Pointer(p_wglDeleteContext) := GetProcAddress(GLLib, 'wglDeleteContext');
  Pointer(p_wglGetProcAddress) := GetProcAddress(GLLib, 'wglGetProcAddress');
  Pointer(p_glGetString) := GetProcAddress(GLLib, 'glGetString');
  Pointer(p_glFinish) := GetProcAddress(GLLib, 'glFinish');

  if (not Assigned(p_wglCreateContext)) or (not Assigned(p_wglMakeCurrent)) or
     (not Assigned(p_wglGetProcAddress)) or (not Assigned(p_glGetString)) then
  begin
    FLastError := 'Funções WGL básicas ausentes em opengl32.dll.';
    Exit(False);
  end;

  FHWnd := CreateWindowExW(0, 'STATIC', 'NeuroGraphGLCompute', 0, 0, 0, 1, 1, 0, 0, 0, nil);
  if FHWnd = 0 then
  begin
    FLastError := 'Falha ao criar janela oculta para contexto OpenGL.';
    Exit(False);
  end;

  FHDC := GetDC(FHWnd);
  if FHDC = 0 then
  begin
    FLastError := 'Falha ao obter DC Win32 para OpenGL.';
    Shutdown;
    Exit(False);
  end;

  FillChar(PFD, SizeOf(PFD), 0);
  PFD.nSize := SizeOf(PFD);
  PFD.nVersion := 1;
  PFD.dwFlags := PFD_DRAW_TO_WINDOW or PFD_SUPPORT_OPENGL or PFD_DOUBLEBUFFER;
  PFD.iPixelType := PFD_TYPE_RGBA;
  PFD.cColorBits := 32;
  PF := ChoosePixelFormat(FHDC, @PFD);
  if (PF = 0) or (not SetPixelFormat(FHDC, PF, @PFD)) then
  begin
    FLastError := 'Falha em SetPixelFormat para contexto OpenGL.';
    Shutdown;
    Exit(False);
  end;

  FHRC := p_wglCreateContext(FHDC);
  if (FHRC = 0) or (not p_wglMakeCurrent(FHDC, FHRC)) then
  begin
    FLastError := 'Falha ao criar/ativar contexto OpenGL (wglCreateContext).';
    Shutdown;
    Exit(False);
  end;

  S := p_glGetString(GL_VENDOR);   if S <> nil then FGPUVendor := string(S);
  S := p_glGetString(GL_RENDERER); if S <> nil then FGPURenderer := string(S);
  S := p_glGetString(GL_VERSION);  if S <> nil then FGLVersion := string(S);

  if not LoadGLFunctions then
  begin
    FLastError := Format('GPU %s (%s) não expõe OpenGL 4.3+ Compute Shaders.', [FGPURenderer, FGLVersion]);
    Shutdown;
    Exit(False);
  end;

  if (not CompileComputeProgram(SHADER_MATMUL_SRC, FProgMatMul)) or
     (not CompileComputeProgram(SHADER_MATMUL_ATB_SRC, FProgMatMulATB)) or
     (not CompileComputeProgram(SHADER_MATMUL_ABT_SRC, FProgMatMulABT)) then
  begin
    Shutdown;
    Exit(False);
  end;

  FillChar(Bufs[0], SizeOf(Bufs), 0);
  p_glGenBuffers(3, @Bufs[0]);
  FBufA := Bufs[0];
  FBufB := Bufs[1];
  FBufC := Bufs[2];

  FLocMM_M := p_glGetUniformLocation(FProgMatMul, 'uM');
  FLocMM_K := p_glGetUniformLocation(FProgMatMul, 'uK');
  FLocMM_N := p_glGetUniformLocation(FProgMatMul, 'uN');
  FLocMM_Accum := p_glGetUniformLocation(FProgMatMul, 'uAccum');
  FLocMM_Scale := p_glGetUniformLocation(FProgMatMul, 'uScale');

  FLocATB_K := p_glGetUniformLocation(FProgMatMulATB, 'uK');
  FLocATB_M := p_glGetUniformLocation(FProgMatMulATB, 'uM');
  FLocATB_N := p_glGetUniformLocation(FProgMatMulATB, 'uN');
  FLocATB_Accum := p_glGetUniformLocation(FProgMatMulATB, 'uAccum');
  FLocATB_Scale := p_glGetUniformLocation(FProgMatMulATB, 'uScale');

  FLocABT_M := p_glGetUniformLocation(FProgMatMulABT, 'uM');
  FLocABT_K := p_glGetUniformLocation(FProgMatMulABT, 'uK');
  FLocABT_N := p_glGetUniformLocation(FProgMatMulABT, 'uN');
  FLocABT_Accum := p_glGetUniformLocation(FProgMatMulABT, 'uAccum');
  FLocABT_Scale := p_glGetUniformLocation(FProgMatMulABT, 'uScale');

  FAvailable := True;
  Result := True;
  {$ELSE}
  FLastError := 'Aceleração OpenGL Compute via WGL disponível apenas no Windows (fallback CPU ativo).';
  Result := False;
  {$ENDIF}
end;

procedure TNGOpenGLAccelerator.Shutdown;
{$IFDEF MSWINDOWS}
var
  Bufs: array[0..2] of Cardinal;
{$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  if (FHRC <> 0) and (FHDC <> 0) and Assigned(p_wglMakeCurrent) then
  begin
    p_wglMakeCurrent(FHDC, FHRC);
    if (FBufA <> 0) and Assigned(p_glDeleteBuffers) then
    begin
      Bufs[0] := FBufA; Bufs[1] := FBufB; Bufs[2] := FBufC;
      p_glDeleteBuffers(3, @Bufs[0]);
      FBufA := 0; FBufB := 0; FBufC := 0;
    end;
    if (FProgMatMul <> 0) and Assigned(p_glDeleteProgram) then begin p_glDeleteProgram(FProgMatMul); FProgMatMul := 0; end;
    if (FProgMatMulATB <> 0) and Assigned(p_glDeleteProgram) then begin p_glDeleteProgram(FProgMatMulATB); FProgMatMulATB := 0; end;
    if (FProgMatMulABT <> 0) and Assigned(p_glDeleteProgram) then begin p_glDeleteProgram(FProgMatMulABT); FProgMatMulABT := 0; end;
    p_wglMakeCurrent(0, 0);
  end;
  if (FHRC <> 0) and Assigned(p_wglDeleteContext) then begin p_wglDeleteContext(FHRC); FHRC := 0; end;
  if (FHDC <> 0) and (FHWnd <> 0) then begin ReleaseDC(FHWnd, FHDC); FHDC := 0; end;
  if FHWnd <> 0 then begin DestroyWindow(FHWnd); FHWnd := 0; end;
  FCapA := 0; FCapB := 0; FCapC := 0;
  {$ENDIF}
  FAvailable := False;
end;

function TNGOpenGLAccelerator.MatMul(const A, B: array of Single; var C: array of Single;
  M, K, N: Integer; AAccumulate: Boolean; AScale: Single): Boolean;
{$IFDEF MSWINDOWS}
var
  BytesA, BytesB, BytesC: SizeUInt;
  GX, GY: Cardinal;
{$ENDIF}
begin
  Result := False;
  if (not FAvailable) or (M <= 0) or (K <= 0) or (N <= 0) then Exit;
  {$IFDEF MSWINDOWS}
  if (Length(A) < M * K) or (Length(B) < K * N) or (Length(C) < M * N) then Exit;
  if (not Assigned(p_wglGetCurrentContext)) or (p_wglGetCurrentContext() <> FHRC) then
    p_wglMakeCurrent(FHDC, FHRC);
  BytesA := SizeUInt(M) * SizeUInt(K) * SizeOf(Single);
  BytesB := SizeUInt(K) * SizeUInt(N) * SizeOf(Single);
  BytesC := SizeUInt(M) * SizeUInt(N) * SizeOf(Single);

  EnsureBufferCapacity(FBufA, FCapA, BytesA);
  p_glBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, TGLsizeiptr(BytesA), @A[0]);

  EnsureBufferCapacity(FBufB, FCapB, BytesB);
  p_glBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, TGLsizeiptr(BytesB), @B[0]);

  EnsureBufferCapacity(FBufC, FCapC, BytesC);
  if AAccumulate then
    p_glBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, TGLsizeiptr(BytesC), @C[0]);

  p_glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 0, FBufA);
  p_glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 1, FBufB);
  p_glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 2, FBufC);

  p_glUseProgram(FProgMatMul);
  p_glUniform1i(FLocMM_M, M);
  p_glUniform1i(FLocMM_K, K);
  p_glUniform1i(FLocMM_N, N);
  p_glUniform1i(FLocMM_Accum, Ord(AAccumulate));
  p_glUniform1f(FLocMM_Scale, AScale);

  GX := Cardinal((N + 15) div 16);
  GY := Cardinal((M + 15) div 16);
  p_glDispatchCompute(GX, GY, 1);
  p_glMemoryBarrier(GL_SHADER_STORAGE_BARRIER_BIT);

  p_glBindBuffer(GL_SHADER_STORAGE_BUFFER, FBufC);
  p_glGetBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, TGLsizeiptr(BytesC), @C[0]);
  Inc(FDispatches);
  Result := True;
  {$ENDIF}
end;

function TNGOpenGLAccelerator.MatMulATB(const A, B: array of Single; var C: array of Single;
  K, M, N: Integer; AAccumulate: Boolean; AScale: Single): Boolean;
{$IFDEF MSWINDOWS}
var
  BytesA, BytesB, BytesC: SizeUInt;
  GX, GY: Cardinal;
{$ENDIF}
begin
  Result := False;
  if (not FAvailable) or (K <= 0) or (M <= 0) or (N <= 0) then Exit;
  {$IFDEF MSWINDOWS}
  if (Length(A) < K * M) or (Length(B) < K * N) or (Length(C) < M * N) then Exit;
  if (not Assigned(p_wglGetCurrentContext)) or (p_wglGetCurrentContext() <> FHRC) then
    p_wglMakeCurrent(FHDC, FHRC);
  BytesA := SizeUInt(K) * SizeUInt(M) * SizeOf(Single);
  BytesB := SizeUInt(K) * SizeUInt(N) * SizeOf(Single);
  BytesC := SizeUInt(M) * SizeUInt(N) * SizeOf(Single);

  EnsureBufferCapacity(FBufA, FCapA, BytesA);
  p_glBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, TGLsizeiptr(BytesA), @A[0]);

  EnsureBufferCapacity(FBufB, FCapB, BytesB);
  p_glBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, TGLsizeiptr(BytesB), @B[0]);

  EnsureBufferCapacity(FBufC, FCapC, BytesC);
  if AAccumulate then
    p_glBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, TGLsizeiptr(BytesC), @C[0]);

  p_glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 0, FBufA);
  p_glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 1, FBufB);
  p_glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 2, FBufC);

  p_glUseProgram(FProgMatMulATB);
  p_glUniform1i(FLocATB_K, K);
  p_glUniform1i(FLocATB_M, M);
  p_glUniform1i(FLocATB_N, N);
  p_glUniform1i(FLocATB_Accum, Ord(AAccumulate));
  p_glUniform1f(FLocATB_Scale, AScale);

  GX := Cardinal((N + 15) div 16);
  GY := Cardinal((M + 15) div 16);
  p_glDispatchCompute(GX, GY, 1);
  p_glMemoryBarrier(GL_SHADER_STORAGE_BARRIER_BIT);

  p_glBindBuffer(GL_SHADER_STORAGE_BUFFER, FBufC);
  p_glGetBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, TGLsizeiptr(BytesC), @C[0]);
  Inc(FDispatches);
  Result := True;
  {$ENDIF}
end;

function TNGOpenGLAccelerator.MatMulABT(const A, B: array of Single; var C: array of Single;
  M, K, N: Integer; AAccumulate: Boolean; AScale: Single): Boolean;
{$IFDEF MSWINDOWS}
var
  BytesA, BytesB, BytesC: SizeUInt;
  GX, GY: Cardinal;
{$ENDIF}
begin
  Result := False;
  if (not FAvailable) or (M <= 0) or (K <= 0) or (N <= 0) then Exit;
  {$IFDEF MSWINDOWS}
  if (Length(A) < M * K) or (Length(B) < N * K) or (Length(C) < M * N) then Exit;
  if (not Assigned(p_wglGetCurrentContext)) or (p_wglGetCurrentContext() <> FHRC) then
    p_wglMakeCurrent(FHDC, FHRC);
  BytesA := SizeUInt(M) * SizeUInt(K) * SizeOf(Single);
  BytesB := SizeUInt(N) * SizeUInt(K) * SizeOf(Single);
  BytesC := SizeUInt(M) * SizeUInt(N) * SizeOf(Single);

  EnsureBufferCapacity(FBufA, FCapA, BytesA);
  p_glBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, TGLsizeiptr(BytesA), @A[0]);

  EnsureBufferCapacity(FBufB, FCapB, BytesB);
  p_glBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, TGLsizeiptr(BytesB), @B[0]);

  EnsureBufferCapacity(FBufC, FCapC, BytesC);
  if AAccumulate then
    p_glBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, TGLsizeiptr(BytesC), @C[0]);

  p_glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 0, FBufA);
  p_glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 1, FBufB);
  p_glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 2, FBufC);

  p_glUseProgram(FProgMatMulABT);
  p_glUniform1i(FLocABT_M, M);
  p_glUniform1i(FLocABT_K, K);
  p_glUniform1i(FLocABT_N, N);
  p_glUniform1i(FLocABT_Accum, Ord(AAccumulate));
  p_glUniform1f(FLocABT_Scale, AScale);

  GX := Cardinal((N + 15) div 16);
  GY := Cardinal((M + 15) div 16);
  p_glDispatchCompute(GX, GY, 1);
  p_glMemoryBarrier(GL_SHADER_STORAGE_BARRIER_BIT);

  p_glBindBuffer(GL_SHADER_STORAGE_BUFFER, FBufC);
  p_glGetBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, TGLsizeiptr(BytesC), @C[0]);
  Inc(FDispatches);
  Result := True;
  {$ENDIF}
end;

function TNGOpenGLAccelerator.RunSelfTest(out AMaxErr: Single; out AGPUMs, ACPUMs: Double): Boolean;
const
  M = 128;
  K = 64;
  N = 1024;
var
  A, B, CGPU, CCPU: array of Single;
  I, J, P: Integer;
  T0: QWord;
  Acc, Diff: Single;
begin
  Result := False;
  AMaxErr := 999.0;
  AGPUMs := 0.0;
  ACPUMs := 0.0;
  if not Initialize then Exit;

  SetLength(A, M * K);
  SetLength(B, K * N);
  SetLength(CGPU, M * N);
  SetLength(CCPU, M * N);
  for I := 0 to High(A) do A[I] := ((I * 37) mod 100 - 50) * 0.01;
  for I := 0 to High(B) do B[I] := ((I * 19) mod 100 - 50) * 0.01;

  { Warmup }
  if not MatMul(A, B, CGPU, M, K, N, False, 1.0) then Exit;

  T0 := GetTickCount64;
  for P := 1 to 10 do
    MatMul(A, B, CGPU, M, K, N, False, 1.0);
  AGPUMs := (GetTickCount64 - T0) / 10.0;

  T0 := GetTickCount64;
  for I := 0 to M - 1 do
    for J := 0 to N - 1 do
    begin
      Acc := 0.0;
      for P := 0 to K - 1 do
        Acc := Acc + A[I * K + P] * B[P * N + J];
      CCPU[I * N + J] := Acc;
    end;
  ACPUMs := GetTickCount64 - T0;

  AMaxErr := 0.0;
  for I := 0 to High(CGPU) do
  begin
    Diff := Abs(CGPU[I] - CCPU[I]);
    if Diff > AMaxErr then AMaxErr := Diff;
  end;
  Result := AMaxErr < 1e-3;
end;

function TNGOpenGLAccelerator.SummaryText: string;
begin
  if FAvailable then
    Result := Format('OpenGL GPU Ativo: %s (%s | %s)', [FGPURenderer, FGPUVendor, FGLVersion])
  else if FLastError <> '' then
    Result := 'OpenGL GPU Indisponível (CPU fallback): ' + FLastError
  else
    Result := 'OpenGL GPU Desativado (CPU Multi-Thread)';
end;

end.

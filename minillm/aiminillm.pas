unit aiminillm;
{$mode objfpc}{$H+}
interface
uses Classes, SysUtils, Math, SyncObjs;
type
  TAIValues = array of Double;
  TAIMiniLLM = class(TComponent)
  private
    FWeights: TAIValues;
    FInputs, FActions: Integer;
    FLock: TCriticalSection;
    function Scores(const State: array of Double): TAIValues;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Configure(Inputs, Actions: Integer);
    function Decide(const State: array of Double; const Allowed: array of Boolean): Integer;
    procedure Learn(const State: array of Double; Action: Integer; Reward: Double);
    procedure Save(const FileName: string);
    procedure Load(const FileName: string);
  end;
implementation
constructor TAIMiniLLM.Create(AOwner: TComponent);
begin inherited Create(AOwner); FLock:=TCriticalSection.Create; end;
destructor TAIMiniLLM.Destroy;
begin FLock.Free; inherited Destroy; end;
procedure TAIMiniLLM.Configure(Inputs, Actions: Integer);
begin
  if (Inputs<1) or (Inputs>4096) or (Actions<1) or (Actions>256) then
    raise Exception.Create('Invalid dimensions');
  FLock.Acquire;
  try
    FInputs:=Inputs; FActions:=Actions;
    FWeights:=nil; SetLength(FWeights,Actions*(Inputs+1));
  finally FLock.Release; end;
end;
function TAIMiniLLM.Scores(const State: array of Double): TAIValues;
var A,I,K: Integer;
begin
  if (FInputs=0) or (Length(State)<>FInputs) then raise Exception.Create('Invalid state');
  SetLength(Result,FActions);
  for A:=0 to FActions-1 do
  begin
    K:=A*(FInputs+1); Result[A]:=FWeights[K+FInputs];
    for I:=0 to FInputs-1 do Result[A]:=Result[A]+FWeights[K+I]*EnsureRange(State[I],-1.0,1.0);
  end;
end;
function TAIMiniLLM.Decide(const State: array of Double; const Allowed: array of Boolean): Integer;
var S: TAIValues; A: Integer;
begin
  FLock.Acquire;
  try
    S:=Scores(State);
    if Length(Allowed)<>FActions then raise Exception.Create('Invalid action mask');
    Result:=-1;
    for A:=0 to High(S) do if Allowed[A] then
      if (Result<0) or (S[A]>S[Result]) then Result:=A;
  finally FLock.Release; end;
end;
procedure TAIMiniLLM.Learn(const State: array of Double; Action: Integer; Reward: Double);
var S: TAIValues; I,K: Integer; Delta: Double;
begin
  FLock.Acquire;
  try
    S:=Scores(State);
    if (Action<0) or (Action>=FActions) or IsNan(Reward) or IsInfinite(Reward) then Exit;
    Delta:=0.05*(EnsureRange(Reward,-1.0,1.0)-S[Action]);
    K:=Action*(FInputs+1);
    for I:=0 to FInputs-1 do FWeights[K+I]:=FWeights[K+I]+Delta*EnsureRange(State[I],-1.0,1.0);
    FWeights[K+FInputs]:=FWeights[K+FInputs]+Delta;
  finally FLock.Release; end;
end;
procedure TAIMiniLLM.Save(const FileName: string);
var S: TFileStream;
begin
  FLock.Acquire;
  try
    S:=TFileStream.Create(FileName,fmCreate);
    try
      S.WriteDWord($314E494D); S.WriteDWord(FInputs); S.WriteDWord(FActions);
      if Length(FWeights)>0 then S.WriteBuffer(FWeights[0],Length(FWeights)*SizeOf(Double));
    finally S.Free; end;
  finally FLock.Release; end;
end;
procedure TAIMiniLLM.Load(const FileName: string);
var S: TFileStream; I,A,J: Integer; W: TAIValues;
begin
  S:=TFileStream.Create(FileName,fmOpenRead or fmShareDenyWrite);
  try
    if S.ReadDWord<>$314E494D then raise Exception.Create('Invalid model');
    I:=S.ReadDWord; A:=S.ReadDWord;
    if (I<1) or (I>4096) or (A<1) or (A>256) then raise Exception.Create('Invalid dimensions');
    SetLength(W,A*(I+1));
    S.ReadBuffer(W[0],Length(W)*SizeOf(Double));
    for J:=0 to High(W) do if IsNan(W[J]) or IsInfinite(W[J]) then raise Exception.Create('Invalid weight');
  finally S.Free; end;
  FLock.Acquire;
  try FInputs:=I; FActions:=A; FWeights:=W; finally FLock.Release; end;
end;
end.

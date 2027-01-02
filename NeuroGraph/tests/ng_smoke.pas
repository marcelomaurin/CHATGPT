program ng_smoke;
{$mode objfpc}{$H+}
uses {$ifdef unix}cthreads,{$endif} Classes, SysUtils, Math, NeuroGraphEngine;
function EqualFiles(const A,B:string):Boolean;
var X,Y:TMemoryStream;
begin
  X:=TMemoryStream.Create;
  Y:=TMemoryStream.Create;
  try
    X.LoadFromFile(A);
    Y.LoadFromFile(B);
    Result:=(X.Size=Y.Size) and (X.Size>0) and CompareMem(X.Memory,Y.Memory,X.Size);
  finally
    Y.Free;
    X.Free;
  end;
end;
var model,loaded:TNGDeepEngine; items:TNGExampleArray; i:Integer;
    started:QWord; path:string; report:TNGEpochReportArray;
begin
  path:=IncludeTrailingPathDelimiter(GetTempDir(False))+'ngsmoke-'+IntToStr(GetTickCount64);
  if ParamCount>0 then path:=ParamStr(1);
  if FileExists(path+'.ngs') or FileExists(path+'.ngm') or FileExists(path+'-direct.ngm') then Halt(5);
  RandSeed:=42;
  SetLength(items,400);
  for i:=0 to High(items) do begin
    items[i].Question:='como medir o sinal '+IntToStr(i);
    items[i].Answer:='valor do sinal '+IntToStr(i mod 37);
  end;
  model:=TNGDeepEngine.Create(True,16,8);
  loaded:=TNGDeepEngine.Create;
  try
    model.UseOpenGL:=GetEnvironmentVariable('TEST_GPU')='1';
    model.UseCPU:=GetEnvironmentVariable('GPU_ONLY')<>'1';
    model.NumThreads:=2;
    model.DropoutRate:=0.15;
    model.BatchSize:=63;
    started:=GetTickCount64;
    report:=model.Fit(items,2);
    WriteLn('train_ms=',GetTickCount64-started,' ',model.LastOpenGLStatus);
    if Length(report)<>2 then Halt(1);
    for i:=0 to High(report) do
      if IsNan(report[i].CrossEntropyLoss) or IsInfinite(report[i].CrossEntropyLoss) then Halt(6);
    if (GetEnvironmentVariable('REQUIRE_GPU')='1') and
       (Pos('CUDA',model.LastOpenGLStatus)=0) then Halt(7);
    started:=GetTickCount64;
    model.SaveToFile(path+'.ngs');
    WriteLn('save_pair_ms=',GetTickCount64-started);
    model.SaveMatrixNGM(path+'-direct.ngm');
    if not EqualFiles(path+'.ngm',path+'-direct.ngm') then Halt(4);
    loaded.LoadFromFile(path+'.ngs');
    if loaded.TokenCount<>model.TokenCount then Halt(2);
    loaded.LoadMatrixNGM(path+'.ngm');
    if loaded.TokenCount<>model.TokenCount then Halt(3);
  finally
    loaded.Free;
    model.Free;
  end;
end.

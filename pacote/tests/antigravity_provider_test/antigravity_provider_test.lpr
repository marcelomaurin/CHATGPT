program antigravity_provider_test;

{ Testes do provider Google Antigravity (AIP_ANTIGRAVITY / CLI agy).

  Parte offline: sempre roda (aspas, factory, nomes, modelo, ini, erros).
  Parte live: roda quando o agy e encontrado; usa a conta logada no agy e
  consome cota. Passe --offline para pular. --model=<id> troca o modelo. }

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Classes, SysUtils, fpjson, jsonparser,
  aillmproviders, aillmmodelcatalog, aiantigravitybridge, chatgpt;

type
  TProbe = class
  public
    Done: Boolean;
    Success: Boolean;
    States: string;
    procedure Complete(Sender: TObject; ASuccess: Boolean);
    procedure StateChange(Sender: TObject; AState: TAILLMRequestState);
  end;

var
  Failures, Checks: Integer;
  LiveModel: string;

procedure TProbe.Complete(Sender: TObject; ASuccess: Boolean);
begin
  Done := True;
  Success := ASuccess;
end;

procedure TProbe.StateChange(Sender: TObject; AState: TAILLMRequestState);
begin
  States := States + IntToStr(Ord(AState));
end;

procedure Check(ACondition: Boolean; const AName: string; const ADetail: string = '');
begin
  Inc(Checks);
  if ACondition then
    Writeln('  ok   ', AName)
  else
  begin
    Inc(Failures);
    Writeln('  FAIL ', AName);
    if ADetail <> '' then
      Writeln('       ', ADetail);
  end;
end;

function TempDir(const AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'agy_test_' + AName +
    '_' + FormatDateTime('hhnnsszzz', Now);
  ForceDirectories(Result);
end;

function NewChat: TCHATGPT;
begin
  Result := TCHATGPT.Create(nil);
  Result.Provider := AIP_ANTIGRAVITY;
  Result.CustomModel := UTF8Decode(LiveModel);
  Result.Timeout := 180000;
end;

function WaitAsync(AProbe: TProbe; AMaxMs: Integer): Boolean;
var
  LStart: QWord;
begin
  LStart := GetTickCount64;
  while (not AProbe.Done) and (GetTickCount64 - LStart < QWord(AMaxMs)) do
  begin
    CheckSynchronize(50);
  end;
  Result := AProbe.Done;
end;

procedure OfflineTests;
var
  P: TAIProvider;
  Chat: TCHATGPT;
  Backend: IAILLMProvider;
  Config: TAILLMProviderConfig;
  Ini, Dir: string;
  Data: TJSONData;
begin
  Writeln('Offline');
  {$IFDEF WINDOWS}
  Check(QuoteWindowsArg('abc') = '"abc"', 'aspas: simples');
  Check(QuoteWindowsArg('') = '""', 'aspas: vazio');
  Check(QuoteWindowsArg('diz "oi"') = '"diz \"oi\""', 'aspas: aspas internas');
  Check(QuoteWindowsArg('C:\a b\') = '"C:\a b\\"', 'aspas: barra final');
  Check(QuoteWindowsArg('a\"b') = '"a\\\"b"', 'aspas: barra antes de aspa');
  Check(QuoteWindowsArg('C:\x\y') = '"C:\x\y"', 'aspas: barras no meio');
  {$ENDIF}

  Backend := TAILLMProviderFactory.CreateProvider(llmAntigravity);
  Check(Backend.GetProviderID = 'antigravity', 'factory cria provider');
  Check(not Backend.SupportsStreaming, 'sem streaming');
  Check(TAILLMProviderFactory.KindFromName('Antigravity') = llmAntigravity, 'KindFromName');
  Check(TryGetAIProviderFromName('Antigravity', P) and (P = AIP_ANTIGRAVITY), 'nome de catalogo');
  Check(TryGetAIProviderFromName('Google Antigravity', P) and (P = AIP_ANTIGRAVITY), 'nome amigavel');
  Check(TryGetAIProviderFromName('Antigravity IDE', P) and (P = AIP_ANTIGRAVITY), 'alias Antigravity IDE');

  Chat := TCHATGPT.Create(nil);
  try
    Chat.Provider := AIP_ANTIGRAVITY;
    Check(UTF8Encode(Chat.TipoModelo) = GetAILLMDefaultModel('Antigravity'),
      'modelo padrao do catalogo', UTF8Encode(Chat.TipoModelo));
    Chat.CustomModel := 'claude-sonnet-5-5-high';
    Check(Chat.TipoModelo = 'claude-sonnet-5-5-high', 'CustomModel prevalece');

    Chat.AntigravityWorkDir := 'C:\pasta teste';
    Chat.AntigravityMode := 'plan';
    Chat.AntigravitySkipPermissions := True;
    Ini := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'agy_test.ini';
    Check(Chat.SaveToIni(Ini), 'salva ini');
    Chat.AntigravityWorkDir := '';
    Chat.AntigravityMode := '';
    Chat.AntigravitySkipPermissions := False;
    Chat.Provider := AIP_OPENAI;
    Check(Chat.LoadFromIni(Ini), 'carrega ini');
    Check(Chat.Provider = AIP_ANTIGRAVITY, 'ini: provider');
    Check(Chat.AntigravityWorkDir = 'C:\pasta teste', 'ini: workdir');
    Check(Chat.AntigravityMode = 'plan', 'ini: mode');
    Check(Chat.AntigravitySkipPermissions, 'ini: skip permissions');
    DeleteFile(Ini);
  finally
    Chat.Free;
  end;

  InitAILLMProviderConfig(Config);
  Config.Model := 'gemini-4-neon-low';
  Config.AgentMode := 'plan';
  Config.SkipPermissions := True;
  Config.SystemPrompt := 'Seja breve.';
  Config.UserPrompt := 'Oi';
  Data := GetJSON(Backend.BuildRequest(Config));
  try
    Check(TJSONObject(Data).Get('model', '') = 'gemini-4-neon-low', 'BuildRequest: model');
    Check(TJSONObject(Data).Get('mode', '') = 'plan', 'BuildRequest: mode');
    Check(TJSONObject(Data).Get('skip_permissions', False), 'BuildRequest: skip');
    Check(Pos('Seja breve.', TJSONObject(Data).Get('prompt', '')) > 0, 'BuildRequest: prompt de sistema');
  finally
    Data.Free;
  end;
  Check(Backend.ParseResponse('{"status":"SUCCESS","response":"ola"}') = 'ola', 'ParseResponse');

  Chat := TCHATGPT.Create(nil);
  try
    Chat.Provider := AIP_ANTIGRAVITY;
    Chat.URL := 'C:\nao\existe\agy.exe';
    Check(not Chat.SendQuestion('oi'), 'CLI inexistente falha');
    Check(Pos('nao encontrado', Chat.LastError) > 0, 'CLI inexistente: mensagem', Chat.LastError);
    Check(Chat.RequestState = lrsError, 'CLI inexistente: estado erro');

    Chat.URL := '';
    Dir := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'agy_pasta_que_nao_existe_42';
    Chat.AntigravityWorkDir := UTF8Decode(Dir);
    if FindAntigravityCLI <> '' then
    begin
      Check(not Chat.SendQuestion('oi'), 'workdir inexistente falha');
      Check(Pos('nao existe', Chat.LastError) > 0, 'workdir inexistente: mensagem', Chat.LastError);
    end;
  finally
    Chat.Free;
  end;
end;

procedure LiveTests;
var
  Chat: TCHATGPT;
  Probe: TProbe;
  Ok: Boolean;
  Start: QWord;
  Elapsed: QWord;
  Dir, Big, Resp: string;
  Models: TStringList;
  SR: TSearchRec;
  I: Integer;
begin
  Writeln('Live (agy: ', FindAntigravityCLI, ', modelo: ', LiveModel, ')');

  Models := TStringList.Create;
  try
    Check(ListAntigravityModels(Models) and (Models.Count > 0), 'ListAntigravityModels',
      IntToStr(Models.Count));
    Check(Models.IndexOfName(LiveModel) >= 0, 'modelo de teste disponivel na conta');
  finally
    Models.Free;
  end;

  // 1. Sincrono, com prompt de sistema e aspas na pergunta.
  Chat := NewChat;
  try
    Chat.Dev := 'Responda sempre em uma unica linha.';
    Ok := Chat.SendQuestion('Quanto e 6 x 7? Responda so o numero, entre "aspas".');
    Resp := UTF8Encode(Chat.Response);
    Check(Ok, 'sincrono: sucesso', Chat.LastError);
    Check(Pos('42', Resp) > 0, 'sincrono: resposta 42', Resp);
    Check((Resp <> '') and not (Resp[Length(Resp)] in [#10, #13, ' ']), 'sincrono: sem quebra no fim');
    Check(Chat.RequestState = lrsCompleted, 'sincrono: estado concluido');
  finally
    Chat.Free;
  end;

  // 2. Assincrono: eventos entregues na thread principal.
  Chat := NewChat;
  Probe := TProbe.Create;
  try
    Chat.OnRequestComplete := @Probe.Complete;
    Chat.OnStateChange := @Probe.StateChange;
    Check(Chat.SendQuestionAsync('Qual a capital da Franca? Responda so o nome.'), 'async: iniciou');
    Check(Chat.Busy, 'async: Busy durante a requisicao');
    Check(WaitAsync(Probe, 180000), 'async: terminou');
    Check(Probe.Success, 'async: sucesso', Chat.LastError);
    Check(Pos('paris', LowerCase(UTF8Encode(Chat.Response))) > 0, 'async: resposta Paris',
      UTF8Encode(Chat.Response));
    Check(Chat.RequestState = lrsCompleted, 'async: estado concluido', Probe.States);
    Check(not Chat.Busy, 'async: nao Busy no fim');
  finally
    Chat.Free;
    Probe.Free;
  end;

  // 3. Cancelamento de uma resposta longa.
  Chat := NewChat;
  Probe := TProbe.Create;
  try
    Chat.OnRequestComplete := @Probe.Complete;
    Chat.SendQuestionAsync('Escreva um ensaio de 3000 palavras sobre a historia da computacao.');
    Start := GetTickCount64;
    while GetTickCount64 - Start < 3000 do
      CheckSynchronize(50);
    Check(not Probe.Done, 'cancel: ainda em andamento apos 3 s');
    Start := GetTickCount64;
    Chat.Cancel;
    Check(WaitAsync(Probe, 20000), 'cancel: terminou');
    Elapsed := GetTickCount64 - Start;
    Check(Elapsed < 10000, 'cancel: rapido', IntToStr(Elapsed) + ' ms');
    Check(Chat.RequestState = lrsCancelled, 'cancel: estado cancelado',
      IntToStr(Ord(Chat.RequestState)) + ' ' + Chat.LastError);
    Check(not Probe.Success, 'cancel: sem sucesso');
  finally
    Chat.Free;
    Probe.Free;
  end;

  // 4. Timeout curto.
  Chat := NewChat;
  try
    Chat.Timeout := 3; // segundos
    Start := GetTickCount64;
    Ok := Chat.SendQuestion('Escreva um ensaio de 3000 palavras sobre a historia da computacao.');
    Elapsed := GetTickCount64 - Start;
    Check(not Ok, 'timeout: falha', UTF8Encode(Chat.Response));
    Check(Elapsed < 25000, 'timeout: respeitado', IntToStr(Elapsed) + ' ms');
    Check(Chat.LastError <> '', 'timeout: mensagem', Chat.LastError);
    Writeln('       mensagem: ', Chat.LastError);
  finally
    Chat.Free;
  end;

  // 5. Prompt longo (> limite inline): vai por arquivo.
  Dir := TempDir('longo');
  Chat := NewChat;
  try
    Chat.AntigravityWorkDir := UTF8Decode(Dir);
    Big := '';
    for I := 1 to 700 do
      Big := Big + 'Linha de enchimento numero ' + IntToStr(I) + ' sem informacao util.' + LineEnding;
    Big := Big + LineEnding + 'A palavra secreta e PITANGA. Responda somente com a palavra secreta.';
    Check(Length(Big) > ANTIGRAVITY_MAX_INLINE_PROMPT, 'longo: prompt acima do limite',
      IntToStr(Length(Big)));
    Ok := Chat.SendQuestion(UTF8Decode(Big));
    Check(Ok, 'longo: sucesso', Chat.LastError);
    Check(Pos('PITANGA', UpperCase(UTF8Encode(Chat.Response))) > 0, 'longo: leu o arquivo',
      UTF8Encode(Chat.Response));
    Check(FindFirst(IncludeTrailingPathDelimiter(Dir) + ANTIGRAVITY_BRIDGE_DIR +
      PathDelim + 'prompt_*', faAnyFile, SR) <> 0, 'longo: arquivo temporario apagado');
    FindClose(SR);
  finally
    Chat.Free;
  end;

  // 6. Modo plan aceito pelo agy.
  Chat := NewChat;
  try
    Chat.AntigravityMode := 'plan';
    Ok := Chat.SendQuestion('Responda apenas: PLANO OK');
    Check(Ok, 'mode plan: sucesso', Chat.LastError);
  finally
    Chat.Free;
  end;

  // 7. SkipPermissions: o agente cria um arquivo numa pasta temporaria.
  Dir := TempDir('skip');
  Chat := NewChat;
  try
    Chat.AntigravityWorkDir := UTF8Decode(Dir);
    Chat.AntigravitySkipPermissions := True;
    Ok := Chat.SendQuestion('Crie nesta pasta de trabalho o arquivo teste_agy.txt contendo ' +
      'exatamente ABC123. Depois responda apenas FEITO.');
    Check(Ok, 'skip permissions: sucesso', Chat.LastError);
    Check(FileExists(IncludeTrailingPathDelimiter(Dir) + 'teste_agy.txt'),
      'skip permissions: arquivo criado', Dir);
  finally
    Chat.Free;
  end;

  // 8. Sem SkipPermissions: so registra o comportamento (pode pedir aprovacao).
  Dir := TempDir('semskip');
  Chat := NewChat;
  try
    Chat.AntigravityWorkDir := UTF8Decode(Dir);
    Chat.Timeout := 90000;
    Ok := Chat.SendQuestion('Crie nesta pasta de trabalho o arquivo teste_agy.txt contendo ' +
      'exatamente ABC123. Depois responda apenas FEITO.');
    Writeln('  info sem skip permissions: ok=', Ok, ' arquivo=',
      FileExists(IncludeTrailingPathDelimiter(Dir) + 'teste_agy.txt'),
      ' erro=', Chat.LastError);
  finally
    Chat.Free;
  end;

  // 9. Modelo invalido devolve erro legivel.
  Chat := NewChat;
  try
    Chat.CustomModel := 'modelo-que-nao-existe-123';
    Chat.Timeout := 60000;
    Ok := Chat.SendQuestion('oi');
    Check(not Ok, 'modelo invalido: falha');
    Check(Chat.LastError <> '', 'modelo invalido: mensagem', Chat.LastError);
    Writeln('       mensagem: ', Copy(Chat.LastError, 1, 200));
  finally
    Chat.Free;
  end;
end;

var
  I: Integer;
  Offline: Boolean;
begin
  Failures := 0;
  Checks := 0;
  Offline := False;
  LiveModel := 'gemini-4-neon-low';
  for I := 1 to ParamCount do
    if SameText(ParamStr(I), '--offline') then
      Offline := True
    else if Pos('--model=', ParamStr(I)) = 1 then
      LiveModel := Copy(ParamStr(I), 9, MaxInt);

  OfflineTests;
  if Offline then
    Writeln('Live: pulado (--offline)')
  else if FindAntigravityCLI = '' then
    Writeln('Live: pulado (agy nao encontrado)')
  else
    LiveTests;

  Writeln;
  Writeln('Antigravity provider: ', Checks - Failures, '/', Checks, ' checks passed.');
  if Failures > 0 then
    Halt(1);
end.

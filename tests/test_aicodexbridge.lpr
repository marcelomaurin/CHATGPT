program test_aicodexbridge;

{$mode objfpc}{$H+}

{ Provider da conta do ChatGPT, com um "codex" de mentira: nao usa conta, rede
  nem cota. O arquivo de mentira confere os argumentos e o ambiente que recebe.
  Com --real, confere tambem o Codex instalado, so ate a parte do login. }

uses
  {$IFDEF UNIX}cthreads, BaseUnix,{$ENDIF}
  Classes, SysUtils, aillmproviders, aicodexbridge, chatgpt;

var
  Checks, Failures: Integer;
  Dir: string;

procedure Check(ACond: Boolean; const AText: string);
begin
  Inc(Checks);
  if ACond then Exit;
  Inc(Failures);
  WriteLn('FALHA: ', AText);
end;

{$IFDEF UNIX}
function Fake(const AName, AStatus, AExec: string): string;
var
  L: TStringList;
begin
  Result := Dir + '/' + AName;
  L := TStringList.Create;
  try
    L.Add('#!/bin/sh');
    L.Add('if [ "$1" = "login" ]; then ' + AStatus + '; exit $?; fi');
    L.Add('printf "%s\n" "$@" > "' + Dir + '/args.txt"');
    L.Add('env > "' + Dir + '/env.txt"');
    L.Add('pwd > "' + Dir + '/pwd.txt"; ls -A | wc -l > "' + Dir + '/count.txt"');
    L.Add('while [ $# -gt 0 ]; do [ "$1" = "--output-last-message" ] && OUT="$2"; shift; done');
    L.Add(AExec);
    L.SaveToFile(Result);
  finally
    L.Free;
  end;
  fpChmod(Result, &700);
end;

function Load(const AName: string): string;
var
  L: TStringList;
begin
  L := TStringList.Create;
  try
    L.LoadFromFile(Dir + '/' + AName);
    Result := L.Text;
  finally
    L.Free;
  end;
end;

type
  TCanceller = class(TThread)
  public
    Provider: IAILLMProvider;
    procedure Execute; override;
  end;

procedure TCanceller.Execute;
begin
  Sleep(700);
  Provider.Cancel;
end;

procedure RunFake;
const
  LOGGED = 'echo "Logged in using ChatGPT" >&2; true';
var
  P: IAILLMProvider;
  C: TAILLMProviderConfig;
  Answer, Work: string;
  Canceller: TCanceller;
  Start: QWord;
begin
  P := TAILLMProviderFactory.CreateProvider(llmCodex);
  Check(P.GetProviderID = 'codex', 'fabrica');
  InitAILLMProviderConfig(C);
  C.Timeout := 20000;
  C.UserPrompt := 'Qual '#$C3#$A9' a "capital"?';
  C.SystemPrompt := 'Seja breve.';

  { resposta certa; o texto vai pela entrada, nunca nos argumentos }
  C.Endpoint := Fake('ok', LOGGED, 'cat > "' + Dir + '/in.txt"; printf "Bras\303\255lia\n" > "$OUT"');
  Check(P.Send(C, nil, Answer), 'envio: ' + P.GetLastError);
  Check(Answer = 'Bras'#$C3#$AD'lia', 'resposta: ' + Answer);
  Check(Pos('capital', Load('in.txt')) > 0, 'pergunta na entrada');
  Check(Pos('Seja breve.', Load('in.txt')) > 0, 'instrucao na entrada');
  Check(Pos('capital', Load('args.txt')) = 0, 'pergunta fora dos argumentos');
  Check(Pos('--sandbox'#10'read-only'#10, Load('args.txt')) > 0, 'so leitura');
  Check(Pos('--model', Load('args.txt')) = 0, 'sem modelo, usa o da conta');
  Check(Trim(Load('count.txt')) = '0', 'pasta vazia');
  Work := Trim(Load('pwd.txt'));
  Check((Work <> '') and not DirectoryExists(Work), 'pasta temporaria apagada: ' + Work);

  { chave no ambiente nao chega ao programa }
  Check(Pos('OPENAI_API_KEY', Load('env.txt')) = 0, 'OPENAI_API_KEY escondida');
  Check(Pos('CODEX_API_KEY', Load('env.txt')) = 0, 'CODEX_API_KEY escondida');
  Check(Pos('PATH=', Load('env.txt')) > 0, 'resto do ambiente segue');

  C.Model := 'modelo-x';
  Check(P.Send(C, nil, Answer) and (Pos('--model'#10'modelo-x'#10, Load('args.txt')) > 0), 'modelo escolhido');
  C.Model := '';

  { texto maior que o cano do sistema, com programa que responde sem ler }
  C.UserPrompt := StringOfChar('x', 400000);
  Check(P.Send(C, nil, Answer) and (Length(Load('in.txt')) > 400000), 'texto grande inteiro');
  C.Endpoint := Fake('naole', LOGGED, 'echo pronto > "$OUT"');
  Check(P.Send(C, nil, Answer) and (Answer = 'pronto'), 'programa que nao le a entrada');
  C.UserPrompt := 'oi';

  { sem conta, com chave, sem programa: nada e enviado }
  DeleteFile(Dir + '/args.txt');
  C.Endpoint := Fake('fora', 'echo "Not logged in" >&2; false', 'echo x > "$OUT"');
  Check(CodexLoginState(C.Endpoint) = cxlNotLoggedIn, 'estado: sem conta');
  Check(not P.Send(C, nil, Answer) and (Pos('Nenhuma conta', P.GetLastError) > 0), 'sem conta: ' + P.GetLastError);
  C.Endpoint := Fake('chave', 'echo "Logged in using an API key - sk-***"; true', 'echo x > "$OUT"');
  Check(CodexLoginState(C.Endpoint) = cxlAPIKey, 'estado: chave');
  Check(not P.Send(C, nil, Answer) and (Pos('cobra por uso', P.GetLastError) > 0), 'chave recusada: ' + P.GetLastError);
  C.Endpoint := Fake('outro', 'echo "Logged in using Amazon"; true', 'echo x > "$OUT"');
  Check(not P.Send(C, nil, Answer), 'login desconhecido e recusado');
  Check(not FileExists(Dir + '/args.txt'), 'nada foi enviado nos tres casos');
  C.Endpoint := Dir + '/naoexiste';
  Check(CodexLoginState(C.Endpoint) = cxlNotInstalled, 'estado: nao instalado');
  Check(not P.Send(C, nil, Answer) and (Pos('nao encontrado', P.GetLastError) > 0), 'nao instalado');

  { erro do programa vira frase }
  C.Endpoint := Fake('erro', LOGGED, 'echo "aviso" >&2; echo "Error: usage limit reached" >&2; exit 1');
  Check(not P.Send(C, nil, Answer) and (P.GetLastError = 'ChatGPT: Error: usage limit reached'),
    'erro: ' + P.GetLastError);
  C.Endpoint := Fake('vazio', LOGGED, 'exit 0');
  Check(not P.Send(C, nil, Answer) and (Pos('vazia', P.GetLastError) > 0), 'resposta vazia');

  { cancelar e tempo esgotado param logo }
  C.Endpoint := Fake('lento', LOGGED, 'exec sleep 30');
  Canceller := TCanceller.Create(True);
  Canceller.Provider := P;
  Canceller.Start;
  Start := GetTickCount64;
  Check(not P.Send(C, nil, Answer) and (Pos('cancelada', P.GetLastError) > 0), 'cancelar: ' + P.GetLastError);
  Check(GetTickCount64 - Start < 5000, 'cancelar e rapido');
  Canceller.WaitFor;
  Canceller.Free;
  C.Timeout := 1000;
  Start := GetTickCount64;
  Check(not P.Send(C, nil, Answer) and (Pos('nao respondeu', P.GetLastError) > 0), 'tempo: ' + P.GetLastError);
  Check(GetTickCount64 - Start < 6000, 'tempo esgotado e rapido');
end;

procedure RunComponent;
var
  Chat: TCHATGPT;
  Ini: string;
  P: TAIProvider;
begin
  Check(GetAIProviderAccess(AIP_CODEX) = paAccount, 'acesso: ChatGPT por conta');
  Check(GetAIProviderAccess(AIP_ANTIGRAVITY) = paAccount, 'acesso: Google por conta');
  Check(GetAIProviderAccess(AIP_OPENAI) = paKey, 'acesso: OpenAI por chave');
  Check(GetAIProviderAccess(AIP_CLAUDE) = paKey, 'acesso: Claude por chave');
  Check(GetAIProviderAccess(AIP_LOCAL) = paLocal, 'acesso: local');
  for P := Low(TAIProvider) to High(TAIProvider) do
    Check(GetAIProviderAccess(P) = AILLMProviderAccess(TAILLMProviderFactory.KindFromName(GetAIProviderCatalogName(P))),
      'as duas camadas concordam: ' + GetAIProviderName(P));
  Check(Ord(AIP_ANTIGRAVITY) = 15, 'numeros antigos nao mudam');
  Check(TryGetAIProviderFromName('ChatGPT (conta)', P) and (P = AIP_CODEX), 'nome');
  Chat := TCHATGPT.Create(nil);
  try
    Chat.Provider := AIP_CODEX;
    Chat.URL := UTF8Decode(Fake('comp', 'echo "Logged in using ChatGPT"; true', 'cat >/dev/null; echo ok > "$OUT"'));
    Check(Chat.TipoModelo = 'padrao-da-conta', 'modelo da conta');
    Check(Chat.SendQuestion('oi') and (Chat.Response = 'ok'), 'componente: ' + Chat.LastError);
    Check(Pos('--model', Load('args.txt')) = 0, 'padrao da conta nao vira argumento');
    Ini := Dir + '/c.ini';
    Check(Chat.SaveToIni(Ini), 'grava');
    Chat.Provider := AIP_OPENAI;
    Check(Chat.LoadFromIni(Ini) and (Chat.Provider = AIP_CODEX), 'le de volta');
  finally
    Chat.Free;
  end;
end;
{$ENDIF}

procedure Clean;
var
  R: TSearchRec;
begin
  if FindFirst(Dir + PathDelim + '*', faAnyFile, R) = 0 then
  begin
    repeat DeleteFile(Dir + PathDelim + R.Name); until FindNext(R) <> 0;
    FindClose(R);
  end;
  RemoveDir(Dir);
end;

begin
  Dir := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'codexteste_' + IntToStr(GetProcessID);
  ForceDirectories(Dir);
  try
    {$IFDEF UNIX}
    RunFake;
    RunComponent;
    {$ELSE}
    Check(GetAIProviderAccess(AIP_CODEX) = paAccount, 'acesso');
    {$ENDIF}
    if ParamStr(1) = '--real' then
    begin
      Check(FindCodexCLI <> '', 'Codex instalado');
      WriteLn('Codex: ', FindCodexCLI, ' estado: ', Ord(CodexLoginState));
    end;
  finally
    Clean;
  end;
  if Failures > 0 then
  begin
    WriteLn('FAIL aicodexbridge: ', Failures, ' de ', Checks);
    Halt(1);
  end;
  WriteLn('PASS aicodexbridge: ', Checks, ' verificacoes');
end.

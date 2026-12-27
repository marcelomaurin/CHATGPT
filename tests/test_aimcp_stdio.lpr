program test_aimcp_stdio;

{$mode objfpc}{$H+}

{ Servidor MCP por entrada e saida padrao.
    test_aimcp_stdio           roda as verificacoes, sem processo externo
    test_aimcp_stdio --serve   vira um servidor de exemplo, para ligar num
                               cliente de verdade (tests/test_aimcp_stdio.py) }

uses
  Classes, SysUtils, fpjson, jsonparser, aitools, aimcp_types, aimcp_server, aimcp_stdio;

type
  THost = class
    Deleted: Integer;
    procedure Sum(Sender: TObject; ACall: TAIToolCall; AResult: TAIToolResult);
    procedure Echo(Sender: TObject; ACall: TAIToolCall; AResult: TAIToolResult);
    procedure List(Sender: TObject; ACall: TAIToolCall; AResult: TAIToolResult);
    procedure Erase(Sender: TObject; ACall: TAIToolCall; AResult: TAIToolResult);
  end;

var
  Checks, Failures: Integer;

procedure Check(ACond: Boolean; const AText: string);
begin
  Inc(Checks);
  if ACond then Exit;
  Inc(Failures);
  WriteLn('FALHA: ', AText);
end;

procedure THost.Sum(Sender: TObject; ACall: TAIToolCall; AResult: TAIToolResult);
begin
  AResult.Success := True;
  AResult.Output := IntToStr(ACall.Arguments.Get('a', 0) + ACall.Arguments.Get('b', 0));
end;

procedure THost.Echo(Sender: TObject; ACall: TAIToolCall; AResult: TAIToolResult);
begin
  AResult.Success := True;
  AResult.Output := ACall.Arguments.Get('text', '');
end;

procedure THost.List(Sender: TObject; ACall: TAIToolCall; AResult: TAIToolResult);
begin
  AResult.Success := True;
  AResult.Output := '2 itens';
  AResult.SetDataJSON('["um","dois"]');
end;

procedure THost.Erase(Sender: TObject; ACall: TAIToolCall; AResult: TAIToolResult);
begin
  Inc(Deleted);
  AResult.Success := True;
end;

var
  Host: THost;
  Registry: TAIToolRegistry;
  Server: TAIMCPServer;

{ Manda o texto cru e devolve as linhas da resposta }
function Talk(const AText: string): TStringList;
var
  InS, OutS: TStringStream;
begin
  Result := TStringList.Create;
  InS := TStringStream.Create(AText);
  OutS := TStringStream.Create('');
  try
    AIMCPServeStreams(Server, InS, OutS);
    Result.Text := OutS.DataString;
  finally
    OutS.Free;
    InS.Free;
  end;
end;

function Ask(const ALine: string): TJSONObject;
var
  L: TStringList;
begin
  L := Talk(ALine + #10);
  try
    if L.Count <> 1 then
    begin
      Check(False, Format('uma resposta para %s, vieram %d', [ALine, L.Count]));
      Exit(TJSONObject.Create);
    end;
    Result := GetJSON(L[0]) as TJSONObject;
  finally
    L.Free;
  end;
end;

function PathText(AObj: TJSONObject; const APath: string): string;
var
  D: TJSONData;
begin
  D := AObj.FindPath(APath);
  if D = nil then Result := '(nada)' else Result := D.AsJSON;
end;

procedure CheckPath(const AAsk, APath, AExpected, AText: string);
var
  O: TJSONObject;
begin
  O := Ask(AAsk);
  try
    Check(PathText(O, APath) = AExpected, AText + ': ' + PathText(O, APath));
  finally
    O.Free;
  end;
end;

procedure RunChecks;
var
  L: TStringList;
  O: TJSONObject;
  Tool: TJSONData;
  Big: string;
  Got: RawByteString;
begin
  { identificador volta com o mesmo tipo }
  CheckPath('{"jsonrpc":"2.0","id":7,"method":"ping"}', 'id', '7', 'id numerico');
  CheckPath('{"jsonrpc":"2.0","id":"7","method":"ping"}', 'id', '"7"', 'id texto');
  CheckPath('{"jsonrpc":"2.0","id":7,"method":"ping"}', 'result', '{}', 'ping');

  { versao: a pedida, se atendida; senao a nossa }
  CheckPath('{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}',
    'result.protocolVersion', '"2025-06-18"', 'versao pedida');
  CheckPath('{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2099-01-01"}}',
    'result.protocolVersion', '"' + AIMCP_PROTOCOL_VERSION + '"', 'versao desconhecida');
  CheckPath('{"jsonrpc":"2.0","id":1,"method":"initialize"}',
    'result.instructions', '"Servidor de teste."', 'instrucoes');

  { notificacao nao tem resposta; linha vazia e ignorada; ultima linha sem fim }
  L := Talk('{"jsonrpc":"2.0","method":"notifications/initialized"}'#13#10#10 +
    '{"jsonrpc":"2.0","id":1,"method":"ping"}'#13#10 + '{"jsonrpc":"2.0","id":2,"method":"ping"}');
  try
    Check(L.Count = 2, Format('duas respostas, vieram %d', [L.Count]));
  finally
    L.Free;
  end;

  { erros nao derrubam a conversa }
  L := Talk('isto nao e json'#10'[1,2]'#10'{"jsonrpc":"2.0","id":3,"method":"ping"}'#10);
  try
    Check(L.Count = 3, 'tres respostas depois de erro');
    if L.Count = 3 then
    begin
      Check((Pos('-32700', L[0]) > 0) and (Pos('null', L[0]) > 0), 'JSON invalido: ' + L[0]);
      Check(Pos('-32600', L[1]) > 0, 'pedido invalido: ' + L[1]);
      Check(Pos('"id" : 3', L[2]) > 0, 'segue depois do erro: ' + L[2]);
    end;
  finally
    L.Free;
  end;
  CheckPath('{"jsonrpc":"2.0","id":1,"method":"server/discover"}', 'error.code', '-32601',
    'metodo novo faz o cliente voltar ao initialize');
  CheckPath('{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"nada"}}',
    'error.code', '-32602', 'ferramenta desconhecida');
  CheckPath('{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"sum","arguments":[1]}}',
    'error.code', '-32602', 'argumentos fora do formato');

  { lista: esquema sempre objeto, e o risco vira aviso para a IA }
  O := Ask('{"jsonrpc":"2.0","id":1,"method":"tools/list"}');
  try
    Tool := O.FindPath('result.tools[2]');
    Check(PathText(TJSONObject(Tool), 'inputSchema.type') = '"object"', 'esquema vazio vira objeto');
    Check(PathText(O, 'result.tools[0].annotations.readOnlyHint') = 'true', 'leitura');
    Check(PathText(O, 'result.tools[3].annotations.destructiveHint') = 'true', 'apagar e destrutivo');
    Check(PathText(O, 'result.tools[3].annotations.readOnlyHint') = 'false', 'apagar nao e leitura');
  finally
    O.Free;
  end;

  CheckPath('{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"sum","arguments":{"a":20,"b":22}}}',
    'result.content[0].text', '"42"', 'soma');
  CheckPath('{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list"}}',
    'result.structuredContent.data[1]', '"dois"', 'lista dentro de objeto');

  { acento direto e escapado, e quebra de linha dentro do texto }
  O := Ask('{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"echo","arguments":' +
    '{"text":"A'#$C3#$A7#$C3#$A3'o\nna \u00e1gua"}}}');
  try
    { bytes, e nao texto: comparar com conversao esconderia acento perdido }
    Got := O.FindPath('result.content[0].text').AsString;
    SetCodePage(Got, CP_NONE, False);
    Check((Length(Got) = 15) and (Pos(#$C3#$A7#$C3#$A3'o'#10, Got) = 2) and (Pos(#$C3#$A1'gua', Got) = 11),
      Format('acentos: %d bytes', [Length(Got)]));
  finally
    O.Free;
  end;

  { apagar sem confirmacao nao executa }
  CheckPath('{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"erase"}}',
    'result.isError', 'true', 'apagar sem confirmar');
  Check(Host.Deleted = 0, 'nada foi apagado');

  { mensagem maior que o pedaco de leitura, e maior que o limite }
  Big := StringOfChar('x', 100000);
  O := Ask('{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"echo","arguments":{"text":"' + Big + '"}}}');
  try
    Check(O.FindPath('result.content[0].text').AsString = Big, 'mensagem grande inteira');
  finally
    O.Free;
  end;
  L := Talk(StringOfChar('y', AIMCP_MAX_LINE + 10) + #10'{"jsonrpc":"2.0","id":9,"method":"ping"}'#10);
  try
    Check((L.Count = 2) and (Pos('too large', L[0]) > 0), 'grande demais e recusada, e a conversa segue');
  finally
    L.Free;
  end;
end;

begin
  SetMultiByteConversionCodePage(CP_UTF8);
  Host := THost.Create;
  Registry := TAIToolRegistry.Create(nil);
  Server := TAIMCPServer.Create(nil);
  try
    Registry.RegisterTool('sum', 'Soma dois inteiros', '{"type":"object","properties":{"a":{"type":"integer"},' +
      '"b":{"type":"integer"}},"required":["a","b"]}', toolRiskSafe, @Host.Sum);
    Registry.RegisterTool('echo', 'Devolve o texto', '{"type":"object","properties":{"text":{"type":"string"}}}',
      toolRiskSafe, @Host.Echo);
    Registry.RegisterTool('list', 'Devolve uma lista', '', toolRiskRead, @Host.List);
    Registry.RegisterTool('erase', 'Apaga', '', toolRiskDelete, @Host.Erase);
    Server.ToolRegistry := Registry;
    Server.ServerName := 'teste-lazarus';
    Server.Instructions := 'Servidor de teste.';
    Server.AddTextResource('memory://guia', 'guia', 'Guia', 'text/plain', 'Texto do guia.');
    if ParamStr(1) = '--serve' then
    begin
      AIMCPServeStdio(Server);
      Exit;
    end;
    RunChecks;
  finally
    Server.Free;
    Registry.Free;
    Host.Free;
  end;
  if Failures > 0 then
  begin
    WriteLn('FAIL aimcp_stdio: ', Failures, ' de ', Checks);
    Halt(1);
  end;
  WriteLn('PASS aimcp_stdio: ', Checks, ' verificacoes');
end.

unit aimcp_stdio;

{$mode objfpc}{$H+}

{ Servidor MCP por entrada e saida padrao: o aplicativo de IA abre o programa e
  conversa com ele, uma mensagem JSON por linha, em UTF-8.

    Server := TAIMCPServer.Create(nil);
    Server.ToolRegistry := Registry;
    AIMCPServeStdio(Server);     // volta quando o aplicativo fecha a entrada

  Enquanto serve, NADA mais pode escrever na saida padrao (WriteLn estraga a
  conversa). Avisos vao para a saida de erro. Nao abre rede nem porta. }

interface

uses
  Classes, SysUtils, aimcp_server;

const
  { Linha maior que isto e recusada sem ocupar a memoria inteira. }
  AIMCP_MAX_LINE = 16 * 1024 * 1024;

{ Uma mensagem por linha de AInput, uma resposta por linha em AOutput. Devolve
  quantas respostas escreveu. Serve tambem para teste, com TMemoryStream. }
function AIMCPServeStreams(AServer: TAIMCPServer; AInput, AOutput: TStream): Integer;
function AIMCPServeStdio(AServer: TAIMCPServer): Integer;

implementation

procedure WriteLineTo(AOutput: TStream; const ALine: string);
var
  S: string;
begin
  { fpjson escapa quebra de linha dentro de texto; se sobrar alguma, e espaco }
  S := StringReplace(StringReplace(ALine, #13, ' ', [rfReplaceAll]), #10, ' ', [rfReplaceAll]) + #10;
  AOutput.WriteBuffer(S[1], Length(S));
end;

function AIMCPServeStreams(AServer: TAIMCPServer; AInput, AOutput: TStream): Integer;
var
  Buffer: array[0..8191] of Char;
  Line, Answer, Part: string;
  Count, Start, I: LongInt;
  TooLong: Boolean;

  procedure Finish;
  begin
    if TooLong then
      Answer := '{"jsonrpc":"2.0","id":null,"error":{"code":-32600,"message":"Message too large"}}'
    else
    begin
      Line := Trim(Line);
      Answer := '';
      if Line <> '' then
        try
          Answer := AServer.HandleRequest(Line);
        except
          { a conversa nao cai por causa de um pedido }
          on E: Exception do
          begin
            WriteLn(StdErr, 'MCP: ', E.ClassName, ': ', E.Message);
            Answer := '{"jsonrpc":"2.0","id":null,"error":{"code":-32603,"message":"Internal error"}}';
          end;
        end;
    end;
    Line := '';
    TooLong := False;
    if Answer <> '' then
    begin
      WriteLineTo(AOutput, Answer);
      Inc(AIMCPServeStreams);
    end;
  end;

  procedure Append(AFrom, ACount: LongInt);
  begin
    if (ACount <= 0) or TooLong then Exit;
    if Length(Line) + ACount > AIMCP_MAX_LINE then
    begin
      Line := '';
      TooLong := True;
      Exit;
    end;
    SetString(Part, PChar(@Buffer[AFrom]), ACount);
    Line := Line + Part;
  end;

begin
  Result := 0;
  Line := '';
  TooLong := False;
  repeat
    Count := AInput.Read(Buffer, SizeOf(Buffer));
    Start := 0;
    for I := 0 to Count - 1 do
      if Buffer[I] = #10 then
      begin
        Append(Start, I - Start);
        Start := I + 1;
        Finish;
      end;
    Append(Start, Count - Start);
  until Count <= 0;
  if (Line <> '') or TooLong then Finish;
end;

function AIMCPServeStdio(AServer: TAIMCPServer): Integer;
var
  Input_, Output_: THandleStream;
begin
  { sem isto, o acento em \u00e1 vira ? quando o sistema nao esta em UTF-8 }
  SetMultiByteConversionCodePage(CP_UTF8);
  Input_ := THandleStream.Create(StdInputHandle);
  Output_ := THandleStream.Create(StdOutputHandle);
  try
    Result := AIMCPServeStreams(AServer, Input_, Output_);
  finally
    Output_.Free;
    Input_.Free;
  end;
end;

end.

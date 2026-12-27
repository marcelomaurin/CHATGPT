# OpenAI MCP package

`openai_mcp` implementa um subconjunto interoperável do Model Context Protocol
sobre JSON-RPC 2.0, negociando a revisão `2025-11-25`:

- lifecycle: `initialize`;
- tools: `tools/list` e `tools/call`;
- resources: `resources/list` e `resources/read`;
- tipos separados para Tool, Resource, Prompt, Request, Response e Error;
- ponte temporária de tools remotas para `TAIToolRegistry`/`TAIAgent`.

## Transporte

- **Entrada e saída padrão** (`aimcp_stdio.pas`): o aplicativo de IA abre o seu programa e conversa com ele, uma
  mensagem por linha. É o que o Claude e outros aplicativos de computador usam. Não abre rede nem porta.
- **Memória** (`TAIMCPInMemoryTransport`): cliente e servidor no mesmo processo, para teste.

`IAIMCPTransport` permite outros. Ainda não há servidor por HTTP, autorização, assinaturas, prompts nem paginação, nem
cliente que abra um servidor externo.

### Servidor em um programa de console

```pascal
Registry.RegisterTool('sum', 'Soma dois inteiros', Schema, toolRiskSafe, @Host.Sum);
Server.ToolRegistry := Registry;
Server.Instructions := 'Para que este servidor serve.';
AIMCPServeStdio(Server);   { volta quando o aplicativo fecha }
```

Enquanto serve, nada mais pode escrever na saída padrão: um `WriteLn` estraga a conversa. Avisos vão para `StdErr`.
O programa não precisa de janela: use as unidades `nogui` da LCL.

No aplicativo de IA, a configuração tem este formato (o arquivo e o menu dependem do aplicativo):

```json
{ "mcpServers": { "meu-programa": { "command": "C:\\caminho\\programa.exe", "args": ["--serve"] } } }
```

### Versões

Atende `2025-11-25`, `2025-06-18`, `2025-03-26` e `2024-11-05`, pelo `initialize`. A revisão `2026-07-28` não usa mais
o `initialize`; o cliente oficial novo recebe `-32601` e volta sozinho para o modo anterior.

### Testes

- `tests/test_aimcp_stdio.lpr`: protocolo, erros, acentos e tamanhos;
- `tests/test_aimcp_stdio.py <executável>`: o **cliente oficial** (`pip install mcp`) falando com o servidor;
- `pacote/tests/mcp_protocol_test`: cliente e servidor da biblioteca.

## Segurança

No servidor, o risco da ferramenta vira aviso para a IA (`readOnlyHint`, `destructiveHint`), e a política do
`TAIToolRegistry` continua valendo: apagar, alterar e executar pedem confirmação em `OnConfirmTool` e, sem ela, são
recusados. Mensagem acima de 16 MB é recusada.

Tools MCP sem annotations são importadas pelo bridge como risco `Execute` e
exigem confirmação pela política padrão do `TAIToolRegistry`. `readOnlyHint` e
`destructiveHint` são usados quando informados. `Refresh` remove proxies antigos
antes de refletir a lista atual, evitando cópias permanentes desnecessárias.

Veja `samples/AI MCP/mcp_demo` para servidor, cliente, tool `sum`, resource e
execução da tool remota pelo `TAIAgent`.

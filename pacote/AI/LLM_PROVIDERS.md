# Arquitetura de LLM e providers

## Auditoria B01/C01

Antes desta revisão, toda a seleção de endpoint, headers, payload, parser e
transporte estava concentrada em `chatgpt.pas`. OpenAI, OpenRouter, Cerebras,
Ollama/local, Gemini, Claude e DeepSeek já eram aceitos, mas não existiam um
contrato genérico, factory, streaming, execução assíncrona ou cancelamento real.
`Cancel` era um método vazio. `TAIModelRegistry` existia parcialmente e mantinha
uma segunda lista de modelos.

Depois da revisão:

- `aillmproviders.pas` contém o único contrato `IAILLMProvider`, a base comum,
  providers concretos e `TAILLMProviderFactory`;
- `aillmmodelcatalog.pas` é a fonte de verdade dos metadados de modelos; o
  registry e as listas públicas de `TCHATGPT` consultam esse catálogo;
- `TCHATGPT` preserva as propriedades e `SendQuestion`, mas delega endpoint,
  headers, payload, parser e HTTP ao provider resolvido;
- `SendQuestionAsync`, streaming SSE OpenAI-compatible, estados e cancelamento
  real foram adicionados.

## Contrato e extensão

`IAILLMProvider` expõe identificação, endpoint padrão, montagem de request e
headers, parsing, envio, erro bruto e `Cancel`. Configurações comuns ficam em
`TAILLMProviderConfig`: endpoint, token, modelo, timeout, `MaxTokens`,
`Temperature`, prompt de sistema, prompt do usuário e streaming.

Para adicionar um provider, herde de `TAILLMProviderBase` ou
`TAILLMOpenAICompatibleProvider`, sobrescreva apenas o que divergir e registre a
classe em `TAILLMProviderFactory.CreateProvider`. Não coloque regras de provider
em formulários.

| Provider | Classe | Streaming | Temperature |
|---|---|---:|---:|
| OpenAI | `TAILLMOpenAIProvider` | SSE | sim |
| OpenAI-compatible | `TAILLMOpenAICompatibleProvider` | SSE | sim |
| llama.cpp | `TAILLMLlamaCppProvider` | SSE | sim |
| neural-api | `TAILLMNeuralAPIProvider` | SSE | sim |
| Ollama | `TAILLMOllamaProvider` | SSE | sim |
| OpenRouter | `TAILLMOpenRouterProvider` | SSE | sim |
| Cerebras | `TAILLMCerebrasProvider` | SSE | sim |
| DeepSeek | `TAILLMDeepSeekProvider` | SSE | sim |
| Gemini | `TAILLMGeminiProvider` | não neste transporte | sim |
| Claude | `TAILLMClaudeProvider` | não neste transporte | sim |
| Google Antigravity | `TAILLMAntigravityProvider` | não | não |
| ChatGPT (conta) | `TAILLMCodexProvider` | não | não |
| Kimi | `TAILLMKimiProvider` | SSE | não (fixa) |
| GLM, Qwen, Groq, Mistral, xAI | `TAILLMHostedCompatibleProvider` | SSE | sim |

## Conta, chave ou local

`GetAIProviderAccess` (ou `AILLMProviderAccess`, para quem usa só os provedores) diz como cada provedor é usado. Mostre isso na tela de escolha:

| Acesso | Provedores | Custo |
|---|---|---|
| `paAccount` | ChatGPT (conta), Google Antigravity | gasta o limite do plano que a pessoa já paga |
| `paKey` | OpenAI, Gemini, Claude, DeepSeek, Qwen, Kimi, GLM e outros | cobra por uso |
| `paLocal` | Ollama, llama.cpp, neural-api | nenhum |

**Regras das empresas, lidas em 27/12/2026. Confira antes de distribuir um programa:**

- **OpenAI:** o uso do plano é voltado a programas de código aberto ou que rodam na máquina da pessoa. Programa pago ou
  hospedado precisa pedir autorização.
- **Google:** desde 18/06/2026 a conta comum não funciona mais no Gemini CLI; o caminho é o Antigravity. Os termos dele
  restringem o acesso por programa de terceiros, e não há resposta oficial sobre chamar o `agy` a partir de outro
  programa. O risco de bloqueio é da conta da pessoa: avise na tela.
- **Anthropic:** não permite oferecer o login do Claude em produto de terceiros sem aprovação. Por isso o Claude fica só
  por chave.
- **DeepSeek, Qwen, Kimi e GLM** são empresas da China. Não envie dado pessoal, de saúde ou de prefeitura sem autorização
  de quem responde por ele.

## ChatGPT pela conta

```pascal
Chat.Provider := AIP_CODEX;          // sem Token
case CodexLoginState of
  cxlNotInstalled: { orientar a instalar o Codex da OpenAI };
  cxlNotLoggedIn:  StartCodexLogin(Erro);   // depois de um clique da pessoa
  cxlAPIKey:       { conectado por chave: cobra por uso, o pedido é recusado };
  cxlAccount:      Chat.SendQuestion('Oi');
end;
```

O pedido roda só de leitura, numa pasta vazia, e não guarda a sessão. `CustomModel` vazio usa o modelo da conta.

`Temperature` é limitada por `TCHATGPT` à faixa 0..2, usa 0,7 como padrão e é
incluída nos payloads compatíveis. `CustomModel`, quando preenchido, prevalece
sobre os enums antigos. Os enums continuam disponíveis para projetos legados.

## Google Antigravity (agente)

O Antigravity não tem API HTTP pública. `TAILLMAntigravityProvider`
(`aiantigravitybridge.pas`) executa o CLI oficial `agy` em modo não interativo
(`agy -p ... --output-format json`) e lê o campo `response` do JSON. Assim a
pergunta passa pela camada de agente do Antigravity (contexto do workspace,
ferramentas, planejamento), e não só pelo modelo.

Requisitos: CLI `agy` instalado e logado (`%USERPROFILE%\.geminiingy.exe`
ou no PATH). Os modelos do catálogo vêm de `agy models` (2026-12-05);
`ListAntigravityModels` consulta a lista atual da conta.

```pascal
Chat.Provider := AIP_ANTIGRAVITY;
Chat.CustomModel := 'claude-sonnet-5-5-medium'; // vazio = primeiro do catálogo
Chat.AntigravityWorkDir := 'D:\meu\projeto';   // workspace do agente
Chat.AntigravityMode := '';                    // accept-edits, auto ou plan
Chat.Timeout := 600000;                        // agentes podem demorar
Chat.SendQuestion('Explique o que a unit principal faz.');
```

`URL` pode apontar para outro `agy.exe`. Prompts acima de 24 000 caracteres
são gravados em `.antigravity_bridge` dentro da pasta de trabalho e o agente é
instruído a lê-los. `AntigravitySkipPermissions` passa
`--dangerously-skip-permissions`: o agente executa ferramentas sem pedir
aprovação, então use só em pastas descartáveis. Sem ele, criar e editar
arquivos dentro de `AntigravityWorkDir` funcionou nos testes; outras ações que
exigem aprovação podem falhar no modo não interativo.

Teste: `tests/antigravity_provider_test` (offline sempre; chamadas reais quando
o `agy` está instalado, consumindo cota; use `--offline` para pular).

## Uso com TCHATGPT

O fluxo síncrono existente continua válido:

```pascal
Chat.Provider := AIP_OPENAI_COMPATIBLE;
Chat.URL := 'http://localhost:8000/v1/chat/completions';
Chat.CustomModel := 'meu-modelo';
Chat.Temperature := 0.4;
Chat.SendQuestion('Olá');
```

Para não bloquear a UI:

```pascal
Chat.Streaming := True;
Chat.OnStreamData := @ReceberTrecho;
Chat.OnRequestComplete := @Concluir;
Chat.SendQuestionAsync('Olá');
```

As transições são `Idle -> Connecting -> Receiving -> Completed`, com saídas
alternativas `Cancelled` e `Error`. `Receiving` ocorre quando chega o primeiro
trecho. `Cancel` chama `TFPHttpClient.Terminate`, encerra depois do chunk atual e
permite outra requisição no mesmo componente.

Nos métodos assíncronos, `OnStreamStart`, `OnStreamData`, `OnStreamEnd`,
`OnStateChange`, `OnRequestError` e `OnRequestComplete` são entregues na thread
principal. No método síncrono, os eventos rodam na thread que fez a chamada.
Não destrua controles a partir de callbacks síncronos executados por uma worker
criada pelo próprio aplicativo.

Veja `samples/AI/llm_provider_demo`, `samples/AI/async_chat_demo` e o teste
`tests/llm_provider_streaming_test`.

## Diagnóstico de conta local no Windows

No AITestLLM, cada provedor mantém URL, modelo e token separados durante a sessão.
Ao trocar para ChatGPT (conta) ou Google Antigravity, deixe URL vazia para
detecção do CLI ou indique o executável local. O modelo padrão vem da conta;
escolha um modelo explicitamente apenas se ele estiver disponível.

Em PowerShell, sem exibir chaves ou tokens:

```powershell
Get-Command codex, agy, claude -ErrorAction SilentlyContinue | Select-Object Name, Source
codex --version
codex login status
agy --version
agy models
claude --version
```

O provedor Anthropic Claude deste framework usa API com chave; o login do
Claude Code não é uma chave da API. Não copie tokens de sessão para o campo Token.

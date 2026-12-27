# Changelog - Lazarus AI Suite

Todas as alterações relevantes para a suíte de componentes Lazarus AI Suite serão registradas neste arquivo.

## [Não lançado]

### Adicionado
- **AI Project Core**: `aipasswordkey.pas`, PBKDF2-HMAC-SHA256 para conferir a senha de uma pessoa sem guardar a senha, com bytes
  sorteados pelo sistema e código de convite. `aisha256.pas` ganha `AISha256Compress` e ficou mais rápida. Teste `test_aipasswordkey`.
- **AI Project Core**: `TAIReviewLog` guarda propostas de mudança por item, campo a campo, com o antes e o depois, e a decisão de
  cada uma (`Propose`, `Decide`, `Reopen`). Registro sem propostas continua gravado como antes. Teste `test_aireviewcycle`.
- **AI Project Core**: `TAITaskSheet` (`aitasksheet.pas`), ficha detalhada de uma tarefa em 14 partes, com a conferência do que falta.
  Usado pelo MultiProject. Teste `test_aitasksheet`.
- **AI Project Core**: `TAIApprovalLog` (`aiapprovallog.pas`), aprovação opcional de um documento por versão, com regras, pedidos,
  respostas informadas por outra pessoa ou dadas pelo aprovador, e histórico. Usado pelo MultiProject. Teste `test_aiapprovallog`.
- **AI Project Core**: `TAIDocLog` (`aidocversions.pas`), documento em capítulos com versões, impressão digital SHA-256
  do conteúdo, confirmação e comparação do que entrou e saiu. Teste `test_aidocversions`.
- **AI Project**: `TAIDocView` (`aidocview.pas`), leitura desse documento numa folha, com índice, tabelas, imagens, ações
  por trecho e comparação. O aviso de um capítulo pode ter duas saídas (`OnNote`, `OnNote2`). As colunas compridas de uma tabela dividem a largura conforme o texto. Criada por código. Teste `test_aidocview`. Windows ainda não ensaiado.
- **AI Output**: `TAIDOCXWriter` ganha título, imagem PNG e JPEG, sumário com links, rodapé com número de página, legenda,
  quebra de página, largura das colunas e `SaveToStream`; o título da tabela agora sai em XML que o Word aceita e as tabelas
  têm borda. As chamadas antigas continuam. Teste `test_aidocxwriter`.
- **AI Project Core**: `aiquantity.pas` lê medidas em texto livre em português ("no máximo 30 cm") sem IA, e
  `TAIConflictLog` (`aiconflictlog.pas`) registra o que não combina num projeto. `TAISurvey.SwapRequirement` troca um
  requisito só. Usados pelo MultiProject. Teste `test_aiconflictlog`.
- **AI Project Core**: `TAIReferenceLog` (`aireferencelog.pas`), registro das imagens, endereços e ideias mostrados num
  projeto, com origem, o que vale de cada um e escolha entre opções; e `aisha256.pas`, SHA-256 só com a FCL. Usados
  pelo MultiProject. `Illustrate` troca uma ideia da IA pelo desenho dela. Teste `test_aireferencelog`.
- **AI Project Core**: `TAIDecisionLog` guarda as saídas de uma dúvida e o que cada uma muda (`SetOptions`, campo `options`).
  Registro sem saídas continua gravado como antes.
- **AI Project Core**: `TAISurvey` (`aisurvey.pas`), levantamento com itens, a fala que sustenta cada resposta e requisitos
  numerados. Usado pelo MultiProject. Teste `test_aisurvey`.
- **AI**: `TAIUnifiedLLM` ganhou `WorkingDir` e `AgentMode`, para os provedores de conta. Sem `WorkingDir`, o Antigravity
  trabalha na pasta atual do programa. `StartCodexLogin` funciona no Linux sem programa de terminal instalado.
- **AI Project**: `TAIChatView` (`aichatview.pas`), conversa com falas, cartões, botões, tabelas e imagens, que não rola
  sozinha enquanto a pessoa lê; e `TAIStepBar` (`aistepbar.pas`), barra de fases. Os dois respondem ao teclado e à
  escala da tela. Usados pelo MultiProject. Teste `test_aichatview`. Windows ainda não ensaiado.
- **Sample** `pacote/samples/AI/ai_access_demo`: testa a IA pela conta (ChatGPT, Google), por chave ou por modelo local,
  com botão para entrar com o ChatGPT e resultado para copiar, sem a chave.
- **Catálogo de modelos** revisto em 27/12/2026: GPT-6.3 Astra e GPT-6.1 Terra, Gemini 4 Neon e Carbon, Claude Sonnet 5.6,
  Opus 5.6 e Fable 5.2, Qwen 4 Max, Qwen 3.8 no Groq. Saíram da lista sugerida, mas continuam aceitos pelo nome:
  GPT-4.1 (desligado em 14/01/2027), GPT-6 Sol e Astra, GPT-6.2 Astra, Gemini 4 Argon, Claude 5.5 (Sonnet e Opus) e Fable 5.1.
- **Samples**: dez deles tinham lista de modelos escrita à mão, com nomes já desligados; agora leem o catálogo.
  `codeassistant_demo` e `AITestLLM` voltaram a compilar em 64 bits.
- **AI**: provedores **Kimi** (`AIP_KIMI`, Moonshot AI) e **GLM** (`AIP_GLM`, Z.ai), por chave de API, com os modelos das
  páginas oficiais em 27/12/2026. DeepSeek e Qwen já existiam. Montagem do pedido testada; chamada real não ensaiada.
- **AI**: provedor `AIP_CODEX`, **ChatGPT pela conta** (`aicodexbridge.pas`): usa o plano do ChatGPT da pessoa, pelo
  programa oficial Codex, sem chave paga por uso. Recusa o pedido se o Codex estiver com chave de API, não repassa
  `OPENAI_API_KEY` nem `CODEX_API_KEY`, e roda só de leitura numa pasta vazia. `CodexLoginState` diz se há conta
  conectada e `StartCodexLogin` abre o login oficial. Teste `test_aicodexbridge`. A resposta com conta de verdade e o
  Windows ainda não foram ensaiados.
- **AI**: `GetAIProviderAccess`, que separa os provedores por **chave** (`paKey`, cobra por uso), **conta** (`paAccount`,
  gasta o limite do plano: ChatGPT e Google Antigravity) e **local** (`paLocal`).
- **AI**: `aillmlocalcli.pas`, base dos provedores por conta; o do Antigravity passou a usá-la, sem mudar o resultado.
- **AI MCP**: `aimcp_stdio.pas` (`AIMCPServeStdio`), servidor MCP por entrada e saída padrão: aplicativos de IA usam as
  funções de um programa Lazarus. Conferido com o cliente oficial. `TAIMCPServer` ganhou `ping`, `Instructions`,
  avisos de risco por ferramenta (`AnnounceRisk`) e negociação de versão. Testes `test_aimcp_stdio` (`.lpr` e `.py`).
  **Corrigido:** a resposta devolvia o `id` numérico como texto e respondia a notificações, o que impedia o uso com
  clientes de verdade.
- **AI Industrial**: `aimotionaxis.pas` / `TAIMotionAxis`, simulação determinística de eixo de passo em malha aberta (fuso/correia, perfil triangular/trapezoidal, curva torque × velocidade, posição comandada e real, estol e limites, histórico SI); sem I/O físico. Teste `test_aimotionaxis`. Cancelamento cooperativo opcional de `RunMotionAxis`, sem resultado parcial; teste de interrupção e reexecução. Validação de compilação da extensão pendente.
- **AI Project Core**: `TAIBackgroundAsk` (`aibackgroundask.pas`), pedido demorado fora da linha principal, com andamento,
  cancelar e descarte da resposta atrasada. Sem LCL. Teste `test_aibackgroundask`.
- **AI**: os provedores de LLM põem o código HTTP no erro (`HTTP 401: ...`) quando o servidor recusa o pedido.
- **AI Project Core**: `TAIDecisionLog` (`aidecisionlog.pas`), registro de dúvidas e decisões com resposta,
  evidência, aprovador e datas, gravado em JSON. Usado pelo MultiProject. Teste `test_aidecisionlog`.
- **AI Project Core**: `TAIReviewLog` (`aireviewcycle.pas`), ciclos de revisão em cascata com impacto por item,
  aprovação e histórico, e `AINextRevision`. Teste `test_aireviewcycle`.
- **AI Project Core**: `TAIFeasibilityLog` (`aifeasibilitylog.pas`), pareceres de viabilidade ligados ao escopo
  avaliado, com alternativas e aceite. Teste `test_aifeasibilitylog`.
- **AI Project Core**: `aitextpack.pas`, texto compactado com SHA-1; `TAIReviewLog` guarda a cópia da versão
  anterior. Teste `test_aitextpack`.
- **AI Project**: `TAIGanttView` e `TAIResourceView` aceitam nomes de meses e dias em outro idioma (`MonthNames`,
  `WeekdayLetters`), e `TAIGanttView.ColumnCaptions` troca só o título da coluna; em
  `TAIResourceView`, `ResourceCaption`. Vazio continua em português.
  Teste `test_aiprojectviews`.
- **AI Project Core**: `TAIChatTranscript` (`aichattranscript.pas`), conversa guardada em JSON. Teste
  `test_aichattranscript`.
- **Robótica (AI Industrial)**: núcleo sem interface para braços e outros robôs, base do MultiArm.
  `TAIRobotModel` (juntas rotativas/prismáticas, limites, TCP, garra, comunicação, capacidades,
  cinemática direta, perfil JSON `CHATGPT.RobotProfile` v1 e importação do formato do
  `TAI_Arm_robot`), `TAIRobotDriver` (contrato comum dos controladores com registro por
  identificador, habilitação explícita, autorização para movimento físico, recebido ≠ concluído),
  `TAIRobotSafety` (rejeita comandos inválidos antes do envio) e `TAIRobotFakeDriver` (driver de
  teste). Testes `test_airobot_model` e `test_airobot_driver`. Inventário em
  `pacote/DOC/AI Industrial/ROBOTICA_INVENTARIO.md`.

### Corrigido
- **AISockets / TAITCPServer**: passa a compilar e funcionar no Linux e no macOS (sockets BSD,
  sem bloqueio, com reaproveitamento de endereço); no Windows continua usando Winsock. Antes a
  unidade dependia de `Winsock2` e impedia, por exemplo, compilar o SimuCNC no Linux.

## [1.12.0] - 2026-12-05

### Adicionado
- **Ícones de paleta faltantes** (`pacote/generate_all_icons.py`): adicionados os recursos `.lrs` para `TAIBroadcastClient`, `TAIWebMCapture`, `TAIWebMPlayer`, `TAIWebMRecorder` (`openai_webrtc_paletteicons.lrs`), `TAIChromeCDP` (`openai_input_paletteicons.lrs`), `TAIUnifiedVideo` (`openai_video_paletteicons.lrs`), `TAITripo3DV3Client` (`aitripo3dclient_icon.lrs`), `TAIUnifiedImage` (`aiunifiedimage_icon.lrs`) e `TAIUnifiedSound`/`TAIHttpVoiceCloneEngine` (`aiunifiedsound_icon.lrs`).
- **NeuroGraph — Treino Contínuo com Captura Web** (`NeuroGraph/treino/capturador_web.py`, `treino_continuo.py`, `app_treino.py`, `interface_desktop.py`, `ustudio.pas`, `NeuroGraphEngine.pas`, `NeuroGraph/README.md`): suporte a captura de páginas web/Wikipédia em português e pipeline contínuo integrado ao Studio.

### Corrigido
- **Duplicidade e consistência de recursos `.lrs`** (`tests/ci_validate_icons.py`): removidos 6 arquivos `*_icon.lrs` avulsos duplicados (`aiwebrtc_client_icon.lrs`, `aidronefq777_icon.lrs`, `aiwifi_icon.lrs`, `aispeakersignature_icon.lrs`, `aijoystick_icon.lrs`, `aih264decoder_icon.lrs`) e seus `{$I ..._icon.lrs}` redundantes nas units de runtime, mantendo os recursos centralizados nos `*_paletteicons.lrs` dos pacotes. Validação final: 285/285 componentes com ícones válidos e 0 erros.
- **Compilação validada**: todos os 33 pacotes `.lpk` em `pacote/packages/`, os 4 projetos `.lpi` do `NeuroGraph`, `tests/ci_guard_fgx.py` (13/13) e `tests/run_pascal_regressions.py` (6/6) validados sem falhas.

## [1.11.0] - 2026-08-15

### Adicionado
- **`TAIMQTTClient` e Protocolo MQTT v3.1.1 Real** (`aimqtt.pas`, pacote `openai_industrial`):
  - Suporte a autenticação por usuário e senha (`Username` e `Password`), flags de conexão (`0x80` e `0x40`) e `CleanSession`.
  - Perfis integrados e baseados na especificação oficial de [test.mosquitto.org](https://test.mosquitto.org/): porta 1883 (não autenticado), porta 1884 (autenticado `rw`/`readwrite`, `ro`/`readonly`, `wo`/`writeonly`), modo descoberta de tópicos com usuário `wildcard` e suporte a brokers locais (`localhost:1883`).
  - Resolução de hostnames e DNS robusta via `WSAStartup` (WinSock2) e detecção automática de IP numérico vs Hostname (`gethostbyname` / `ResolveHostByName`).
  - Rastreamento e log em milissegundos `[hh:nn:ss.zzz]` para DNS, sockets TCP, pacotes `CONNECT`, `CONNACK` (decodificando códigos 0 a 5), `SUBSCRIBE`, `SUBACK`, `PUBLISH`, `PINGREQ`/`PINGRESP` e `DISCONNECT`.
- **Sample `mqtt_demo`** (`samples/AI Industrial/mqtt_demo/`):
  - Removido modo de simulação sintética; opera 100% com o protocolo MQTT real.
  - Componente `AIMQTTClient1` declarado nativamente no form `.lfm` e publicado na classe `TfrmMain`.
  - Barra de conexão com presets do `test.mosquitto.org`, campos para Host Real, Porta, Usuário, Senha e envio de telemetria JSON industrial em tempo real.
- **Sample `model3d_viewer_demo`** (`samples/AI Graphic/model3d_viewer_demo/`):
  - Componentes `AIModel3D1: TAIModel3D` e `AI3DModelViewer1: TAI3DModelViewer` incorporados diretamente no form `.lfm` com renderização real.
- **Runtimes OpenSSL 1.1.1.10**:
  - Resolução de biblioteca OpenSSL parametrizada para `runtime/OpenSSL/1.1.1.10` nas plataformas Win32 e Win64 em `airuntimepaths.pas` e `installer/dependencies.json`.

### Corrigido
- **Preservação de Erro de Socket no `TAIMQTTClient`**: Captura imediata do código de erro (`WSAGetLastError` / `SocketError`) antes do fechamento do socket via `CloseSocket`, formatando mensagens descritivas com `SysErrorMessage`.
- **Eliminação de Logs Duplicados**: Remoção de chamadas redundantes de `Log(llError, ...)` que já eram efetuadas pelo `TAIBaseComponent.SetError`.
- **Compilação de Pacotes e Samples**: Ajuste no caminho de busca de `openai_input.lpk` para incluir `AI Vision` (`aicamera_backend.pas`) e limpeza dos search paths de `mqtt_demo.lpi`.

## [1.10.0] - 2026-06-10

### Adicionado
- Novo componente `TAI_ARM_RobotControl` + sample atualizado para usá-lo.
- **Runtimes Python Embutidos**: Suporte para carregar interpretador portátil 32-bits e 64-bits (Python 3.12.6) a partir de `runtime/python/libs/windows` de forma transparente.
- **Amostras de Imagens de Alta Confiança**: Adição de 7 novas imagens JPG (`banana.jpg`, `coffee_mug.jpg`, `soccer_ball.jpg`, `goldfish.jpg`, `zebra.jpg`, `school_bus.jpg`, `sports_car.jpg`) facilitando o teste e validação do modelo com ImageNet.
- **Screenshots e Documentação**: Atualização do `README.md` com avisos de compatibilidade 64-bits (requisitada pelo TensorFlow) e inclusão da captura de tela `cnn_classifier_complete_demo.jpg`.

### Corrigido
- **FPU Exceptions (HDF5/TensorFlow)**: Mascaramento automático via `SetExceptionMask` evitando falhas e crashes silenciosos ao carregar pesos de rede neural CNN.
- **Crash em Execuções Consecutivas**: Correção do crash no segundo clique do botão "Execute Test". Agora a sessão ativa do Python e TensorFlow é reutilizada se o caminho da DLL/SO for o mesmo, evitando re-inicializações e vazamento de ponteiros de C.
- **Feedback Visual na UI**: O rótulo de status (`lblStatus`) agora mostra detalhadamente a classe identificada e a respectiva taxa de confiança ou erros detalhados.

## [1.9.0] - 2026-06-07

### ⚡ Breaking Changes
- **Componentes removidos da paleta**: `TAICameraInput`, `TAICFTVIP` e `TAIOSInputCapture` foram removidos de todos os pacotes `.lpk` e seus arquivos `.pas` foram deletados. Projetos existentes devem migrar para `TAICaptureSource`.

### Adicionado
- **`TAICaptureSource`** (`aicapturesource.pas`, pacote `openai_input`): componente unificado de captura com 5 modos via `SourceKind`:
  - `cskCameraLocal` — câmera USB/webcam nativa (VFW no Windows, V4L2 no Linux)
  - `cskCameraIPSnapshot` — snapshot HTTP/HTTPS de câmera IP com decodificação real via `TPicture`
  - `cskCameraIPRTSP` — RTSP (retorna erro claro, **não simula sucesso**)
  - `cskScreen` — captura de desktop com rastreamento opcional de mouse e teclado
  - `cskFile` — carregamento de frame a partir de arquivo de imagem (BMP, JPEG, PNG)
- **`aicapturesource_icon.lrs`**: ícone de paleta para `TAICaptureSource` (sigla `CS`, cor verde `C_INPUT`)
- **`capture_source_demo`** (`samples/AI Input/capture_source_demo/`): sample unificado demonstrando todos os 5 modos com preview compartilhado, log e 6 botões de ação
- **`DOC/AI Input/README.md`** e **`DOC/AI Input/TAICaptureSource.md`**: documentação completa do novo componente
- **`CHANGELOG.md`** (`pacote/`): histórico de versões do pacote criado

### Removido
- `AI Input/aicamera.pas` + ícone (`TAICameraInput`)
- `AI Input/aicftvip.pas` + ícone (`TAICFTVIP`)
- `AI Input/aioscapture.pas` + ícone (`TAIOSInputCapture`)
- `samples/AI Vision/camera_capture_linux_demo/`
- `samples/AI Native Vision/camera_capture_demo/`
- `samples/AI Input/os_capture_demo/`

### Modificado
- **`openai_input.lpk`**: `aicapturesource` adicionado; `aicamera`, `aicftvip`, `aioscapture` removidos
- **`openai_vision.lpk`**: `aicameracapture` removido; backends `aicamera_vfw/v4l2/backend` mantidos como units auxiliares internas
- **`hardware_net_demo/main.pas`**: migrado para `TAICaptureSource` (`cskCameraLocal` e `cskScreen`); `TAICFTVIP` removido
- **`COMPONENT_STATUS.md`** (`pacote/`): seção Input adicionada, componentes removidos movidos para Legacy
- **`README.md`** (`pacote/`): descrições dos pacotes e lista de samples atualizadas

### Guia de Migração

| Componente Antigo | Substituto | Configuração |
|---|---|---|
| `TAICameraInput` /| `TAICaptureSource` | `SourceKind := cskCameraLocal` |
| `TAICFTVIP` | `TAICaptureSource` | `SourceKind := cskCameraIPSnapshot` |
| `TAIOSInputCapture.CaptureScreen` | `TAICaptureSource.CaptureToBitmap` | `SourceKind := cskScreen` |
| `TAIOSInputCapture.TrackKeyboard` | `TAICaptureSource.TrackKeyboard` | ⚠️ padrão alterado de `True` para `False` |

---

## [1.8.0] - 2026-06-07

### Adicionado
- **AI Simulation — Ícones completos**: Todos os 13 componentes do pacote `openai_simulation` receberam ícones na paleta do Lazarus IDE (`TAIGridWorld`, `TAISimEntity`, `TAIEntityFactory`, `TAISimulationEngine`, `TAIRuleEngine`, `TAITriggerEngine`, `TAIMovementEngine`, `TAIEvolutionEngine`, `TAISimulationStats`, `TAIGridRenderer2D`, `TAIScenarioConfig`, `TAIScenarioGenerator`, `TAISimulationExporter`). Gerados 13 arquivos `.lrs` com cor identificadora verde-azulada.
- **`generate_all_icons.py`**: Adicionada cor `C_SIMULATION` e entradas para todos os componentes do pacote AI Simulation. Os `.pas` foram patchados automaticamente com `LResources` e bloco `initialization`.
- **`news/`**: Criada pasta de novidades diárias com arquivo `news/2026-06-07.md` documentando todas as alterações do dia.

### Corrigido
- **AI Vision — Ícones faltantes**: 4 componentes nativos de visão estavam sem ícone na paleta: `TAIImageInfo`, `TAIFrameBuffer`, `TAINativeImageFilter` e `TAIFrameDiff`. Criados os respectivos arquivos `.lrs` e adicionado bloco `initialization` em cada `.pas`.
- **`install_components.bat` / `install_components.sh`**: Adicionados `openai_simulation.lpk` eque estavam faltando nos modos `recommended` e `all`. Scripts agora executam `lazbuild --build-ide=` automaticamente ao final de uma instalação bem-sucedida.

---

## [1.7.0] - 2026-06-02

### Adicionado
- **TAIBaseComponent**: Nova classe base comum (`aibase.pas`) que unifica logs estruturados (`OnLog`, `TAILogLevel`, `TAILogEvent`), versão global da suíte (`AI_SUITE_VERSION`) e propriedades comuns de controle de erro (`Prompt`, `LastError`, `LastResult`, `LastSuccess`).
- **TAIGraphMap**: Novo componente de classificação textual local e explicável baseado em grafo ponderado de tokens (IA local leve, sem necessidade de LLM ou GPU externos).
- **TAIProject**: Novo componente coordenador de projetos de IA, permitindo carregar e salvar definições de forma segura e gerenciar modos de simulação.
- **TAIPipeline**: Novo componente para orquestrar esteiras operacionais e conectar percepção a modelos e a geradores de documentos. Suporta classificação local usando `TAIGraphMap` com o modo `pmGraphMapClassification`.
- **TAIPromptBuilder**: Varrimento inteligente de componentes e formulários com suporte a idiomas (Português, Inglês, Espanhol) e múltiplos formatos de saída (Text, Markdown, JSON).
- **TAIAgentSafety**: Camada de proteção física para agentes autônomos com normalização estrita de diretórios, fallbacks de portas de rede (como HTTPS para 443) e confirmações de ações com o evento `OnConfirmAction`.
- **aiagent_executors.pas**: Novo módulo contendo executores modulares desacoplados (`TAIAgentDocsExecutor`, `TAIAgentNetworkExecutor`, `TAIAgentIndustrialExecutor`, `TAIAgentMessagingExecutor`, `TAIAgentHardwareExecutor`) para processar ações físicas solicitadas pelo Agente.

### Modificado
- `TAIAgent` agora herda de `TAIBaseComponent` e armazena os detalhes da sua última tomada de decisão no novo objeto encapsulado `TAIAgentDecision`.
- Refatorado `TAIAgentResourceItem.Execute` para utilizar o despachante de executores modulares em vez de manter uma lógica monolítica gigante.
- Refatorado `TAIModbusClient`, `TAIMQTTClient` e `TAIIndustrialBridge` para herdar de `TAIBaseComponent`.
- `TAIMQTTClient` agora armazena os campos `LastTopic` e `LastPayload` ao receber mensagens de tópicos subscritos.
- Melhorada a injeção RTTI de propriedades em recursos de agentes com suporte a listas de segurança de propriedades permitidas (`AllowedProperties`) e bloqueadas (`BlockedProperties`), além de suportar tipos enums e inteiros longos de 64 bits (`Int64`).

### Corrigido
- Corrigido vazamento potencial de API Keys no `TAIProject.SaveToFile` criando a propriedade `SaveToken` desativada por padrão.
- Corrigida validação de caminho seguro no `TAIAgentSafety` prevenindo desvio com comparação prefixada estrita.
- Corrigido check de objeto `Action` nulo no método `RunAgent` da classe `TAIPipeline` para evitar falhas de Access Violation.
- Corrigido trecho de instrução de idioma misto no prompt do Agente (`entre las listadas` alterado para `entre as listadas`).

---

## [1.6.0] - 2026-05-xx

### Adicionado
- **AI Simulation — Pacote completo**: Implementados todos os componentes do pacote `openai_simulation` com demos funcionais: `robot_grid_demo`, `service_queue_demo`, `contamination_demo`, `warehouse_agents_demo`.
- Componentes adicionados: `TAIGridWorld`, `TAIGridCell`, `TAIGridBuffer`, `TAISimEntity`, `TAIEntityFactory`, `TAISimulationEngine`, `TAIRuleEngine`, `TAITriggerEngine`, `TAIMovementEngine`, `TAIEvolutionEngine`, `TAISimulationStats`, `TAIGridRenderer2D`, `TAIScenarioConfig`, `TAIScenarioGenerator`, `TAISimulationExporter`.
- **`graph_visualizer_demo`**: Demo corrigido com propriedades corretas de `TAIGraphVisualizer` e método de exportação visual.

### Documentado
- Bugs conhecidos registrados para `avatar_demo`, `contamination_demo`, `warehouse_agents_demo`, `service_queue_demo`, `graph_visualizer_demo` e `robot_grid_demo`.

---

## [1.5.0] - 2026-05-xx

### Adicionado
- **AI Native Vision Layer**: Implementada camada de visão nativa multiplataforma sem dependência do OpenCV:(backend Windows VFW nativo), `TAINativeImageFilter`, `TAIMotionTracker` (detecção por luminância), `TAIFrameBuffer`, `TAIFrameDiff`, `TAIFaceTracker` (rastreamento por template nativo).
- `TAIImageInfo`: Componente de metadados de imagem.
- Suporte a câmera Linux via V4L2 (`aicamera_v4l2.pas`) e Windows VFW (`aicamera_vfw.pas`) com abstração via `aicamera_backend.pas`.

### Modificado
- `TAIOpenCV` atualizado para usar runtime Python seguro com `TAISafeProcessRunner`.
- Detecção inteligente de runtime OpenCV com suporte a libraries placeholder identificadas por tamanho.

### Corrigido
- Corrigido `PreviewHandle` para usar `pnlCamera.Handle` antes de iniciar câmera no `opencv_vision_demo`.
- Corrigidos erros de compilação e incompatibilidade de tipos em demos de visão e câmera.

---

## [1.4.0] - 2026-05-xx

### Adicionado
- **Runtime OpenCV multiplataforma**: Adicionados templates de runtime para Windows x86/x64, Linux x64/arm64, Windows 7 x86/x64 (legado).
- **Scripts de instalação**: `install_components.bat` (Windows) e `install_components.sh` (Linux) com modos `core`, `recommended` e `all`.
- **Sistema de pacotes modular**: `openai_core`, `openai_ml`, `openai_graph`, `openai_output`, `openai_input`, `openai_python`, `openai_vision`, `openai_image`, `openai_voice`, `openai_industrial`, `openai_graphic`, `openai_agent`, `openai_simulation`.
- **Guia de instalação** (`INSTALL.md`) com instruções detalhadas para Windows e Linux.

### Adicionado (Runtime)
- Estrutura de distribuição para Linux x64, armhf, arm64.
- Gerador de `runtime.ini`, verificador de runtime e notas de distribuição.
- Perfis de requisitos: vision, ml, python, arm64.

---

## [1.3.0] - 2026-04-xx

### Adicionado
- **TAIOpenCV**: Componente de integração com OpenCV via Python runtime com detecção segura de biblioteca.
- **TAISafeProcessRunner**: Executor seguro de processos externos.
- **TAICrossLibLoader**: Carregador de biblioteca multiplataforma.
- **TAIRuntimePathResolver**: Resolvedor de caminhos de runtime.
- **TAIPlatformHelper**: Auxiliares de detecção de plataforma.
- Unidades de runtime de plataforma registradas no pacote core.

---

## [1.2.0] - 2026-04-xx

### Adicionado
- **Documentação completa de componentes** em `DOC/`: guias individuais para `TAIFrameProcessor`, `TAIFaceTracker`, `TAIMotionTracker`, `TAIAgent`, `TAIAgentSafety`, `TAIAgentExecutor`, `TPythonConnector`, `TAIOutputData`, `TAIOutputDocs` (PDF, Word, Excel, TXT), `TAIModel3D`, `TAI3DModelViewer`, `TAIAvatar3D`, `TAIScene3D`, `TYoloDetect`, `TFaceDetection`, `TCNNClassifier`, `TLSTMPredictor`, `TAIGraphMap`, `TAITrainingExporter`, `TAIDatasetAnalyzer`, `TAITrainingReport`, `TAIGraphVisualizer`, `TAIImageInfo`, `TAIFrameBuffer`, `TAIFrameDiff`, `TAINativeImageFilter`, `TAIMotionTracker` (nativo).
- **Ícones gerados** para todos os componentes existentes via `generate_all_icons.py` usando recursos BMP 24×24 px embutidos em arquivos `.lrs`.

---

## [1.1.0] - 2026-03-xx

### Adicionado
- Componentes de ML: `TNeuralNetwork`, `TPerceptron`, `TSOMMap`, `TAIDatasetGenerator`.
- Componentes de IA: `TCHATGPT`, `TAICodeAssistant`, `TTokenList`, `TAIWizardConfig`, `TAIModelRegistry`.
- Documentação inicial no `DOC/` para componentes de base.

---

## [1.0.0] - 2026-02-xx

### Adicionado
- Estrutura inicial do projeto com `funcoes.pas` e componentes base.
- Suporte a `funcoes.pas` com diretivas para Raspberry Pi.
- Matriz de compatibilidade de plataformas.
- Manifesto, histórico e documento legado do projeto.
# ⚙️ AI Project Core — Núcleo de Modelagem, Grafos e Cronogramas

A pasta **`pacote/AI Project Core/`** contém o motor matemático e as estruturas de dados fundamentais para planejamento de projetos, gerenciamento de dependências e cálculo de caminho crítico (CPM). Estes componentes compõem o pacote Lazarus [**`openai_project_core.lpk`**](../packages/openai_project_core.lpk).

---

## 🎯 Propósito do Módulo

Fornecer uma camada agnóstica de UI (sem dependência de formulários LCL) capaz de ser executada tanto no Lazarus desktop quanto em serviços console, servidores ou daemons em segundo plano:
- **Cálculo de Caminho Crítico (CPM):** Determinação de folgas livres/totais, datas de início mais cedo/tarde e identificação exata das tarefas críticas.
- **Grafo de Dependências com Detecção de Ciclos:** Validação de vínculos término-a-início (FS), início-a-início (SS), término-a-término (FF) e início-a-término (SF) com latências (lead/lag).
- **Calendário de Trabalho e Feriados:** Contabilização de dias úteis, jornadas de trabalho e feriados móveis/fixos nacionais.
- **Tipo de Tarefa e Empenho:** duração fixa, unidades fixas ou trabalho fixo, com Trabalho = Duração × Unidades, como no Microsoft Project.
- **Custos:** taxa por hora, custo por uso, material, custo fixo com acumulação no início, rateada ou no fim, e leitura e formatação de valores em R$ sem depender da configuração regional.
- **Histórico de Desfazer/Refazer (Undo/Redo):** Gerenciamento determinístico de alterações de projeto em memória.
- **Serialização JSON:** Carga e salvamento com preservação de integridade em formato leve e interoperável.

---

## 📂 Arquivos Fontes e Componentes

| Arquivo | Componente / Classe | Descrição |
|---|---|---|
| [`aicpmscheduler.pas`](aicpmscheduler.pas) | [`TAICPMScheduler`](aicpmscheduler.pas) | Algoritmo do Caminho Crítico (Critical Path Method). Calcula Early Start, Early Finish, Late Start, Late Finish, Total Float e Free Float. |
| [`aitaskgraph.pas`](aitaskgraph.pas) | [`TAITaskGraph`](aitaskgraph.pas) | Grafo direcionado de dependências entre tarefas, com ordenação topológica e validação de ciclos acíclicos (DAG). |
| [`aiworkcalendar.pas`](aiworkcalendar.pas) | [`TAIWorkCalendar`](aiworkcalendar.pas) | Calendário operacional: calcula datas úteis, horas úteis por dia, finais de semana e feriados nacionais. |
| [`aiprojectduration.pas`](aiprojectduration.pas) | [`TAIProjectDuration`](aiprojectduration.pas) | Modelagem de durações em horas, dias, semanas ou meses úteis com conversão precisa. |
| [`airesourceload.pas`](airesourceload.pas) | [`TAIResourceLoad`](airesourceload.pas) | Análise de capacidade e alocação de recursos humanos/máquinas, detectando superalocação e nivelamento. |
| [`aitasktype.pas`](aitasktype.pas) | `TAITaskType` | Tipo de tarefa (duração, unidades ou trabalho fixo) e empenho: funções puras que recalculam duração, trabalho e fator das unidades quando uma das três grandezas muda. |
| [`aicostmodel.pas`](aicostmodel.pas) | `TAICostBreakdown` | Custo de trabalho, por uso, material, recurso de custo e custo fixo; acumulação (início, rateada, fim), custo vencido numa data e dinheiro em texto (`R$ 1.234,50`). |
| [`aiundohistory.pas`](aiundohistory.pas) | [`TAIUndoHistory`](aiundohistory.pas) | Pilha transacional de desfazer/refazer para edições de projetos e tarefas. |
| [`aidecisionlog.pas`](aidecisionlog.pas) | `TAIDecisionLog` | Registro de dúvidas e decisões: pergunta, origem, resposta, evidência, aprovador e datas; resolver não apaga o item. |
| [`aisurvey.pas`](aisurvey.pas) | `TAISurvey` | Levantamento antes de começar um projeto: itens com resposta, estimativa ou motivo, sempre com a fala que sustenta, e requisitos numerados. Confirmar exige tudo resolvido; mudar reabre. |
| [`aireferencelog.pas`](aireferencelog.pas) | `TAIReferenceLog` | Imagens, endereços e ideias mostrados num projeto: de quem veio, o que vale de cada um, resumo do arquivo e escolha entre opções. Recusar guarda o motivo, não apaga. |
| [`aidocversions.pas`](aidocversions.pas) | `TAIDocLog` | Documento em capítulos com versões: rascunho muda, confirmada não; SHA-256 do conteúdo sem data; comparação de duas versões. |
| [`aiapprovallog.pas`](aiapprovallog.pas) | `TAIApprovalLog` | Aprovação opcional de um documento, por versão exata: quem aprova, um só ou todos, pedidos, respostas informadas ou diretas. Silêncio e prazo nunca aprovam; o registro só cresce. |
| [`aitasksheet.pas`](aitasksheet.pas) | `TAITaskSheet` | Ficha detalhada de uma tarefa, em 14 partes. Aponta parte vazia, valor sem unidade ou origem, palavra vaga sem número, ID que não existe, critério sem jeito de medir, medida diferente na ficha vizinha e texto copiado. Guarda a segunda leitura, a liberação e os pontos aceitos com motivo. |
| [`aiconflictlog.pas`](aiconflictlog.pas) | `TAIConflictLog` | O que não combina num projeto: conta certa trava, suspeita da IA é só pergunta. Descartada com motivo não volta enquanto os textos forem os mesmos. |
| [`aiquantity.pas`](aiquantity.pas) | `AIFindQuantities` | Medidas escritas em texto livre, em português: valor, unidade, limite (no máximo, pelo menos) e do que se fala. |
| [`aisha256.pas`](aisha256.pas) | `AISha256File` | SHA-256 de texto, stream e arquivo, só com a FCL. Serve para saber se um arquivo mudou. |
| [`aipasswordkey.pas`](aipasswordkey.pas) | `AIDerivePassword` | Senha de pessoa sem guardar a senha: PBKDF2 com HMAC-SHA256, sorteio do sistema e código de convite. |
| [`aireviewcycle.pas`](aireviewcycle.pas) | `TAIReviewLog` | Ciclos de revisão em cascata: motivo, revisão anterior e nova, conferência de cada item com impacto e texto, propostas de mudança campo a campo (antes e depois) com a decisão de cada uma, aprovação e histórico. |
| [`aifeasibilitylog.pas`](aifeasibilitylog.pas) | `TAIFeasibilityLog` | Pareceres de viabilidade: conclusão, razões, limites, alternativas e aceite, válidos só para o escopo avaliado. |
| [`aitextpack.pas`](aitextpack.pas) | `AIPackText`, `AITryUnpackText` | Texto compactado com impressão SHA-1 conferida, para guardar cópias dentro de um JSON. |
| [`aichattranscript.pas`](aichattranscript.pas) | `TAIChatTranscript` | Conversa guardada entre pessoa e assistente, com o trecho final limitado por tamanho. |
| [`aibackgroundask.pas`](aibackgroundask.pas) | `TAIBackgroundAsk` | Pedido demorado (uma pergunta à IA) fora da linha principal: um por vez, andamento, cancelar na hora e resposta atrasada descartada. Sem LCL. |
| [`aijsonutils.pas`](aijsonutils.pas) | [`TAIJsonUtils`](aijsonutils.pas) | Helpers para serialização de documentos de projetos, cronogramas e grafos em JSON. |
| [`aiproject_core.pas`](aiproject_core.pas) | `openai_project_core` | Unit de registro do pacote. |

---

## 🧪 Testes Automatizados Disponíveis

- [**`tests/test_aicpmscheduler.lpr`**](../../tests/test_aicpmscheduler.lpr): Validação do algoritmo CPM com 12+ cenários de teste de folgas e caminho crítico.
- [**`tests/test_aitaskgraph.lpr`**](../../tests/test_aitaskgraph.lpr): Validação com 61 verificações de ciclos, vínculos e ordenação topológica.
- [**`tests/test_aiworkcalendar.lpr`**](../../tests/test_aiworkcalendar.lpr): Teste de dias úteis e feriados nacionais.
- [**`tests/test_airesourceload.lpr`**](../../tests/test_airesourceload.lpr): Teste de nivelamento e histograma de carga de recursos.
- [**`tests/test_aitasktype.lpr`**](../../tests/test_aitasktype.lpr): 21 verificações dos três tipos de tarefa e do empenho.
- [**`tests/test_aidecisionlog.lpr`**](../../tests/test_aidecisionlog.lpr): 20 verificações do registro de dúvidas e decisões.
- [**`tests/test_aisurvey.lpr`**](../../tests/test_aisurvey.lpr): levantamento, regras de cada estado, ida e volta e trecho citado.
- [**`tests/test_aireferencelog.lpr`**](../../tests/test_aireferencelog.lpr): 34 verificações das referências e do SHA-256.
- [**`tests/test_aidocversions.lpr`**](../../tests/test_aidocversions.lpr): 37 verificações do documento com versões.
- [**`tests/test_aiapprovallog.lpr`**](../../tests/test_aiapprovallog.lpr): 49 verificações da aprovação por versão.
- [**`tests/test_aitasksheet.lpr`**](../../tests/test_aitasksheet.lpr): 35 verificações da ficha de tarefa.
- [**`tests/test_aiconflictlog.lpr`**](../../tests/test_aiconflictlog.lpr): 138 verificações das medidas em texto e das contradições.
- [**`tests/test_aireviewcycle.lpr`**](../../tests/test_aireviewcycle.lpr): 30 verificações dos ciclos de revisão.
- [**`tests/test_aifeasibilitylog.lpr`**](../../tests/test_aifeasibilitylog.lpr): 15 verificações dos pareceres de viabilidade.
- [**`tests/test_aitextpack.lpr`**](../../tests/test_aitextpack.lpr): 7 verificações do texto compactado.
- [**`tests/test_aichattranscript.lpr`**](../../tests/test_aichattranscript.lpr): 8 verificações da conversa guardada.
- [**`tests/test_aibackgroundask.lpr`**](../../tests/test_aibackgroundask.lpr): 21 verificações do pedido em segundo plano.
- [**`tests/test_aicostmodel.lpr`**](../../tests/test_aicostmodel.lpr): 22 verificações de custo, acumulação e valores em R$.
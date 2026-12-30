# NeuroGraph — Módulo Experimental (Protótipo Lazarus / Free Pascal)

> [!WARNING]
> **Status do Módulo:** O **NeuroGraph** é estritamente **experimental** e encontra-se em fase ativa de pesquisa e prototipação. **Ele pode não compor a lista final de componentes oficiais da suíte TCHATGPT.**

Módulo experimental do framework CHATGPT para investigar uma arquitetura híbrida de rede neural compacta e grafo associativo direcionado, com execução em Linux/ARM64 (Raspberry Pi 4 GB).

## Requisitos de arquitetura (discussão inicial)

- Tokens de entrada acionam uma única consulta ao grafo por interação.
- Propagação direcionada por no máximo três saltos, com atenuação por nível e pesos das arestas.
- A rede neural recebe os tokens originais e as ativações associativas ponderadas.
- Os tokens **de saída** da rede são candidatos a criar/reforçar relações no grafo, disponíveis apenas na próxima interação.
- Aprendizado incremental, conexões provisórias e confirmação para reduzir reforço de erros.
- Preservar ordem, papéis e contexto; conexões por coocorrência não são, por si, compreensão semântica.
- Medir consumo de RAM, latência, qualidade das respostas e crescimento do grafo; meta de operar no Raspberry Pi com 4 GB.

## Organização planejada

- `src/`: unidades Free Pascal para tokens, grafo esparso, propagação e atualização.
- `demo/`: aplicação de teste Lazarus.
- `tests/`: testes de direção, atenuação, persistência e aprendizado.
- `docs/`: especificação matemática e experimentos.

## Algoritmo inicial

1. Tokenizar a entrada preservando posições.
2. Ativar nós correspondentes e propagar por até três níveis com pesos e decaimento.
3. Selecionar ativações relevantes com orçamento de CPU/memória.
4. Reprocessar uma vez na rede neural compacta e gerar saída.
5. Propor atualizações de arestas direcionadas a partir dos tokens gerados, com confiança e validação.

Peso candidato: `w' = clamp((1 - lambda)*w + eta*ai*aj*confianca*relevancia, 0, 1)`.

**Estado do núcleo Pascal:** `src/NeuroGraphEngine.pas` e [lazarus_pure](lazarus_pure/README.md) implementam o motor v8 nativo (treino, inferência, aferição e formatos `.ngs`/`.ngm`) sem Python. Em 05/12/2026 o modelo `neurograph_pascal_v8.ngs` acertou 22/54 no holdout v7 pelo `--eval` nativo; não foi testado no Raspberry Pi. Veja [o estado medido](docs/CONTINUIDADE_NEUROGRAPH.md#atualização-de-05122026).

## Integração com Componentes da Suíte CHATGPT

As bibliotecas do núcleo NeuroGraph foram convertidas e integradas aos componentes oficiais da suíte CHATGPT preservando 100% de retrocompatibilidade com aplicações antigas:

- **`TAINeuroGraph`** (`pacote/AI Graph/aineurograph.pas`, pacote `openai_graph.lpk`): componente oficial herdado de `TAIBaseComponent` que encapsula o motor Wide & Deep (`TNGDeepEngine`), a sessão (`TNGSession`) e o motor nativo TinyGPT `int8` com KV-Cache (`TMachadoGPTEngine`).
- **`TTokenList`** (`pacote/AI/tokenizer.pas`, pacote `openai_core.lpk`): componente existente expandido com tokenizador **BPE (Byte Pair Encoding)** UTF-8 compatível com o formato `vocab`/`fusoes` do Machadinho, mantendo intactas todas as propriedades e métodos legados.
- **`TAIDatasetGenerator`** (`pacote/AI/aidatasetgenerator.pas`, pacote `openai_ml.lpk`): componente existente expandido com curadoria literária (normalização tipográfica, filtro de palavras `TRAVA`, split determinístico por documento sem vazamento e exportação JSON para NeuroGraph), mantendo intacta toda a API legada.

## Créditos e Inspirações

As melhorias de treinamento, tokenização BPE, quantização pós-treinamento `int8` por linha, amostragem *Nucleus (Top-p)* com temperatura, trava de palavras (`TRAVA`), inferência TinyGPT com KV-Cache e curadoria da base literária de Machado de Assis foram inspiradas diretamente no projeto **[Machadinho](https://github.com/mandelli05/machadinho)** ([página interativa](https://mandelli05.github.io/machadinho/)), desenvolvido por **Matheus Mandelli** (Engenheiro de IA · [LinkedIn](https://www.linkedin.com/in/matheusmandelli) · [Portfólio](https://mandelli05.github.io)).

- **Base literária de referência:** corpus público [Machado, do NLTK](https://www.nltk.org/nltk_data/), montado a partir de `machado.mec.gov.br` (domínio público).
- **Referências técnicas citadas pelo projeto original:** [nanoGPT](https://github.com/karpathy/nanoGPT) (Andrej Karpathy) e [LLMs-from-scratch](https://github.com/rasbt/LLMs-from-scratch) (Sebastian Raschka).

## Experimento contextual v7 em Python

Disponível em [experiments/contextual_v7](experiments/contextual_v7/README.md): ajuste de conexões pelo erro de previsão, geração token por token, estado recorrente e contexto persistente. Na publicação (13/11), em um teste pequeno separado do treino, a v7 obteve 51/54 decisões corretas, contra 37/54 da v6 recalibrada com os mesmos dados, com regressão na abstenção. Os pesos foram retreinados depois de observar esse teste e hoje dão 54/54; por isso o teste passou a ser de desenvolvimento e não mede mais generalização. Nove testes automatizados passam.

Os [pesos publicados](experiments/contextual_v7/results/neurograph_contextual_v7.ngs) e o [relatório completo](docs/contextual_v7_20261113.md) acompanham o código. Este experimento ainda não foi portado para Free Pascal nem testado no Raspberry Pi; não constitui um modelo geral de português.

## Treino contínuo

`treino/app_treino.py --continuo` (ou a aba *Treino Contínuo* do Studio) repete, por assunto: busca no YouTube, busca na internet, geração de pares pela IA configurada, treino do `.ngs` e exportação do `.ngm`. Todas as fontes são filtradas para português.

- `--videos-ciclo N`: vídeos do YouTube por ciclo (0 desliga).
- `--paginas-ciclo N`: páginas da internet por ciclo (0 desliga). A busca usa a Wikipédia em português (API pública, sem chave). Para buscar na web aberta, configure uma instância SearXNG em `treino/config.json` (`web.searxng_url`) ou na variável `NEUROGRAPH_SEARXNG_URL`, ou uma chave da Brave Search API em `BRAVE_API_KEY`. Páginas comuns só são baixadas se o `robots.txt` permitir; o texto bruto fica em `treino/dados/raw/web_<id>.json` e os pares recebem a categoria `web_curated`.
- Teste rápido da captura, sem treinar: `python treino/capturador_web.py "fotossíntese"`.

Os pares são extraídos pela IA do `neurograph_studio.ini`; revise o `dataset_curado.json`, porque um modelo local pequeno pode gerar erros factuais.

## Histórico e continuidade

Comece por [CONTINUIDADE_NEUROGRAPH.md](docs/CONTINUIDADE_NEUROGRAPH.md): decisões, resultados, limitações e próximos passos. O pacote original de 12/11 está preservado em [history/2026-11-12](history/2026-11-12/NEUROGRAPH_CONTINUIDADE_2026-11-12.json); o [teste noturno](docs/relational_holdout_20261113.md) permanece separado do experimento v7.

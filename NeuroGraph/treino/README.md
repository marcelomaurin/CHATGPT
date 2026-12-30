# Treinador do NeuroGraph via YouTube, PDF & IA ChatGPT

Módulo do ecossistema NeuroGraph para **coleta contínua e curadoria de conhecimento pedagógico em português (PT-BR)** através de:
1. **Vídeos educativos do YouTube** (legendas e transcrições automáticas/oficiais).
2. **Documentos e livros em PDF** (leitura local, segmentação semântica e curadoria).
3. **Curadoria com IA (ChatGPT / Heurística)**: extração de fatos conceituais e geração de pares de perguntas e respostas.
4. **Treinamento contínuo autoregressivo** do modelo `TokenGraph` do NeuroGraph com exportação para pesos binários `NGCTX007` (`.ngs`).

---

## 🎯 Arquitetura do Pipeline

```
  [ YouTube / PDF ]             [ ChatGPT / Heurística ]               [ NeuroGraph ]
  Busca de vídeos ou leitura --> Curadoria e extração       -->   Treinamento autoregressivo
  de documentos PDF em PT        Pares atômicos {P, R}           Pesos binários NGCTX007 (.ngs)
```

1. **`leitor_pdf.py`**:
   - Extrai texto integral de arquivos PDF usando `pypdf` ou `PyPDF2`.
   - Limpa quebras de linhas artificiais e remove ruídos estruturais.
   - Segmenta documentos longos em blocos semânticos para processamento com a IA.

2. **`capturador_youtube.py`**:
   - Localiza vídeos educativos em português por termos conceituais ("o que é...", "como funciona...").
   - Baixa e limpa legendas em português (`pt`, `pt-BR`) usando a biblioteca `youtube-transcript-api`.
   - Remove ruídos de áudio (marcadores de música, aplausos, carimbos de tempo).

3. **`curador_chatgpt.py`**:
   - Utiliza a IA do ChatGPT (OpenAI API / `gpt-4o-mini`) para:
     - Sugerir termos de busca didáticos para o YouTube.
     - Analisar textos (transcrições ou PDFs) e formular perguntas diretas e respostas concisas ($\le 60$ tokens).
   - Possui modo heurístico local que funciona offline mesmo se `OPENAI_API_KEY` não estiver definida.

4. **`treinador_neurograph.py`**:
   - Integra diretamente com o núcleo Python do NeuroGraph (`experiments/contextual_v7/model.py`).
   - Mescla a base existente do benchmark (`benchmark.json`) com os novos dados curados para evitar esquecimento catastrófico.
   - Ajusta os pesos das conexões via entropia cruzada (`TokenGraph.fit()`) e salva o novo binário `.ngs`.

5. **`app_treino.py`**:
   - Aplicativo com **menu interativo** e **interface de linha de comando** (CLI).

---

## 🚀 Instalação e Requisitos

O pipeline requer Python 3.10 ou superior e os seguintes pacotes já instalados:

```bash
pip install pypdf youtube-transcript-api openai numpy scipy
```

> **Nota sobre a chave da OpenAI:**
> Para usar o ChatGPT na curadoria, defina a variável de ambiente:
> ```powershell
> $env:OPENAI_API_KEY="sua_chave_aqui"
> ```
> Se a chave não for fornecida, o aplicativo funcionará no modo heurístico local.

---

## 💻 Como Usar

### 1. Interface Gráfica Desktop em Lazarus (Nativa)

O projeto conta com um aplicativo nativo desktop desenvolvido em **Lazarus / Free Pascal (LCL)** localizado em:
`NeuroGraph\treino\lazarus\`

#### Como Iniciar:
- **Duplo clique no inicializador:** [iniciar_treinador.bat](file:///D:/projetos/maurinsoft/CHATGPT/NeuroGraph/iniciar_treinador.bat)
- **Ou executando o binário compilado:**
  [neurograph_studio.exe](file:///D:/projetos/maurinsoft/CHATGPT/NeuroGraph/treino/lazarus/neurograph_studio.exe)
- **Para recompilar no Lazarus:**
  Abra o arquivo de projeto `neurograph_studio.lpi` no Lazarus IDE ou execute [compilar.bat](file:///D:/projetos/maurinsoft/CHATGPT/NeuroGraph/treino/lazarus/compilar.bat) com `lazbuild`.

#### Recursos da Interface Lazarus:
1. **Aba 🤖 Provedores & Modelos (TCHATGPT)**:
   - **Seleção de Provedores:** Suporta todos os 15 provedores oficiais (`OpenAI`, `OpenRouter`, `Cerebras`, `Local / Ollama`, `Google Gemini`, `Anthropic Claude`, `DeepSeek`, `OpenAI-compatible`, `llama.cpp`, `neural-api`, `RunPod`, `Groq`, `Mistral`, `xAI`, `Qwen`).
   - **Catálogo Dinâmico de Modelos:** Ao selecionar um provedor, lista automaticamente todos os modelos associados (ex: GPT-4o, GPT-4o-mini, o1, Gemini 2.0 Flash, Claude 3.7 Sonnet, DeepSeek R1, Llama 3.3 70B, etc.).
   - **URL / Endpoint:** Atualiza automaticamente com a URL padrão do provedor e modelo selecionado (editável para servidores locais ou customizados).
   - **Botão 🧪 Testar Conexão:** Envia um ping/pergunta de teste em tempo real com cronometragem em milissegundos e diagnóstico de erro.
   - **Interação Completa:** Envio de prompts, streaming de resposta e botão para enviar o par gerado direto ao dataset do NeuroGraph.
2. **Aba 🎥 Treinar via YouTube**:
   - Campo para tema ou conceito didático em português com controle de quantidade de vídeos.
   - Campo para colar URL direta de vídeo individual do YouTube.
3. **Aba 📄 Treinar via PDF**:
   - Diálogo nativo de seleção de arquivos (`TOpenDialog`) para escolher qualquer apostila ou livro `.pdf`.
   - Controle de quantidade de pares conceituais a extrair do documento.
4. **Aba 💬 Conversar com o NeuroGraph**:
   - Campo para enviar perguntas com resposta imediata e histórico visual das respostas geradas pelo modelo.
5. **Aba 📊 Dataset Consolidado**:
   - Visualização em tempo real de todos os fatos aprendidos (`dataset_curado.json`), estatísticas e botão para retreinar o modelo completo.
6. **Console de Log Inferior**:
   - `TMemo` de log em tempo real com `TProgressBar` alimentado via `TProcess`, permitindo acompanhar o progresso das épocas sem congelar a tela.

---

### 2. Modo Console Interativo (Menu Amigável)

```powershell
python D:\projetos\maurinsoft\CHATGPT\NeuroGraph\treino\app_treino.py
```

Opções disponíveis no menu:
1. Buscar tema educativo no YouTube, curar e treinar.
2. Processar URL ou ID específico de vídeo do YouTube.
3. **Processar documento PDF local (extrair texto, gerar perguntas/respostas com IA e treinar).**
4. Retreinar o NeuroGraph com todo o dataset acumulado.
5. Fazer uma pergunta ao NeuroGraph treinado.
6. Ver estatísticas do dataset atual.

---

### 2. Linha de Comando (CLI Direta)

#### Treinar a partir de um arquivo PDF:
```powershell
python app_treino.py --pdf "C:\caminho\para\seu_documento.pdf" --max-pares 15
```

#### Buscar um tema no YouTube e treinar automaticamente:
```powershell
python app_treino.py --tema "energia solar" --max-videos 2
```

#### Processar um vídeo específico:
```powershell
python app_treino.py --video "https://www.youtube.com/watch?v=5Q0B273l5MQ"
```

#### Fazer perguntas ao modelo treinado:
```powershell
python app_treino.py --perguntar "o que é buraco negro"
```

---

## 📂 Estrutura de Arquivos Criada

- `dados/raw/`: Arquivos JSON com textos brutos de transcrições e PDFs lidos.
- `dados/processados/dataset_curado.json`: Coleção cumulativa de fatos conceituais `{question, answer}` prontos para o NeuroGraph.
- `modelos/neurograph_youtube.ngs`: Pesos binários do NeuroGraph gerados após o treinamento.
- `config.json`: Configurações de hiperparâmetros e limites.
- `bases/`: Bases isoladas gerenciadas por `gerenciador_bases.py`:
  - `bases/base_zerada/`: Base completamente zerada (`0` fatos em `dados/dataset_curado.json`, `incluir_base_legado: false`, modelos virgens `modelos/neurograph_zerado.ngs` e `.ngm`) para começar um dataset do zero sem contaminação.
  - `bases/base_pretreino/`: Base de pré-treino construída diretamente a partir dos **documentos de referência** (por padrão, as 243 obras públicas de Machado de Assis do projeto exemplo Machadinho — `machado.zip` / `machado.mec.gov.br`, com limpeza `limpar`, `FORA`, filtro `TRAVA` e split por documento inteiro `231` treino / `12` validação holdout — ou qualquer pasta/arquivos `.txt`, `.md`, `.pdf` passados pelo usuário via `--docs-referencia`):
    - `documentos_referencia/`: Documentos de referência limpos/armazenados localmente.
    - `dados/corpus_treino.txt` e `dados/corpus_validacao.txt`: Corpus textual contínuo para pré-treino BPE / TinyGPT.
    - `dados/tokenizador_bpe.json`: Tokenizador BPE (1.024 fichas) treinado nos documentos de referência.
    - `dados/dataset_pretreino.json`, `dados/dataset_validacao.json`, `dados/pretreino_completo.json` e `dados/documentos_index.json`: Pares de continuação e catálogo extraídos diretamente dos documentos de referência.
    - `modelos/`: Pesos pré-treinados `.ngs`, `.ngm`, `.ngq8` e TinyGPT `int8` (`tinygpt_pretreino/`).
  - `bases/base_legado_backup/`: Backup automático de segurança do acervo anterior antes de qualquer reset ou troca de base.

### Comandos de Gerenciamento de Bases e Pré-Treino

```powershell
# Criar/ativar base zerada (faz backup automático do acervo atual e zera o dataset)
python treino\app_treino.py --zerar-dataset

# Montar/ativar a base de pré-treino com os documentos de referência (padrão: Machado/Machadinho)
python treino\app_treino.py --criar-base-pretreino --ativar-base base_pretreino

# Montar a base de pré-treino com documentos de referência próprios do usuário (.txt, .md, .pdf)
python treino\app_treino.py --criar-base-pretreino --docs-referencia "C:\meus_documentos_referencia"

# Executar pré-treino limpo sobre os documentos de referência (Python TokenGraph)
python treino\app_treino.py --pretreinar base_pretreino

# Executar pré-treino nativo Free Pascal (Deep MLP + int8 e TinyGPT BPE com auditoria medir.py)
NeuroGraph\bin\neurograph_native.exe --pretreinar
NeuroGraph\bin\neurograph_native.exe --train-gpt --machado-corpus NeuroGraph\treino\bases\base_pretreino\documentos_referencia --gpt-steps=40 --save-gpt NeuroGraph\treino\bases\base_pretreino\modelos\tinygpt_pretreino --bench-machado

# Treinar TODOS os documentos de referência (com grafo, sem grafo ou comparativo A/B + GPU OpenGL)
python treino\app_treino.py --treinar-todos-docs --com-grafo --usar-opengl
python treino\app_treino.py --treinar-todos-docs --sem-grafo --usar-opengl
python treino\app_treino.py --comparar-grafo --usar-opengl --epochs 40

# Testar aceleração GPU OpenGL 4.3+ Compute Shaders (Free Pascal e Python)
NeuroGraph\bin\neurograph_native.exe --bench-opengl
python treino\app_treino.py --bench-opengl

# Listar todas as bases disponíveis
python treino\app_treino.py --listar-bases
```

# NeuroGraph v8 Native — 100% Free Pascal / Lazarus (Zero Python)

Este projeto implementa o **treinamento completo, camadas ocultas não-lineares (Deep MLP com ativação SiLU), persistência binária (`.ngs`), aferição de benchmarks e chat interativo** do **NeuroGraph** inteiramente em **Free Pascal / Lazarus nativo (`x86_64` / `ARM64`)**, sem qualquer dependência de Python, NumPy, SciPy ou DLLs externas.

---

## 1. Arquitetura Híbrida (Wide & Deep Residual TokenGraph v8)

A equação central em [`src/NeuroGraphEngine.pas`](../src/NeuroGraphEngine.pas) combina dois ramos treinados conjuntamente via **Backpropagation + AdamW** na CPU:

$$\text{Logits}(y_t \mid x) = \underbrace{x \cdot W_{\text{sparse}}}_{\text{Ramo Wide (Grafo Direto)}} + \underbrace{\text{SiLU}\!\left(\text{SiLU}(x_{\text{base}} \cdot W_1 + b_1) \cdot W_2 + b_2\right) \cdot W_{\text{out}}}_{\text{Ramo Deep (Camadas Ocultas Não-Lineares)}}$$

1. **Ramo Wide (Memória Associativa Direta):**
   - Preserva arestas esparsas direcionadas (`Feature -> Token`) para retenção imediata de fatos específicos, nomes próprios e transições diretas.
2. **Ramo Deep (Camadas Ocultas Não-Lineares $H_1 \to H_2$ com ativação $\text{SiLU}(u) = \frac{u}{1 + e^{-u}}$):**
   - Projeta as *features* atômicas da pergunta, morfologia (`stem4`, `stem5`), pares de conceitos (`cpair`), atenção de cobertura (`pending`) e histórico de diálogo em um espaço contínuo denso.
   - Resolve problemas **não-lineares inseparáveis** (como o **XOR Contextual / Polissemia**, onde o sentido da resposta se inverte conforme a combinação de dois fatores do contexto).

---

## 2. Estrutura de Arquivos

- [`../src/NeuroGraphEngine.pas`](../src/NeuroGraphEngine.pas): Motor completo em Pascal puro (`TNGDeepEngine`, `TNGSession`, tokenizador UTF-8 português, extrator morfológico, otimizador AdamW + Backpropagation, avaliador F1/EM e serializador `.ngs`).
- [`../src/NeuroGraphCore.pas`](../src/NeuroGraphCore.pas): Grafo esparso direcionado (`TNeuroGraph`) + classe `TNGDeepMLP` para camadas ocultas genéricas em CPU.
- [`neurograph_native.lpi`](neurograph_native.lpi) / [`neurograph_native.lpr`](neurograph_native.lpr) / [`unative.pas`](unative.pas): Aplicação Desktop Lazarus (GUI + CLI) para treinar, conversar e aferir modelos sem Python.
- [`compilar.bat`](compilar.bat): Script de compilação direta via `lazbuild`.

---

## 3. Como Compilar e Executar

### Compilar no Lazarus
```bat
C:\lazarus\lazbuild.exe --build-all NeuroGraph\lazarus_pure\neurograph_native.lpi
```

### Executar a Interface Gráfica (Studio + Player + Benchmark Nativo)
```bat
NeuroGraph\lazarus_pure\neurograph_native.exe
```

### Executar via Linha de Comando (CLI)
```powershell
# Auto-teste completo (Treina na CPU, avalia Holdout 54Q, testa XOR e responde pergunta):
.\NeuroGraph\lazarus_pure\neurograph_native.exe --self-test "--ask=descreva luma e nino" | Out-String
```

O `--self-test` treina do zero e grava o resultado em um arquivo temporário (`%TEMP%\neurograph_selftest_v8.ngs` e `.ngq8`); ele não altera `treino/modelos`. Para treinar e gravar o modelo de produção use `--train`; para só avaliar um modelo existente, `--eval --modelo <arquivo>`. A raiz do NeuroGraph é localizada a partir do executável ou pela variável `NEUROGRAPH_ROOT`.

### Execução com Componentes CHATGPT & Modo Machadinho (TinyGPT `int8` + BPE)
```powershell
# Inferência nativa em Free Pascal carregando o modelo int8 do Machadinho via TAINeuroGraph + TTokenList (BPE):
.\NeuroGraph\bin\neurograph_native.exe --machado-model C:\projetos\machadinho\modelo "--ask=Capitu olhou para mim e"

# Treinar BPE + NeuroGraph (Mini-Batch Multi-Thread AdamW, Label Smoothing, Best-Checkpoint e Auto-Balance):
.\NeuroGraph\bin\neurograph_native.exe --self-test --batch-size=64 --label-smoothing=0.05 --quant-int8

# Treinar TinyGPT do zero 100% em Free Pascal (Forward + Backward analítico + AdamW β2=0.98) e exportar modelo.json/modelo.bin int8:
.\NeuroGraph\bin\neurograph_native.exe --train-gpt --gpt-steps=40 --save-gpt .\saida_gpt_int8

# Auditoria completa estilo medir.py (Cross-Entropy, Perplexidade, Trigramas EM, Fidelidade Lexical e Cópia N-Grama):
.\NeuroGraph\bin\neurograph_native.exe --machado-model C:\projetos\machadinho\modelo --bench-machado
```

---

## 4. Créditos e Inspirações Técnicas

As técnicas de treinamento e inferência incorporadas ao `NeuroGraphEngine`, ao componente `TAINeuroGraph` (`openai_graph.lpk`), ao `TTokenList` (`openai_core.lpk`) e ao `TAIDatasetGenerator` (`openai_ml.lpk`) — incluindo **tokenização BPE com pré-tokenização por fronteira de palavra**, **Warmup linear + Cosine Decay**, **Global Gradient Clipping**, **AdamW desacoplado seletivo ($\beta_2 = 0.98$)**, **ativação GELU aproximada**, **quantização simétrica `int8` por linha**, **amostragem Top-p + temperatura**, **trava de palavras (`TRAVA`)** e **inferência TinyGPT com KV-Cache** — foram inspiradas diretamente no projeto **[Machadinho](https://github.com/mandelli05/machadinho)** ([demo online](https://mandelli05.github.io/machadinho/)), de autoria de **Matheus Mandelli** (Engenheiro de IA · [LinkedIn](https://www.linkedin.com/in/matheusmandelli) · [Portfólio](https://mandelli05.github.io)).

Base literária de referência: corpus público [Machado (NLTK)](https://www.nltk.org/nltk_data/) (`machado.mec.gov.br`), além das referências educacionais originais [nanoGPT](https://github.com/karpathy/nanoGPT) (Andrej Karpathy) e [LLMs-from-scratch](https://github.com/rasbt/LLMs-from-scratch) (Sebastian Raschka).

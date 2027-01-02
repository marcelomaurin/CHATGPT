# Treino nativo do NeuroGraph

O motor TNGDeepEngine usa a opção de GPU existente. No executável Lazarus nativo, --usar-opengl solicita GPU, --usar-hibrido habilita também os workers de CPU e --usar-cpu desliga a GPU. Os nomes da interface antiga podem mencionar OpenGL. Consulte LastOpenGLStatus ou o monitor do treino para identificar o motor em uso. O autoteste OpenGL separado continua específico do OpenGL.

Em 64 bits o motor tenta carregar cuBLAS e o runtime CUDA da mesma série, primeiro 12 e depois 11. Para Windows com GTX 1070, use uma distribuição compatível com Pascal, por exemplo CUDA 12.6 com cuBLAS e suas dependências no PATH. O driver sozinho pode não fornecer essas DLLs. Para pular CUDA, defina NEUROGRAPH_GPU=opengl antes de iniciar. Se a inicialização falhar, tenta OpenGL e depois CPU. Uma falha de cálculo interrompe o lote antes de aplicar os gradientes.

A execução CUDA conserva as entradas e os pesos das duas multiplicações densas durante o lote. Duas filas com um evento compartilhado permitem calcular os gradientes dos pesos e das entradas em paralelo. A CPU ainda prepara dados, calcula ativações, softmax, grafo e AdamW. A divisão híbrida começa em 80% para GPU e se ajusta em janelas de pelo menos oito lotes com base no tempo dos dois ramos. A redução precede a atualização de pesos. A sobreposição efetiva depende da placa e das dimensões das matrizes. O motor Python e o MachadoGPT seguem independentes.

## Validação

Na pasta NeuroGraph, compile em uma pasta de testes com FPC e unidades FCL disponíveis.

```
fpc -Fusrc tests/ng_gpu_math.pas
fpc -Fusrc tests/ng_smoke.pas
```

O primeiro teste compara três produtos retangulares com referência escalar e informa SKIP GPU se não houver acelerador. O segundo usa 400 exemplos artificiais, verifica NGM direto e derivado, recarrega os arquivos e imprime tempos em ms. Aceita um prefixo de saída novo. Defina TEST_GPU=1 para híbrido e adicione GPU_ONLY=1 para GPU. Verifique o nome do motor antes de comparar tempos. Use o mesmo conjunto e tamanho de lote em cada execução. Os arquivos de teste ficam na pasta temporária quando não há prefixo.

A gravação de NGS inclui o NGM companheiro e propaga erros de escrita. O NGM independente recebe o conteúdo NGS diretamente no fim do fluxo. O checkpoint de pausa mantém os estados do otimizador e continua sendo uma gravação separada.

O Studio conserva a fila de treinos e os perfis de IA da versão principal. O treino de todos os documentos e o comparativo A/B passam o modo híbrido selecionado ao processo de treino. O pipeline Python pode delegar ao executável Pascal; CUDA/cuBLAS é do motor nativo, não do motor Python.

A validação dedicada `NeuroGraph validation` compila e testa o núcleo em Linux e Windows, tenta o caminho GPU/fallback, e valida a interface CUDA com uma biblioteca de teste síncrona executada na CPU. Essa biblioteca simula a ABI e os produtos matriciais; não prova desempenho, concorrência real ou compatibilidade de driver. O job Windows também tenta compilar Native, Studio, Player e Tester e executar os testes de OpenSSL e perfil DPAPI. A validação física na GTX 1070 continua necessária.

Os autotestes de OpenSSL e DPAPI usam o programa de console `tests/ng_runtime_check.pas`, com as mesmas unidades do Studio e limite de tempo. A compilação gráfica e a implantação de DLLs permanecem independentes.

As DLLs OpenSSL do repositório são Git LFS. Antes de compilar no Windows, execute `git lfs pull --include="runtime/OpenSSL/1.1.1.10/**" --exclude=""` na raiz do CHATGPT. O build verifica a assinatura PE, recusando arquivos ponteiro.

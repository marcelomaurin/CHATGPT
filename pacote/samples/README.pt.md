# 📂 Projetos de Demonstração (Samples)

> [!NOTE]
> Este diretório contém a suíte completa de exemplos desenvolvidos para demonstrar e testar todos os componentes de Inteligência Artificial, Aprendizado de Máquina (Machine Learning), Processamento de Imagens, Processamento de Sinais (DSP), Automação de Hardware e Geração de Documentos da Lazarus AI Suite.

## 🖥️ Demonstrações em Interface Gráfica (GUI)
Os exemplos a seguir são projetos visuais prontos para compilação e execução interativa através do Lazarus:

### 📦 AI

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[async_chat_demo](AI/async_chat_demo/)** | `pacote/samples/AI/async_chat_demo` | Chat visual assincrono com streaming, estados, Temperature e cancelamento. |
| **[ai_access_demo](AI/ai_access_demo/)** | `pacote/samples/AI/ai_access_demo` | Testa a IA pela conta (ChatGPT, Google), por chave de API ou por modelo local. |
| **[llm_provider_demo](AI/llm_provider_demo/)** | `pacote/samples/AI/llm_provider_demo` | Factory de providers, payload configuravel e catalogo central de modelos. |
| **[cnn_demo](AI/cnn_demo/)**<br><br>![cnn_demo](../../screenshots/cnn_demo.jpg) | `pacote/samples/AI/cnn_demo` | Classificação de imagens usando redes convolucionais com TensorFlow e Python. |
| **[face_detection_demo](AI/face_detection_demo/)** | `pacote/samples/AI/face_detection_demo` | Detecção e rastreamento facial em tempo real com OpenCV. |
| **[graphmap_demo](AI/graphmap_demo/)** | `pacote/samples/AI/graphmap_demo` | Classificação e mapeamento de texto usando grafos de tokens ponderados. |
| **[lstm_demo](AI/lstm_demo/)** | `pacote/samples/AI/lstm_demo` | Previsão gráfica de séries temporais com modelo LSTM via Python. |
| **[neural_network_demo](AI/neural_network_demo/)** | `pacote/samples/AI/neural_network_demo` | Treinamento e visualização local de redes neurais multicamadas (MLP). |
| **[perceptron_demo](AI/perceptron_demo/)** | `pacote/samples/AI/perceptron_demo` | Visualizador interativo do treinamento de um perceptron simples de camada única. |
| **[python_demo](AI/python_demo/)**<br><br>![python_demo](../../screenshots/python_demo.jpg) | `pacote/samples/AI/python_demo` | Playground interativo para testes e execução de scripts Python. |
| **[som_demo](AI/som_demo/)**<br><br>![som_demo](../../screenshots/som_demo.jpg) | `pacote/samples/AI/som_demo` | Agrupamento topológico visual de cores usando redes Self-Organizing Maps. |
| **[tokenizer_demo](AI/tokenizer_demo/)** | `pacote/samples/AI/tokenizer_demo` | Demonstração de processamento, segmentação e tokenização de textos. |
| **[visual_demo](AI/visual_demo/)** | `pacote/samples/AI/visual_demo` | Playground unificado reunindo várias demonstrações visuais e abas de teste. |
| **[yolo_demo](AI/yolo_demo/)** | `pacote/samples/AI/yolo_demo` | Detecção profunda de objetos com YOLOv8 via integração Python. |

### 📦 AI Agent

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[action_builder_recovery_test](AI Agent/action_builder_recovery_test/)** | `pacote/samples/AI Agent/action_builder_recovery_test` | Nenhuma descrição disponível. |
| **[agent_demo](AI Agent/agent_demo/)** | `pacote/samples/AI Agent/agent_demo` | Simulação de agentes inteligentes autônomos para tomada de decisão e disparo de saídas. |
| **[agent_rag_demo](AI Agent/agent_rag_demo/)** | `pacote/samples/AI Agent/agent_rag_demo` | Fluxo console TAIAgent -> TAIRAG -> TAIGraphMap -> TCHATGPT, com contexto, fontes e erros visíveis. |
| **[tool_call_demo](AI Agent/tool_call_demo/)** | `pacote/samples/AI Agent/tool_call_demo` | Tool segura e tool sensível com schema, política, rejeição e confirmação explícita. |
| **[agent_graph_demo](AI Agent/agent_graph_demo/)** | `pacote/samples/AI Agent/agent_graph_demo` | Grafo de Agent com condições, checkpoint/resume, aprovação humana, delegação e dry-run. |
| **[guardrail_demo](AI Agent/guardrail_demo/)** | `pacote/samples/AI Agent/guardrail_demo` | Guardrails de entrada, saída e tools com decisões estruturadas. |
| **[agent_memorymap_demo](AI Agent/agent_memorymap_demo/)** | `pacote/samples/AI Agent/agent_memorymap_demo` | Demonstração de fluxo multiagente com histórico estruturado persistente no componente TAIMapaDeMemoria. |
| **[agent_serial_demo](AI Agent/agent_serial_demo/)** | `pacote/samples/AI Agent/agent_serial_demo` | Nenhuma descrição disponível. |
| **[agent_task_memory_action_demo](AI Agent/agent_task_memory_action_demo/)** | `pacote/samples/AI Agent/agent_task_memory_action_demo` | Demonstração visual avançada de fluxo multiagente orientado por tarefas, com mapa de memória e execução simulada/real de ações. |
| **[tests](AI Agent/agent_serial_demo/tests/)** | `pacote/samples/AI Agent/agent_serial_demo/tests` | Nenhuma descrição disponível. |

### 📦 AI Core

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[AITestLLM](AI Core/AITestLLM/)**<br><br>![AITestLLM](../../screenshots/AITestLLM.jpg) | `pacote/samples/AI Core/AITestLLM` | Nenhuma descrição disponível. |
| **[codeassistant_demo](AI Core/codeassistant_demo/)** | `pacote/samples/AI Core/codeassistant_demo` | Assistente interativo de código para refatoração e documentação automática em Pascal. |
| **[pipeline_full_demo](AI Core/pipeline_full_demo/)** | `pacote/samples/AI Core/pipeline_full_demo` | Criação e execução de pipelines complexos de processamento sequencial de texto. |

### 📦 AI DBase

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[ai_sqlite_query_assistant_demo](AI DBase/ai_sqlite_query_assistant_demo/)**<br><br>![ai_sqlite_query_assistant_demo](../../screenshots/ai_sqlite_query_assistant_demo.jpg) | `pacote/samples/AI DBase/ai_sqlite_query_assistant_demo` | Assistente de consulta SQL em linguagem natural usando ChatGPT e SQLite. |
| **[db_dictionary_demo](AI DBase/db_dictionary_demo/)**<br><br>![db_dictionary_demo](../../screenshots/db_dicitionary_demo.jpg) | `pacote/samples/AI DBase/db_dictionary_demo` | Extrator visual de dicionário de dados e metadados de bancos SQLite/PostgreSQL. |

### 📦 AI Files

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[disk_tree_ai_dataset_demo](AI Files/disk_tree_ai_dataset_demo/)**<br><br>![disk_tree_ai_dataset_demo](../../screenshots/disk_tree_ai_dataset_demo.jpg) | `pacote/samples/AI Files/disk_tree_ai_dataset_demo` | Varredura e pesquisa de pastas em disco para montagem de bases de dados de IA. |
| **[docfilesmanager_demo](AI Files/docfilesmanager_demo/)**<br><br>![docfilesmanager_demo](../../screenshots/docfilesmanager_demo.jpg) | `pacote/samples/AI Files/docfilesmanager_demo` | Gerenciador estruturado de arquivos de documentação do projeto. |

### 📦 AI Filtros Sonoros

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[sound_filters_demo](AI Filtros Sonoros/sound_filters_demo/)** | `pacote/samples/AI Filtros Sonoros/sound_filters_demo` | Nenhuma descrição disponível. |

### 📦 AI Graph

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[dataset_analyzer_demo](AI Graph/dataset_analyzer_demo/)** | `pacote/samples/AI Graph/dataset_analyzer_demo` | Ferramenta gráfica de análise estatística de bases de treinamento. |
| **[graph_visualizer_demo](AI Graph/graph_visualizer_demo/)** | `pacote/samples/AI Graph/graph_visualizer_demo` | Visualizador interativo de grafos e nós relacionais de termos. |
| **[graphmap_basic](AI Graph/graphmap_basic/)** | `pacote/samples/AI Graph/graphmap_basic` | Versão básica em linha de comando de classificação por mapa de grafos. |
| **[graphmaproad](AI Graph/graphmaproad/)** | `pacote/samples/AI Graph/graphmaproad` | Nenhuma descrição disponível. |

### 📦 AI RAG

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[hybrid_retrieval_demo](AI RAG/hybrid_retrieval_demo/)** | `pacote/samples/AI RAG/hybrid_retrieval_demo` | Combina grafo, embedding local e BM25 por Reciprocal Rank Fusion, sem API externa. |

### 📦 AI MCP

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[mcp_demo](AI MCP/mcp_demo/)** | `pacote/samples/AI MCP/mcp_demo` | Servidor e cliente MCP em memória com tool de soma, resource e execução pelo Agent. |

### 📦 AI Evaluation

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[eval_demo](AI Evaluation/eval_demo/)** | `pacote/samples/AI Evaluation/eval_demo` | Dataset, avaliação lexical/RAG e relatório de regressão reproduzível. |

### 📦 AI Observability

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[trace_viewer_demo](AI Observability/trace_viewer_demo/)** | `pacote/samples/AI Observability/trace_viewer_demo` | Visualizador de TraceID, spans, duração, status, métricas e JSON exportável. |

### 📦 AI Graphic

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[avatar_demo](AI Graphic/avatar_demo/)** | `pacote/samples/AI Graphic/avatar_demo` | Playground visual de avatares com controle de esqueleto e malhas deformáveis. |
| **[model3d_viewer_demo](AI Graphic/model3d_viewer_demo/)** | `pacote/samples/AI Graphic/model3d_viewer_demo` | Visualizador interativo de modelos tridimensionais e controle de câmera. |
| **[opengl_graphic_demo](AI Graphic/opengl_graphic_demo/)** | `pacote/samples/AI Graphic/opengl_graphic_demo` | Renderização gráfica interactiva 3D com grids, luzes e OpenGL nativo. |
| **[physics_training_demo](AI Graphic/physics_training_demo/)** | `pacote/samples/AI Graphic/physics_training_demo` | Simulação física básica para treinamento de comportamento em tempo real. |
| **[pose_animation_demo](AI Graphic/pose_animation_demo/)** | `pacote/samples/AI Graphic/pose_animation_demo` | Biblioteca e sequenciador interativo de poses corporais em modelos 3D. |
| **[scene3d_demo](AI Graphic/scene3d_demo/)** | `pacote/samples/AI Graphic/scene3d_demo` | Visualizador de cena 3D e controle de múltiplas câmeras em OpenGL. |
| **[skeleton_rig_demo](AI Graphic/skeleton_rig_demo/)** | `pacote/samples/AI Graphic/skeleton_rig_demo` | Controle de esqueleto em malhas e deformação de vértices gráficos 3D. |
| **[tripo3d_demo](AI Graphic/tripo3d_demo/)** | `pacote/samples/AI Graphic/tripo3d_demo` | Geração de malhas 3D a partir de texto ou imagens usando a API Tripo3D. |

### 📦 AI Hardware

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[hardware_system_manager_demo](AI Hardware/hardware_system_manager_demo/)** | `pacote/samples/AI Hardware/hardware_system_manager_demo` | Nenhuma descrição disponível. |

### 📦 AI Image

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[image_filters_demo](AI Image/image_filters_demo/)** | `pacote/samples/AI Image/image_filters_demo` | Processamento matricial de filtros de imagem nativos em canvas Pascal. |

### 📦 AI Industrial

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[AI_Arm_robot](AI Industrial/AI_Arm_robot/)** | `pacote/samples/AI Industrial/AI_Arm_robot` | Nenhuma descrição disponível. |
| **[arduino_modbus_pinmap_demo](AI Industrial/arduino_modbus_pinmap_demo/)** | `pacote/samples/AI Industrial/arduino_modbus_pinmap_demo` | Nenhuma descrição disponível. |
| **[industrial_bridge_demo](AI Industrial/industrial_bridge_demo/)** | `pacote/samples/AI Industrial/industrial_bridge_demo` | Ponte de comunicação industrial ligando brokers IoT e CLPs. |
| **[modbus_demo](AI Industrial/modbus_demo/)** | `pacote/samples/AI Industrial/modbus_demo` | Demonstração de leitura/escrita física no protocolo industrial Modbus. |
| **[mqtt_demo](AI Industrial/mqtt_demo/)** | `pacote/samples/AI Industrial/mqtt_demo` | Conexão e publicação de eventos em brokers MQTT. |

### 📦 AI Input

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[aiusb_devices_demo](AI Input/aiusb_devices_demo/)** | `pacote/samples/AI Input/aiusb_devices_demo` | Nenhuma descrição disponível. |
| **[capture_source_demo](AI Input/capture_source_demo/)** | `pacote/samples/AI Input/capture_source_demo` | Demonstração de captura física de frames a partir de múltiplas fontes. |
| **[chromium_capture_demo](AI Input/chromium_capture_demo/)** | `pacote/samples/AI Input/chromium_capture_demo` | Captura visual programada de telas de navegadores embarcados (CEF). |
| **[email_classifier_demo](AI Input/email_classifier_demo/)** | `pacote/samples/AI Input/email_classifier_demo` | Classificação inteligente e triagem automatizada de caixas de entrada de e-mails. |
| **[hardware_net_demo](AI Input/hardware_net_demo/)** | `pacote/samples/AI Input/hardware_net_demo` | Demonstração de integração com câmeras, brokers MQTT, e-mails e pontes CLP. |
| **[kinect_capture_demo](AI Input/kinect_capture_demo/)** | `pacote/samples/AI Input/kinect_capture_demo` | Nenhuma descrição disponível. |
| **[kinect_frame_capture_test](AI Input/kinect_frame_capture_test/)** | `pacote/samples/AI Input/kinect_frame_capture_test` | Nenhuma descrição disponível. |
| **[kinect_sdk10_direct_frame_test](AI Input/kinect_sdk10_direct_frame_test/)** | `pacote/samples/AI Input/kinect_sdk10_direct_frame_test` | Nenhuma descrição disponível. |
| **[kinect_skeleton_demo](AI Input/kinect_skeleton_demo/)** | `pacote/samples/AI Input/kinect_skeleton_demo` | Nenhuma descrição disponível. |
| **[serial_demo](AI Input/serial_demo/)** | `pacote/samples/AI Input/serial_demo` | Comunicação direta bidirecional com portas seriais e Arduino. |
| **[socket_server_client_demo](AI Input/socket_server_client_demo/)** | `pacote/samples/AI Input/socket_server_client_demo` | Servidor e cliente TCP/UDP nativo para troca rápida de pacotes de dados. |
| **[webserver_demo](AI Input/webserver_demo/)** | `pacote/samples/AI Input/webserver_demo` | Servidor HTTP leve nativo para disponibilizar serviços locais. |

### 📦 AI ML

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[dataset_generator_visual_demo](AI ML/dataset_generator_visual_demo/)** | `pacote/samples/AI ML/dataset_generator_visual_demo` | Interface visual Lazarus para criação e exportação estruturada de datasets. |
| **[matrix_component_demo](AI ML/matrix_component_demo/)** | `pacote/samples/AI ML/matrix_component_demo` | Showcase de operações avançadas com matrizes matemáticas em Pascal puro. |
| **[numps_demo](AI ML/numps_demo/)** | `pacote/samples/AI ML/numps_demo` | Integração visual Pascal para computação científica com o NUMPS. |

### 📦 AI Math

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[math_input_output_demo](AI Math/math_input_output_demo/)**<br><br>![math_input_output_demo](../../screenshots/math_input_output_demo.jpg) | `pacote/samples/AI Math/math_input_output_demo` | Visualizador e processador de dados matemáticos de entrada e saída. |

### 📦 AI MediaPipe Vision

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[pose_detector_demo](AI MediaPipe Vision/pose_detector_demo/)**<br><br>![pose_detector_demo](../../screenshots/pose_detector_demo.jpg) | `pacote/samples/AI MediaPipe Vision/pose_detector_demo` | Rastreamento corporal de articulações em tempo real com MediaPipe. |

### 📦 AI Native Vision

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[motion_tracker_demo](AI Native Vision/motion_tracker_demo/)** | `pacote/samples/AI Native Vision/motion_tracker_demo` | Identificação e rastreamento óptico de movimentos em tempo real. |
| **[native_image_filter_demo](AI Native Vision/native_image_filter_demo/)** | `pacote/samples/AI Native Vision/native_image_filter_demo` | Filtros gráficos nativos de alto desempenho baseados em CPU. |

### 📦 AI Output

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[output_docs_demo](AI Output/output_docs_demo/)** | `pacote/samples/AI Output/output_docs_demo` | Motor de exportação estruturada para múltiplos formatos documentais. |
| **[output_text_json_demo](AI Output/output_text_json_demo/)** | `pacote/samples/AI Output/output_text_json_demo` | Geração de strings formatadas em texto estruturado e JSON. |
| **[pdf_word_excel_demo](AI Output/pdf_word_excel_demo/)** | `pacote/samples/AI Output/pdf_word_excel_demo` | Exportação nativa Pascal para PDF, planilhas Excel e arquivos Word. |
| **[posprinter_demo](AI Output/posprinter_demo/)** | `pacote/samples/AI Output/posprinter_demo` | Utilitário de formatação física de comandos ESC/POS para impressoras térmicas. |
| **[word_object_demo](AI Output/word_object_demo/)** | `pacote/samples/AI Output/word_object_demo` | Manipulação real e edição estruturada de arquivos DOCX via OpenXML. |
| **[word_viewer_demo](AI Output/word_viewer_demo/)** | `pacote/samples/AI Output/word_viewer_demo` | Visualizador nativo e renderizador de documentos DOCX dentro de formulários Lazarus. |

### 📦 AI Project

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[AI Project](AI Project/)** | `pacote/samples/AI Project` | Nenhuma descrição disponível. |
| **[Demo_AI_Project](AI Project/Demo_AI_Project/)** | `pacote/samples/AI Project/Demo_AI_Project` | Nenhuma descrição disponível. |
| **[framework_graph_explorer](AI Project/framework_graph_explorer/)** | `pacote/samples/AI Project/framework_graph_explorer` | Nenhuma descrição disponível. |
| **[project_tasklist_ai_demo](AI Project/project_tasklist_ai_demo/)** | `pacote/samples/AI Project/project_tasklist_ai_demo` | Nenhuma descrição disponível. |

### 📦 AI Python

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[cnn_classifier_complete_demo](AI Python/cnn_classifier_complete_demo/)**<br><br>![cnn_classifier_complete_demo](../../screenshots/cnn_classifier_complete_demo.jpg) | `pacote/samples/AI Python/cnn_classifier_complete_demo` | Demo completo de classificação visual por redes neurais convolucionais (CNN). |
| **[lstm_timeseries_demo](AI Python/lstm_timeseries_demo/)** | `pacote/samples/AI Python/lstm_timeseries_demo` | Predição e análise estatística de séries temporais usando modelos LSTM. |
| **[python_runtime_check_demo](AI Python/python_runtime_check_demo/)**<br><br>![python_runtime_check_demo](../../screenshots/python_runtime_check_demo.jpg) | `pacote/samples/AI Python/python_runtime_check_demo` | Utilitário de verificação e diagnóstico de runtimes Python instalados. |
| **[yolo_detection_complete_demo](AI Python/yolo_detection_complete_demo/)** | `pacote/samples/AI Python/yolo_detection_complete_demo` | Demo visual completo de detecção de objetos YOLOv8. |

### 📦 AI Schedule

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[schedule_demo](AI Schedule/schedule_demo/)** | `pacote/samples/AI Schedule/schedule_demo` | Gerenciamento estruturado de cronogramas e fila de tarefas baseadas em cron. |

### 📦 AI Simulation

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[contamination_demo](AI Simulation/contamination_demo/)** | `pacote/samples/AI Simulation/contamination_demo` | Simulação didática de proximidade e propagação de contaminação gráfica 2D. |
| **[robot_grid_demo](AI Simulation/robot_grid_demo/)** | `pacote/samples/AI Simulation/robot_grid_demo` | Simulação interativa de robôs buscando estações de carga de forma autônoma. |
| **[service_queue_demo](AI Simulation/service_queue_demo/)** | `pacote/samples/AI Simulation/service_queue_demo` | Simulação visual de fila de atendimento dinâmico (hospitalar, comercial, bancário). |
| **[warehouse_agents_demo](AI Simulation/warehouse_agents_demo/)** | `pacote/samples/AI Simulation/warehouse_agents_demo` | Simulação logística e movimentação autônoma de empilhadeiras em armazém. |

### 📦 AI Vision

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[aiframeprocessor_demo](AI Vision/aiframeprocessor_demo/)**<br><br>![aiframeprocessor_demo](../../screenshots/TAIFrameProcessor Demo.jpg) | `pacote/samples/AI Vision/aiframeprocessor_demo` | Processador genérico de frames e pixels nativo sem dependências OpenCV. |
| **[camera_capture_windows_demo](AI Vision/camera_capture_windows_demo/)** | `pacote/samples/AI Vision/camera_capture_windows_demo` | Utilitário de captura de vídeo de dispositivos USB no Windows. |
| **[frame_diff_demo](AI Vision/frame_diff_demo/)** | `pacote/samples/AI Vision/frame_diff_demo` | Detecção simplificada de movimento por diferença acumulada de frames consecutivas. |
| **[image_info_demo](AI Vision/image_info_demo/)**<br><br>![image_info_demo](../../screenshots/image_info_demo.jpg) | `pacote/samples/AI Vision/image_info_demo` | Exibição e leitura rápida de cabeçalhos e metadados de arquivos de imagem. |
| **[opencv_filter_demo](AI Vision/opencv_filter_demo/)** | `pacote/samples/AI Vision/opencv_filter_demo` | Filtros de imagem básicos em OpenCV usando LCL e formulários. |
| **[opencv_image_real_demo](AI Vision/opencv_image_real_demo/)** | `pacote/samples/AI Vision/opencv_image_real_demo` | Demonstração de integração OpenCV e LCL em tempo real. |
| **[opencv_vision_demo](AI Vision/opencv_vision_demo/)** | `pacote/samples/AI Vision/opencv_vision_demo` | Playground visual completo de controle de câmera, filtros e face tracking OpenCV. |

### 📦 AI Voice

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[audio_capture_demo](AI Voice/audio_capture_demo/)**<br><br>![audio_capture_demo](../../screenshots/audio_capture_demo.jpg) | `pacote/samples/AI Voice/audio_capture_demo` | Demo gráfico para captura real de áudio do microfone, salvando em WAV, sem modo simulado. |
| **[sound_filters_visual_demo](AI Voice/sound_filters_visual_demo/)**<br><br>![sound_filters_visual_demo](../../screenshots/sound_filters_visual_demo.jpg) | `pacote/samples/AI Voice/sound_filters_visual_demo` | Equalizador e painel visual de filtros sonoros aplicados em tempo real. |
| **[speech_recognizer_demo](AI Voice/speech_recognizer_demo/)** | `pacote/samples/AI Voice/speech_recognizer_demo` | Nenhuma descrição disponível. |
| **[speech_file_demo](AI Voice/speech_file_demo/)** | `pacote/samples/AI Voice/speech_file_demo` | Transcrição de WAV por engine Whisper configurável, com estados e erros visíveis. |
| **[speech_microphone_demo](AI Voice/speech_microphone_demo/)** | `pacote/samples/AI Voice/speech_microphone_demo` | Captura pelo microfone reutilizando TAIAudioInput, transcrição e modo contínuo em blocos. |
| **[voice_clone_demo](AI Voice/voice_clone_demo/)** | `pacote/samples/AI Voice/voice_clone_demo` | Clonagem/síntese autorizada via F5-TTS e reprodução somente após WAV válido. |
| **[voice_assistant_demo](AI Voice/voice_assistant_demo/)** | `pacote/samples/AI Voice/voice_assistant_demo` | Fluxo microfone -> STT -> LLM -> voz clonada -> reprodução, com cancelamento. |
| **[voice_synthesizer_complete_demo](AI Voice/voice_synthesizer_complete_demo/)**<br><br>![voice_synthesizer_complete_demo](../../screenshots/voice_synthesizer_complete_demo.jpg) | `pacote/samples/AI Voice/voice_synthesizer_complete_demo` | Demo gráfico completo para síntese real de voz usando vozes locais do sistema ou a API de voz da OpenAI. |
| **[voicesynthesizer_demo](AI Voice/voicesynthesizer_demo/)**<br><br>![voicesynthesizer_demo](../../screenshots/voicesynthesizer_demo.jpg) | `pacote/samples/AI Voice/voicesynthesizer_demo` | Demonstração de sintetização de voz (Text-to-Speech) nativa e multiplataforma. |

## 💻 Demonstrações em Linha de Comando (Console)
Estes exemplos demonstram a invocação direta de componentes via linha de comando para cenários de depuração rápida ou automação de rotinas:

### ⌨️ AI

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[aicodeassistant_sample.lpr](AI/aicodeassistant_sample.lpr)** | `pacote/samples/AI/aicodeassistant_sample.lpr` | Rotina em console para otimização e documentação automática de código pascal. |
| **[aidatasetgenerator_sample.lpr](AI/aidatasetgenerator_sample.lpr)** | `pacote/samples/AI/aidatasetgenerator_sample.lpr` | Loop de compilação e exportação de base de dados em formato JSONL. |
| **[chatgpt_sample.lpr](AI/chatgpt_sample.lpr)** | `pacote/samples/AI/chatgpt_sample.lpr` | Envio de perguntas e auditoria de respostas brutas em OpenAI, Claude e Gemini. |
| **[neuralnetwork_sample.lpr](AI/neuralnetwork_sample.lpr)** | `pacote/samples/AI/neuralnetwork_sample.lpr` | Treinamento clássico de perceptron multicamadas XOR em Pascal puro. |

### ⌨️ AI Input

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[aiinput_sample.lpr](AI Input/aiinput_sample.lpr)** | `pacote/samples/AI Input/aiinput_sample.lpr` | Demonstração em linha de comando de envio/recebimento de dados usando componentes da aba AI Input. |

### ⌨️ AI Math

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[numps_sample.lpr](AI Math/numps_sample.lpr)** | `pacote/samples/AI Math/numps_sample.lpr` | Demonstração simples de console para operações matemáticas de matrizes e vetores com o NUMPS. |

### ⌨️ AI Output

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[aioutput_sample.lpr](AI Output/aioutput_sample.lpr)** | `pacote/samples/AI Output/aioutput_sample.lpr` | Demonstração de console do componente de saída de dados estruturados em JSON ou texto puro. |
| **[math_output_docs_demo.lpr](AI Output/math_output_docs_demo.lpr)** | `pacote/samples/AI Output/math_output_docs_demo.lpr` | Geração simplificada de documentos e planilhas matemáticas via linha de comando. |

### ⌨️ AI Project

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[fgx_findings_tests.lpr](AI Project/framework_graph_explorer/src/fgx_findings_tests.lpr)** | `pacote/samples/AI Project/framework_graph_explorer/src/fgx_findings_tests.lpr` | Nenhuma descrição disponível. |
| **[fgx_graph_tests.lpr](AI Project/framework_graph_explorer/src/fgx_graph_tests.lpr)** | `pacote/samples/AI Project/framework_graph_explorer/src/fgx_graph_tests.lpr` | Nenhuma descrição disponível. |
| **[fgx_parser_tests.lpr](AI Project/framework_graph_explorer/src/fgx_parser_tests.lpr)** | `pacote/samples/AI Project/framework_graph_explorer/src/fgx_parser_tests.lpr` | Nenhuma descrição disponível. |
| **[fgxcli.lpr](AI Project/framework_graph_explorer/src/fgxcli.lpr)** | `pacote/samples/AI Project/framework_graph_explorer/src/fgxcli.lpr` | Nenhuma descrição disponível. |

### ⌨️ AI Voice

| Exemplo | Caminho | Descrição |
|---|---|---|
| **[aivoicesynthesizer_sample.lpr](AI Voice/aivoicesynthesizer_sample.lpr)** | `pacote/samples/AI Voice/aivoicesynthesizer_sample.lpr` | Invocação direta de sintetização síncrona/assíncrona de voz via console. |

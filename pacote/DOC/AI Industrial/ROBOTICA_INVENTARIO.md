# Robótica e automação — inventário da biblioteca (tarefa D01 do MultiArm)

Data: 20/12/2026. Base: `main` em `bc7f8c3`. Objetivo: decidir, para cada necessidade do MultiArm
(`marcelomaurin/multicnc`, pasta `multiarm/docs`), o que **reutilizar**, **estender** ou **criar** na
biblioteca. Só entra aqui o que foi lido no código; "não existe" significa que a busca não achou.

## O que já existe

| Unidade / componente | O que faz | Testes | Observações |
|---|---|---|---|
| `AI Industrial/aiarm_robot.pas` — `TAI_Arm_robot`, `TAI_Arm_robotViewer` (3787 linhas) | Juntas em coleção (nome, pai, eixo, direção, comprimento, limites, valor inicial, tipo angular/linear, peça visual), cinemática direta própria, inversa por CCD (só posição), JSON do modelo, texto para IA, visualização GLScene | nenhum teste automático | Modelo, cinemática e desenho na mesma unidade: depende de LCL e GLScene, não roda em serviço nem em teste de console. Sem velocidade, aceleração, TCP, orientação, comunicação ou capacidades. Regras particulares (`JointAffectsPosition`) |
| `AI Industrial/aiarm_robotcontrol.pas` — `TAI_ARM_RobotControl` | Barras deslizantes por junta ligadas ao `TAI_Arm_robot` | nenhum | Interface; serve para o controle manual do MultiArm |
| `AI Industrial/aimodbus.pas` — `TAIModbusClient` | Modbus TCP e RTU (sockets/serial) | nenhum dedicado | Reutilizável como transporte (ex.: UFACTORY) |
| `AI Industrial/aimodbuscommandmap.pas`, `aiarduinomodbuspinmap.pas` | Mapas de comandos/pinos Modbus | nenhum | Reutilizáveis para E/S |
| `AI Industrial/aimqtt.pas` — `TAIMQTTClient` | MQTT com linha de recepção | nenhum | Telemetria opcional |
| `AI Industrial/aiindustrial.pas` — `TAIIndustrialBridge` | Ponte com biblioteca nativa (DynLibs) | nenhum | Não é controle de movimento |
| `AI Drone/aidronebase.pas` — `TAIDroneBase`, `TAIDroneWorker` | Base dos drones: eventos entregues na linha principal, linha de trabalho com pausa interrompível | nenhum dedicado | **Padrão** seguido no contrato de robô (classe por equipamento, eventos em fila) |
| `AI Input/AISockets` — `TAISocketTCP`, `TAISocketUDP`, `TAITCPServer` | TCP/UDP cliente e servidor | nenhum automático | Servidor passou a ser multiplataforma em `bc7f8c3` |
| `AI Input/AISerial` — `TAIListSerialDevices`, `TAISerialModem` | Lista portas, modem serial | `test_ailistserialdevices` | Transporte do Doctor |
| `AI Input/AIVirtualSerial` — `TAIVirtualSerialPair` | Par serial virtual | `test_virtualserial_backend` | Útil para testar protocolo do Doctor sem placa |
| `AI Input/AIJoystick` — `TAIJoystick` | Leitura de joystick (XInput e outros) | `test_aijoystick` | Controle manual de juntas |
| `AI Input/AICaptureSource` — backends de câmera local, IP, RTSP, tela | Captura de quadros | `test_aicameracapture` | Ponto de partida da captura multicâmera (sem sincronização nem carimbo comum) |
| `AI Vision/aicamera_backend.pas`, `aicamera_v4l2.pas`, `aicamera_vfw.pas` | Câmera nativa Linux/Windows | `test_aicameracapture` | Idem |
| `AI Vision/aiframebuffer.pas` — `TAIFrameBuffer` | Guarda os últimos quadros (TBitmap) | `test_aiframebuffer` | Sem carimbo de tempo nem identificação de câmera |
| `AI Vision/aiframediff`, `aimotiontracker`, `ainativeimagefilter` | Diferença de quadros, movimento, filtros | testes próprios | Detecção de presença/movimento |
| `AI Vision/aiopencv.pas` — `TAIOpenCV` | Filtros OpenCV por processo Python, arquivo a arquivo | nenhum | Não serve para pose em tempo real |
| `AI/yolodetect.pas`, `AI/cnnclassifier.pas` | Detecção e classificação | samples | Identidade da peça (V03) |
| `AI Input/AIKinect` | Kinect (profundidade) via freenect | testes Kinect | Única fonte de profundidade existente |
| Lazarus `components/PascalScript` | Interpretador Pascal (RemObjects) | — | Fora da biblioteca, presente na instalação do Lazarus: candidato para L07 |

Não existe na biblioteca: contrato de driver de robô, drivers de fabricantes (UR, ABB, KUKA, FANUC,
Yaskawa, Dobot, UFACTORY), perfil versionado de robô, validação de comandos antes do envio,
calibração de câmera (intrínseca, extrínseca, mão-olho), fusão multicâmera, estimativa de pose 6D,
executor/gravador de sequências de robô, motor de script Pascal integrado.

## Decisão por necessidade

| Necessidade (tarefa) | Decisão | Onde |
|---|---|---|
| Modelo de juntas, limites, TCP, perfil JSON (L01) | **Criar** núcleo sem interface; **reutilizar** `TAI_Arm_robot` para desenho e importar o JSON dele | `airobot_model.pas` (feito) |
| Contrato de driver, registro por modelo, estados, comandos (L02) | **Criar**, no padrão de `TAIDroneBase` | `airobot_driver.pas`, `airobot_fakedriver.pas` (feito) |
| Validação antes da transmissão (parte de L08) | **Criar** | `airobot_safety.pas` (limites, valores inválidos, velocidade; feito) |
| Linha de comunicação, fila, vigia, cancelamento (L04) | **Estender**: padrão `TAIDroneWorker` + transportes `AISockets`/`AISerial` | pendente |
| Driver Doctor (L03) | **Criar** sobre `AISerial`; testar com `AIVirtualSerial` | pendente (depende do levantamento do Doctor, D02) |
| Cinemática inversa e planejamento (L05) | **Estender**: CCD do `TAI_Arm_robot` serve de referência; criar solucionador sobre `TAIRobotModel` com orientação quando houver | pendente |
| Executor, gravador, script Pascal (L06, L07) | **Criar** executor; **reutilizar** PascalScript do Lazarus | pendente |
| Câmeras múltiplas (V01) | **Estender** `AICaptureSource` com identificador, carimbo de tempo e perda de fonte | pendente |
| Calibração, pose, fusão (V02–V04) | **Criar** | pendente |
| Controle manual por joystick (R11) | **Reutilizar** `TAIJoystick` e `TAI_ARM_RobotControl` | aplicação |

## Contrato criado nesta etapa

- `TAIRobotModel`: cadeia de juntas rotativas/prismáticas (eixo e deslocamento no referencial anterior),
  limites de posição, velocidade e aceleração, base, TCP, garra, comunicação, capacidades, modo
  permitido (só simulação ou físico), tipos articulado, SCARA, cartesiano, cilíndrico, polar e delta
  (colaborativo é marcação à parte). Cinemática direta com orientação. Perfil
  `CHATGPT.RobotProfile` versão 1; versão desconhecida é recusada sem estragar o modelo carregado.
  `ImportArmRobotJSON` traz nomes, tipos, limites, posição inicial e garra do formato do
  `TAI_Arm_robot`, e avisa que a geometria precisa ser revisada.
- `TAIRobotDriver`: conectar, habilitar (driver físico exige autorização do operador e perfil com
  modo físico), mover juntas, garra, pausar, retomar, parar (sempre aceito), reconhecer falha.
  Comando com identificador; recebido ≠ concluído; rejeitado não é transmitido; capacidades =
  perfil ∩ driver; origem da posição (comandada, estimada, medida); eventos na linha principal ou
  diretos; registro `RegisterRobotDriver`/`CreateRobotDriver`.
- `TAIRobotFakeDriver` (`fake`): sem porta; move no tempo pela velocidade do perfil, simula atraso de
  confirmação, perda de comunicação e alarme.

Testes: `tests/test_airobot_model.lpr` (34 verificações) e `tests/test_airobot_driver.lpr`
(51 verificações), incluídos em `tests/run_pascal_regressions.py` com verificação de faixa e
estouro. Nada aqui foi ensaiado em robô físico.

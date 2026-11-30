# TAIBroadcastClient

Cliente nativo (Lazarus/Free Pascal) do protocolo do **bcastd**, o servidor de
transmissão "um orador por vez" do Sala Reunião (`marcelomaurin/salareuniao`,
`linuxsrv/broadcast/docs/PROTOCOL.md`). Pacote `openai_webrtc`, aba **AI Communication**.

Fala o protocolo direto, sem navegador: WebSocket `ws://` ou `wss://` (TLS pela
OpenSSL), mensagens JSON de controle e quadros binários de mídia com o cabeçalho
de 16 bytes (`0xB5`, tipo, flags, geração, seq, timestamp) seguido do pedaço WebM.

O componente **não codifica nem decodifica vídeo**: entrega os pedaços WebM
recebidos (`OnMediaFrame`) e envia os do orador (`SendMediaFrame`).

## Uso

```pascal
BC.Url := 'wss://maurinsoft.com.br/salareuniao/broadcast';
BC.Origin := 'https://maurinsoft.com.br';          // precisa estar em allowed_origin
BC.RoomToken := JoinTokenDaSala;                    // rooms.join_token
BC.InviteToken := MeuConvite;                       // room_invites.token (opcional)
BC.DisplayName := 'Marcelo';
BC.OnChat := @Chat;  BC.OnLobbyJoin := @Espera;  BC.OnMediaFrame := @Midia;
if not BC.Connect then ShowMessage(BC.LastError);
...
BC.ChatSend('olá');  BC.HandRaise;
if BC.IsAdmin then BC.AdminAdmit(Chave);
```

Eventos chegam na thread principal (`TThread.Queue`). Em aplicação de console,
chame `CheckSynchronize` no laço e ponha `DefaultSystemCodePage := CP_UTF8`
(o Lazarus já faz isso pela `LazUTF8`): o protocolo é UTF-8.

## O que cobre

- entrada: `hello` (link público ou convite), `welcome`, sala de espera, `admitted`;
- participante: `chat.send`, `chat.private`, `hand.raise/lower`, `state.sync.request`, `bye`;
- orador: `media.init`, `media.stop`, envio dos quadros WebM;
- organizador: `admin.admit/admit_all/deny/ban_waiting/kick/ban/unban/bans.list/invite/
  invite.revoke/speaker.set/speaker.clear/hand.accept/hand.reject/resolution.set/
  mute/unmute/lock/unlock/close/stats`;
- eventos específicos (chat, espera, participantes, fila de mão, orador, `speaker.you`/
  `media.profile`, `ack`, `error`, `goodbye`) e `OnMessage` com todo JSON recebido;
- `ping` automático (`PingIntervalMs`);
- `EncodeFrame` / `DecodeFrame` do cabeçalho binário.

## Observações do Free Pascal 3.2.2

- Com TLS, o `TInetSocket` não conecta no construtor quando recebe um tratador; o
  componente chama `Connect` e confere `SSLActive` (o FPC não avisa falha no handshake).
- No Windows, o FPC 3.2.2 usa a OpenSSL 1.1 (`libssl-1_1-x64.dll`,
  `libcrypto-1_1-x64.dll`) ao lado do executável.
- No Linux, `SIGPIPE` é ignorado: servidor que fechou vira erro de escrita.

Teste ponta a ponta: `pacote/samples/AI Communication/broadcast_client_test`.

## Vídeo e áudio: `aiwebm_media.pas`

Três componentes que usam o **ffmpeg como processo** (o caminho mais portável:
Windows, Linux, Raspberry Pi e macOS; só os argumentos de captura mudam):

| Componente | Faz |
| --- | --- |
| `TAIWebMCapture` | câmera + microfone, ou a tela (`Screen`), em pedaços WebM VP8+Opus ao vivo (`OnChunk`), prontos para `TAIBroadcastClient.SendMediaFrame` |
| `TAIWebMPlayer` | recebe os pedaços (`Feed`), mostra a imagem mais recente (`OnFrame` + `Draw`) e toca o som; `Reset` a cada fluxo novo |
| `TAIWebMRecorder` | grava sem recodificar: vídeo e áudio (`.webm`) ou só áudio (`.ogg`); fluxo novo abre uma nova parte (`_parte2`...) |

- Captura: Windows `dshow` (câmera e microfone pelo nome; `ListDevices` lista) e
  `gdigrab` para a tela; Linux `v4l2` (`/dev/video0`), `pulse`/`alsa` e `x11grab`;
  macOS `avfoundation`. `InputArgs` substitui a entrada (testes, fontes especiais).
- Som de saída: `waveOut` no Windows; `aplay` ou `paplay` no Linux.
- O ffmpeg é procurado em `FFmpegPath`, ao lado do programa e no `PATH`; precisa
  de libvpx e libopus.
- Só a imagem mais recente é desenhada (o atraso não acumula se a tela atrasar).
- No Linux as pontas dos pipes ficam com `FD_CLOEXEC`: sem isso um ffmpeg herdaria
  a entrada de outro e o gravador nunca fecharia o arquivo.

Teste: `pacote/samples/AI Communication/webm_media_test`.

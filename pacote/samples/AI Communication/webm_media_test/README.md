# Teste de mídia WebM (captura, exibição e gravação)

Um orador transmite pelo `TAIWebMCapture` (fonte de teste do ffmpeg: imagem de
teste 640x360 a 15 qps e tom de 440 Hz, em tempo real), passando por um bcastd
real; o organizador mostra pelo `TAIWebMPlayer` e grava ao mesmo tempo com dois
`TAIWebMRecorder`: vídeo e áudio (`.webm`) e só áudio (`.ogg`).

```
lazbuild teste_midia.lpi
xvfb-run -a ./teste_midia ws://127.0.0.1:8090/salareuniao/broadcast saida
```

Requer ffmpeg com libvpx e libopus no PATH (ou ao lado do executável) e o bcastd
com o banco de teste do Sala Reunião.

Resultado em 30/11/2026 (Linux, Lazarus 3.0, ffmpeg com libvpx/libopus):
12 ok; ~14 imagens/s mostradas para 15 enviadas; imagem recebida igual à de
teste; `saida/gravacao_video.webm` (VP8+Opus, 7,0 s) e
`saida/gravacao_audio.ogg` (Opus, 7,0 s) decodificam sem aviso.

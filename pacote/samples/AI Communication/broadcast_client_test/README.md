# Teste ponta a ponta do TAIBroadcastClient

Programa de console que sobe dois clientes Pascal (organizador por convite e
visitante pelo link público) contra um **bcastd real** do Sala Reunião e confere
27 itens: cabeçalho binário, entrada e sala de espera, admitir, chat (com acento),
chat privado, mão, palavra, `media.init`, envio de um WebM real em pedaços e
recebimento pelo organizador, `media.profile`, erros `not_admin`/`unknown_type`,
retirar e encerrar a sala.

## Compilar

```
fpc -Mobjfpc -Sh -Fu"../../../AI Communication/AIBroadcast" teste_broadcast.lpr
```

## Rodar

1. bcastd com o banco de teste do Sala Reunião
   (`linuxsrv/broadcast/tests/integration/seed_mysql.sql`) e
   `allowed_origin = https://maurinsoft.com.br`.
2. Um WebM VP8+Opus "ao vivo":
   ```
   ffmpeg -f lavfi -i testsrc=size=320x240:rate=15 -f lavfi -i sine=frequency=440:sample_rate=48000 \
     -t 6 -c:v libvpx -b:v 300k -g 15 -keyint_min 15 -c:a libopus -f webm -live 1 src.webm
   ```
3. ```
   ./teste_broadcast ws://127.0.0.1:8090/salareuniao/broadcast https://maurinsoft.com.br src.webm recebido.webm 0
   ```
   Para `wss://` com certificado autoassinado, o último argumento `0` desliga a
   verificação do certificado; `1` verifica (e recusa o autoassinado).
4. `recebido.webm` é o que o organizador recebeu: `ffprobe recebido.webm` deve
   mostrar o vídeo VP8.

Resultado em 30/11/2026 (Linux, FPC 3.2.2, OpenSSL 3): 27 ok por `ws://` e por
`wss://`; o vídeo recebido decodifica (VP8 320x240, 90 quadros).

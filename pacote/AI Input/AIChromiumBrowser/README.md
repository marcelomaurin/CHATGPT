# TAIChromiumBrowser

Componente visual para integração de navegação real do Chromium (CEF4Delphi) no Lazarus, habilitando automação e interação direta com o DOM (Document Object Model) via agentes cognitivos e código.

## Integração com Agentes Cognitivos

Este componente pode ser controlado dinamicamente pelas ações preparadas no executor de planos `TAIActionExecutor`.

Ações registradas prontas para uso:
- `BROWSER_NAVIGATE`: Navega até a URL especificada.
- `BROWSER_WAIT_SELECTOR`: Aguarda o surgimento de um seletor CSS no DOM.
- `BROWSER_READ_PAGE`: Captura o texto do body e lista tags DOM importantes (inputs, buttons, forms).
- `BROWSER_SET_VALUE`: Define o valor de um campo de formulário no DOM pelo seletor CSS e índice.
- `BROWSER_CLICK`: Simula o clique em um elemento DOM.
- `BROWSER_PRESS_ENTER`: Envia a tecla Enter em um campo de entrada.
- `BROWSER_SUBMIT_FORM`: Submete o formulário associado a um elemento.
- `BROWSER_SCREENSHOT`: Salva uma captura de tela em arquivo PNG.

## Videoconferência (câmera, microfone e tela)

Por padrão, pedidos de câmera/microfone das páginas são **negados**. Para uma
página de videoconferência (WebRTC, `getUserMedia`, `getDisplayMedia`):

```pascal
// no .lpr, antes de GlobalCEFApp.StartMainProcess:
GlobalCEFApp := TCefApplication.Create;
TAIChromiumBrowser.ConfigureMediaSupport;   // getUserMedia + áudio sem clique

// no formulário:
AIChromiumBrowser1.AllowMediaDevices := True;
AIChromiumBrowser1.MediaAllowedOrigins.Text := 'https://maurinsoft.com.br';
AIChromiumBrowser1.Navigate('https://maurinsoft.com.br/salareuniao/broadcast.php?token=...');
```

- `MediaAllowedOrigins`: origens (`esquema://host[:porta]`) que podem usar os
  dispositivos. Comparação exata: `http://` não vale por `https://` e
  `maurinsoft.com.br.outro.example` não vale por `maurinsoft.com.br`.
  Lista vazia: só a origem da página aberta (um iframe de outro site é negado).
- `OnMediaAccessRequest(Sender, Origem, Audio, Video, Tela, var Allow)`: a
  aplicação pode mudar a decisão. Roda na thread do CEF; não mexa em controles
  LCL dentro dele.
- `DecideMediaAccess(Origem, OrigemDaPagina, Permissoes)`: a mesma decisão,
  pública, para testes. `LastMediaRequest` guarda o último pedido.
- `OriginOf(URL)`: origem de uma URL (porta padrão removida).

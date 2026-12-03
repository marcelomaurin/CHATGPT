# Controle do Google Chrome via Chrome DevTools Protocol (CDP)

Este documento descreve como controlar o Google Chrome externamente (navegação, requisições usando a sessão do navegador, simulação de cliques, preenchimento de texto e captura de tela) utilizando o **Chrome DevTools Protocol (CDP)** sobre **TCP / HTTP / WebSocket**.

---

## 1. Por que usar CDP (e não uma extensão TCP)?

Por questões de segurança e sandbox, extensões modernas do Google Chrome (**Manifest V3**) **não podem abrir portas TCP servidoras diretamente**.

O **CDP** já vem **embutido no próprio `chrome.exe`** (tanto nas versões **32 bits** quanto **64 bits**), sem necessidade de instalar plugins ou DLLs extras no navegador. Ele expõe uma interface **HTTP + WebSocket sobre TCP** para automação completa.

---

## 2. Como iniciar o Chrome com CDP habilitado

Para ativar o controle remoto, inicie o Chrome com `--remote-debugging-port`.

> **Importante (Chrome 136+):** Nas versões recentes do Chrome, é obrigatório informar um diretório de perfil dedicado com `--user-data-dir` (não é permitido usar o perfil padrão diretamente para depuração remota).

### Windows (64 bits)

```bat
"C:\Program Files\Google\Chrome\Application\chrome.exe" --remote-debugging-port=9222 --user-data-dir="C:\temp\chrome-cdp"
```

### Windows (32 bits)

```bat
"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe" --remote-debugging-port=9222 --user-data-dir="C:\temp\chrome-cdp"
```

### Linux

```bash
google-chrome --remote-debugging-port=9222 --user-data-dir="/tmp/chrome-cdp"
```

### Scripts prontos

Nesta pasta há dois scripts auxiliares que detectam automaticamente o executável do Chrome (32/64 bits no Windows ou Chrome/Chromium no Linux) e aceitam porta e diretório de perfil opcionais (`[porta] [user-data-dir]`):

- **Windows:** `start_chrome_cdp.bat` (padrão: porta `9222`, perfil `%TEMP%\chrome-cdp`)
- **Linux:** `start_chrome_cdp.sh` (padrão: porta `9222`, perfil `/tmp/chrome-cdp`)

---

## 3. Fluxo de conexão (HTTP + WebSocket sobre TCP)

1. **Consultar versão e endpoint do navegador:**
   ```http
   GET http://127.0.0.1:9222/json/version
   ```

2. **Listar abas abertas e obter a URL WebSocket da aba:**
   ```http
   GET http://127.0.0.1:9222/json
   ```
   A resposta JSON contém o campo `webSocketDebuggerUrl` de cada aba, por exemplo:
   ```text
   ws://127.0.0.1:9222/devtools/page/<TAB_ID>
   ```

3. **Abrir uma nova aba (opcional):**
   ```http
   PUT http://127.0.0.1:9222/json/new?https://exemplo.com
   ```

4. **Enviar comandos CDP:**
   Conecte-se ao `webSocketDebuggerUrl` via WebSocket e envie mensagens JSON-RPC:
   ```json
   {
     "id": 1,
     "method": "Page.navigate",
     "params": {
       "url": "https://exemplo.com"
     }
   }
   ```

---

## 4. Principais operações suportadas

### 4.1. Navegação e chamadas HTTP pelo browser

- **Navegar para uma URL (`Page.navigate`):**
  ```json
  {
    "id": 1,
    "method": "Page.navigate",
    "params": { "url": "https://exemplo.com" }
  }
  ```

- **Executar `fetch(...)` usando a sessão e cookies do Chrome (`Runtime.evaluate`):**
  ```json
  {
    "id": 2,
    "method": "Runtime.evaluate",
    "params": {
      "expression": "fetch('/api/dados', { credentials: 'include' }).then(r => r.text())",
      "awaitPromise": true,
      "returnByValue": true
    }
  }
  ```

- **Inspecionar ou interceptar tráfego de rede:**
  - Domínio `Network` (`Network.enable`, `Network.getResponseBody`) para ler requisições e respostas feitas pela página.
  - Domínio `Fetch` (`Fetch.enable`, `Fetch.continueRequest`, `Fetch.fulfillRequest`) para interceptar, modificar headers/payloads ou responder requisições.

---

### 4.2. Simulação de cliques

Para gerar cliques reais (com `isTrusted: true`, idênticos aos do mouse físico):

1. Localize o centro `(x, y)` do elemento desejado via `Runtime.evaluate` (`el.getBoundingClientRect()`) ou `DOM.getBoxModel`.
2. Dispare os eventos de mouse com `Input.dispatchMouseEvent`:

```json
{
  "id": 3,
  "method": "Input.dispatchMouseEvent",
  "params": {
    "type": "mouseMoved",
    "x": 250,
    "y": 180
  }
}
```
```json
{
  "id": 4,
  "method": "Input.dispatchMouseEvent",
  "params": {
    "type": "mousePressed",
    "x": 250,
    "y": 180,
    "button": "left",
    "clickCount": 1
  }
}
```
```json
{
  "id": 5,
  "method": "Input.dispatchMouseEvent",
  "params": {
    "type": "mouseReleased",
    "x": 250,
    "y": 180,
    "button": "left",
    "clickCount": 1
  }
}
```

---

### 4.3. Preenchimento de texto e teclado

1. **Focar o campo:** clique nas coordenadas do campo com `Input.dispatchMouseEvent` ou execute `document.querySelector('#campo').focus()` via `Runtime.evaluate` / `DOM.focus`.
2. **Inserir o texto:**
   - **`Input.insertText`** (recomendado para textos inteiros, acentos/Unicode e frameworks como React, Vue e Angular):
     ```json
     {
       "id": 6,
       "method": "Input.insertText",
       "params": {
         "text": "Texto de exemplo"
       }
     }
     ```
   - **`Input.dispatchKeyEvent`** (para teclas especiais como `Enter`, `Tab`, `Backspace` ou campos com máscara tecla a tecla):
     ```json
     {
       "id": 7,
       "method": "Input.dispatchKeyEvent",
       "params": {
         "type": "keyDown",
         "key": "Enter",
         "code": "Enter",
         "windowsVirtualKeyCode": 13
       }
     }
     ```
     ```json
     {
       "id": 8,
       "method": "Input.dispatchKeyEvent",
       "params": {
         "type": "keyUp",
         "key": "Enter",
         "code": "Enter",
         "windowsVirtualKeyCode": 13
       }
     }
     ```

---

### 4.4. Captura de tela (Screenshot)

```json
{
  "id": 9,
  "method": "Page.captureScreenshot",
  "params": {
    "format": "png"
  }
}
```
O resultado retorna a imagem codificada em Base64 no campo `result.data`.

---

## 5. Alternativas caso não possa iniciar o Chrome com `--remote-debugging-port`

Se for necessário controlar uma sessão já aberta pelo usuário sem reiniciar o navegador com a flag de depuração:

1. **Extensão + Native Messaging (ponte para TCP local):**
   - Uma extensão do Chrome conversa com um executável local via `chrome.runtime.connectNative()` (`stdin`/`stdout`).
   - O executável local abre um servidor **TCP** e repassa os comandos para a extensão executar na aba.
2. **Extensão como cliente WebSocket:**
   - A aplicação local abre um servidor **WebSocket** (`ws://127.0.0.1:PORTA`).
   - O *service worker* da extensão conecta via `new WebSocket(...)` (mantendo *heartbeat* para não hibernar no Manifest V3).
3. **ChromeDriver (`win32` / `win64`):**
   - Executável oficial do *Chrome for Testing* que escuta em uma porta TCP (ex.: `9515`) usando o protocolo WebDriver.

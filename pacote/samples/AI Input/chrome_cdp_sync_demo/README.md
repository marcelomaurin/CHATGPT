# Chrome CDP Sync Demo (`chrome_cdp_sync_demo`)

Exemplo demonstrando o componente **`TAIChromeCDP`** sincronizado com o **`TChromiumWindow`** (CEF4Delphi).

## O que este exemplo faz

1. **Chrome -> Chromium (espelhamento):**
   - Ao conectar na porta CDP (`9222`), lê a URL atual do Google Chrome e carrega a mesma página no `TChromiumWindow`.
   - Um `TTimer` monitora mudanças de URL no Chrome e atualiza o Chromium automaticamente.
2. **Chromium -> Chrome (reflexo de interações):**
   - **Navegação:** navegar no Chromium envia `Page.navigate` para o Chrome.
   - **Cliques:** clicar em elementos no Chromium dispara `ClickSelector` no Chrome (via `Input.dispatchMouseEvent` real).
   - **Digitação / Teclado:** preencher campos ou pressionar `Enter` no Chromium reflete o valor e a tecla no Chrome.
3. **Screenshot do Chrome:**
   - Na aba **Screenshot do Chrome**, é possível capturar a tela atual do navegador externo via `Page.captureScreenshot`.

## Como executar

1. Clique em **Iniciar Chrome (CDP)** (ou execute `runtime\chrome\start_chrome_cdp.bat` / `.sh`).
2. Clique em **Conectar CDP**.
3. Navegue, clique ou preencha campos no **Chromium Espelho** e observe o Google Chrome espelhando as ações em tempo real.

# Testar a IA: conta, chave ou local

Uma janela para conferir se a IA responde neste computador, pelos três jeitos da biblioteca:

- **Com a conta que já tenho:** ChatGPT (programa Codex) ou Google Antigravity. Gasta o limite do plano.
- **Chave de API:** OpenAI, Gemini, Claude, DeepSeek, Qwen, Kimi, GLM e outros. Cobra por uso.
- **Modelo na minha máquina:** Ollama, llama.cpp e neural-api.

## ChatGPT pela conta, no Windows

1. Instale o Codex da OpenAI. Com o Node.js: `npm install -g @openai/codex`.
2. No Lazarus, abra `ai_access_demo.lpi`. Se ele pedir, deixe recompilar o pacote `openai_core`.
3. Execute. A janela diz se achou o Codex e se há conta.
4. Clique em **Entrar com o ChatGPT**, entre na página da OpenAI e volte em **Verificar de novo**.
5. Clique em **Testar**. Deve responder 42.
6. **Copiar resultado** guarda tudo para colar, sem a chave.

Se ele não achar o Codex, informe o caminho do `codex.exe`.

Nada é enviado antes do **Testar**. A chave digitada não é gravada.

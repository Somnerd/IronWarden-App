# IronWarden Browser Extension (Chrome / Edge / Brave / Firefox)

Zero-Root-CA, Manifest V3 pre-TLS privacy shield for **ChatGPT** (`chatgpt.com`), **Claude** (`claude.ai`), **Gemini** (`gemini.google.com`, `geminiweb-pa.clients6.google.com`), **AI Studio** (`aistudio.google.com`), **NotebookLM** (`notebooklm.google.com`), **OpenRouter** (`openrouter.ai`), **Grok**, **Perplexity**, **DeepSeek**, **Mistral**, **Copilot**, **Poe**, and **Qwen**.

## Install (30 seconds)
1. Launch **IronWarden Desktop** (`ironwarden_app.exe`), flip the **Shield** toggle **ON**, and click **Copy Extension Token**.
2. Open `chrome://extensions` (or `edge://extensions` / `brave://extensions`).
3. Enable **Developer mode** (top right) and click **Load unpacked**.
4. Select this extracted `ironwarden-browser-extension` folder.
5. Click the IronWarden extension icon, paste the token, and click **Test & Save Connection**.

Already-open AI tabs are **hot-injected live with zero reload** when the extension is installed, started, opened, or paired (idempotency guards prevent duplicate hooks). Every prompt you send is scrubbed locally on `127.0.0.1:8080` **before TLS encryption**, including JSON, Gemini `f.req`/WebChannel `req*_` payloads, and UTF-8 `ArrayBuffer`/`Uint8Array` bodies, and placeholders (`[NAME_1]`, `[EMAIL_1]`, `[AFM_1]`) are restored live as responses stream back.

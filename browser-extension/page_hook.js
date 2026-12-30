(() => {
  if (window.__IRONWARDEN_HOOKED__) return;
  window.__IRONWARDEN_HOOKED__ = true;

  const PAGE_TO_EXT = "__IRONWARDEN_PAGE_TO_EXT__";
  const EXT_TO_PAGE = "__IRONWARDEN_EXT_TO_PAGE__";
  const HOST = (location.hostname || "").toLowerCase();
  const SESSION_ID = `browser_${HOST}`;

  let reqSeq = 1;
  const pending = new Map();
  const sessionTokenMap = Object.create(null);

  window.addEventListener("message", (event) => {
    if (event.source !== window || !event.data || event.data.channel !== EXT_TO_PAGE) {
      return;
    }
    const resolver = pending.get(event.data.id);
    if (resolver) {
      pending.delete(event.data.id);
      resolver(event.data.response);
    }
  });

  function postToast(message, warn = false) {
    window.postMessage(
      { channel: PAGE_TO_EXT, action: "TOAST", payload: { message, warn } },
      "*"
    );
  }

  function scrubTextViaBridge(text) {
    return new Promise((resolve) => {
      if (!text || !text.trim()) {
        resolve({ ok: true, sanitized_text: text, redaction_count: 0, token_map: {} });
        return;
      }
      const id = `iw_${reqSeq++}_${Date.now()}`;
      const timer = setTimeout(() => {
        if (pending.has(id)) {
          pending.delete(id);
          resolve({ ok: false, error: "timeout" });
        }
      }, 4000);
      pending.set(id, (resp) => {
        clearTimeout(timer);
        resolve(resp || { ok: false, error: "no_response" });
      });
      window.postMessage(
        {
          channel: PAGE_TO_EXT,
          id,
          action: "SCRUB",
          payload: { text, session_id: SESSION_ID },
        },
        "*"
      );
    });
  }

  function mergeTokens(tokenMap) {
    if (!tokenMap || typeof tokenMap !== "object") return;
    for (const [k, v] of Object.entries(tokenMap)) {
      if (k && typeof v === "string") {
        sessionTokenMap[k] = v;
      }
    }
  }

  function hasTokens() {
    return Object.keys(sessionTokenMap).length > 0;
  }

  function restoreString(str) {
    if (!str || !hasTokens()) return str;
    let out = str;
    for (const [placeholder, original] of Object.entries(sessionTokenMap)) {
      if (out.includes(placeholder)) {
        out = out.split(placeholder).join(original);
      }
    }
    return out;
  }

  function createRestoreStream(origBody) {
    if (!origBody || !hasTokens() || typeof TransformStream === "undefined") {
      return origBody;
    }
    const decoder = new TextDecoder();
    const encoder = new TextEncoder();
    let carry = "";
    const maxLen = Math.max(
      24,
      ...Object.keys(sessionTokenMap).map((k) => k.length)
    );

    const transform = new TransformStream({
      transform(chunk, controller) {
        carry += decoder.decode(chunk, { stream: true });
        carry = restoreString(carry);
        const openIdx = carry.lastIndexOf("[");
        if (openIdx !== -1) {
          const tail = carry.slice(openIdx);
          if (!tail.includes("]") && tail.length < maxLen) {
            const emit = carry.slice(0, openIdx);
            carry = tail;
            if (emit) controller.enqueue(encoder.encode(emit));
            return;
          }
        }
        if (carry) {
          controller.enqueue(encoder.encode(carry));
          carry = "";
        }
      },
      flush(controller) {
        carry += decoder.decode();
        carry = restoreString(carry);
        if (carry) controller.enqueue(encoder.encode(carry));
        carry = "";
      },
    });

    return origBody.pipeThrough(transform);
  }

  function getUrlHost(urlStr) {
    try {
      return new URL(String(urlStr || ""), location.href).hostname.toLowerCase();
    } catch (_) {
      return "";
    }
  }

  function isGoogleAiHost(host) {
    if (!host) return false;
    return (
      host.includes("gemini.google.com") ||
      host.includes("aistudio.google.com") ||
      host.includes("notebooklm.google.com") ||
      host.includes("geminiweb-pa.clients6.google.com") ||
      host.includes("alkalimakersuite-pa.clients6.google.com") ||
      host.includes("generativelanguage.googleapis.com")
    );
  }

  function decodeUtf8Body(body) {
    if (typeof body === "string") {
      return { text: body, kind: "string" };
    }
    if (body instanceof ArrayBuffer) {
      try {
        const text = new TextDecoder("utf-8", { fatal: true }).decode(new Uint8Array(body));
        return { text, kind: "arraybuffer" };
      } catch (_) {
        return null;
      }
    }
    if (ArrayBuffer.isView(body)) {
      try {
        const bytes = new Uint8Array(body.buffer, body.byteOffset, body.byteLength);
        const text = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
        return { text, kind: "view" };
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  function encodeBodyLikeOriginal(text, kind) {
    if (kind === "string") return text;
    const encoded = new TextEncoder().encode(text);
    if (kind === "arraybuffer") {
      return encoded.buffer.slice(encoded.byteOffset, encoded.byteOffset + encoded.byteLength);
    }
    return encoded;
  }

  function isTargetPromptUrl(urlStr, method) {
    if (!method || method.toUpperCase() !== "POST") return false;
    const lower = String(urlStr || "").toLowerCase();
    const targetHost = getUrlHost(urlStr);
    const isHost = (h) => HOST.includes(h) || targetHost.includes(h);

    if (isHost("chatgpt.com") || isHost("chat.openai.com")) {
      if (lower.includes("/sentinel/") || lower.includes("/lat/") || lower.includes("/ces/")) {
        return false;
      }
      return (
        lower.includes("/backend-api/conversation") ||
        lower.includes("/backend-api/f/conversation") ||
        lower.includes("/backend-api/codex/") ||
        lower.includes("/conversation")
      );
    }
    if (isHost("claude.ai")) {
      return (
        lower.includes("/completion") ||
        lower.includes("/chat_conversations/") ||
        lower.includes("/append_message")
      );
    }
    if (
      isHost("geminiweb-pa.clients6.google.com") ||
      isHost("alkalimakersuite-pa.clients6.google.com") ||
      isHost("generativelanguage.googleapis.com")
    ) {
      if (lower.includes("cspreport") || lower.includes("/log")) return false;
      return (
        lower.includes("processsession") ||
        lower.includes("streamgenerate") ||
        lower.includes("generatecontent") ||
        lower.includes("batchexecute") ||
        lower.includes("/$rpc/") ||
        lower.includes("/v1/") ||
        lower.includes("/v1beta/")
      );
    }
    if (
      isHost("gemini.google.com") ||
      isHost("aistudio.google.com") ||
      isHost("notebooklm.google.com")
    ) {
      if (lower.includes("cspreport") || lower.includes("/log")) return false;
      return (
        lower.includes("streamgenerate") ||
        lower.includes("bardfrontendservice") ||
        lower.includes("batchexecute") ||
        lower.includes("processsession") ||
        lower.includes("/_/bardchatui/data/") ||
        lower.includes("generatecontent") ||
        lower.includes("/$rpc/") ||
        lower.includes("/v1/") ||
        lower.includes("/v1beta/")
      );
    }
    if (isHost("openrouter.ai")) {
      return (
        lower.includes("/api/v1/chat/completions") ||
        lower.includes("/api/frontend/") ||
        lower.includes("/completions") ||
        lower.includes("/chat") ||
        lower.includes("/messages")
      );
    }
    if (isHost("grok.com")) {
      return lower.includes("/rest/app-chat/") || lower.includes("/conversations") || lower.includes("/chat");
    }
    if (isHost("perplexity.ai")) {
      return lower.includes("perplexity_ask") || lower.includes("/ask") || lower.includes("/chat");
    }
    if (isHost("deepseek.com") || isHost("mistral.ai") || isHost("qwen.ai")) {
      return lower.includes("/completion") || lower.includes("/chat") || lower.includes("/messages");
    }
    if (isHost("copilot.microsoft.com")) {
      return lower.includes("/c/api/") || lower.includes("/conversations") || lower.includes("/chat");
    }
    if (isHost("poe.com")) {
      return lower.includes("/api/gql_post") || lower.includes("/chat");
    }
    return false;
  }

  function looksLikeGeminiUserText(s) {
    if (typeof s !== "string") return false;
    const t = s.trim();
    if (t.length < 4) return false;
    if (
      t.startsWith("http://") ||
      t.startsWith("https://") ||
      t.startsWith("c_") ||
      t.startsWith("r_") ||
      t.startsWith("rc_") ||
      t.startsWith("boq_") ||
      t.startsWith("/")
    ) {
      return false;
    }
    return t.includes(" ") || t.includes("@") || /[^\x00-\x7F]/.test(t) || (t.match(/\d/g) || []).length >= 6;
  }

  async function scrubNestedGeminiValue(val, depth) {
    if (depth > 6) return { val, count: 0 };
    if (Array.isArray(val)) {
      let count = 0;
      for (let i = 0; i < val.length; i++) {
        const res = await scrubNestedGeminiValue(val[i], depth + 1);
        val[i] = res.val;
        count += res.count;
      }
      return { val, count };
    }
    if (typeof val === "string") {
      const t = val.trim();
      if ((t.startsWith("[") && t.endsWith("]")) || (t.startsWith("{") && t.endsWith("}"))) {
        try {
          const parsed = JSON.parse(t);
          const res = await scrubNestedGeminiValue(parsed, depth + 1);
          if (res.count > 0) {
            return { val: JSON.stringify(res.val), count: res.count };
          }
          return { val, count: 0 };
        } catch (_) {}
      }
      if (looksLikeGeminiUserText(val)) {
        const r = await scrubTextViaBridge(val);
        if (r.ok && r.sanitized_text !== val) {
          mergeTokens(r.token_map);
          return { val: r.sanitized_text, count: r.redaction_count || 1 };
        }
      }
    }
    return { val, count: 0 };
  }

  async function scrubPayloadString(rawBody, urlStr) {
    if (typeof rawBody !== "string" || !rawBody.trim()) {
      return { body: rawBody, count: 0 };
    }

    const targetHost = getUrlHost(urlStr);
    const googleAi = isGoogleAiHost(HOST) || isGoogleAiHost(targetHost);

    // 1. Google AI: StreamGenerate, batchexecute (f.req) & WebChannel (req0___data__, req*_...) form-urlencoded payloads
    if (
      googleAi &&
      (rawBody.includes("f.req=") || rawBody.includes("___data__") || /(?:^|&)req\d+_/.test(rawBody))
    ) {
      try {
        const params = new URLSearchParams(rawBody);
        const nextEntries = [];
        let totalCount = 0;
        for (const [k, v] of params.entries()) {
          if (k === "f.req" || k.endsWith("___data__") || /^req\d+_/.test(k)) {
            const trimmed = v.trim();
            if ((trimmed.startsWith("[") && trimmed.endsWith("]")) || (trimmed.startsWith("{") && trimmed.endsWith("}"))) {
              try {
                const outer = JSON.parse(trimmed);
                const res = await scrubNestedGeminiValue(outer, 0);
                if (res.count > 0) {
                  nextEntries.push([k, JSON.stringify(res.val)]);
                  totalCount += res.count;
                  continue;
                }
              } catch (_) {}
            } else if (v) {
              const res = await scrubNestedGeminiValue(v, 0);
              if (res.count > 0) {
                nextEntries.push([k, res.val]);
                totalCount += res.count;
                continue;
              }
            }
          }
          nextEntries.push([k, v]);
        }
        if (totalCount > 0) {
          const out = new URLSearchParams();
          for (const [k, v] of nextEntries) {
            out.append(k, v);
          }
          return { body: out.toString(), count: totalCount };
        }
      } catch (_) {}
      return { body: rawBody, count: 0 };
    }

    // 2. ChatGPT Web, Claude Web, OpenRouter & Google AI JSON payloads
    try {
      const json = JSON.parse(rawBody);
      let totalCount = 0;

      // Google AI top-level JSON array payloads (e.g. RPC / StreamGenerate array bodies)
      if (googleAi && Array.isArray(json)) {
        const res = await scrubNestedGeminiValue(json, 0);
        if (res.count > 0) {
          return { body: JSON.stringify(res.val), count: res.count };
        }
        return { body: rawBody, count: 0 };
      }

      // Google AI REST payloads: { contents: [{ parts: [{ text: "..." }] }] }
      if (googleAi && Array.isArray(json.contents)) {
        for (const item of json.contents) {
          if (item && Array.isArray(item.parts)) {
            for (let i = 0; i < item.parts.length; i++) {
              const part = item.parts[i];
              if (part && typeof part.text === "string" && part.text.trim()) {
                const res = await scrubTextViaBridge(part.text);
                if (res.ok && res.sanitized_text !== part.text) {
                  part.text = res.sanitized_text;
                  mergeTokens(res.token_map);
                  totalCount += res.redaction_count || 1;
                }
              } else if (typeof part === "string" && part.trim()) {
                const res = await scrubTextViaBridge(part);
                if (res.ok && res.sanitized_text !== part) {
                  item.parts[i] = res.sanitized_text;
                  mergeTokens(res.token_map);
                  totalCount += res.redaction_count || 1;
                }
              }
            }
          }
        }
      }

      // Claude Web: { prompt: "..." }
      // Top-level prompt / message / query / text fields (Claude, Grok, Perplexity, Mistral, Copilot)
      for (const key of ["prompt", "message", "query", "query_str", "text", "content"]) {
        if (typeof json[key] === "string" && json[key].trim()) {
          const res = await scrubTextViaBridge(json[key]);
          if (res.ok && res.sanitized_text !== json[key]) {
            json[key] = res.sanitized_text;
            mergeTokens(res.token_map);
            totalCount += res.redaction_count || 1;
          }
        }
      }

      // GraphQL variables (Poe & GraphQL AI apps)
      if (json.variables && typeof json.variables === "object") {
        for (const key of ["query", "message", "prompt", "text", "queryText", "humanMessage"]) {
          if (typeof json.variables[key] === "string" && json.variables[key].trim()) {
            const res = await scrubTextViaBridge(json.variables[key]);
            if (res.ok && res.sanitized_text !== json.variables[key]) {
              json.variables[key] = res.sanitized_text;
              mergeTokens(res.token_map);
              totalCount += res.redaction_count || 1;
            }
          }
        }
      }

      // ChatGPT Web: { messages: [{ content: { parts: ["..."] } }] }
      if (Array.isArray(json.messages)) {
        for (const msg of json.messages) {
          const content = msg?.content;
          if (typeof content === "string" && content.trim()) {
            const res = await scrubTextViaBridge(content);
            if (res.ok && res.sanitized_text !== content) {
              msg.content = res.sanitized_text;
              mergeTokens(res.token_map);
              totalCount += res.redaction_count || 1;
            }
          } else if (content && Array.isArray(content.parts)) {
            for (let i = 0; i < content.parts.length; i++) {
              const part = content.parts[i];
              if (typeof part === "string" && part.trim()) {
                const res = await scrubTextViaBridge(part);
                if (res.ok && res.sanitized_text !== part) {
                  content.parts[i] = res.sanitized_text;
                  mergeTokens(res.token_map);
                  totalCount += res.redaction_count || 1;
                }
              } else if (part && typeof part.text === "string" && part.text.trim()) {
                const res = await scrubTextViaBridge(part.text);
                if (res.ok && res.sanitized_text !== part.text) {
                  part.text = res.sanitized_text;
                  mergeTokens(res.token_map);
                  totalCount += res.redaction_count || 1;
                }
              }
            }
          }
        }
      }

      if (totalCount > 0) {
        return { body: JSON.stringify(json), count: totalCount };
      }
    } catch (_) {}

    return { body: rawBody, count: 0 };
  }

  // --- Hook 1: window.fetch (ChatGPT, Claude, OpenRouter, modern web clients) ---
  const origFetch = window.fetch.bind(window);
  window.fetch = async function ironWardenFetch(input, init) {
    const isReq = typeof Request !== "undefined" && input instanceof Request;
    const urlStr = typeof input === "string" ? input : input?.url || "";
    const method = (init?.method || (isReq ? input.method : "GET")).toUpperCase();

    if (!isTargetPromptUrl(urlStr, method)) {
      return origFetch(input, init);
    }

    let nextInput = input;
    let nextInit = init ? { ...init } : undefined;
    let scrubbedCount = 0;

    try {
      let decoded = null;
      if (nextInit?.body !== undefined && nextInit?.body !== null) {
        decoded = decodeUtf8Body(nextInit.body);
      } else if (isReq && !nextInit?.body) {
        const buf = await input.clone().arrayBuffer();
        decoded = decodeUtf8Body(buf);
        if (decoded) decoded.kind = "string";
      }

      if (decoded && decoded.text.length > 0) {
        const result = await scrubPayloadString(decoded.text, urlStr);
        if (result.count > 0) {
          scrubbedCount = result.count;
          const nextBody = encodeBodyLikeOriginal(result.body, decoded.kind);
          if (isReq && !init) {
            nextInput = new Request(input, { body: nextBody });
          } else {
            nextInit = { ...(nextInit || {}), body: nextBody };
          }
          postToast(`IronWarden scrubbed ${scrubbedCount} PII item(s) before sending`);
        }
      }
    } catch (_) {}

    const response = await origFetch(nextInput, nextInit);
    if (hasTokens() && response.body) {
      try {
        const restoredBody = createRestoreStream(response.body);
        return new Response(restoredBody, {
          status: response.status,
          statusText: response.statusText,
          headers: response.headers,
        });
      } catch (_) {}
    }
    return response;
  };

  // --- Hook 2: XMLHttpRequest (Gemini Web StreamGenerate & WebChannel use XHR) ---
  const origXhrOpen = XMLHttpRequest.prototype.open;
  const origXhrSend = XMLHttpRequest.prototype.send;

  XMLHttpRequest.prototype.open = function ironWardenXhrOpen(method, url, ...rest) {
    this.__iwMethod = String(method || "GET").toUpperCase();
    this.__iwUrl = String(url || "");
    return origXhrOpen.call(this, method, url, ...rest);
  };

  XMLHttpRequest.prototype.send = function ironWardenXhrSend(body) {
    const xhr = this;
    if (!isTargetPromptUrl(xhr.__iwUrl, xhr.__iwMethod)) {
      return origXhrSend.call(xhr, body);
    }

    const decoded = decodeUtf8Body(body);
    if (!decoded) {
      return origXhrSend.call(xhr, body);
    }

    // Intercept responseText / response getters so Gemini displays restored values locally.
    const respTextDesc = Object.getOwnPropertyDescriptor(XMLHttpRequest.prototype, "responseText");
    if (respTextDesc && respTextDesc.get && !xhr.__iwPatchedResp) {
      xhr.__iwPatchedResp = true;
      Object.defineProperty(xhr, "responseText", {
        configurable: true,
        get() {
          const raw = respTextDesc.get.call(this);
          return typeof raw === "string" ? restoreString(raw) : raw;
        },
      });
    }

    scrubPayloadString(decoded.text, xhr.__iwUrl)
      .then((result) => {
        if (result.count > 0) {
          postToast(`IronWarden scrubbed ${result.count} PII item(s) before sending`);
          origXhrSend.call(xhr, encodeBodyLikeOriginal(result.body, decoded.kind));
          return;
        }
        origXhrSend.call(xhr, body);
      })
      .catch(() => {
        origXhrSend.call(xhr, body);
      });
  };
})();

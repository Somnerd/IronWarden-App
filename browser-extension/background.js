const DEFAULT_SETTINGS = {
  enabled: true,
  port: 8080,
  token: "",
};

const AI_TAB_URL_PATTERNS = [
  "https://chatgpt.com/*",
  "https://chat.openai.com/*",
  "https://claude.ai/*",
  "https://gemini.google.com/*",
  "https://enterprise.gemini.google.com/*",
  "https://aistudio.google.com/*",
  "https://notebooklm.google.com/*",
  "https://grok.com/*",
  "https://perplexity.ai/*",
  "https://www.perplexity.ai/*",
  "https://chat.deepseek.com/*",
  "https://chat.mistral.ai/*",
  "https://copilot.microsoft.com/*",
  "https://poe.com/*",
  "https://chat.qwen.ai/*",
  "https://openrouter.ai/*",
];

async function hotInjectOpenAiTabs() {
  if (!chrome.tabs?.query || !chrome.scripting?.executeScript) {
    return { ok: true, hooked_tabs: 0 };
  }
  let tabs = [];
  try {
    tabs = await chrome.tabs.query({ url: AI_TAB_URL_PATTERNS });
  } catch (_) {
    return { ok: true, hooked_tabs: 0 };
  }
  let hooked_tabs = 0;
  for (const tab of tabs) {
    const tabId = tab?.id;
    if (typeof tabId !== "number" || tab.discarded) {
      continue;
    }
    try {
      try {
        await chrome.scripting.executeScript({
          target: { tabId },
          files: ["content_bridge.js"],
          world: "ISOLATED",
        });
      } catch (err) {
        if (/world/i.test(String(err))) {
          await chrome.scripting.executeScript({
            target: { tabId },
            files: ["content_bridge.js"],
          });
        } else {
          throw err;
        }
      }
      await chrome.scripting.executeScript({
        target: { tabId },
        files: ["page_hook.js"],
        world: "MAIN",
      });
      hooked_tabs += 1;
    } catch (_) {
      // Skip restricted, crashed, or transient tabs cleanly.
    }
  }
  return { ok: true, hooked_tabs };
}

chrome.runtime.onInstalled?.addListener(() => {
  hotInjectOpenAiTabs().catch(() => {});
});

chrome.runtime.onStartup?.addListener(() => {
  hotInjectOpenAiTabs().catch(() => {});
});

async function getSettings() {
  const stored = await chrome.storage.local.get(DEFAULT_SETTINGS);
  return {
    enabled: stored.enabled !== false,
    port: Number(stored.port) || 8080,
    token: String(stored.token || "").trim(),
  };
}

async function callLocalApi(path, method = "GET", body = null) {
  const settings = await getSettings();
  if (!settings.token) {
    return { ok: false, error: "not_paired" };
  }
  const url = `http://127.0.0.1:${settings.port}${path}`;
  try {
    const resp = await fetch(url, {
      method,
      headers: {
        Authorization: `Bearer ${settings.token}`,
        "Content-Type": "application/json",
      },
      body: body ? JSON.stringify(body) : undefined,
    });
    if (!resp.ok) {
      return { ok: false, status: resp.status, error: `HTTP ${resp.status}` };
    }
    const data = await resp.json();
    return { ok: true, data };
  } catch (err) {
    return { ok: false, error: String(err) };
  }
}

chrome.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
  (async () => {
    switch (msg?.type) {
      case "IW_GET_SETTINGS": {
        sendResponse({ ok: true, settings: await getSettings() });
        return;
      }
      case "IW_SAVE_SETTINGS": {
        const next = {
          enabled: msg.settings?.enabled !== false,
          port: Number(msg.settings?.port) || 8080,
          token: String(msg.settings?.token || "").trim(),
        };
        await chrome.storage.local.set(next);
        const hot = next.enabled !== false ? await hotInjectOpenAiTabs() : { ok: true, hooked_tabs: 0 };
        sendResponse({ ok: true, settings: next, hooked_tabs: hot.hooked_tabs });
        return;
      }
      case "IW_HOT_INJECT": {
        sendResponse(await hotInjectOpenAiTabs());
        return;
      }
      case "IW_GET_STATUS": {
        const res = await callLocalApi("/api/v1/status", "GET");
        sendResponse(res);
        return;
      }
      case "IW_SET_PRESET": {
        const res = await callLocalApi("/api/v1/presets/select", "POST", {
          preset: msg.preset,
        });
        sendResponse(res);
        return;
      }
      case "IW_SCRUB": {
        const settings = await getSettings();
        if (!settings.enabled) {
          sendResponse({ ok: true, bypassed: true, sanitized_text: msg.text, redaction_count: 0, token_map: {} });
          return;
        }
        const res = await callLocalApi("/api/v1/scrub", "POST", {
          text: msg.text,
          session_id: msg.session_id || "browser_extension",
          check_injection: false,
          preview_only: false,
        });
        if (!res.ok) {
          sendResponse({ ok: false, error: res.error });
          return;
        }
        const d = res.data || {};
        sendResponse({
          ok: true,
          sanitized_text: d.sanitized_text ?? msg.text,
          is_blocked: Boolean(d.is_blocked),
          redaction_count: Array.isArray(d.redactions) ? d.redactions.length : 0,
          token_map: d.token_map?.tokens || d.token_map || {},
        });
        return;
      }
      case "IW_RESTORE": {
        const res = await callLocalApi("/api/v1/restore", "POST", {
          text: msg.text,
          session_id: msg.session_id || "browser_extension",
          token_map: msg.token_map || undefined,
        });
        if (!res.ok) {
          sendResponse({ ok: false, error: res.error });
          return;
        }
        sendResponse({
          ok: true,
          restored_text: res.data?.restored_text ?? msg.text,
        });
        return;
      }
      default:
        sendResponse({ ok: false, error: "unknown_message" });
    }
  })();
  return true;
});

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../core/ironwarden_theme.dart';
import '../view_models/shield_view_model.dart';

class _AiProvider {
  const _AiProvider(this.id, this.label, this.url);
  final String id;
  final String label;
  final String url;
}

const _kAiProviders = [
  _AiProvider('chatgpt', 'ChatGPT', 'https://chatgpt.com'),
  _AiProvider('claude', 'Claude', 'https://claude.ai'),
  _AiProvider('gemini', 'Gemini', 'https://gemini.google.com'),
  _AiProvider('perplexity', 'Perplexity', 'https://www.perplexity.ai'),
  _AiProvider('deepseek', 'DeepSeek', 'https://chat.deepseek.com'),
  _AiProvider('mistral', 'Mistral', 'https://chat.mistral.ai'),
  _AiProvider('copilot', 'Copilot', 'https://copilot.microsoft.com'),
  _AiProvider('poe', 'Poe', 'https://poe.com'),
];

const _kQuickTestPrompts = [
  'Summarize contract for Nikolas, AFM 110380405, email nikos@company.eu.',
  'Draft reply to patient Jane Doe, SSN 123-45-6789, MRN 994827.',
  'Check transfer to IBAN GR1201101250000000012345678.',
];

class WebAiTab extends StatefulWidget {
  const WebAiTab({super.key, required this.viewModel});

  final ShieldViewModel viewModel;

  @override
  State<WebAiTab> createState() => _WebAiTabState();
}

class _WebAiTabState extends State<WebAiTab> {
  String _selectedId = _kAiProviders.first.id;
  WebViewController? _controller;
  int _lastRedactionCount = 0;
  bool _loading = false;

  bool get _supportsEmbeddedWebView =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    if (_supportsEmbeddedWebView) {
      _initWebView();
    }
  }

  void _initWebView() {
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(IronWardenTheme.obsidianBg)
      ..addJavaScriptChannel(
        'IronWardenNative',
        onMessageReceived: _handleJsMessage,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) setState(() => _loading = true);
          },
          onPageFinished: (_) async {
            if (mounted) setState(() => _loading = false);
            await _injectPreTlsHook();
          },
        ),
      )
      ..loadRequest(Uri.parse(_kAiProviders.first.url));
    _controller = controller;
  }

  Future<void> _handleJsMessage(JavaScriptMessage msg) async {
    try {
      final data = jsonDecode(msg.message) as Map<String, dynamic>;
      final id = data['id']?.toString() ?? '';
      final text = data['text']?.toString() ?? '';
      if (id.isEmpty) return;

      final outcome = await widget.viewModel.scrubForWebAi(text);
      if (outcome.redactionCount > 0 && mounted) {
        setState(() => _lastRedactionCount += outcome.redactionCount);
      }
      final replyPayload = jsonEncode({
        'id': id,
        'ok': outcome.ok,
        'sanitized_text': outcome.sanitizedText,
        'redaction_count': outcome.redactionCount,
        'token_map': outcome.tokenMap,
      });
      await _controller?.runJavaScript(
        'window.__iwNativeReply && window.__iwNativeReply(${jsonEncode(replyPayload)});',
      );
    } catch (_) {
      // Ignore malformed bridge frames.
    }
  }

  Future<void> _injectPreTlsHook() async {
    await _controller?.runJavaScript(_kPreTlsWebHookJs);
  }

  void _switchProvider(_AiProvider provider) {
    setState(() => _selectedId = provider.id);
    _controller?.loadRequest(Uri.parse(provider.url));
  }

  @override
  Widget build(BuildContext context) {
    final osName = widget.viewModel.osDisplayName;
    final proxyOn = widget.viewModel.windowsProxy.systemProxyEnabled;
    final running = widget.viewModel.status.running;
    if (!_supportsEmbeddedWebView) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.public_rounded, color: IronWardenTheme.emerald),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Protected Web AI (ChatGPT, Claude, Gemini & 40+ Providers)',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Chip(
                        avatar: Icon(
                          running ? Icons.check_circle : Icons.pause_circle,
                          size: 16,
                          color: running
                              ? IronWardenTheme.emerald
                              : IronWardenTheme.amber,
                        ),
                        label: Text(
                          running ? 'Shield Engine Active' : 'Shield Paused',
                        ),
                      ),
                      Chip(
                        avatar: Icon(
                          proxyOn ? Icons.vpn_lock_rounded : Icons.vpn_lock_outlined,
                          size: 16,
                          color: proxyOn
                              ? IronWardenTheme.emerald
                              : Colors.white54,
                        ),
                        label: Text(
                          proxyOn
                              ? '$osName AI Proxy ON'
                              : '$osName AI Proxy OFF',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'On $osName Desktop, open ChatGPT, Claude, Gemini, Perplexity, DeepSeek, Mistral, Copilot, or Poe directly in Chrome, Edge, or Firefox — IronWarden protects them transparently via either:',
                    style: const TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 12),
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      Icons.vpn_lock_rounded,
                      color: IronWardenTheme.emerald,
                    ),
                    title: Text('1. $osName Selective AI Proxy (VPN Mode)'),
                    subtitle: const Text(
                      'Enable on the Shield tab: installs a per-device Local Root CA and routes only AI domains through 127.0.0.1.',
                      style: TextStyle(color: Colors.white60),
                    ),
                  ),
                  const ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.extension_rounded,
                      color: Colors.lightBlueAccent,
                    ),
                    title: Text('2. IronWarden Browser Extension'),
                    subtitle: Text(
                      'Zero Root CA needed: load browser-extension/ in Chrome/Edge/Firefox and paste your Extension Token from the Shield tab.',
                      style: TextStyle(color: Colors.white60),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Quick-Test Prompts (Safe Synthetic PII)',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Copy any test prompt below and paste it into your browser AI tab to verify live redaction.',
                    style: TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                  const SizedBox(height: 10),
                  ..._kQuickTestPrompts.map(
                    (sample) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        sample,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                      trailing: IconButton(
                        tooltip: 'Copy prompt',
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: sample));
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Copied test prompt to clipboard.'),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        Container(
          color: IronWardenTheme.surfaceCard,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  children: _kAiProviders.map((p) {
                    final selected = _selectedId == p.id;
                    return ChoiceChip(
                      label: Text(p.label),
                      selected: selected,
                      onSelected: (_) => _switchProvider(p),
                      selectedColor:
                          IronWardenTheme.emerald.withValues(alpha: 0.25),
                      visualDensity: VisualDensity.compact,
                    );
                  }).toList(),
                ),
              ),
              if (_lastRedactionCount > 0)
                Chip(
                  visualDensity: VisualDensity.compact,
                  backgroundColor:
                      IronWardenTheme.emerald.withValues(alpha: 0.2),
                  label: Text(
                    '$_lastRedactionCount scrubbed',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: IronWardenTheme.emerald,
                    ),
                  ),
                ),
              IconButton(
                tooltip: 'Reload',
                icon: const Icon(Icons.refresh, size: 20),
                onPressed: () => _controller?.reload(),
              ),
            ],
          ),
        ),
        if (_loading)
          const LinearProgressIndicator(
            minHeight: 2,
            color: IronWardenTheme.emerald,
          ),
        Expanded(
          child: _controller != null
              ? WebViewWidget(controller: _controller!)
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

const String _kPreTlsWebHookJs = r'''
(() => {
  if (window.__IW_WEBVIEW_HOOKED__) return;
  window.__IW_WEBVIEW_HOOKED__ = true;
  const HOST = (location.hostname || '').toLowerCase();
  const pending = new Map();
  const tokenMap = Object.create(null);
  let seq = 1;

  window.__iwNativeReply = function(rawJson) {
    try {
      const resp = JSON.parse(rawJson);
      const resolver = pending.get(resp.id);
      if (resolver) {
        pending.delete(resp.id);
        resolver(resp);
      }
    } catch (_) {}
  };

  function scrubNative(text) {
    return new Promise((resolve) => {
      if (!text || !text.trim() || !window.IronWardenNative) {
        resolve({ ok: false, sanitized_text: text, redaction_count: 0, token_map: {} });
        return;
      }
      const id = 'wv_' + (seq++) + '_' + Date.now();
      const t = setTimeout(() => {
        if (pending.has(id)) {
          pending.delete(id);
          resolve({ ok: false, sanitized_text: text, redaction_count: 0, token_map: {} });
        }
      }, 4000);
      pending.set(id, (resp) => { clearTimeout(t); resolve(resp); });
      window.IronWardenNative.postMessage(JSON.stringify({ id, text }));
    });
  }

  function mergeTokens(map) {
    if (!map) return;
    for (const [k, v] of Object.entries(map)) {
      if (k && typeof v === 'string') tokenMap[k] = v;
    }
  }
  function hasTokens() { return Object.keys(tokenMap).length > 0; }
  function restoreStr(s) {
    if (!s || !hasTokens()) return s;
    let out = s;
    for (const [k, v] of Object.entries(tokenMap)) {
      if (out.includes(k)) out = out.split(k).join(v);
    }
    return out;
  }

  function getUrlHost(url) {
    try {
      return new URL(String(url || ''), location.href).hostname.toLowerCase();
    } catch (_) {
      return '';
    }
  }

  function isGoogleAiHost(host) {
    if (!host) return false;
    return host.includes('gemini.google.com')
      || host.includes('aistudio.google.com')
      || host.includes('notebooklm.google.com')
      || host.includes('geminiweb-pa.clients6.google.com')
      || host.includes('alkalimakersuite-pa.clients6.google.com')
      || host.includes('generativelanguage.googleapis.com');
  }

  function decodeUtf8Body(body) {
    if (typeof body === 'string') return { text: body, kind: 'string' };
    if (body instanceof ArrayBuffer) {
      try {
        return { text: new TextDecoder('utf-8', { fatal: true }).decode(new Uint8Array(body)), kind: 'arraybuffer' };
      } catch (_) {
        return null;
      }
    }
    if (ArrayBuffer.isView(body)) {
      try {
        const bytes = new Uint8Array(body.buffer, body.byteOffset, body.byteLength);
        return { text: new TextDecoder('utf-8', { fatal: true }).decode(bytes), kind: 'view' };
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  function encodeBodyLikeOriginal(text, kind) {
    if (kind === 'string') return text;
    const encoded = new TextEncoder().encode(text);
    if (kind === 'arraybuffer') {
      return encoded.buffer.slice(encoded.byteOffset, encoded.byteOffset + encoded.byteLength);
    }
    return encoded;
  }

  function isTarget(url, method) {
    if (!method || method.toUpperCase() !== 'POST') return false;
    const u = String(url || '').toLowerCase();
    const targetHost = getUrlHost(url);
    const isHost = (h) => HOST.includes(h) || targetHost.includes(h);
    if (isHost('chatgpt.com') || isHost('chat.openai.com')) {
      if (u.includes('/sentinel/') || u.includes('/lat/') || u.includes('/ces/')) return false;
      return u.includes('/backend-api/conversation') || u.includes('/backend-api/f/conversation') || u.includes('/conversation');
    }
    if (isHost('claude.ai')) {
      return u.includes('/completion') || u.includes('/chat_conversations/') || u.includes('/append_message');
    }
    if (
      isHost('geminiweb-pa.clients6.google.com')
      || isHost('alkalimakersuite-pa.clients6.google.com')
      || isHost('generativelanguage.googleapis.com')
    ) {
      if (u.includes('cspreport') || u.includes('/log')) return false;
      return u.includes('processsession')
        || u.includes('streamgenerate')
        || u.includes('generatecontent')
        || u.includes('batchexecute')
        || u.includes('/$rpc/')
        || u.includes('/v1/')
        || u.includes('/v1beta/');
    }
    if (isHost('gemini.google.com') || isHost('aistudio.google.com') || isHost('notebooklm.google.com')) {
      if (u.includes('cspreport') || u.includes('/log')) return false;
      return u.includes('streamgenerate')
        || u.includes('bardfrontendservice')
        || u.includes('batchexecute')
        || u.includes('processsession')
        || u.includes('/_/bardchatui/data/')
        || u.includes('generatecontent')
        || u.includes('/$rpc/')
        || u.includes('/v1/')
        || u.includes('/v1beta/');
    }
    if (isHost('openrouter.ai')) {
      return u.includes('/api/v1/chat/completions')
        || u.includes('/api/frontend/')
        || u.includes('/completions')
        || u.includes('/chat')
        || u.includes('/messages');
    }
    return false;
  }

  function looksLikeGeminiUserText(s) {
    if (typeof s !== 'string') return false;
    const t = s.trim();
    if (t.length < 4) return false;
    if (t.startsWith('http://') || t.startsWith('https://') || t.startsWith('c_') || t.startsWith('r_') || t.startsWith('rc_') || t.startsWith('boq_') || t.startsWith('/')) return false;
    return t.includes(' ') || t.includes('@') || /[^\x00-\x7F]/.test(t) || (t.match(/\d/g) || []).length >= 6;
  }

  async function scrubNestedGemini(val, depth) {
    if (depth > 6) return { val, count: 0 };
    if (Array.isArray(val)) {
      let count = 0;
      for (let i = 0; i < val.length; i++) {
        const res = await scrubNestedGemini(val[i], depth + 1);
        val[i] = res.val;
        count += res.count;
      }
      return { val, count };
    }
    if (typeof val === 'string') {
      const t = val.trim();
      if ((t.startsWith('[') && t.endsWith(']')) || (t.startsWith('{') && t.endsWith('}'))) {
        try {
          const parsed = JSON.parse(t);
          const res = await scrubNestedGemini(parsed, depth + 1);
          if (res.count > 0) return { val: JSON.stringify(res.val), count: res.count };
          return { val, count: 0 };
        } catch (_) {}
      }
      if (looksLikeGeminiUserText(val)) {
        const r = await scrubNative(val);
        if (r.ok && r.sanitized_text !== val) {
          mergeTokens(r.token_map);
          return { val: r.sanitized_text, count: r.redaction_count || 1 };
        }
      }
    }
    return { val, count: 0 };
  }

  async function scrubBody(raw, url) {
    if (typeof raw !== 'string' || !raw.trim()) return { body: raw, count: 0 };
    const googleAi = isGoogleAiHost(HOST) || isGoogleAiHost(getUrlHost(url));
    if (googleAi && (raw.includes('f.req=') || raw.includes('___data__') || /(?:^|&)req\d+_/.test(raw))) {
      try {
        const params = new URLSearchParams(raw);
        const nextEntries = [];
        let totalCount = 0;
        for (const [k, v] of params.entries()) {
          if (k === 'f.req' || k.endsWith('___data__') || /^req\d+_/.test(k)) {
            const trimmed = v.trim();
            if ((trimmed.startsWith('[') && trimmed.endsWith(']')) || (trimmed.startsWith('{') && trimmed.endsWith('}'))) {
              try {
                const outer = JSON.parse(trimmed);
                const res = await scrubNestedGemini(outer, 0);
                if (res.count > 0) {
                  nextEntries.push([k, JSON.stringify(res.val)]);
                  totalCount += res.count;
                  continue;
                }
              } catch (_) {}
            } else if (v) {
              const res = await scrubNestedGemini(v, 0);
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
          for (const [k, v] of nextEntries) out.append(k, v);
          return { body: out.toString(), count: totalCount };
        }
      } catch (_) {}
      return { body: raw, count: 0 };
    }
    try {
      const json = JSON.parse(raw);
      let count = 0;
      if (googleAi && Array.isArray(json)) {
        const res = await scrubNestedGemini(json, 0);
        if (res.count > 0) return { body: JSON.stringify(res.val), count: res.count };
        return { body: raw, count: 0 };
      }
      if (googleAi && Array.isArray(json.contents)) {
        for (const item of json.contents) {
          if (item && Array.isArray(item.parts)) {
            for (let i = 0; i < item.parts.length; i++) {
              const part = item.parts[i];
              if (part && typeof part.text === 'string' && part.text.trim()) {
                const r = await scrubNative(part.text);
                if (r.ok && r.sanitized_text !== part.text) {
                  part.text = r.sanitized_text;
                  mergeTokens(r.token_map);
                  count += r.redaction_count || 1;
                }
              } else if (typeof part === 'string' && part.trim()) {
                const r = await scrubNative(part);
                if (r.ok && r.sanitized_text !== part) {
                  item.parts[i] = r.sanitized_text;
                  mergeTokens(r.token_map);
                  count += r.redaction_count || 1;
                }
              }
            }
          }
        }
      }
      if (typeof json.prompt === 'string' && json.prompt.trim()) {
        const r = await scrubNative(json.prompt);
        if (r.ok && r.sanitized_text !== json.prompt) {
          json.prompt = r.sanitized_text;
          mergeTokens(r.token_map);
          count += r.redaction_count || 1;
        }
      }
      if (Array.isArray(json.messages)) {
        for (const m of json.messages) {
          const c = m?.content;
          if (typeof c === 'string' && c.trim()) {
            const r = await scrubNative(c);
            if (r.ok && r.sanitized_text !== c) {
              m.content = r.sanitized_text;
              mergeTokens(r.token_map);
              count += r.redaction_count || 1;
            }
          } else if (c && Array.isArray(c.parts)) {
            for (let i = 0; i < c.parts.length; i++) {
              if (typeof c.parts[i] === 'string' && c.parts[i].trim()) {
                const r = await scrubNative(c.parts[i]);
                if (r.ok && r.sanitized_text !== c.parts[i]) {
                  c.parts[i] = r.sanitized_text;
                  mergeTokens(r.token_map);
                  count += r.redaction_count || 1;
                }
              }
            }
          }
        }
      }
      if (count > 0) return { body: JSON.stringify(json), count };
    } catch (_) {}
    return { body: raw, count: 0 };
  }

  const origFetch = window.fetch.bind(window);
  window.fetch = async function(input, init) {
    const isReq = typeof Request !== 'undefined' && input instanceof Request;
    const url = typeof input === 'string' ? input : input?.url || '';
    const method = (init?.method || (isReq ? input.method : 'GET')).toUpperCase();
    if (!isTarget(url, method)) return origFetch(input, init);

    let nextInput = input;
    let nextInit = init ? { ...init } : undefined;
    try {
      let decoded = null;
      if (nextInit?.body !== undefined && nextInit?.body !== null) {
        decoded = decodeUtf8Body(nextInit.body);
      } else if (isReq && !nextInit?.body) {
        const buf = await input.clone().arrayBuffer();
        decoded = decodeUtf8Body(buf);
        if (decoded) decoded.kind = 'string';
      }
      if (decoded && decoded.text.length > 0) {
        const res = await scrubBody(decoded.text, url);
        if (res.count > 0) {
          const nextBody = encodeBodyLikeOriginal(res.body, decoded.kind);
          if (isReq && !init) {
            nextInput = new Request(input, { body: nextBody });
          } else {
            nextInit = { ...(nextInit || {}), body: nextBody };
          }
        }
      }
    } catch (_) {}

    const resp = await origFetch(nextInput, nextInit);
    if (hasTokens() && resp.body && typeof TransformStream !== 'undefined') {
      try {
        const dec = new TextDecoder();
        const enc = new TextEncoder();
        let carry = '';
        const ts = new TransformStream({
          transform(chunk, ctrl) {
            carry += dec.decode(chunk, { stream: true });
            carry = restoreStr(carry);
            const idx = carry.lastIndexOf('[');
            if (idx !== -1 && !carry.slice(idx).includes(']') && carry.length - idx < 32) {
              const out = carry.slice(0, idx);
              carry = carry.slice(idx);
              if (out) ctrl.enqueue(enc.encode(out));
              return;
            }
            if (carry) { ctrl.enqueue(enc.encode(carry)); carry = ''; }
          },
          flush(ctrl) {
            carry += dec.decode();
            carry = restoreStr(carry);
            if (carry) ctrl.enqueue(enc.encode(carry));
          }
        });
        return new Response(resp.body.pipeThrough(ts), {
          status: resp.status, statusText: resp.statusText, headers: resp.headers
        });
      } catch (_) {}
    }
    return resp;
  };

  const origOpen = XMLHttpRequest.prototype.open;
  const origSend = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.open = function(m, u, ...rest) {
    this.__iwM = String(m || 'GET').toUpperCase();
    this.__iwU = String(u || '');
    return origOpen.call(this, m, u, ...rest);
  };
  XMLHttpRequest.prototype.send = function(body) {
    const xhr = this;
    if (!isTarget(xhr.__iwU, xhr.__iwM)) {
      return origSend.call(xhr, body);
    }
    const decoded = decodeUtf8Body(body);
    if (!decoded) {
      return origSend.call(xhr, body);
    }
    const d = Object.getOwnPropertyDescriptor(XMLHttpRequest.prototype, 'responseText');
    if (d && d.get && !xhr.__iwP) {
      xhr.__iwP = true;
      Object.defineProperty(xhr, 'responseText', {
        configurable: true,
        get() { const r = d.get.call(this); return typeof r === 'string' ? restoreStr(r) : r; }
      });
    }
    scrubBody(decoded.text, xhr.__iwU)
      .then((res) => origSend.call(xhr, res.count > 0 ? encodeBodyLikeOriginal(res.body, decoded.kind) : body))
      .catch(() => origSend.call(xhr, body));
  };
})();
''';

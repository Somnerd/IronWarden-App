import 'package:flutter/material.dart';
import '../../../../domain/models/shield_models.dart';
import '../../../core/ironwarden_theme.dart';
import '../view_models/shield_view_model.dart';

class ShieldedChatTab extends StatefulWidget {
  const ShieldedChatTab({super.key, required this.viewModel});

  final ShieldViewModel viewModel;

  @override
  State<ShieldedChatTab> createState() => _ShieldedChatTabState();
}

class _ShieldedChatTabState extends State<ShieldedChatTab> {
  final _promptController = TextEditingController();
  late final TextEditingController _keyController;
  late final TextEditingController _modelController;
  late String _selectedTarget;

  static const _baseProviders = <String, ({String url, String defaultModel})>{
    'OpenAI': (
      url: 'https://api.openai.com/v1/chat/completions',
      defaultModel: 'gpt-4o-mini',
    ),
    'Ollama (Local)': (
      url: 'http://127.0.0.1:11434/v1/chat/completions',
      defaultModel: 'llama3.2',
    ),
    'LM Studio (Local)': (
      url: 'http://127.0.0.1:1234/v1/chat/completions',
      defaultModel: 'local-model',
    ),
  };

  @override
  void initState() {
    super.initState();
    final saved = widget.viewModel.chatConfig;
    final managedGateway = _managedGatewayUrl();
    final inServerGateway =
        widget.viewModel.managedEnrollment?.policy.mode == 'server_gateway' &&
            managedGateway != null;
    _selectedTarget = inServerGateway ? managedGateway : saved.targetUrl;
    _modelController = TextEditingController(text: saved.model);
    _keyController = TextEditingController(text: saved.upstreamApiKey);
  }

  String? _managedGatewayUrl() {
    final raw = widget.viewModel.managedEnrollment?.policy.gatewayUrl;
    if (raw == null || raw.trim().isEmpty) return null;
    return raw.trim();
  }

  Map<String, ({String url, String defaultModel})> _availableProviders() {
    final map = <String, ({String url, String defaultModel})>{
      ..._baseProviders,
    };
    final gw = _managedGatewayUrl();
    if (gw != null) {
      map['Managed Corporate Gateway'] = (
        url: gw,
        defaultModel: 'corporate-default',
      );
    }
    return map;
  }

  void _persistConfig() {
    widget.viewModel.saveChatConfig(
      ChatConfig(
        targetUrl: _selectedTarget,
        model: _modelController.text.trim().isEmpty
            ? 'gpt-4o-mini'
            : _modelController.text.trim(),
        upstreamApiKey: _keyController.text,
      ),
    );
  }

  @override
  void dispose() {
    _promptController.dispose();
    _keyController.dispose();
    _modelController.dispose();
    super.dispose();
  }

  void _send() {
    final text = _promptController.text;
    if (text.trim().isEmpty) return;
    _persistConfig();
    _promptController.clear();
    widget.viewModel.sendChatMessage(
      prompt: text,
      targetUrl: _selectedTarget,
      model: _modelController.text.trim().isEmpty
          ? 'gpt-4o-mini'
          : _modelController.text.trim(),
      upstreamApiKey: _keyController.text,
    );
  }

  @override
  Widget build(BuildContext context) {
    final messages = widget.viewModel.chatMessages;
    final providers = _availableProviders();
    final safeValue = providers.values.any((v) => v.url == _selectedTarget)
        ? _selectedTarget
        : providers.values.first.url;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: safeValue,
                          decoration: const InputDecoration(
                            labelText: 'Upstream Provider',
                            isDense: true,
                          ),
                          items: providers.entries
                              .map(
                                (e) => DropdownMenuItem(
                                  value: e.value.url,
                                  child: Text(e.key),
                                ),
                              )
                              .toList(),
                          onChanged: (url) {
                            if (url == null) return;
                            final match = providers.values
                                .firstWhere((v) => v.url == url);
                            setState(() {
                              _selectedTarget = url;
                              _modelController.text = match.defaultModel;
                            });
                            _persistConfig();
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _modelController,
                          onChanged: (_) => _persistConfig(),
                          decoration: const InputDecoration(
                            labelText: 'Model',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _keyController,
                          obscureText: true,
                          onChanged: (_) => _persistConfig(),
                          decoration: const InputDecoration(
                            labelText:
                                'Upstream API Key (stored in OS keystore)',
                            isDense: true,
                          ),
                        ),
                      ),
                      if (messages.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        IconButton(
                          key: const Key('clear_chat_btn'),
                          tooltip: 'Clear Chat',
                          onPressed: widget.viewModel.clearChatMessages,
                          icon: const Icon(Icons.delete_outline_rounded),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: messages.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Every message sent here is scrubbed on-device by IronWarden before leaving your phone or PC, and tokens are rehydrated in the reply.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white54),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: messages.length,
                  itemBuilder: (context, idx) {
                    final msg = messages[idx];
                    final isUser = msg.role == 'user';
                    return Align(
                      alignment:
                          isUser ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        padding: const EdgeInsets.all(12),
                        constraints: const BoxConstraints(maxWidth: 520),
                        decoration: BoxDecoration(
                          color: msg.isError
                              ? IronWardenTheme.crimson.withValues(alpha: 0.2)
                              : (isUser
                                  ? IronWardenTheme.emerald
                                      .withValues(alpha: 0.22)
                                  : IronWardenTheme.surfaceElevated),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: SelectableText(msg.text),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _promptController,
                    onSubmitted: (_) => _send(),
                    decoration: const InputDecoration(
                      hintText: 'Ask anything — PII is redacted locally first…',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: widget.viewModel.isSendingChat ? null : _send,
                  icon: widget.viewModel.isSendingChat
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

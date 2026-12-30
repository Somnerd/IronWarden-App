import 'package:flutter/material.dart';

import '../../../../domain/models/shield_models.dart';
import '../../../core/ironwarden_theme.dart';
import '../view_models/shield_view_model.dart';

class EnterpriseTab extends StatefulWidget {
  const EnterpriseTab({super.key, required this.viewModel});

  final ShieldViewModel viewModel;

  @override
  State<EnterpriseTab> createState() => _EnterpriseTabState();
}

class _EnterpriseTabState extends State<EnterpriseTab> {
  final _serverUrlCtrl = TextEditingController();
  final _tokenCtrl = TextEditingController();
  final _aliasCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  bool _formExpanded = false;
  bool _prefilledFromMdm = false;

  @override
  void dispose() {
    _serverUrlCtrl.dispose();
    _tokenCtrl.dispose();
    _aliasCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  void _prefillMdm(MdmBootstrapConfig cfg) {
    _serverUrlCtrl.text = cfg.serverUrl;
    _tokenCtrl.text = cfg.enrollmentToken;
    _aliasCtrl.text = cfg.deviceAlias;
    _emailCtrl.text = cfg.userEmail;
    setState(() {
      _formExpanded = true;
      _prefilledFromMdm = true;
    });
  }

  Future<void> _submitEnroll() async {
    final ok = await widget.viewModel.enrollEnterprise(
      serverUrl: _serverUrlCtrl.text,
      enrollmentToken: _tokenCtrl.text,
      deviceAlias: _aliasCtrl.text,
      userEmail: _emailCtrl.text,
    );
    if (ok && mounted) {
      _tokenCtrl.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Device enrolled in Managed Enterprise fleet.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final enrollment = vm.managedEnrollment;
    final mdm = vm.mdmBootstrap;

    if (enrollment != null) {
      final policy = enrollment.policy;
      final hasRemoteAudit = policy.remoteAuditEndpoint != null &&
          policy.remoteAuditEndpoint!.isNotEmpty;
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (vm.managedError != null) ...[
            _ErrorNotice(message: vm.managedError!),
            const SizedBox(height: 12),
          ],
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.verified_user_rounded,
                        color: IronWardenTheme.emerald,
                        size: 28,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              enrollment.orgName,
                              key: const Key('enterprise_org_name'),
                              style: Theme.of(context)
                                  .textTheme
                                  .titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            Text(
                              enrollment.serverUrl,
                              style: const TextStyle(
                                color: Colors.white54,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Chip(
                        visualDensity: VisualDensity.compact,
                        backgroundColor:
                            IronWardenTheme.emerald.withValues(alpha: 0.2),
                        label: Text(
                          enrollment.licenseTier.toUpperCase(),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: IronWardenTheme.emerald,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Chip(
                        label: Text('Policy v${policy.policyVersion}'),
                        avatar: const Icon(Icons.policy_outlined, size: 16),
                      ),
                      Chip(
                        label: Text(policy.modeDisplayLabel),
                        avatar: const Icon(Icons.security_rounded, size: 16),
                      ),
                      if (policy.lockedPreset != null)
                        Chip(
                          key: const Key('enterprise_locked_preset_badge'),
                          backgroundColor:
                              IronWardenTheme.amber.withValues(alpha: 0.18),
                          avatar: const Icon(
                            Icons.lock_rounded,
                            size: 16,
                            color: IronWardenTheme.amber,
                          ),
                          label: Text(
                            'Preset Locked: ${PresetInfo.displayNameFor(policy.lockedPreset!)}',
                          ),
                        ),
                      Chip(
                        avatar: Icon(
                          hasRemoteAudit
                              ? Icons.cloud_done_outlined
                              : Icons.cloud_off_outlined,
                          size: 16,
                          color: hasRemoteAudit
                              ? IronWardenTheme.emerald
                              : Colors.white54,
                        ),
                        label: Text(
                          hasRemoteAudit
                              ? 'Encrypted Audit Sink Active'
                              : 'Local-Only Audit',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (enrollment.lastSyncedAt != null)
                    Text(
                      'Last synced: ${enrollment.lastSyncedAt}',
                      style:
                          const TextStyle(fontSize: 12, color: Colors.white54),
                    ),
                  if (enrollment.deviceAlias.isNotEmpty)
                    Text(
                      'Device: ${enrollment.deviceAlias} (${enrollment.deviceId})',
                      style:
                          const TextStyle(fontSize: 12, color: Colors.white54),
                    ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FilledButton.icon(
                        key: const Key('enterprise_sync_btn'),
                        onPressed: vm.isSyncingManaged
                            ? null
                            : vm.syncManagedPolicyNow,
                        icon: vm.isSyncingManaged
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.sync_rounded),
                        label: const Text('Sync Policy Now'),
                      ),
                      OutlinedButton.icon(
                        key: const Key('enterprise_unenroll_btn'),
                        onPressed:
                            vm.isSyncingManaged ? null : vm.unenrollEnterprise,
                        icon: const Icon(Icons.link_off_rounded),
                        label: const Text('Unenroll Device'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Managed AI Domain Policy',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Blocked Shadow-AI Domains',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFFCA5A5),
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (policy.blockedAiHosts.isEmpty)
                    const Text(
                      'None configured.',
                      style: TextStyle(color: Colors.white54),
                    )
                  else
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: policy.blockedAiHosts
                          .map(
                            (h) => Chip(
                              visualDensity: VisualDensity.compact,
                              backgroundColor: IronWardenTheme.crimson
                                  .withValues(alpha: 0.16),
                              avatar: const Icon(
                                Icons.block_rounded,
                                size: 15,
                                color: IronWardenTheme.crimson,
                              ),
                              label: Text(h),
                            ),
                          )
                          .toList(),
                    ),
                  const SizedBox(height: 14),
                  const Text(
                    'Managed Custom AI Domains',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: IronWardenTheme.emerald,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (policy.customAiHosts.isEmpty)
                    const Text(
                      'None configured.',
                      style: TextStyle(color: Colors.white54),
                    )
                  else
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: policy.customAiHosts
                          .map(
                            (h) => Chip(
                              visualDensity: VisualDensity.compact,
                              label: Text(h),
                            ),
                          )
                          .toList(),
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.shield_rounded,
                      color: IronWardenTheme.emerald,
                      size: 26,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Community Edition',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                    ),
                    Chip(
                      visualDensity: VisualDensity.compact,
                      backgroundColor:
                          IronWardenTheme.emerald.withValues(alpha: 0.18),
                      label: const Text(
                        'FREE',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: IronWardenTheme.emerald,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  '100% On-Device • Zero Server • Zero Telemetry.\nAll PII redaction, token vaulting, and hash-chained auditing run locally on this device with MIT-licensed IronWarden Core.',
                  style: TextStyle(color: Colors.white70),
                ),
              ],
            ),
          ),
        ),
        if (mdm != null && !_prefilledFromMdm) ...[
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const Icon(
                Icons.business_rounded,
                color: IronWardenTheme.emerald,
              ),
              title: const Text('MDM Bootstrap Detected'),
              subtitle: Text('Server: ${mdm.serverUrl}'),
              trailing: FilledButton(
                onPressed: () => _prefillMdm(mdm),
                child: const Text('Load'),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Card(
          child: ExpansionTile(
            key: const Key('enterprise_connect_expansion'),
            initiallyExpanded: _formExpanded,
            onExpansionChanged: (v) => setState(() => _formExpanded = v),
            leading: const Icon(Icons.corporate_fare_rounded),
            title: const Text(
              'Connect to Managed Enterprise Server (Paid Tier)',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: const Text(
              'Optional fleet policy locking, shadow-AI blocking, and encrypted audit sink.',
              style: TextStyle(fontSize: 12, color: Colors.white60),
            ),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              if (vm.managedError != null) ...[
                _ErrorNotice(message: vm.managedError!),
                const SizedBox(height: 12),
              ],
              TextField(
                key: const Key('enterprise_server_url_input'),
                controller: _serverUrlCtrl,
                decoration: const InputDecoration(
                  labelText: 'Enterprise Server URL',
                  hintText: 'https://warden.company.com:8443',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('enterprise_token_input'),
                controller: _tokenCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Enrollment Token',
                  hintText: 'iw_enroll_...',
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('enterprise_alias_input'),
                      controller: _aliasCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Device Alias',
                        hintText: 'laptop-nikolas',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      key: const Key('enterprise_email_input'),
                      controller: _emailCtrl,
                      decoration: const InputDecoration(
                        labelText: 'User Email',
                        hintText: 'user@company.com',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  key: const Key('enterprise_enroll_btn'),
                  onPressed: vm.isSyncingManaged ? null : _submitEnroll,
                  icon: vm.isSyncingManaged
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.login_rounded),
                  label: const Text('Enroll Device'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ErrorNotice extends StatelessWidget {
  const _ErrorNotice({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: IronWardenTheme.crimson.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border:
            Border.all(color: IronWardenTheme.crimson.withValues(alpha: 0.5)),
      ),
      child: Text(
        message,
        style: const TextStyle(color: Color(0xFFFCA5A5)),
      ),
    );
  }
}

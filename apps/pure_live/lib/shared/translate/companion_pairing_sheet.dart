import 'dart:async';

import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_models.dart';

/// Opens the Sheet 05 LAN Companion pairing and handshake sheet.
Future<void> showCompanionPairingSheet(BuildContext context, TranslationHost host) => showLiveFluidSheet<void>(
  context,
  title: '连接局域网翻译主机',
  scrollableBody: false,
  forcedDark: Theme.of(context).brightness == Brightness.dark,
  body: (_) => CompanionPairingSheet(host: host),
);

/// Full Sheet 05 Companion pairing panel with security notice, 6-digit pairing
/// code exchange (`POST /v1/pair`), TLS SHA-256 fingerprint pinning, and
/// probe-before-persist `/v1/health` + `/v1/capabilities` validation.
class CompanionPairingSheet extends StatefulWidget {
  /// Creates the LAN companion pairing sheet.
  const new({required this.host, super.key});

  /// Owning translation host.
  final TranslationHost host;

  @override
  State<CompanionPairingSheet> createState() => _CompanionPairingSheetState();
}

class _CompanionPairingSheetState extends State<CompanionPairingSheet> {
  static final RegExp _sixDigitCode = RegExp(r'^\d{6}$');

  late final TextEditingController _hostCtrl = TextEditingController(
    text: widget.host.companionHost.isEmpty ? 'http://192.168.1.10:18765' : widget.host.companionHost,
  );
  final _tokenCtrl = TextEditingController();
  final _fpCtrl = TextEditingController();
  bool _loadingSaved = true;
  bool _probing = false;
  String? _probeResult;
  bool _probeOk = false;

  @override
  void initState() {
    super.initState();
    unawaited(_hydrateSavedCredentials());
  }

  Future<void> _hydrateSavedCredentials() async {
    try {
      final saved = await widget.host.store.translation.secrets.readCompanionCredentials();
      if (!mounted) return;
      if (saved != null) {
        if (saved.host.isNotEmpty) _hostCtrl.text = saved.host;
        _tokenCtrl.text = saved.token;
        _fpCtrl.text = saved.tlsFingerprint;
      }
    } on Object {
      // Ignore sealed-store read failures on unconfigured devices; user can still input fresh credentials.
    } finally {
      if (mounted) setState(() => _loadingSaved = false);
    }
  }

  @override
  void dispose() {
    _hostCtrl.dispose();
    _tokenCtrl.dispose();
    _fpCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveAndHandshake() async {
    if (_probing) return;
    final hostUrl = _hostCtrl.text.trim();
    if (hostUrl.isEmpty) {
      AppNavigator.toast('请填写局域网主机地址');
      return;
    }
    setState(() {
      _probing = true;
      _probeResult = null;
      _probeOk = false;
    });
    try {
      var candidateToken = _tokenCtrl.text.trim();
      var candidateFp = _fpCtrl.text.trim();
      // If user entered a 6-digit single-use pairing code, exchange via POST /v1/pair first.
      if (_sixDigitCode.hasMatch(candidateToken)) {
        final exchanged = await widget.host.exchangeCompanionPairingCode(
          host: hostUrl,
          pairingCode: candidateToken,
          tlsFingerprint: candidateFp,
        );
        candidateToken = exchanged.token;
        if (exchanged.tlsFingerprint.isNotEmpty && candidateFp.isEmpty) {
          candidateFp = exchanged.tlsFingerprint;
        }
      }
      // Probe candidate credentials BEFORE writing to the encrypted vault so bad edits never clobber saved state.
      final res = await widget.host.probeCompanionConfig(
        host: hostUrl,
        token: candidateToken,
        tlsFingerprint: candidateFp,
      );
      if (!mounted) return;
      if (!res.ok) {
        setState(() {
          _probeOk = false;
          _probeResult = '握手失败（未覆盖现有配置）：${TranslationSyncIsolation.redactDiagnostic(res.message)}';
        });
        return;
      }
      await widget.host.saveCompanionConfig(host: hostUrl, token: candidateToken, tlsFingerprint: candidateFp);
      _tokenCtrl.text = candidateToken;
      _fpCtrl.text = candidateFp;
      final verified = await widget.host.testConnection();
      if (!mounted) return;
      setState(() {
        _probeOk = verified.ok;
        _probeResult = verified.ok
            ? '握手成功并已加密保存 · ${verified.latencyMs} ms · ${verified.message}'
            : '握手校验未通过：${TranslationSyncIsolation.redactDiagnostic(verified.message)}';
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _probeOk = false;
        _probeResult = '握手异常（未覆盖现有配置）：${TranslationSyncIsolation.redactDiagnostic(error.toString())}';
      });
    } finally {
      if (mounted) setState(() => _probing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context);
    final cs = Theme.of(context).colorScheme;
    return ListView(
      key: const ValueKey('companion-pairing-sheet'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: pal.line.withValues(alpha: 0.55)),
          ),
          child: Text(
            '桌面端 PureLive 内置 Companion 主机默认端口 18765（默认仅监听本机回环，开启局域网共享后自动生成 6 位一次性配对码）。输入 6 位配对码将自动换取长期 Bearer 密钥，先探测握手成功后再写入本机加密库，且绝不随 WebDAV 同步。',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: pal.sub, height: 1.45),
          ),
        ),
        if (_loadingSaved) ...[const SizedBox(height: 8), const LinearProgressIndicator()],
        const SizedBox(height: 14),
        TextField(
          key: const ValueKey('companion-host-field'),
          controller: _hostCtrl,
          enabled: !_probing,
          decoration: const InputDecoration(
            labelText: '服务地址 (HTTP / HTTPS)',
            hintText: 'http://192.168.1.24:18765',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('companion-token-field'),
          controller: _tokenCtrl,
          enabled: !_probing,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: '6 位一次性配对码 / 已换取的配对密钥',
            hintText: '输入 6 位数字将自动向 /v1/pair 换取 Bearer Token',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('companion-fp-field'),
          controller: _fpCtrl,
          enabled: !_probing,
          decoration: const InputDecoration(
            labelText: 'TLS SHA-256 证书指纹（可选固定校验 · 64 位十六进制）',
            hintText: '留空使用系统证书链校验（HTTPS/WSS 双通道生效）',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 14),
        if (_probeResult != null) ...[
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: (_probeOk ? cs.primaryContainer : cs.errorContainer).withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(_probeResult!, style: Theme.of(context).textTheme.bodySmall),
          ),
          const SizedBox(height: 10),
        ],
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _probing
                    ? null
                    : () async {
                        await widget.host.saveCompanionConfig(host: '', token: '');
                        _hostCtrl.clear();
                        _tokenCtrl.clear();
                        _fpCtrl.clear();
                        if (mounted) {
                          setState(() {
                            _probeResult = null;
                            _probeOk = false;
                          });
                        }
                        AppNavigator.toast('已清除局域网主机配对信息');
                      },
                child: const Text('解除配对'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                key: const ValueKey('companion-handshake-btn'),
                onPressed: _probing ? null : () => unawaited(_saveAndHandshake()),
                icon: _probing
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(AppIcons.localInteraction, size: 18),
                label: Text(_probing ? '握手中…' : '测试握手并保存'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

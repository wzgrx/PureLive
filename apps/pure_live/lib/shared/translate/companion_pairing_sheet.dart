import 'dart:async';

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
/// code, TLS SHA-256 fingerprint pinning, and `/v1/health` + `/v1/capabilities` probe.
class CompanionPairingSheet extends StatefulWidget {
  /// Creates the LAN companion pairing sheet.
  const new({required this.host, super.key});

  /// Owning translation host.
  final TranslationHost host;

  @override
  State<CompanionPairingSheet> createState() => _CompanionPairingSheetState();
}

class _CompanionPairingSheetState extends State<CompanionPairingSheet> {
  late final TextEditingController _hostCtrl = TextEditingController(
    text: widget.host.companionHost.isEmpty ? 'https://192.168.1.10:9420' : widget.host.companionHost,
  );
  final _tokenCtrl = TextEditingController();
  final _fpCtrl = TextEditingController();
  bool _probing = false;
  String? _probeResult;

  @override
  void dispose() {
    _hostCtrl.dispose();
    _tokenCtrl.dispose();
    _fpCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveAndHandshake() async {
    final hostUrl = _hostCtrl.text.trim();
    if (hostUrl.isEmpty) {
      AppNavigator.toast('请填写局域网主机地址');
      return;
    }
    setState(() {
      _probing = true;
      _probeResult = null;
    });
    await widget.host.saveCompanionConfig(
      host: hostUrl,
      token: _tokenCtrl.text.trim(),
      tlsFingerprint: _fpCtrl.text.trim(),
    );
    final res = await widget.host.testConnection();
    if (!mounted) return;
    setState(() {
      _probing = false;
      _probeResult = res.ok ? '握手成功 · ${res.latencyMs} ms · ${res.message}' : '握手失败：${res.message}';
    });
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
            '主机默认仅监听本机回环；局域网访问须在电脑端 PureLive Translate Companion 开启配对认证与 TLS 加密。地址、配对密钥与 TLS 指纹受隐私隔离，绝不随 WebDAV 同步。',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: pal.sub, height: 1.45),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _hostCtrl,
          decoration: const InputDecoration(
            labelText: '服务地址 (HTTPS / WSS)',
            hintText: 'https://192.168.1.24:9420',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _tokenCtrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: '6 位一次性配对码 / 配对密钥',
            hintText: '在桌面端 Companion 面板查看',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _fpCtrl,
          decoration: const InputDecoration(
            labelText: 'TLS SHA-256 证书指纹（可选固定校验）',
            hintText: '留空使用系统证书链校验',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 14),
        if (_probeResult != null) ...[
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: (_probeResult!.startsWith('握手成功') ? cs.primaryContainer : cs.errorContainer).withValues(
                alpha: 0.45,
              ),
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
                label: Text(_probing ? '握手中…' : '保存并测试握手'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

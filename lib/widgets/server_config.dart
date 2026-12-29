import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/online_controller.dart';
import '../services/settings_controller.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// Dialog for configuring the optional companion server address. Saving
/// triggers an immediate connection check and reports the result.
Future<void> showServerConfigDialog(BuildContext context) async {
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withOpacity(0.35),
    builder: (_) => const _ServerConfigDialog(),
  );
}

class _ServerConfigDialog extends StatefulWidget {
  const _ServerConfigDialog();

  @override
  State<_ServerConfigDialog> createState() => _ServerConfigDialogState();
}

class _ServerConfigDialogState extends State<_ServerConfigDialog> {
  late final TextEditingController _controller;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: context.read<SettingsController>().serverUrl);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _normalize(String raw) {
    var url = raw.trim();
    if (url.isEmpty) return '';
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'http://$url';
    }
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  Future<void> _save() async {
    final url = _normalize(_controller.text);
    if (url.isNotEmpty) {
      final uri = Uri.tryParse(url);
      if (uri == null || uri.host.isEmpty) {
        setState(() => _error = '地址格式不正确，例如 http://192.168.1.10:8080');
        return;
      }
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final settings = context.read<SettingsController>();
    final online = context.read<OnlineController>();
    await settings.setServerUrl(url);
    final ok = url.isEmpty ? false : await online.checkConnection();
    if (!mounted) return;
    setState(() => _saving = false);
    if (url.isEmpty) {
      Navigator.of(context).pop();
      if (context.mounted) showLuneSnack(context, '已清除服务器地址，在线功能已停用，本地播放不受影响');
      return;
    }
    if (ok) {
      Navigator.of(context).pop();
      if (context.mounted) showLuneSnack(context, '服务器已连接，歌单分享与一起听已启用', success: true);
    } else {
      setState(() => _error = online.message ?? '连接失败，请确认服务器已启动且地址可达');
    }
  }

  @override
  Widget build(BuildContext context) {
    final online = context.watch<OnlineController>();
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 22),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: Container(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
            decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(26), boxShadow: AppShadows.floating),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(gradient: AppColors.brandGradient, borderRadius: BorderRadius.circular(12)),
                      child: const Icon(Icons.dns_rounded, size: 19, color: Colors.white),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('服务器地址', style: AppText.h3),
                          const SizedBox(height: 1),
                          Text('可选 · 仅歌单分享与一起听需要连接', style: AppText.caption.copyWith(fontSize: 11.5)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.line)),
                  child: TextField(
                    controller: _controller,
                    autofocus: true,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    style: AppText.body.copyWith(fontFamily: 'monospace', fontSize: 13.5, fontWeight: FontWeight.w600),
                    onSubmitted: (_) => _save(),
                    decoration: InputDecoration(
                      hintText: 'http://192.168.1.10:8080',
                      hintStyle: AppText.bodyMuted.copyWith(color: AppColors.faint, fontFamily: 'monospace', fontSize: 13),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '填写 Lune 伴生服务（Java + Spring Boot）的访问地址，手机与服务器需在同一网络。'
                  'Android 模拟器访问本机可用 http://10.0.2.2:8080，或执行 adb reverse tcp:8080 tcp:8080 后使用 http://127.0.0.1:8080。',
                  style: AppText.caption.copyWith(fontSize: 11.5, height: 1.5),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                  decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(12)),
                  child: Row(
                    children: [
                      _statusDot(online.state),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          online.isConfigured
                              ? '${online.statusLabel}${online.info != null ? ' · 服务 ${online.info!.version} · 数据库 ${online.info!.database}' : ''}'
                              : '未配置服务器：仅本地功能可用',
                          style: AppText.caption.copyWith(fontWeight: FontWeight.w600, fontSize: 12, height: 1.4),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 9),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                    decoration: BoxDecoration(color: AppColors.dangerSoft, borderRadius: BorderRadius.circular(12)),
                    child: Text(_error!, style: AppText.caption.copyWith(color: AppColors.dangerDeep, fontWeight: FontWeight.w600, height: 1.45)),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    if (context.read<SettingsController>().hasServer)
                      Expanded(
                        child: SizedBox(
                          height: 42,
                          child: TextButton(
                            onPressed: _saving
                                ? null
                                : () async {
                                    _controller.clear();
                                    await _save();
                                  },
                            style: TextButton.styleFrom(
                              backgroundColor: AppColors.fill,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                            ),
                            child: Text('清除地址', style: AppText.button.copyWith(color: AppColors.ink)),
                          ),
                        ),
                      ),
                    if (context.read<SettingsController>().hasServer) const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: SizedBox(
                        height: 42,
                        child: TextButton(
                          onPressed: _saving ? null : _save,
                          style: TextButton.styleFrom(
                            backgroundColor: AppColors.accent,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                          ),
                          child: _saving
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : Text('保存并测试连接', style: AppText.button.copyWith(color: Colors.white)),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _statusDot(ServerConnection state) {
    Color color;
    switch (state) {
      case ServerConnection.connected:
        color = AppColors.green;
      case ServerConnection.checking:
        color = AppColors.amber;
      case ServerConnection.failed:
        color = AppColors.danger;
      case ServerConnection.unconfigured:
      case ServerConnection.unknown:
        color = AppColors.faint;
    }
    return Container(width: 9, height: 9, decoration: BoxDecoration(color: color, shape: BoxShape.circle));
  }
}

/// Compact server status card used in the settings center and online pages.
class ServerStatusCard extends StatelessWidget {
  final bool showActions;
  const ServerStatusCard({super.key, this.showActions = true});

  @override
  Widget build(BuildContext context) {
    final online = context.watch<OnlineController>();
    final connected = online.isConnected;
    final Color tint;
    final IconData icon;
    switch (online.state) {
      case ServerConnection.connected:
        tint = AppColors.green;
        icon = Icons.cloud_done_rounded;
      case ServerConnection.checking:
        tint = AppColors.amber;
        icon = Icons.sync_rounded;
      case ServerConnection.failed:
        tint = AppColors.danger;
        icon = Icons.cloud_off_rounded;
      case ServerConnection.unconfigured:
      case ServerConnection.unknown:
        tint = AppColors.sub;
        icon = Icons.cloud_queue_rounded;
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.line.withOpacity(0.75)),
        boxShadow: AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: tint.withOpacity(0.12), borderRadius: BorderRadius.circular(12)),
                child: online.isChecking
                    ? Padding(padding: const EdgeInsets.all(11), child: CircularProgressIndicator(strokeWidth: 2, color: tint))
                    : Icon(icon, size: 20, color: tint),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(online.statusLabel, style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 14.5)),
                        if (connected && online.info != null) ...[
                          const SizedBox(width: 6),
                          Text('· 服务 ${online.info!.version}', style: AppText.caption.copyWith(fontSize: 11.5)),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      online.isConfigured ? online.baseUrl : '未配置服务器地址：本地播放、歌单与数据源照常使用',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(fontSize: 11.5, height: 1.4),
                    ),
                  ],
                ),
              ),
              if (showActions)
                IconCircleButton(
                  icon: Icons.edit_outlined,
                  size: 34,
                  iconSize: 17,
                  background: AppColors.fill,
                  foreground: AppColors.inkSoft,
                  tooltip: '修改服务器地址',
                  onTap: () => showServerConfigDialog(context),
                ),
            ],
          ),
          if (online.state == ServerConnection.failed && online.message != null) ...[
            const SizedBox(height: 9),
            Text(online.message!, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontSize: 11.5, color: AppColors.dangerDeep, fontWeight: FontWeight.w600, height: 1.4)),
          ],
          if (showActions) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                SecondaryButton(label: '配置服务器', icon: Icons.dns_rounded, height: 34, onTap: () => showServerConfigDialog(context)),
                const SizedBox(width: 8),
                if (online.isConfigured)
                  SecondaryButton(
                    label: online.isChecking ? '检测中…' : (connected ? '重新检测' : '重试连接'),
                    icon: Icons.wifi_tethering_rounded,
                    height: 34,
                    onTap: online.isChecking ? null : () => online.checkConnection(),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Helper used by the share/listen-together pages when no server is connected.
void showServerRequiredSnack(BuildContext context, OnlineController online) {
  if (!online.isConfigured) {
    showLuneSnack(context, '请先配置服务器地址，再使用歌单分享与一起听', error: true);
    showServerConfigDialog(context);
  } else {
    showLuneSnack(context, '服务器未连接：${online.message ?? '请检查网络或服务器状态'}', error: true);
  }
}

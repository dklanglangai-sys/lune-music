import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../app_info.dart';
import '../services/library_controller.dart';
import '../services/source_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/lune_logo.dart';

/// 「关于」页面：应用与仓库信息、系统版本与开源许可入口。
class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  Map<String, String> _sys = const {};

  @override
  void initState() {
    super.initState();
    SystemInfo.load().then((info) {
      if (mounted) setState(() => _sys = info);
    });
  }

  String get _systemLabel {
    final release = _sys['androidRelease'] ?? '';
    final sdk = _sys['sdkInt'] ?? '';
    if (release.isEmpty && sdk.isEmpty) return 'Android';
    if (sdk.isEmpty) return 'Android $release';
    return 'Android $release（API $sdk）';
  }

  String get _deviceLabel {
    final m = (_sys['manufacturer'] ?? '').trim();
    final model = (_sys['model'] ?? '').trim();
    if (model.isEmpty) return '未知设备';
    if (m.isEmpty || model.toLowerCase().startsWith(m.toLowerCase())) return model;
    return '$m $model';
  }

  Future<void> _copy(String text, String hint) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showLuneSnack(context, hint, success: true, icon: Icons.copy_rounded);
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final sources = context.watch<SourceController>();
    final padding = pagePadding(context);
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: padding,
          child: PageBody(
            maxWidth: 720,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconCircleButton(icon: Icons.arrow_back_rounded, size: 40, tooltip: '返回', onTap: () => Navigator.of(context).maybePop()),
                    const SizedBox(width: 12),
                    Text('关于', style: AppText.h3),
                  ],
                ),
                const SizedBox(height: 18),
                _heroCard(),
                const SizedBox(height: 22),
                _groupTitle('版本信息'),
                _group([
                  _InfoRow(icon: Icons.music_note_rounded, color: AppColors.accent, title: '应用版本', trailing: 'v${AppInfo.version}'),
                  _divider(),
                  _InfoRow(icon: Icons.android_rounded, color: AppColors.green, title: '系统版本', trailing: _systemLabel),
                  _divider(),
                  _InfoRow(icon: Icons.phone_android_rounded, color: AppColors.blue, title: '设备型号', trailing: _deviceLabel),
                ]),
                const SizedBox(height: 22),
                _groupTitle('代码仓库与开源'),
                _group([
                  _ActionRow(
                    icon: Icons.code_rounded,
                    color: AppColors.purple,
                    title: '代码仓库',
                    subtitle: AppInfo.repoUrl,
                    trailing: Icon(Icons.copy_rounded, size: 18, color: AppColors.sub),
                    onTap: () => _copy(AppInfo.repoUrl, '仓库地址已复制'),
                  ),
                  _divider(),
                  _ActionRow(
                    icon: Icons.bug_report_outlined,
                    color: AppColors.amber,
                    title: '问题反馈',
                    subtitle: AppInfo.issuesUrl,
                    trailing: Icon(Icons.copy_rounded, size: 18, color: AppColors.sub),
                    onTap: () => _copy(AppInfo.issuesUrl, '反馈地址已复制'),
                  ),
                  _divider(),
                  _ActionRow(
                    icon: Icons.description_outlined,
                    color: AppColors.blue,
                    title: '开源许可',
                    subtitle: '查看应用使用的第三方开源组件许可',
                    onTap: () => showLicensePage(
                      context: context,
                      applicationName: AppInfo.name,
                      applicationVersion: 'v${AppInfo.version}',
                    ),
                  ),
                  _divider(),
                  _InfoRow(icon: Icons.memory_rounded, color: AppColors.accent, title: '脚本引擎', trailing: 'QuickJS · 本地沙箱'),
                  _divider(),
                  _InfoRow(icon: Icons.extension_rounded, color: AppColors.purple, title: '兼容协议', trailing: 'MusicFree · LXMUSIC'),
                  _divider(),
                  _InfoRow(
                    icon: Icons.library_music_rounded,
                    color: AppColors.green,
                    title: '本地曲库',
                    trailing: '${library.localCount} 首 · ${sources.enabledCount} 个数据源已启用',
                  ),
                ]),
                const SizedBox(height: 22),
                _groupTitle('隐私与数据'),
                _group([
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.lock_outline_rounded, size: 18, color: AppColors.sub),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '曲库、歌单、脚本、配置和听歌统计只保存在这台设备上。只有在你配置并连接了伴生服务器后，歌单分享与一起听才会把歌单信息 / 房间播放状态发送到该服务器；未连接时所有本地功能照常可用。',
                            style: TextStyle(fontSize: 12.5, height: 1.55, color: AppColors.sub, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ],
                    ),
                  ),
                ]),
                const SizedBox(height: 26),
                Center(
                  child: Column(
                    children: [
                      const LuneLogo(size: 40, radius: 12),
                      const SizedBox(height: 8),
                      Text(AppInfo.slogan, style: AppText.caption.copyWith(color: AppColors.sub, fontSize: 12.5)),
                      const SizedBox(height: 2),
                      Text('© ${DateTime.now().year} ${AppInfo.name}', style: AppText.caption.copyWith(color: AppColors.faint, fontSize: 11.5)),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _heroCard() {
    final dark = AppColors.isDark;
    final titleColor = dark ? Colors.white : AppColors.ink;
    final subColor = dark ? Colors.white.withOpacity(0.70) : AppColors.sub;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? [Color.lerp(AppColors.accentDeep, const Color(0xFF17161F), 0.70)!, const Color(0xFF101118)]
              : const [Color(0xFFFFFFFF), Color(0xFFF3F0FB)],
        ),
        border: Border.all(color: dark ? AppColors.accent.withOpacity(0.22) : AppColors.line),
        boxShadow: AppShadows.floating,
      ),
      child: Row(
        children: [
          const LuneLogo(size: 62, radius: 18, shadow: true),
          const SizedBox(width: 15),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(AppInfo.name, style: AppText.h2.copyWith(fontSize: 22, color: titleColor, letterSpacing: -0.2)),
                const SizedBox(height: 3),
                Text('版本 ${AppInfo.version}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.accentDeep)),
                const SizedBox(height: 3),
                Text(AppInfo.slogan, style: TextStyle(fontSize: 12, color: subColor, fontWeight: FontWeight.w500)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _groupTitle(String text) => Padding(
        padding: const EdgeInsets.only(left: 6, bottom: 8),
        child: Text(text, style: AppText.label.copyWith(fontSize: 12)),
      );

  Widget _group(List<Widget> children) => SoftCard(
        padding: const EdgeInsets.symmetric(vertical: 4),
        radius: 20,
        child: Column(children: children),
      );

  Widget _divider() => Padding(
        padding: const EdgeInsets.only(left: 56),
        child: Divider(height: 1, color: AppColors.lineSoft),
      );
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String trailing;
  const _InfoRow({required this.icon, required this.color, required this.title, required this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: color.withOpacity(0.11), borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 12),
          Text(title, style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              trailing,
              textAlign: TextAlign.right,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.copyWith(color: AppColors.sub, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback onTap;
  const _ActionRow({required this.icon, required this.color, required this.title, required this.subtitle, this.trailing, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(color: color.withOpacity(0.11), borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, size: 18, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(height: 1.4)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            trailing ?? Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.faint),
          ],
        ),
      ),
    );
  }
}

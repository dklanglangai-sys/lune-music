import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../services/listen_together_controller.dart';
import '../services/online_controller.dart';
import '../services/player_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/common.dart';
import '../widgets/cover_art.dart';
import '../widgets/server_config.dart';

/// Opens the listen-together page only after a server address has been set.
/// Without a configured server the user is guided to configure it first.
Future<void> openListenTogether(BuildContext context) async {
  final online = context.read<OnlineController>();
  if (!online.isConfigured) {
    showLuneSnack(context, '一起听需要先设置服务器地址，启用后才能创建或加入房间', error: true);
    await showServerConfigDialog(context);
    if (!context.mounted) return;
    if (!online.isConfigured) return;
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ListenTogetherScreen()));
}

/// "Listen together" entry: create a room from the current queue and invite
/// friends with a 6-character room code, or join a room and follow its host.
class ListenTogetherScreen extends StatefulWidget {
  const ListenTogetherScreen({super.key});

  @override
  State<ListenTogetherScreen> createState() => _ListenTogetherScreenState();
}

class _ListenTogetherScreenState extends State<ListenTogetherScreen> {
  final TextEditingController _nickname = TextEditingController(text: '我');
  final TextEditingController _roomName = TextEditingController();
  final TextEditingController _joinCode = TextEditingController();
  bool _allowGuestControl = true;

  @override
  void dispose() {
    _nickname.dispose();
    _roomName.dispose();
    _joinCode.dispose();
    super.dispose();
  }

  Future<void> _host() async {
    FocusScope.of(context).unfocus();
    final together = context.read<ListenTogetherController>();
    await together.hostRoom(nickname: _nickname.text, roomName: _roomName.text, allowGuestControl: _allowGuestControl);
  }

  Future<void> _join() async {
    FocusScope.of(context).unfocus();
    final together = context.read<ListenTogetherController>();
    await together.joinRoom(code: _joinCode.text, nickname: _nickname.text);
  }

  @override
  Widget build(BuildContext context) {
    final together = context.watch<ListenTogetherController>();
    final padding = pagePadding(context);
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: padding,
          child: PageBody(
            maxWidth: 760,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PageHeader(
                  leading: IconCircleButton(
                    icon: Icons.arrow_back_rounded,
                    size: 40,
                    tooltip: '返回',
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                  title: '一起听',
                  subtitle: '和好友同步播放同一份队列，房主控制时所有成员自动跟随',
                  padding: const EdgeInsets.only(bottom: 16),
                ),
                if (!together.isActive) ..._lobby(context, together) else ..._room(context, together, padding),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ Lobby

  List<Widget> _lobby(BuildContext context, ListenTogetherController together) {
    final online = context.watch<OnlineController>();
    final player = context.watch<PlayerController>();
    final queue = player.queue;
    final current = player.current;
    // Listen together can only be enabled after a server address is configured.
    if (!online.isConfigured) {
      return [
        const ServerStatusCard(),
        const SizedBox(height: 16),
        SoftCard(
          radius: 24,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(13)),
                    child: Icon(Icons.dns_rounded, size: 21, color: AppColors.accent),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('一起听暂未启用', style: AppText.h3),
                        const SizedBox(height: 2),
                        Text('一起听需要先设置服务器地址，房间状态通过你的服务器同步', style: AppText.caption.copyWith(fontSize: 11.5, height: 1.4)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(14)),
                child: Text(
                  '请先填写 Lune 伴生服务地址并连接，连接成功后即可创建房间或加入好友的房间。未设置服务器时，本地播放、歌单与数据源不受影响。',
                  style: AppText.caption.copyWith(fontSize: 12, height: 1.55),
                ),
              ),
              const SizedBox(height: 14),
              PrimaryButton(
                label: '设置服务器地址',
                icon: Icons.dns_rounded,
                expanded: true,
                height: 46,
                onTap: () async {
                  await showServerConfigDialog(context);
                  if (context.mounted) setState(() {});
                },
              ),
            ],
          ),
        ),
      ];
    }
    return [
      const ServerStatusCard(),
      if (together.error != null) ...[
        const SizedBox(height: 12),
        _ErrorBanner(message: together.error!),
      ],
      const SizedBox(height: 16),
      // ---------------------------------------------------------- Host card
      SoftCard(
        radius: 24,
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(gradient: AppColors.brandGradient, borderRadius: BorderRadius.circular(13), boxShadow: AppShadows.accent),
                  child: const Icon(Icons.podcasts_rounded, size: 21, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('发起一起听', style: AppText.h3),
                      const SizedBox(height: 2),
                      Text('用当前播放队列创建房间，把房间号发给好友', style: AppText.caption.copyWith(fontSize: 11.5)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(14)),
              child: Row(
                children: [
                  if (current != null) CoverArt(track: current, size: 40, radius: 10) else Container(width: 40, height: 40, decoration: BoxDecoration(color: AppColors.fill, borderRadius: BorderRadius.circular(10)), child: Icon(Icons.queue_music_rounded, size: 20, color: AppColors.sub)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          queue.isEmpty ? '当前没有播放队列' : '当前队列 · ${queue.length} 首',
                          style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 14),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          queue.isEmpty ? '先在曲库、搜索或歌单里播放一首歌，再回来发起一起听。' : '正在播放：${current?.title ?? '-'} · ${current?.displayArtist ?? ''}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.caption.copyWith(fontSize: 11.5, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _InputBox(
                    controller: _nickname,
                    label: '我的昵称',
                    hint: '例如 小月',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _InputBox(
                    controller: _roomName,
                    label: '房间名称（可选）',
                    hint: '例如 周五夜聊',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('允许成员控制播放', style: AppText.body.copyWith(fontWeight: FontWeight.w600, fontSize: 14)),
                      const SizedBox(height: 2),
                      Text('开启后成员也能切歌、暂停与拖动进度，并同步给所有人；关闭后只有你能控制。', style: AppText.caption.copyWith(fontSize: 11.5, height: 1.4)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Transform.scale(scale: 0.9, child: Switch.adaptive(value: _allowGuestControl, onChanged: (v) => setState(() => _allowGuestControl = v))),
              ],
            ),
            const SizedBox(height: 14),
            PrimaryButton(
              label: '创建房间并开始同步',
              icon: Icons.podcasts_rounded,
              expanded: true,
              height: 46,
              loading: together.busy,
              onTap: (together.busy || !online.isConnected || queue.isEmpty) ? null : _host,
            ),
            if (!online.isConnected) ...[
              const SizedBox(height: 9),
              _InlineHint(
                text: online.isConfigured ? '服务器尚未连接，连接后才能创建房间' : '还没有配置服务器：请先填写伴生服务地址再发起一起听',
                actionLabel: online.isConfigured ? '重试' : '配置服务器',
                onTap: online.isConfigured ? () => online.checkConnection() : () => showServerConfigDialog(context),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 16),
      // ---------------------------------------------------------- Join card
      SoftCard(
        radius: 24,
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(color: AppColors.blueSoft, borderRadius: BorderRadius.circular(13)),
                  child: Icon(Icons.group_add_rounded, size: 21, color: AppColors.blue),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('加入好友的房间', style: AppText.h3),
                      const SizedBox(height: 2),
                      Text('输入 6 位房间号，加入后自动跟随房间当前进度', style: AppText.caption.copyWith(fontSize: 11.5)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  flex: 4,
                  child: _InputBox(
                    controller: _joinCode,
                    label: '房间号',
                    hint: '6 位字母数字',
                    maxLength: 6,
                    center: true,
                    mono: true,
                    upper: true,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 5,
                  child: _InputBox(
                    controller: _nickname,
                    label: '加入后的昵称',
                    hint: '会显示给房间里的其他人',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SecondaryButton(
              label: '加入并跟随播放',
              icon: Icons.login_rounded,
              expanded: true,
              height: 46,
              onTap: (together.busy || !online.isConnected) ? null : _join,
            ),
            const SizedBox(height: 10),
            Text(
              '提示：一起听只同步“正在播放什么、播放到哪、是否暂停”和队列；音频仍由每台设备各自播放（本地歌曲需要各自都有该文件）。',
              style: AppText.caption.copyWith(fontSize: 11.5, height: 1.5),
            ),
          ],
        ),
      ),
    ];
  }

  // ------------------------------------------------------------------- Room

  List<Widget> _room(BuildContext context, ListenTogetherController together, EdgeInsets padding) {
    final player = context.watch<PlayerController>();
    final online = context.watch<OnlineController>();
    final isHost = together.isHost;
    final closed = together.closed;
    final current = player.current;
    final queue = player.queue;
    final canControl = together.canControlPlayback && !closed;

    return [
      // ------------------------------------------------------------- Hero
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: AppColors.isDark
                ? const [Color(0xFF262633), Color(0xFF15151C)]
                : [AppColors.accentDeep, AppColors.accent, AppColors.accentWarm],
          ),
          boxShadow: AppShadows.accent,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(color: Colors.white.withOpacity(0.2), borderRadius: BorderRadius.circular(9)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(isHost ? Icons.star_rounded : Icons.headphones_rounded, size: 13, color: Colors.white),
                      const SizedBox(width: 4),
                      Text(isHost ? '我是房主' : '跟随 ${together.hostName}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.white)),
                    ],
                  ),
                ),
                const Spacer(),
                if (closed)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(color: Colors.black.withOpacity(0.28), borderRadius: BorderRadius.circular(9)),
                    child: const Text('房间已关闭', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.white)),
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(color: Colors.black.withOpacity(0.2), borderRadius: BorderRadius.circular(9)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(width: 6, height: 6, decoration: const BoxDecoration(color: Color(0xFF7CF5A4), shape: BoxShape.circle)),
                        const SizedBox(width: 5),
                        Text('同步中 · v${together.stateVersion}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.white)),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text(together.roomName.isEmpty ? '一起听房间' : together.roomName, style: AppText.h2.copyWith(color: Colors.white, fontSize: 20), maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('房间号', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: Colors.white.withOpacity(0.75))),
                      const SizedBox(height: 2),
                      Text(
                        together.code ?? '------',
                        style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: 5, color: Colors.white, fontFamily: 'monospace', height: 1.1),
                      ),
                    ],
                  ),
                ),
                IconCircleButton(
                  icon: Icons.copy_rounded,
                  size: 38,
                  iconSize: 18,
                  background: Colors.white.withOpacity(0.22),
                  foreground: Colors.white,
                  tooltip: '复制房间号',
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: together.code ?? ''));
                    if (context.mounted) showLuneSnack(context, '房间号已复制，发给好友即可加入', success: true, icon: Icons.copy_rounded);
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: together.members.map((m) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(color: Colors.white.withOpacity(0.16), borderRadius: BorderRadius.circular(10)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(m.isHost ? Icons.star_rounded : Icons.person_rounded, size: 12, color: Colors.white),
                      const SizedBox(width: 4),
                      Text('${m.nickname}${m.isHost ? ' · 房主' : ''}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.white)),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      if (together.error != null) ...[
        _ErrorBanner(
          message: together.error!,
          actionLabel: closed ? '退出房间' : '立即重试',
          onTap: closed ? () => together.dismissClosed() : () => together.syncNow(),
        ),
        const SizedBox(height: 12),
      ],
      // ----------------------------------------------------- Now playing card
      SoftCard(
        radius: 22,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (current != null) CoverArt(track: current, size: 54, radius: 14, shadow: true) else Container(width: 54, height: 54, decoration: BoxDecoration(color: AppColors.fill, borderRadius: BorderRadius.circular(14)), child: Icon(Icons.music_off_rounded, size: 24, color: AppColors.sub)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        current == null ? '还没有播放歌曲' : current.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 15),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        current == null ? '等待房主选择歌曲…' : '${current.displayArtist} · ${queue.isEmpty ? 0 : player.currentIndex + 1}/${queue.length}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption.copyWith(fontSize: 11.5),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(player.isPlaying ? Icons.graphic_eq_rounded : Icons.pause_circle_outline_rounded, size: 14, color: AppColors.accentDeep),
                          const SizedBox(width: 4),
                          Text(
                            '${player.isPlaying ? '播放中' : '已暂停'} · ${formatDuration(player.position)} / ${formatDuration(player.duration)}',
                            style: AppText.caption.copyWith(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.accentDeep),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (player.error != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(color: AppColors.dangerSoft, borderRadius: BorderRadius.circular(11)),
                child: Text('本机播放失败：${player.error}', maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontSize: 11.5, color: AppColors.dangerDeep, fontWeight: FontWeight.w600)),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _RoomControl(
                  icon: Icons.skip_previous_rounded,
                  label: '上一首',
                  enabled: canControl && queue.length > 1,
                  onTap: () => player.previous(),
                ),
                const SizedBox(width: 14),
                _RoomControl(
                  icon: player.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  label: player.isPlaying ? '暂停' : '播放',
                  primary: true,
                  enabled: canControl,
                  onTap: player.togglePlayPause,
                ),
                const SizedBox(width: 14),
                _RoomControl(
                  icon: Icons.skip_next_rounded,
                  label: '下一首',
                  enabled: canControl && queue.length > 1,
                  onTap: () => player.next(),
                ),
              ],
            ),
            if (!canControl && !closed) ...[
              const SizedBox(height: 10),
              Center(
                child: Text('房主已关闭成员控制播放，当前由房主统一控制；你仍可在搜索页把歌曲加入一起听队列', style: AppText.caption.copyWith(fontSize: 11.5, color: AppColors.sub)),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 14),
      _roomQueueCard(context, together, player, canControl, isHost),
      const SizedBox(height: 14),
      // ----------------------------------------------------- Sync & controls
      SoftCard(
        radius: 22,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: AppColors.greenSoft, borderRadius: BorderRadius.circular(11)),
                  child: Icon(online.isConnected ? Icons.sync_rounded : Icons.sync_disabled_rounded, size: 18, color: online.isConnected ? AppColors.green : AppColors.amber),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(isHost ? '你的操作会实时同步给所有成员' : '正在跟随房主同步', style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 14)),
                      const SizedBox(height: 2),
                      Text(
                        isHost
                            ? '每 2 秒发送一次播放进度心跳；切歌、暂停、拖动进度会立即同步，成员加歌也会实时合并进队列。'
                            : '每 1.2 秒校准一次房间进度，偏差超过 0.9 秒自动对齐；加入房间时直接从当前播放位置开始，歌词与进度保持一致。最近同步：${together.secondsSinceSync} 秒前',
                        style: AppText.caption.copyWith(fontSize: 11.5, height: 1.45),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (isHost && !closed) ...[
              const SizedBox(height: 12),
              Divider(height: 1, color: AppColors.lineSoft),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('允许成员控制播放', style: AppText.body.copyWith(fontWeight: FontWeight.w600, fontSize: 14)),
                        const SizedBox(height: 2),
                        Text(together.allowGuestControl ? '成员可以切歌、暂停与跳转进度；所有成员都可以在搜索页加歌' : '只有房主可以控制播放；所有成员仍然可以在搜索页加歌', style: AppText.caption.copyWith(fontSize: 11.5)),
                      ],
                    ),
                  ),
                  Transform.scale(scale: 0.9, child: Switch.adaptive(value: together.allowGuestControl, onChanged: closed ? null : (v) => together.setGuestControl(v))),
                ],
              ),
            ],
            if (together.notice != null) ...[
              const SizedBox(height: 8),
              Text(together.notice!, style: AppText.caption.copyWith(fontSize: 11.5, color: AppColors.accentDeep, fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: SecondaryButton(
                    label: '立即同步',
                    icon: Icons.sync_rounded,
                    expanded: true,
                    height: 42,
                    onTap: closed ? null : () => together.syncNow(),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SecondaryButton(
                    label: closed ? '关闭房间' : (isHost ? '结束一起听' : '离开房间'),
                    icon: closed ? Icons.check_rounded : Icons.logout_rounded,
                    expanded: true,
                    height: 42,
                    foreground: AppColors.danger,
                    onTap: closed ? () => together.dismissClosed() : () => _confirmLeave(context, together),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(color: AppColors.bgDeep, borderRadius: BorderRadius.circular(16)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(padding: const EdgeInsets.only(top: 1), child: Icon(Icons.info_outline_rounded, size: 16, color: AppColors.sub)),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                isHost
                    ? '房主离开后房间会自动关闭，成员会收到“房间已关闭”的提示。成员最多 12 人，离线后可通过相同房间号重新加入。'
                    : '离开房间后本机继续播放当前歌曲，不再跟随房间。重新输入房间号即可再次加入并同步到最新进度。',
                style: AppText.caption.copyWith(fontSize: 11.5, height: 1.5),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  Widget _roomQueueCard(BuildContext context, ListenTogetherController together, PlayerController player, bool canControl, bool isHost) {
    final queue = player.queue;
    final currentIndex = player.currentIndex;
    return SoftCard(
      radius: 22,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: AppColors.purpleSoft, borderRadius: BorderRadius.circular(11)),
                child: Icon(Icons.queue_music_rounded, size: 19, color: AppColors.purple),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('一起听队列 · ${queue.length} 首', style: AppText.h3.copyWith(fontSize: 15.5)),
                    const SizedBox(height: 1),
                    Text(
                      '所有成员都可以在搜索页把歌曲加入一起听队列，加入后会同步到每个人的队列里',
                      style: AppText.caption.copyWith(fontSize: 11.5, height: 1.4),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (queue.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('队列还是空的，去搜索页找首歌加入吧。', style: AppText.caption.copyWith(fontSize: 12)),
            )
          else
            ...List.generate(queue.length, (i) {
              final t = queue[i];
              final isCurrent = i == currentIndex;
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: canControl ? () => player.playTrack(t, queue: queue, index: i) : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 24,
                        child: isCurrent
                            ? Icon(player.isPlaying ? Icons.graphic_eq_rounded : Icons.pause_rounded, size: 16, color: AppColors.accent)
                            : Text('${i + 1}'.padLeft(2, '0'), style: AppText.caption.copyWith(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.faint)),
                      ),
                      CoverArt(track: t, size: 36, radius: 9),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w600, fontSize: 13.5, color: isCurrent ? AppColors.accentDeep : AppColors.ink)),
                            Text(t.displayArtist, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontSize: 11)),
                          ],
                        ),
                      ),
                      if (isCurrent) TagBadge(label: '播放中', color: AppColors.accent),
                    ],
                  ),
                ),
              );
            }),
          if (queue.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              isHost ? '点按队列里的歌曲可直接切歌并同步给所有人' : (canControl ? '点按队列里的歌曲可切歌并同步给所有人' : '房主已关闭成员控制，仅可加歌，切歌由房主控制'),
              style: AppText.caption.copyWith(fontSize: 11.5, height: 1.4),
            ),
          ],
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Future<void> _confirmLeave(BuildContext context, ListenTogetherController together) async {
    final host = together.isHost;
    final ok = await showConfirmDialog(
      context,
      title: host ? '结束一起听？' : '离开房间？',
      message: host ? '房间会立即关闭，所有成员将停止同步。本机播放不受影响。' : '离开后不再跟随房间播放，本机当前播放保持不变。',
      confirmLabel: host ? '结束房间' : '离开',
      destructive: true,
    );
    if (!ok) return;
    await together.leave();
    if (context.mounted) showLuneSnack(context, host ? '已结束一起听，房间已关闭' : '已离开房间');
  }
}

// ---------------------------------------------------------------- Small bits

class _InputBox extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final int? maxLength;
  final bool center;
  final bool mono;
  final bool upper;

  const _InputBox({
    required this.controller,
    required this.label,
    required this.hint,
    this.maxLength,
    this.center = false,
    this.mono = false,
    this.upper = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 5),
          child: Text(label, style: AppText.label.copyWith(fontSize: 11, color: AppColors.sub)),
        ),
        Container(
          decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(13), border: Border.all(color: AppColors.line)),
          child: TextField(
            controller: controller,
            textAlign: center ? TextAlign.center : TextAlign.start,
            textCapitalization: upper ? TextCapitalization.characters : TextCapitalization.none,
            maxLength: maxLength,
            style: mono
                ? AppText.h3.copyWith(fontFamily: 'monospace', letterSpacing: 4, fontSize: 18)
                : AppText.body.copyWith(fontSize: 14.5),
            onChanged: upper
                ? (v) {
                    final up = v.toUpperCase();
                    if (up != v) {
                      controller.value = TextEditingValue(text: up, selection: TextSelection.collapsed(offset: up.length));
                    }
                  }
                : null,
            decoration: InputDecoration(
              counterText: '',
              hintText: hint,
              hintStyle: AppText.caption.copyWith(fontSize: 13, color: AppColors.faint, letterSpacing: 0),
              border: InputBorder.none,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
          ),
        ),
      ],
    );
  }
}

class _RoomControl extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool primary;
  final bool enabled;
  final VoidCallback onTap;

  const _RoomControl({required this.icon, required this.label, this.primary = false, required this.enabled, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final size = primary ? 56.0 : 46.0;
    final child = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: primary ? (enabled ? AppColors.brandGradient : null) : null,
        color: primary ? (enabled ? null : AppColors.fillStrong) : AppColors.fill,
        shape: BoxShape.circle,
        boxShadow: primary && enabled ? AppShadows.accent : null,
      ),
      child: Icon(icon, size: primary ? 28 : 22, color: primary ? (enabled ? Colors.white : AppColors.faint) : (enabled ? AppColors.ink : AppColors.faint)),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ScaleTap(onTap: enabled ? onTap : null, enabled: enabled, pressedScale: 0.9, child: child),
        const SizedBox(height: 4),
        Text(label, style: AppText.caption.copyWith(fontSize: 10.5, color: enabled ? AppColors.sub : AppColors.faint)),
      ],
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  final String message;
  final String? actionLabel;
  final VoidCallback? onTap;
  const _ErrorBanner({required this.message, this.actionLabel, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(color: AppColors.dangerSoft, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, size: 17, color: AppColors.dangerDeep),
          const SizedBox(width: 8),
          Expanded(child: Text(message, style: AppText.caption.copyWith(fontWeight: FontWeight.w600, fontSize: 12, color: AppColors.dangerDeep, height: 1.4))),
          if (actionLabel != null)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: AppColors.dangerDeep, borderRadius: BorderRadius.circular(9)),
                child: Text(actionLabel!, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.white)),
              ),
            ),
        ],
      ),
    );
  }
}

class _InlineHint extends StatelessWidget {
  final String text;
  final String actionLabel;
  final VoidCallback onTap;
  const _InlineHint({required this.text, required this.actionLabel, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(Icons.info_outline_rounded, size: 15, color: AppColors.sub),
        const SizedBox(width: 6),
        Expanded(child: Text(text, style: AppText.caption.copyWith(fontSize: 11.5, height: 1.4))),
        TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(foregroundColor: AppColors.accentDeep, padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
          child: Text(actionLabel, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }
}

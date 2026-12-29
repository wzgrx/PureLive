import 'package:material_ui/material_ui.dart';

import '../design64/tokens_64.dart';
import '../media_icons.dart';
import '../tokens/surface_scale.dart';
import '../tokens/visual.dart';
import '../words.dart';

/// Stable command identities. A missing action is hidden. A null action is
/// visible, but unavailable with the current library or device capabilities.
enum HomeCommand {
  history('观看历史', AstraIcons.recent, Color(0xFF235BC6)),
  link('链接播放', AstraIcons.line, Color(0xFF0E8A78)),
  search('搜索或粘贴链接', AstraIcons.search, Color(0xFF5B5CE6)),
  tools('工具箱', AstraIcons.tune, Color(0xFF2A72C9)),
  wall('多画面', AstraIcons.grid, Color(0xFF7B57C9)),
  popular('热门视频', Icons.movie_outlined, Color(0xFFD64E54)),
  replay('直播回放', Icons.video_library_outlined, Color(0xFF168A52)),
  file('打开本地视频', Icons.folder_open, Color(0xFFC47A16)),
  window('新建独立播放窗口', Icons.open_in_new, Color(0xFF0D8EA0)),
  follow('批量关注', Icons.playlist_add, Color(0xFF1B8F4E)),
  unfollow('批量取消关注', Icons.playlist_remove, Color(0xFFD64E54)),
  export('选择关注并导出', Icons.file_download_outlined, Color(0xFF235BC6)),
  data('我的数据', Icons.storage_outlined, Color(0xFF52647F));

  const HomeCommand(this.label, this.icon, this.tint);
  final String label;
  final IconData icon;
  final Color tint;
}

typedef HomeShortcut = ({String label, IconData icon, VoidCallback open});

/// Neon 6.0 / 6.4 unified side navigation drawer & compact command menu.
/// Keeps Settings and Dismiss pinned in the top bar even when the menu scrolls
/// at large accessibility font scales.
class AstraHomeMenu extends StatelessWidget {
  const AstraHomeMenu({
    super.key,
    required this.actions,
    required this.settings,
    required this.dismiss,
    this.shortcuts = const [],
    this.autofocus = false,
  });

  final Map<HomeCommand, VoidCallback?> actions;
  final List<HomeShortcut> shortcuts;
  final VoidCallback settings, dismiss;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = PureLiveTokens64.of(context);
    final showTopRim = tokens.isDark &&
        !tokens.highContrast &&
        tokens.materiality != MaterialityTier64.solidContrast;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;

    return Material(
      color: tokens.canvas,
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, box) {
            final narrowDrawer = box.maxWidth < 360 * scale.clamp(1, 1.5);
            final inset = box.maxWidth < 340 ? 10.0 : AstraMetrics.pageInset;
            final width = box.maxWidth - 2 * inset;
            final cell = narrowDrawer ? width : (width - 8) / 2;

            final header = Container(
              padding: EdgeInsets.fromLTRB(inset, 10, 6, 10),
              decoration: BoxDecoration(
                color: tokens.surface,
                border: Border(
                  bottom: BorderSide(
                    color: tokens.hairline,
                    width: tokens.borderWidth,
                  ),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: AstraText(
                        '更多',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: tokens.ink,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      heightFactor: 1,
                      child: FilledButton.tonalIcon(
                        key: const ValueKey('home-settings'),
                        onPressed: settings,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(48, 44),
                          foregroundColor: tokens.onAccentSoft,
                          backgroundColor: tokens.accentSoft,
                          shape: SurfaceScale64.squircle(
                            14,
                            side: BorderSide(
                              color: tokens.accent.withValues(
                                alpha: tokens.isDark ? 0.34 : 0.18,
                              ),
                              width: tokens.borderWidth,
                            ),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 8,
                          ),
                        ),
                        icon: const Icon(AstraIcons.prefs, size: 19),
                        label: const AstraText(
                          '设置',
                          role: 'nav',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('home-dismiss'),
                    tooltip: ClientWords.of(context, '关闭'),
                    constraints: const BoxConstraints.tightFor(
                      width: 44,
                      height: 44,
                    ),
                    color: tokens.inkMuted,
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: dismiss,
                  ),
                ],
              ),
            );

            Widget tile(
              String label,
              IconData icon,
              VoidCallback? action, {
              Color? tint,
              bool first = false,
            }) {
              final disabled = action == null;
              final baseTint = tint ?? tokens.accent;
              final badgeBg = disabled
                  ? tokens.surfaceSecondary
                  : baseTint.withValues(alpha: tokens.isDark ? 0.22 : 0.12);
              final badgeFg = disabled
                  ? theme.disabledColor
                  : (tokens.isDark
                      ? ensureContrast64(
                          baseTint,
                          Color.alphaBlend(badgeBg, tokens.surface),
                          minRatio: 5.0,
                        )
                      : baseTint);
              final tileBody = InkWell(
                autofocus: first && autofocus,
                onTap: action,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 50),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 9,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: ShapeDecoration(
                            color: badgeBg,
                            shape: SurfaceScale64.squircle(9),
                          ),
                          child: Icon(icon, size: 18, color: badgeFg),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: AstraText(
                            label,
                            role: 'nav',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: disabled
                                  ? theme.disabledColor
                                  : tokens.ink,
                            ),
                          ),
                        ),
                        if (narrowDrawer && !disabled)
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: tokens.inkSubtle,
                          ),
                      ],
                    ),
                  ),
                ),
              );
              return SizedBox(
                width: cell,
                child: Material(
                  color: tokens.surface,
                  surfaceTintColor: Colors.transparent,
                  shape: SurfaceScale64.squircle(
                    14,
                    side: BorderSide(
                      color: tokens.cardHairline,
                      width: tokens.borderWidth,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: showTopRim && !disabled
                      ? Stack(
                          fit: StackFit.passthrough,
                          children: [
                            tileBody,
                            Positioned(
                              left: 0,
                              right: 0,
                              top: 0,
                              height: 1,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: tokens.topSpecularRim,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        )
                      : tileBody,
                ),
              );
            }

            Widget sectionTitle(String text) => Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
              child: Semantics(
                header: true,
                child: AstraText(
                  text,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.accent,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
            );

            Widget group(List<HomeCommand> keys, {bool extra = false}) => Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final key in keys)
                  if (actions.containsKey(key))
                    tile(
                      key.label,
                      key.icon,
                      actions[key],
                      tint: key.tint,
                      first: key == HomeCommand.history,
                    ),
                if (extra)
                  for (final item in shortcuts)
                    tile(item.label, item.icon, item.open),
              ],
            );

            final hasTools = const [
              HomeCommand.history,
              HomeCommand.link,
              HomeCommand.search,
              HomeCommand.tools,
              HomeCommand.wall,
              HomeCommand.popular,
              HomeCommand.replay,
              HomeCommand.file,
              HomeCommand.window,
            ].any(actions.containsKey) || shortcuts.isNotEmpty;

            final hasManage = const [
              HomeCommand.follow,
              HomeCommand.unfollow,
              HomeCommand.export,
              HomeCommand.data,
            ].any(actions.containsKey);

            final body = Padding(
              padding: EdgeInsets.fromLTRB(inset, 4, inset, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (hasTools) ...[
                    sectionTitle('观看与工具'),
                    group(const [
                      HomeCommand.history,
                      HomeCommand.replay,
                      HomeCommand.popular,
                      HomeCommand.wall,
                      HomeCommand.link,
                      HomeCommand.search,
                      HomeCommand.tools,
                      HomeCommand.file,
                      HomeCommand.window,
                    ], extra: true),
                  ],
                  if (hasManage) ...[
                    if (hasTools)
                      Divider(
                        height: 22,
                        thickness: tokens.borderWidth,
                        color: tokens.hairline,
                      ),
                    sectionTitle('关注与数据'),
                    group(const [
                      HomeCommand.follow,
                      HomeCommand.unfollow,
                      HomeCommand.export,
                      HomeCommand.data,
                    ]),
                  ],
                ],
              ),
            );

            if (box.maxHeight < 108 + 32 * scale) {
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [header, body],
                ),
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                header,
                Flexible(child: SingleChildScrollView(child: body)),
              ],
            );
          },
        ),
      ),
    );
  }
}

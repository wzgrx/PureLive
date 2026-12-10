import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/settings/settings_dialogs.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/background/custom_background.dart';
import 'package:pure_live/shared/phone_bridge.dart';
import 'package:pure_live/tv/settings/tv_settings_section_page.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/wallpaper/tv_wallpaper_layer.dart';
import 'package:pure_live/tv/wallpaper/tv_wallpaper_preview.dart';
import 'package:pure_live/tv/wallpaper/wallpaper_files.dart';
import 'package:pure_live/tv/wallpaper/wallpaper_model.dart';
import 'package:pure_live/tv/wallpaper/wallpaper_sources.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_focusable.dart';
import 'package:pure_live/tv/widgets/tv_grid.dart';
import 'package:pure_live/tv/widgets/tv_settings_rows.dart';
import 'package:pure_live/tv/widgets/tv_status.dart';
import 'package:pure_live/tv/widgets/tv_tabs.dart';

void _push(BuildContext context, String name, WidgetBuilder builder) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    settings: RouteSettings(name: name),
    builder: builder,
  ),
);

/// The words of [blur] ("关闭" or the sigma).
String tvBlurLabel(double blur) => blur <= 0 ? i18n('tv_wallpaper_blur_off') : '${blur.round()}';

/// The words of [fit].
String tvFitLabel(BoxFit fit) {
  for (final (value, key) in tvWallpaperFits) {
    if (value == fit) return i18n(key);
  }
  return fit.name;
}

/// "背景设置" (`TV-078`, `TV-083`, Sheet 12): distinct local-image icon
/// ([TvIcons.wallpaperLocal]), LAN phone QR image push fallback for TV boxes
/// without DocumentsUI, solid/gradient picker, merged tabbed library gallery,
/// random APIs, video background, and 5%-step mask/blur/fit controls.
class TvWallpaperSettingsPage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.read(tvWallpaperStoreProvider);
    final settings = ref.read(storeProvider).settings;
    final wallpaper = watchTvWallpaper(ref);
    final blur = watchSetting(ref, Settings.tvWallpaperBlur);
    return TvSettingsScaffold(
      pageKey: const ValueKey('tv-settings-page-wallpaper'),
      title: i18n('tv_wallpaper'),
      child: TvSettingsColumn(
        children: [
          TvSettingsGroup(
            title: i18n('tv_wallpaper_sources'),
            children: [
              const _LocalWallpaperRow(),
              const _PhoneWallpaperRow(),
              TvLinkRow(
                id: 'wallpaper-solid',
                icon: TvIcons.wallpaperSolid,
                title: i18n('tv_wallpaper_solid'),
                subtitle: i18n('tv_wallpaper_solid_desc'),
                onTap: () => _push(context, 'tv-wallpaper-solid', (_) => const TvWallpaperSolidPage()),
              ),
              TvLinkRow(
                id: 'wallpaper-library',
                icon: TvIcons.wallpaperLibrary,
                title: i18n('tv_wallpaper_library'),
                subtitle: i18n('tv_wallpaper_library_desc'),
                onTap: () => _push(context, 'tv-wallpaper-library', (_) => const TvWallpaperLibraryPage()),
              ),
              TvLinkRow(
                id: 'wallpaper-api',
                icon: TvIcons.wallpaperRandom,
                title: i18n('tv_wallpaper_api'),
                subtitle: i18n('tv_wallpaper_api_desc'),
                onTap: () => _push(context, 'tv-wallpaper-api', (_) => const TvWallpaperApiPage()),
              ),
              TvLinkRow(
                id: 'wallpaper-video',
                icon: TvIcons.wallpaperVideo,
                title: i18n('tv_wallpaper_video'),
                subtitle: i18n('tv_wallpaper_video_desc'),
                onTap: () => unawaited(_video(context, store)),
              ),
            ],
          ),
          TvSettingsGroup(
            title: i18n('tv_wallpaper_display'),
            children: [
              TvChoiceRow<BoxFit>(
                id: 'wallpaper-fit',
                icon: TvIcons.wallpaperFit,
                title: i18n('tv_wallpaper_fit'),
                value: wallpaper.fit,
                options: [for (final (fit, key) in tvWallpaperFits) TvChoice(value: fit, label: i18n(key))],
                onChanged: (fit) => settings.set(Settings.tvWallpaperFit, fit.name),
              ),
              TvSliderRow(
                id: 'wallpaper-mask',
                icon: TvIcons.wallpaperMask,
                title: i18n('tv_wallpaper_mask'),
                value: wallpaper.mask,
                min: 0,
                max: 1,
                step: 0.05,
                label: '${(wallpaper.mask * 100).round()}%',
                onChanged: (value) => unawaited(settings.set(Settings.tvWallpaperMask, (value * 20).round() / 20)),
              ),
              TvChoiceRow<double>(
                id: 'wallpaper-blur',
                icon: TvIcons.wallpaperBlur,
                title: i18n('tv_wallpaper_blur'),
                subtitle: wallpaper.kind == TvWallpaperKind.video ? i18n('tv_wallpaper_blur_video') : null,
                value: blur,
                options: [for (final value in tvWallpaperBlurs) TvChoice(value: value, label: tvBlurLabel(value))],
                onChanged: (value) {
                  if (wallpaper.kind == TvWallpaperKind.video) {
                    AppNavigator.toast(i18n('tv_wallpaper_blur_video'));
                    return;
                  }
                  unawaited(store.setBlur(value));
                },
              ),
            ],
          ),
          TvSettingsGroup(
            children: [
              TvLinkRow(
                id: 'wallpaper-clear',
                icon: TvIcons.delete,
                title: i18n('tv_wallpaper_clear'),
                subtitle: wallpaper.active ? null : i18n('tv_wallpaper_none'),
                onTap: () async {
                  final clear = await showTvConfirm(
                    context,
                    title: i18n('tv_wallpaper_clear'),
                    message: i18n('tv_wallpaper_clear_confirm'),
                    confirmLabel: i18n('tv_wallpaper_clear_action'),
                    danger: true,
                  );
                  if (clear) await store.clear();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _video(BuildContext context, TvWallpaperStore store) async {
    final url = await TvTextInput.prompt(
      context,
      title: i18n('tv_wallpaper_video'),
      hint: i18n('tv_wallpaper_video_hint'),
      text: store.current.kind == TvWallpaperKind.video ? store.current.source : '',
    );
    final address = url?.trim() ?? '';
    if (address.isEmpty) return;
    if (!(Uri.tryParse(address)?.isScheme('http') ?? false) && !(Uri.tryParse(address)?.isScheme('https') ?? false)) {
      AppNavigator.toast(i18n('tv_wallpaper_video_bad'));
      return;
    }
    AppNavigator.toast(i18n('tv_wallpaper_downloading'));
    try {
      await store.setVideo(address);
      AppNavigator.toast(i18n('tv_wallpaper_applied'));
    } on Object {
      AppNavigator.toast(i18n('tv_wallpaper_failed'));
    }
  }
}

class _LocalWallpaperRow extends ConsumerStatefulWidget {
  const new();

  @override
  ConsumerState<_LocalWallpaperRow> createState() => _LocalWallpaperRowState();
}

class _LocalWallpaperRowState extends ConsumerState<_LocalWallpaperRow> {
  bool _busy = false;

  Future<void> _pick() async {
    if (_busy) return;
    final store = ref.read(tvWallpaperStoreProvider);
    final picker = ref.read(customBackgroundPickerProvider);
    setState(() => _busy = true);
    String? imported;
    try {
      final source = await picker();
      if (source == null || !mounted) return;
      final name = await CustomBackgroundFiles(store.files.folder).importImage(source);
      imported = name;
      if (!mounted) return;
      final file = (await CustomBackgroundFiles(store.files.folder).resolve(name))!;
      final current = store.current;
      await store.setPicture(file.uri.toString(), fit: current.fit, mask: current.mask, blur: current.blur);
    } on Object {
      if (mounted) AppNavigator.toast(i18n('custom_background_failed'));
    } finally {
      if (imported != null) {
        final current = store.current;
        final file = await CustomBackgroundFiles(store.files.folder).resolve(imported);
        if (file != null && current.value != file.path && current.source != file.uri.toString()) {
          try {
            await file.delete();
          } on Object {
            // A later replacement can remove an in-use generated copy.
          }
        }
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => TvLinkRow(
    id: 'wallpaper-local-image',
    icon: TvIcons.wallpaperLocal,
    title: i18n('custom_background_image'),
    subtitle: i18n(_busy ? 'refresh_loading' : 'custom_background_image_desc'),
    onTap: () => unawaited(_pick()),
  );
}

class _PhoneWallpaperRow extends ConsumerStatefulWidget {
  const new();

  @override
  ConsumerState<_PhoneWallpaperRow> createState() => _PhoneWallpaperRowState();
}

class _PhoneWallpaperRowState extends ConsumerState<_PhoneWallpaperRow> {
  bool _busy = false;

  Future<void> _upload() async {
    if (_busy) return;
    final bridge = PhoneBridge.maybeOf(context);
    final String? raw;
    if (bridge != null) {
      final values = await bridge.input(
        context,
        PhoneInputRequest(
          title: i18n('tv_wallpaper_phone_upload'),
          note: i18n('tv_wallpaper_phone_upload_desc'),
          fields: [PhoneInputField(key: 'url', label: i18n('tv_wallpaper_phone_upload'), hint: 'https://...')],
        ),
      );
      raw = values?['url'];
    } else {
      raw = await TvTextInput.prompt(context, title: i18n('tv_wallpaper_phone_upload'), hint: 'https://...');
    }
    final address = raw?.trim() ?? '';
    if (address.isEmpty || !mounted) return;
    final uri = Uri.tryParse(address);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      AppNavigator.toast(i18n('tv_wallpaper_failed'));
      return;
    }
    setState(() => _busy = true);
    AppNavigator.toast(i18n('tv_wallpaper_downloading'));
    try {
      final store = ref.read(tvWallpaperStoreProvider);
      final current = store.current;
      await store.setPicture(address, fit: current.fit, mask: current.mask, blur: current.blur);
      AppNavigator.toast(i18n('tv_wallpaper_applied'));
    } on Object {
      if (mounted) AppNavigator.toast(i18n('tv_wallpaper_failed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => TvLinkRow(
    id: 'wallpaper-phone-upload',
    icon: TvIcons.phoneInput,
    title: i18n('tv_wallpaper_phone_upload'),
    subtitle: i18n(_busy ? 'refresh_loading' : 'tv_wallpaper_phone_upload_desc'),
    onTap: () => unawaited(_upload()),
  );
}

/// "纯色和渐变" (`TV-079`, Sheet 12): split into two clearly titled sections
/// (`纯色` and `渐变`) with comfortable bottom overscan padding so the bottom
/// row never clips.
class TvWallpaperSolidPage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  static const int _columns = 6;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.read(tvWallpaperStoreProvider);
    final wallpaper = watchTvWallpaper(ref);
    final scale = TvScale.of(context);
    final palette = TvTheme.of(context);
    const solidColors = LiveSwatches.common;
    final gradients = tvGradients;

    Widget sectionTitle(String text) => Padding(
      padding: EdgeInsets.only(top: scale.px(8), bottom: scale.px(10)),
      child: Text(
        text,
        style: scale.font(TvTextSize.body, weight: FontWeight.w600, color: palette.accent),
      ),
    );

    Widget gridRows(int count, Widget Function(int i) tileBuilder) {
      final rowCount = (count / _columns).ceil();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var r = 0; r < rowCount; r++) ...[
            if (r > 0) SizedBox(height: scale.px(12)),
            Row(
              children: [
                for (var c = 0; c < _columns; c++) ...[
                  if (c > 0) SizedBox(width: scale.px(12)),
                  Expanded(
                    child: (r * _columns + c) < count
                        ? AspectRatio(aspectRatio: 16 / 9, child: tileBuilder(r * _columns + c))
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ],
        ],
      );
    }

    return TvSettingsScaffold(
      pageKey: const ValueKey('tv-wallpaper-solid'),
      title: i18n('tv_wallpaper_solid'),
      child: SingleChildScrollView(
        padding: EdgeInsets.only(bottom: scale.px(TvOverscan.vertical), right: scale.px(8)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            sectionTitle(i18n('tv_wallpaper_solid_only')),
            gridRows(solidColors.length, (i) {
              final hex = colorHex(solidColors[i]);
              final current = wallpaper.kind == TvWallpaperKind.color && wallpaper.value == hex;
              return TvFocusable(
                key: ValueKey('tv-wallpaper-swatch-$i'),
                autofocus: i == 0,
                onTap: () => unawaited(store.setColor(hex)),
                builder: (context, focused) => _Swatch(color: solidColors[i], current: current),
              );
            }),
            SizedBox(height: scale.px(18)),
            sectionTitle(i18n('tv_wallpaper_gradients')),
            gridRows(gradients.length, (i) {
              final gradient = gradients[i];
              final swatchIndex = solidColors.length + i;
              final current = wallpaper.kind == TvWallpaperKind.gradient && wallpaper.value == gradient.name;
              return TvFocusable(
                key: ValueKey('tv-wallpaper-swatch-$swatchIndex'),
                onTap: () => unawaited(store.setGradient(gradient.name)),
                builder: (context, focused) => _Swatch(gradient: gradient.gradient, current: current),
              );
            }),
          ],
        ),
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const new({required this.current, this.color, this.gradient});

  final Color? color;
  final Gradient? gradient;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final scale = TvScale.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        gradient: gradient,
        borderRadius: BorderRadius.circular(scale.px(TvRadius.card)),
      ),
      child: current ? const Align(alignment: Alignment.bottomRight, child: TvCurrentMark()) : null,
    );
  }
}

/// "✓ 当前" on the picture in use (A17.8 h8).
class TvCurrentMark extends StatelessWidget {
  /// Creates the mark.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = TvTheme.of(context);
    final scale = TvScale.of(context);
    return Padding(
      padding: EdgeInsets.all(scale.px(8)),
      child: DecoratedBox(
        key: const ValueKey('tv-wallpaper-current'),
        decoration: BoxDecoration(color: palette.accent, borderRadius: BorderRadius.circular(scale.px(TvRadius.pill))),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: scale.px(12), vertical: scale.px(4)),
          child: Text(
            i18n('tv_wallpaper_current'),
            style: scale.font(TvTextSize.small, weight: FontWeight.w600, color: palette.onAccent),
          ),
        ),
      ),
    );
  }
}

/// Merged tabbed Wallpaper Library Gallery (`TV-080`, Sheet 12): combines
/// library/category switching (`TvTabBar`) with the 4-column thumbnail grid on
/// a single screen instead of a 3-deep page stack.
class TvWallpaperLibraryPage extends ConsumerStatefulWidget {
  /// Creates the tabbed gallery page.
  const new({super.key});

  @override
  ConsumerState<TvWallpaperLibraryPage> createState() => _TvWallpaperLibraryPageState();
}

class _TvWallpaperLibraryPageState extends ConsumerState<TvWallpaperLibraryPage> {
  late final List<({TvWallpaperLibrary library, TvWallpaperCategory category})> _entries = [
    for (final library in tvWallpaperLibraries)
      for (final category in library.categories) (library: library, category: category),
  ];
  final GlobalKey<TvTabBarState> _tabs = GlobalKey();
  final GlobalKey<_TvWallpaperGridBodyState> _grid = GlobalKey();
  int _selected = 0;

  @override
  Widget build(BuildContext context) {
    final scale = TvScale.of(context);
    if (_entries.isEmpty) {
      return TvSettingsScaffold(
        pageKey: const ValueKey('tv-wallpaper-library'),
        title: i18n('tv_wallpaper_library'),
        child: TvStatusView(icon: TvIcons.noResults, title: i18n('tv_wallpaper_empty')),
      );
    }
    final active = _entries[_selected.clamp(0, _entries.length - 1)];
    return TvSettingsScaffold(
      pageKey: const ValueKey('tv-wallpaper-library'),
      title: i18n('tv_wallpaper_library'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TvTabBar(
            key: _tabs,
            tabs: [
              for (final entry in _entries)
                TvTab(
                  id: '${entry.library.id}-${entry.category.id}',
                  label: entry.library.categories.length == 1
                      ? i18n(entry.library.nameKey)
                      : i18n(entry.category.nameKey),
                ),
            ],
            selected: _selected,
            onSelect: (index) => setState(() => _selected = index),
            onDown: () => _grid.currentState?.enter() ?? false,
          ),
          SizedBox(height: scale.px(12)),
          Expanded(
            child: _TvWallpaperGridBody(
              key: _grid,
              library: active.library,
              category: active.category,
              autofocusFirst: false,
              onLeaveUp: () => _tabs.currentState?.focusSelected(),
            ),
          ),
        ],
      ),
    );
  }
}

/// Standalone category thumbnail grid (retained for direct routes & tests).
class TvWallpaperGridPage extends StatelessWidget {
  /// Creates the page.
  const new({required this.library, required this.category, super.key});

  /// The library.
  final TvWallpaperLibrary library;

  /// The category.
  final TvWallpaperCategory category;

  @override
  Widget build(BuildContext context) => TvSettingsScaffold(
    pageKey: const ValueKey('tv-wallpaper-grid'),
    title: '${i18n(library.nameKey)} · ${i18n(category.nameKey)}',
    child: _TvWallpaperGridBody(library: library, category: category, autofocusFirst: true),
  );
}

class _TvWallpaperGridBody extends ConsumerStatefulWidget {
  const new({required this.library, required this.category, required this.autofocusFirst, this.onLeaveUp, super.key});

  final TvWallpaperLibrary library;
  final TvWallpaperCategory category;
  final bool autofocusFirst;
  final VoidCallback? onLeaveUp;

  @override
  ConsumerState<_TvWallpaperGridBody> createState() => _TvWallpaperGridBodyState();
}

class _TvWallpaperGridBodyState extends ConsumerState<_TvWallpaperGridBody> {
  final GlobalKey<TvGridState> _grid = GlobalKey();
  final List<TvWallpaperItem> _items = [];
  int _page = 0;
  int _epoch = 0;
  bool _loading = false;
  bool _end = false;
  Object? _error;

  bool enter() => _grid.currentState?.enter() ?? false;

  @override
  void initState() {
    super.initState();
    unawaited(_more());
  }

  @override
  void didUpdateWidget(covariant _TvWallpaperGridBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.library.id != widget.library.id || oldWidget.category.id != widget.category.id) {
      _epoch++;
      _items.clear();
      _page = 0;
      _loading = false;
      _end = false;
      _error = null;
      unawaited(_more());
    }
  }

  Future<void> _more() async {
    if (_loading || _end) return;
    final token = _epoch;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final next = await widget.library.items(ref.read(appServicesProvider).http, widget.category.id, _page + 1);
      if (!mounted || token != _epoch) return;
      setState(() {
        _page++;
        _items.addAll(next);
        _end = next.isEmpty;
        _error = null;
      });
      if (_page == 1 && next.isNotEmpty && widget.autofocusFirst) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && token == _epoch) _grid.currentState?.enter();
        });
      }
    } on Object catch (error) {
      if (mounted && token == _epoch) setState(() => _error = error);
    } finally {
      if (mounted && token == _epoch) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wallpaper = watchTvWallpaper(ref);
    final scale = TvScale.of(context);
    final palette = TvTheme.of(context);
    if (_items.isEmpty) {
      return _error != null
          ? TvStatusView.failure(_error, onRetry: () => unawaited(_more()), autofocus: widget.autofocusFirst)
          : _loading
          ? const Center(child: CircularProgressIndicator())
          : TvStatusView(icon: TvIcons.noResults, title: i18n('tv_wallpaper_empty'));
    }
    return TvGrid(
      key: _grid,
      itemCount: _items.length,
      columns: 4,
      aspectRatio: 16 / 9,
      onLeaveUp: widget.onLeaveUp,
      onEndReached: () => unawaited(_more()),
      itemBuilder: (context, index, node, onKey) {
        final item = _items[index];
        return TvFocusable(
          key: ValueKey('tv-wallpaper-item-$index'),
          focusNode: node,
          onKey: onKey,
          onTap: () =>
              _push(context, 'tv-wallpaper-preview', (_) => TvWallpaperPreviewPage(items: _items, index: index)),
          builder: (context, focused) => ClipRRect(
            borderRadius: BorderRadius.circular(scale.px(TvRadius.card)),
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: palette.card),
                Image.network(item.thumb, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                if (wallpaper.source == item.url) const Align(alignment: Alignment.bottomRight, child: TvCurrentMark()),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// "随机壁纸" (A17.8 h1): the groups of random APIs, each with its sources;
/// OK on a source fetches one picture and previews it ("换一张" fetches
/// another).
class TvWallpaperApiPage extends StatelessWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context) => TvSettingsScaffold(
    pageKey: const ValueKey('tv-wallpaper-api'),
    title: i18n('tv_wallpaper_api'),
    child: TvSettingsColumn(
      children: [
        for (final group in tvRandomGroups)
          TvSettingsGroup(
            title: i18n(group.nameKey),
            children: [
              for (final (index, source) in group.sources.indexed)
                TvLinkRow(
                  id: 'api-${group.id}-$index',
                  title: source.name,
                  subtitle: Uri.tryParse(source.url)?.host,
                  onTap: () =>
                      _push(context, 'tv-wallpaper-preview', (_) => TvWallpaperPreviewPage.random(source: source)),
                ),
            ],
          ),
      ],
    ),
  );
}

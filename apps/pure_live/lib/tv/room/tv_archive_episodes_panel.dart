import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:live_ui/live_ui.dart';
import 'package:live_vod/live_vod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/logic/predictive_back.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/archive/archive_recording.dart';
import 'package:pure_live/shared/rooms/archive/archive_time.dart';
import 'package:pure_live/shared/rooms/archive/bilibili_archive_controller.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_focus_region.dart';

/// Forced-dark TV side drawer for switching archive parts and loaded recordings.
class TvArchiveEpisodesPanel extends StatefulWidget {
  /// Creates the episodes drawer for [controller].
  const new({
    required this.controller,
    required this.onSelectPart,
    required this.onSelectRecording,
    required this.onClose,
    this.onLeaveArchive,
    super.key,
  });

  /// Active room controller in archive mode.
  final LiveRoomController controller;

  /// Switches to a multi-part segment within the active recording.
  final ValueChanged<ArchiveVideo> onSelectPart;

  /// Switches to another loaded recording in the current selection.
  final ValueChanged<ArchiveRecording> onSelectRecording;

  /// Closes the drawer and returns focus to the video surface.
  final VoidCallback onClose;

  /// Returns to the invoking live room when available.
  final VoidCallback? onLeaveArchive;

  /// Standardized drawer width on the 960×540 TV canvas.
  static const double width = 400;

  @override
  State<TvArchiveEpisodesPanel> createState() => _TvArchiveEpisodesPanelState();
}

class _TvArchiveEpisodesPanelState extends State<TvArchiveEpisodesPanel> {
  final FocusNode _initialFocus = FocusNode(debugLabel: 'tv replay episodes initial');
  final FocusNode _listFocus = FocusNode(debugLabel: 'tv replay episodes list');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_initialFocus.context != null && _initialFocus.canRequestFocus) {
        _initialFocus.requestFocus();
        return;
      }
      tvFocusFirst(_listFocus);
    });
  }

  @override
  void dispose() {
    _initialFocus.dispose();
    _listFocus.dispose();
    super.dispose();
  }

  String _subtitle(ArchiveRecording item) {
    final date = item.date;
    return [
      if (date != null) '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
      if (item.duration > Duration.zero) vodTime(item.duration),
    ].join(' · ');
  }

  // Build the active row on the first frame even when it is far down a
  // creator's list. Both directions stay lazy for large multi-part archives.
  Widget _rows(List<Widget> rows) {
    final selected = rows.indexWhere((row) => row is TvOptionRow && row.focusNode == _initialFocus);
    final first = selected > 2 ? selected - 1 : 0;
    const center = ValueKey('tv-replay-active-rows');
    return CustomScrollView(
      center: center,
      slivers: [
        if (first > 0) SliverList.list(children: rows.sublist(0, first).reversed.toList()),
        SliverList.list(key: center, children: rows.sublist(first)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = TvTheme.of(context);
    final scale = TvScale.of(context);
    final drawerWidth = math.min(scale.px(TvArchiveEpisodesPanel.width), MediaQuery.sizeOf(context).width * 0.46);
    return TvOverlayFocusScope(
      debugLabel: 'tv replay episodes scope',
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (_, event) {
          final back = RoomBackChannel.instance.handleKeyBack(event, widget.onClose);
          if (back == KeyEventResult.handled) return back;
          if (event is KeyUpEvent) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
            widget.onClose();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: FocusTraversalGroup(
          child: Container(
            key: const ValueKey('tv-replay-episodes-panel'),
            width: drawerWidth,
            color: palette.drawerSurface,
            padding: EdgeInsets.fromLTRB(
              scale.px(20),
              scale.px(TvOverscan.vertical),
              scale.px(20),
              scale.px(TvOverscan.vertical),
            ),
            child: ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) {
                final controller = widget.controller;
                final archive = controller.archive;
                final selection = controller.archiveSelection;
                final busy = controller.archiveChanging || archive == null || archive.busy;
                final parts = archive?.segments ?? const <ArchiveVideo>[];
                final recordings = selection == null
                    ? const <ArchiveRecording>[]
                    : selection.recordings.isEmpty
                    ? [selection.recording]
                    : selection.recordings;
                final activeVideoId = archive?.video?.id;
                final activePartIndex = parts.indexWhere((part) => part.id == activeVideoId);
                final focusPartIndex = activePartIndex >= 0 ? activePartIndex : 0;
                final activeRecIndex = selection == null
                    ? -1
                    : recordings.indexWhere((item) => item.id == selection.recording.id);
                final focusRecIndex = activeRecIndex >= 0 ? activeRecIndex : 0;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      i18n('archive_scenes'),
                      style: scale.font(TvTextSize.title, weight: FontWeight.w600, color: palette.text),
                    ),
                    if (controller.archiveTitle.trim().isNotEmpty) ...[
                      SizedBox(height: scale.px(4)),
                      Text(
                        controller.archiveTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: scale.font(TvTextSize.small, color: palette.textSecondary),
                      ),
                    ],
                    SizedBox(height: scale.px(12)),
                    Expanded(
                      child: Focus(
                        focusNode: _listFocus,
                        canRequestFocus: false,
                        skipTraversal: true,
                        child: _rows([
                          if (parts.length > 1) ...[
                            Padding(
                              padding: EdgeInsets.only(bottom: scale.px(6)),
                              child: Text(
                                i18n('archive_parts', args: {'count': '${parts.length}'}),
                                style: scale.font(
                                  TvTextSize.small,
                                  weight: FontWeight.w600,
                                  color: palette.textSecondary,
                                ),
                              ),
                            ),
                            for (final (index, part) in parts.indexed)
                              TvOptionRow(
                                key: ValueKey('tv-replay-part-${part.id}'),
                                focusNode: index == focusPartIndex ? _initialFocus : null,
                                label:
                                    '${(index + 1).toString().padLeft(2, '0')}  '
                                    '${part is BilibiliArchivePart ? part.part.title : part.title}',
                                description: part.duration > Duration.zero ? vodTime(part.duration) : null,
                                current: part.id == activeVideoId,
                                onTap: busy || part.id == activeVideoId ? null : () => widget.onSelectPart(part),
                              ),
                            SizedBox(height: scale.px(14)),
                          ],
                          if (recordings.isNotEmpty) ...[
                            Padding(
                              padding: EdgeInsets.only(bottom: scale.px(6)),
                              child: Text(
                                i18n('archive_creator_replays'),
                                style: scale.font(
                                  TvTextSize.small,
                                  weight: FontWeight.w600,
                                  color: palette.textSecondary,
                                ),
                              ),
                            ),
                            for (final (index, item) in recordings.indexed)
                              TvOptionRow(
                                key: ValueKey('tv-replay-recording-${item.id}'),
                                focusNode: parts.length <= 1 && index == focusRecIndex ? _initialFocus : null,
                                label: archiveDisplayTitle(item.title, author: item.author),
                                description: _subtitle(item),
                                current: item.id == selection?.recording.id,
                                onTap: busy || item.id == selection?.recording.id
                                    ? null
                                    : () => widget.onSelectRecording(item),
                              ),
                          ],
                          SizedBox(height: scale.px(12)),
                        ]),
                      ),
                    ),
                    if (controller.canReturnToLive && widget.onLeaveArchive != null) ...[
                      Divider(height: scale.px(1), thickness: scale.px(1), color: palette.divider),
                      Padding(
                        padding: EdgeInsets.only(top: scale.px(12)),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: TvButton(
                            key: const ValueKey('tv-replay-episodes-return-live'),
                            small: true,
                            icon: TvIcons.modeLive,
                            kind: TvButtonKind.primary,
                            label: i18n('archive_return_live'),
                            onTap: busy ? null : widget.onLeaveArchive,
                          ),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

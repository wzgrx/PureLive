import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';

/// 3.x's video fit list: the setting `videoFitIndex` is an index into it.
const List<BoxFit> videoFits = [
  BoxFit.contain,
  BoxFit.cover,
  BoxFit.fill,
  BoxFit.fitHeight,
  BoxFit.fitWidth,
  BoxFit.scaleDown,
];

/// The names of [videoFits] (3.x `AppConsts.videoFitType`).
const List<String> videoFitKeys = [
  'video_fit_default',
  'video_fit_crop_center',
  'video_fit_fill_screen',
  'video_fit_fit_height',
  'video_fit_fit_width',
  'video_fit_scale_down',
];

/// The fit stored in [settings], as an index of [videoFits].
int videoFitIndexOf(SettingsStore settings) => settings.get(Settings.videoFitIndex).clamp(0, videoFits.length - 1);

/// The name of fit [index].
String videoFitName(int index) => i18n(videoFitKeys[index.clamp(0, videoFitKeys.length - 1)]);

/// The next fit (3.x `advanceVideoFitIndex`: the fullscreen text button).
Future<void> advanceVideoFit(SettingsStore settings) =>
    settings.set(Settings.videoFitIndex, (videoFitIndexOf(settings) + 1) % videoFits.length);

/// Picks the picture's fit in the small menu next to [anchor]
/// (docs/A-界面设计/A07-直播间界面/A07.12-直播间子弹窗统一): the room menu's "画面比例" and the fullscreen bar's
/// button open this same menu; the current fit in the primary colour with
/// a tick; a choice applies at once. [preferAbove] on a bar along the
/// bottom.
Future<void> showVideoFitMenu(BuildContext anchor, SettingsStore settings, {bool preferAbove = false}) async {
  final current = videoFitIndexOf(settings);
  final mirrored = settings.get(Settings.videoMirror);
  final chosen = await showSmallMenu(
    anchor,
    entries: [
      for (var index = 0; index < videoFits.length; index++) videoFitName(index),
      i18n(mirrored ? 'video_mirror_on' : 'video_mirror_off'),
    ],
    current: current,
    entryKey: 'video-fit',
    preferAbove: preferAbove,
  );
  if (chosen == videoFits.length) {
    await settings.set(Settings.videoMirror, !mirrored);
  } else if (chosen != null && chosen != settings.get(Settings.videoFitIndex)) {
    await settings.set(Settings.videoFitIndex, chosen);
  }
}

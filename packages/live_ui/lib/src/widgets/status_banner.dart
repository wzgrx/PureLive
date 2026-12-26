import 'package:live_ui/src/icons/app_icons.dart';
import 'package:live_ui/src/scope.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:live_ui/src/theme/metrics.dart';
import 'package:live_ui/src/theme/text_styles.dart';
import 'package:live_ui/src/theme/text_wrapping.dart';
import 'package:material_ui/material_ui.dart';

/// The semantic tone of a [StatusBanner] (`DS-082`).
enum StatusBannerKind {
  /// An explanation (a partial directory): a calm surface bar with ⓘ.
  info,

  /// A reminder (mobile data, proxy notice): warm amber container.
  warning,

  /// A failure while the old content stays (a failed refresh): error container.
  error,

  /// A positive confirmation strip.
  success,

  /// An active recording notice (`REC #C81E32` accent, distinct from live).
  recording,
}

/// One action of a [StatusBanner]: a short text button under the words.
typedef StatusBannerAction = ({String label, VoidCallback? onPressed, Key? key});

/// Inline dismissible/actionable alert strip (`DS-082`): 12 px radius
/// (`AppRadii.md`), 1 px semantic hairline border, 18 px icon, optional
/// [title] + body copy, trailing close or chevron affordance.
class StatusBanner extends StatefulWidget {
  /// Creates the bar.
  const new({
    required this.kind,
    required this.text,
    this.title,
    this.icon,
    this.actions = const [],
    this.onClose,
    this.onTap,
    this.margin = const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.xs, AppSpacing.sm, 0),
    super.key,
  });

  /// Semantic tone.
  final StatusBannerKind kind;

  /// Optional bold heading displayed above [text].
  final String? title;

  /// The body copy.
  final String text;

  /// The icon; null takes the kind's default icon.
  final IconData? icon;

  /// Buttons under the words ("不再显示", "重试", "详情").
  final List<StatusBannerAction> actions;

  /// Shows ✕, which calls it.
  final VoidCallback? onClose;

  /// A tap on the bar; shows › at the end. Without it an explanation
  /// unfolds on tap.
  final VoidCallback? onTap;

  /// Space around the bar.
  final EdgeInsetsGeometry margin;

  @override
  State<StatusBanner> createState() => _StatusBannerState();
}

class _StatusBannerState extends State<StatusBanner> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final brightness = theme.brightness;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final (Color background, Color ink, Color iconColor, Color borderColor, IconData glyph) = switch (widget.kind) {
      StatusBannerKind.info => (
        scheme.surfaceContainerLow,
        scheme.onSurfaceVariant,
        scheme.primary,
        tokens.borderSubtle,
        AppIcons.info,
      ),
      StatusBannerKind.warning => (
        LiveSemanticColors.warningContainer(brightness),
        LiveSemanticColors.onWarningContainer(brightness),
        LiveSemanticColors.warning(brightness),
        LiveSemanticColors.warning(brightness).withValues(alpha: 0.25),
        AppIcons.warning,
      ),
      StatusBannerKind.error => (
        scheme.errorContainer,
        scheme.onErrorContainer,
        scheme.onErrorContainer,
        scheme.error.withValues(alpha: 0.28),
        AppIcons.bannerError,
      ),
      StatusBannerKind.success => (
        tokens.successContainer,
        tokens.onSuccessContainer,
        tokens.success,
        tokens.success.withValues(alpha: 0.28),
        AppIcons.recordSaved,
      ),
      StatusBannerKind.recording => (
        LiveSemanticColors.recordingNote(brightness),
        LiveSemanticColors.onRecordingNote(brightness),
        tokens.rec,
        tokens.rec.withValues(alpha: 0.30),
        AppIcons.homeRecordSelected,
      ),
    };
    final folds = widget.kind == StatusBannerKind.info && widget.onTap == null && widget.title == null;
    final tap = widget.onTap ?? (folds ? () => setState(() => _open = !_open) : null);
    final style = context.textStyles.t13.copyWith(color: ink, height: 1.5);
    final close = widget.onClose;
    final title = widget.title;
    final highContrastTone =
        widget.kind == StatusBannerKind.error ||
        widget.kind == StatusBannerKind.recording ||
        widget.kind == StatusBannerKind.success;

    return Padding(
      padding: widget.margin,
      child: Semantics(
        container: true,
        liveRegion: widget.kind == StatusBannerKind.error || widget.kind == StatusBannerKind.recording,
        child: Material(
          color: background,
          shape: RoundedRectangleBorder(
            borderRadius: AppRadii.md,
            side: BorderSide(color: borderColor),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            borderRadius: AppRadii.md,
            onTap: tap,
            child: Padding(
              // The buttons are 48 to tap: less padding under them.
              padding: EdgeInsetsDirectional.fromSTEB(
                14,
                10,
                close != null || widget.onTap != null ? 2 : 14,
                widget.actions.isEmpty ? 10 : 0,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(widget.icon ?? glyph, size: 18, color: iconColor),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (title != null && title.isNotEmpty)
                          Text(title, style: style.copyWith(fontWeight: FontWeight.w600)),
                        Text(
                          withoutOrphan(widget.text),
                          maxLines: folds && !_open ? 2 : null,
                          overflow: folds && !_open ? TextOverflow.ellipsis : null,
                          style: style,
                        ),
                        if (widget.actions.isNotEmpty)
                          Transform.translate(
                            offset: Offset(rtl ? AppSpacing.sm : -AppSpacing.sm, 0),
                            child: Wrap(
                              spacing: 2,
                              children: [
                                for (final action in widget.actions)
                                  TextButton(
                                    key: action.key,
                                    onPressed: action.onPressed,
                                    style: TextButton.styleFrom(
                                      foregroundColor: highContrastTone ? ink : null,
                                      minimumSize: const Size(48, 32),
                                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                                      textStyle: context.textStyles.t13.copyWith(fontWeight: FontWeight.w600),
                                    ),
                                    child: Text(action.label),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (close != null)
                    Transform.translate(
                      offset: const Offset(0, -AppSpacing.xs),
                      child: IconButton(
                        key: const ValueKey('status-banner-close'),
                        tooltip: LiveUiScope.of(context).strings.close,
                        onPressed: close,
                        color: highContrastTone ? ink : scheme.onSurfaceVariant,
                        icon: const Icon(AppIcons.close, size: AppIconSizes.md),
                      ),
                    )
                  else if (widget.onTap != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                      child: Icon(AppIcons.navigate, size: AppIconSizes.md, color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

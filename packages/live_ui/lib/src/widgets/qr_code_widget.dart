import 'package:live_ui/src/icons/app_icons.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:live_ui/src/theme/metrics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

/// The colours around a QR code: scanners always require dark modules on white
/// paper; states laid over the white veil keep WCAG-safe high-contrast ink in
/// both light and dark themes.
abstract final class QrColors {
  /// The code's paper.
  static const Color paper = Color(0xFFFFFFFF);

  /// The modules, and primary text/icons laid over the white veil.
  static const Color ink = Color(0xFF191C20);

  /// High-contrast error ink (> 5.8:1) on [paper] / [veil] in every theme.
  static const Color errorInk = Color(0xFFC62828);

  /// A veil over the code while it is loading, scanned or expired.
  static const Color veil = Color(0xE6FFFFFF);
}

/// A QR code of [data] painted module by module: dark `#191C20` modules on
/// white paper in every theme so scanners read reliably, with a 12-point quiet
/// zone, 12-point corners (`AppRadii.md`), and a 1 px hairline quiet-zone
/// border in light mode so white QR paper never bleeds into light surfaces.
class QrCodeWidget extends StatelessWidget {
  /// Creates the code.
  const new({
    required this.data,
    this.size = 180,
    this.padding = const EdgeInsets.all(AppSpacing.sm),
    this.borderRadius = AppRadii.md,
    this.backgroundColor = QrColors.paper,
    this.foregroundColor = QrColors.ink,
    super.key,
  });

  /// The text encoded.
  final String data;

  /// Width and height, quiet zone included.
  final double size;

  /// Quiet zone.
  final EdgeInsets padding;

  /// The corners.
  final BorderRadius borderRadius;

  /// Background colour.
  final Color backgroundColor;

  /// Module colour.
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    final qrCode = QrCode(payload: QrPayload.fromString(data), errorCorrectLevel: QrErrorCorrectLevel.low);
    final qrImage = QrImage(qrCode);
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    final needsQuietBorder = theme.brightness == Brightness.light && backgroundColor == QrColors.paper;

    return Container(
      width: size,
      height: size,
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: borderRadius,
        border: needsQuietBorder ? Border.all(color: tokens.borderSubtle) : null,
      ),
      child: CustomPaint(
        painter: _QrCodePainter(qrImage: qrImage, foregroundColor: foregroundColor),
        size: Size.infinite,
      ),
    );
  }
}

/// Where a [QrCodeCard] is.
enum QrCodeStatus {
  /// The code is being fetched: a spinner on a white square of its size.
  loading,

  /// The code waits to be scanned: nothing over it.
  ready,

  /// The code was scanned (confirm on the phone).
  scanned,

  /// The code expired: a button gets a new one.
  expired,

  /// Fetching or checking the code failed: a button retries.
  failed,

  /// Something runs after the scan (checking the login).
  working,

  /// Done.
  done,
}

/// The QR code in its card: 16-point corners (`AppRadii.card`) with a 1 px
/// hairline border; every overlay state sits directly over the code on white
/// [QrColors.veil] with guaranteed high-contrast dark ink (`#191C20` /
/// `#C62828`) in both light and dark themes.
class QrCodeCard extends StatelessWidget {
  /// Creates the card.
  const new({
    required this.data,
    required this.status,
    this.size = 200,
    this.message,
    this.actionLabel,
    this.onAction,
    this.actionKey,
    super.key,
  });

  /// The text encoded; null while there is none yet.
  final String? data;

  /// The state.
  final QrCodeStatus status;

  /// The code's side, quiet zone included.
  final double size;

  /// The words over the code.
  final String? message;

  /// The button of [QrCodeStatus.expired] and [QrCodeStatus.failed].
  final String? actionLabel;

  /// What the button does.
  final VoidCallback? onAction;

  /// Key of the button.
  final Key? actionKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;
    final ink = (theme.textTheme.bodyLarge ?? const TextStyle()).copyWith(color: QrColors.ink);
    final heading = ink.copyWith(fontSize: theme.textTheme.titleMedium?.fontSize, fontWeight: FontWeight.w600);
    // The veil is always bright white like the QR paper: in dark mode light
    // primary / error colours would wash out below 2:1 contrast, so always use
    // dark-on-white high-contrast ink.
    final mark = isDark ? QrColors.ink : scheme.primary;
    final errorInk = isDark ? QrColors.errorInk : scheme.error;
    final words = message;
    Widget? text(TextStyle style) =>
        words == null || words.isEmpty ? null : Text(words, textAlign: TextAlign.center, style: style);
    final spinner = SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 3, color: mark));
    Widget? button() => onAction == null || actionLabel == null
        ? null
        : FilledButton.icon(
            key: actionKey,
            onPressed: onAction,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              backgroundColor: isDark ? QrColors.ink : scheme.primary,
              foregroundColor: isDark ? QrColors.paper : scheme.onPrimary,
            ),
            icon: const Icon(AppIcons.qrCardRefresh, size: AppIconSizes.sm),
            label: Text(actionLabel!),
          );
    final children = switch (status) {
      QrCodeStatus.ready => null,
      QrCodeStatus.loading || QrCodeStatus.working => [spinner, ?_gap(AppSpacing.sm, text(ink))],
      QrCodeStatus.scanned || QrCodeStatus.done => [
        Icon(AppIcons.qrCardScanned, size: 44, color: mark),
        ?_gap(AppSpacing.xs, text(status == QrCodeStatus.scanned ? heading : ink)),
      ],
      QrCodeStatus.expired || QrCodeStatus.failed => [
        Icon(AppIcons.qrCardFailed, size: 32, color: status == QrCodeStatus.failed ? errorInk : QrColors.ink),
        ?_gap(AppSpacing.xs, text(ink)),
        ?_gap(AppSpacing.xs, button()),
      ],
    };
    final code = data;
    return Center(
      child: Container(
        key: const ValueKey('qr-card'),
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: AppRadii.card,
          border: Border.all(color: tokens.borderSubtle),
        ),
        child: ClipRRect(
          borderRadius: AppRadii.md,
          child: SizedBox.square(
            dimension: size,
            child: Stack(
              children: [
                if (code != null && code.isNotEmpty)
                  QrCodeWidget(key: const ValueKey('qr-code'), data: code, size: size)
                else
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: QrColors.paper,
                        borderRadius: AppRadii.md,
                        border: isDark ? null : Border.all(color: tokens.borderSubtle),
                      ),
                    ),
                  ),
                if (children != null)
                  Positioned.fill(
                    key: ValueKey('qr-${status.name}'),
                    child: ColoredBox(
                      color: QrColors.veil,
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: children),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static Widget? _gap(double height, Widget? child) => child == null
      ? null
      : Padding(
          padding: EdgeInsets.only(top: height),
          child: child,
        );
}

class _QrCodePainter extends CustomPainter {
  const new({required this.qrImage, required this.foregroundColor});

  final QrImage qrImage;
  final Color foregroundColor;

  @override
  void paint(Canvas canvas, Size size) {
    final moduleCount = qrImage.moduleCount;
    final moduleSize = size.width / moduleCount;

    final paint = Paint()
      ..color = foregroundColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = false;

    for (var row = 0; row < moduleCount; row++) {
      for (var col = 0; col < moduleCount; col++) {
        if (qrImage.isDark(row, col)) {
          canvas.drawRect(
            Rect.fromLTRB(col * moduleSize, row * moduleSize, (col + 1) * moduleSize, (row + 1) * moduleSize),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrCodePainter oldDelegate) {
    return oldDelegate.qrImage != qrImage || oldDelegate.foregroundColor != foregroundColor;
  }
}

import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/settings_directory_64.dart';

import '../design64/tokens_64.dart';
import '../words.dart';

/// Labels come from the catalogue. The optional value is already display text
/// (for example an account name) and must never be used as a translation key.
class AstraSettingsDestination {
  const AstraSettingsDestination({
    this.key,
    required this.title,
    required this.icon,
    required this.onOpen,
    this.iconColor,
    this.summary = const [],
    this.value = '',
    this.selected = false,
  });

  final Key? key;
  final String title, value;
  final List<String> summary;
  final IconData icon;
  final Color? iconColor;
  final VoidCallback onOpen;
  final bool selected;
}

/// The client and Studio keep their own search, navigation and scroll state.
/// Group order follows the host's capabilities, independent of translated labels.
class AstraSettingsIndex extends StatelessWidget {
  const AstraSettingsIndex({
    super.key,
    required this.groups,
    required this.controller,
    required this.rail,
  });

  final Map<String, List<AstraSettingsDestination>> groups;
  final ScrollController controller;
  final bool rail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = PureLiveTokens64.of(context);
    final isDark = tokens.isDark;

    // Mount all categories together inside SettingsDirectory64 so a restored
    // scroll offset can reach the last entry on the first frame.
    return SettingsDirectory64(
      controller: controller,
      primary: false,
      rail: rail,
      palette: SettingsDirectoryPalette64(
        isDark: isDark,
        cardSurface: tokens.surface,
        cardBorder: tokens.hairline.withValues(alpha: isDark ? 0.78 : 0.72),
        divider: tokens.hairline.withValues(alpha: 0.60),
        accent: tokens.accent,
        selectedBackground: tokens.accentSoft,
        selectedForeground: tokens.onAccentSoft,
        ink: tokens.ink,
        inkMuted: tokens.inkMuted,
        inkSubtle: tokens.inkSubtle,
        phoneGroupTitle: tokens.accent,
        railGroupTitle: tokens.inkSubtle,
        selectedIconBackground:
            colors.onPrimaryContainer.withValues(alpha: isDark ? 0.16 : 0.12),
        selectedIconForeground: tokens.onAccentSoft,
        fontFamily: theme.textTheme.titleSmall?.fontFamily,
        borderWidth: tokens.borderWidth,
      ),
      groups: [
        for (final group in groups.entries)
          if (group.value.isNotEmpty)
            SettingsDirectoryGroup64(
              title: ClientWords.of(context, group.key),
              items: [
                for (final entry in group.value)
                  SettingsDirectoryItem64(
                    key: entry.key,
                    title: ClientWords.of(context, entry.title),
                    subtitle: rail
                        ? ''
                        : entry.summary
                            .map((key) => ClientWords.of(context, key))
                            .join(' · '),
                    value: entry.value,
                    icon: entry.icon,
                    iconColor: entry.iconColor,
                    onTap: entry.onOpen,
                    selected: rail && entry.selected,
                  ),
              ],
            ),
      ],
    );
  }
}

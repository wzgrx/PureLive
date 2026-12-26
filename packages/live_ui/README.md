# `packages/live_ui`

PureLive's Flutter design system: color/typography/spacing/motion tokens, `AppIcons`, platform logos, and reusable UI widgets.

## Responsibility

- Own visual tokens (`LiveTheme`, `LiveColors`, OLED pure-black, Forced-Dark cinema & TV palettes, 5 typography roles, motion curves).
- Provide `AppIcons` (single icon registry) and shared components (`AdaptivePanel`, `AppToast`, `LiveRoomCard`, `SettingsRow`, `FocusRing`, `LiquidGlassBar`, dialogs, menus, status views).

## Dependency Rules

- **Allowed `live_*` deps**: NONE (Flutter only).
- **Forbidden**: NEVER depend on any other `live_*` package (`live_core`, `live_store`, etc.). Accept small plain value structs instead of domain models.
- **Lint Contract**: Never use raw `Icons.*` / `Remix.*`, raw `fontSize: <num>`, or `FontWeight.bold/w500/w700+`; keep every `AppIcons` entry referenced (`tools/gate/check_ui_structure.py`).

## Core Entrypoints

- `lib/live_ui.dart` — public barrel export.
- `lib/src/scope.dart` — `LiveUiScope` runtime tokens and text-scale/layout context.
- `lib/src/theme/live_theme.dart`, `live_colors.dart`, `tv_colors.dart`, `text_styles.dart`, `motion.dart` — design tokens.
- `lib/src/icons/app_icons.dart` & `platform_logo.dart` — unified icon and platform logo registries.
- `lib/src/widgets/adaptive_panel.dart`, `app_toast.dart`, `anchored_menu.dart` — half-sheet trays, floating island toasts, menus.
- `lib/src/widgets/live_room_card.dart`, `settings_row.dart`, `focus_ring.dart`, `window_layout.dart` — core visual primitives.

## Key Invariants

- Enforce single-card color budget `<= 1`, 2x text scaling without overflow, and zero global backdrop blur over video.

## Test & Verification

```bash
(cd packages/live_ui && flutter test)
python3 tools/gate/check_ui_structure.py
```

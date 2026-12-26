# PureLive Core UI/UX Design Pillars

This document defines the mandatory interaction, layout, theming, and performance contract for all PureLive UI work across Phone, Tablet, Desktop, and Android TV. Any UI PR or AI edit must comply with all eight pillars.

---

## Pillar 1: Half-Sheet True-Color Drawer & Single-Shell Multi-Page Sub-Tray

- **True-Color Canvas Visibility**: Auxiliary tools and quick pickers use half-sheet drawers (`AdaptivePanel`, `side_panel.dart`, `room_panel.dart`) over the live or browse canvas without opaque full-screen dimmer stacks that obscure the underlying content.
- **Single-Shell Multi-Page Sub-Tray**: Never stack a second modal dialog on top of an open drawer or sheet. Multi-step controls (such as quality + line selection, danmaku settings, volume/orientation/aspect ratio, or sleep timer) switch views inside one unified panel shell (`RoomPanelKind` / `RoomMenuPanel` with inline segmented selectors inside hairline-divided cards).
- **Consistent Cross-Client Component**: The same action uses the same widget across Portrait, Landscape, Tablet, Desktop, and TV — only the anchor position changes (bottom sheet in portrait, right drawer in landscape/wide screen, anchored menu on desktop).

## Pillar 2: Dynamic Floating Island, 58dp Top Clearance & 4s Optimistic Undo

- **Dynamic Floating Island Prompts**: Non-blocking status notices, playback notices, and action feedback render as a compact top floating island (`AppToast` / `apps/pure_live/lib/shared/app_prompts.dart` / `app/page_toasts.dart`).
- **58dp Top-Bar Clearance**: Floating feedback reserves at least `58dp` top clearance below status/app bars so back buttons, room titles, network status, and fullscreen chrome are never covered.
- **4-Second Optimistic Undo**: High-frequency reversible actions (unfollow, add/remove block rule, clear queue item, quick room/source switch) apply immediately with a **4-second optimistic undo action** in the floating island instead of interrupting users with blocking confirmation dialogs. Reserve blocking confirmation dialogs solely for irreversible destructive operations (e.g., wiping all data or deleting recorded files).

## Pillar 3: 120Hz Frame Budget & Transition Quiet Gate

- **Hard Frame Budgets**:
  - 120Hz phones / 144Hz desktops: **P90 frame time <= 8.0ms** (hard budget **8.3ms** per frame, jank < 1%).
  - High-density danmaku (200 msg/s): UI thread budget **<= 3.0ms/frame**; decode and filter off the UI isolate where needed.
- **Transition Quiet Gate**: During route push/pop, fullscreen enter/exit, and drawer slide transitions, defer non-essential background work (follow-list refresh bursts, off-screen cover pre-decoding, non-urgent polling) until the animation settles.
- **Strict Rendering Hygiene**:
  - **No global backdrop blur**: Never place `BackdropFilter` over video or across arbitrary cards. The sole opt-in exception is the phone home bottom bar (`LiquidGlassBar`, default-off, auto-disabled on low-tier devices).
  - **No Windows Mica/Acrylic**, **no shimmer sweep animations** on skeletons (use static placeholders), **no rolling-number viewer tickers**.
  - **Repaint isolation**: Keep video, flying danmaku, player controls, and chat/page scrollables in separate `RepaintBoundary` layers with narrow `ListenableSelector` / Riverpod `select` rebuilds.

## Pillar 4: Global Anti-Occlusion & 2x Large Font Contract

- **Safe-Area & Platform Anti-Occlusion**:
  - Respect system bars, notches, gesture insets, and desktop window chrome everywhere.
  - **Douyin Portrait Fullscreen**: Keep the `Full / Immersive / Center` display-mode toggle permanently visible outside horizontal scroll containers next to the fullscreen button; avoid overlapping bottom fixed controls; drop redundant clock text in portrait-FS top bar and keep PiP + Menu accessible (`<360dp` switches to ultra-compact follow icon).
  - **Android TV**: Enforce **5% overscan safe margin** consistently across 720p and 1080p, with `#F1F3F9` high-contrast focus rings and zero mobile-only settings leakage.
- **2x Typography & Overflow Contract** (enforced by `tools/gate/check_ui_structure.py`):
  - Every UI text widget uses `live_ui`'s five typography roles (`text_styles.dart`) and only `FontWeight.w400` or `FontWeight.w600`. Raw `fontSize: <num>` and `FontWeight.w500/w700/w800/w900/bold` are forbidden in app pages, shared UI, and `live_ui`.
  - Every screen must pass **2.0x system text scale** and **360dp narrow width** with zero `RenderFlex` overflow, zero clipping, and zero overlapping text.
  - Text overlaid directly on top of video caps scaling at **1.3x** so controls never swallow the stream.

## Pillar 5: Single-Card Color Budget <= 1 & Forced-Dark Cinema Consistency

- **Single-Card Color Budget <= 1**: Any single room card, list tile, or settings card may use at most **one** semantic accent color (for example, live status indicator or brand/platform pill); all remaining metadata stays on neutral surface/text tokens from `live_ui`.
- **OLED Pure Black & Token Discipline**:
  - Colors and icons MUST come from `packages/live_ui` (`LiveColors`, `ThemeData`, `AppIcons`) — raw `Color(0x...)`, `Colors.*`, `Icons.*`, or `Remix.*` are blocked by `check_ui_structure.py`.
  - OLED pure-black mode uses `#000000` canvas, `#0E0E10` L1 card surface, and `1px #2C2C30` crisp dividers.
- **Forced-Dark Cinema Surface**: Fullscreen live rooms, mini/PiP overlays, MultiView fullscreen drawers, all player popups/sheets, and Android TV ALWAYS use Forced-Dark cinema styling — **zero Light-over-Dark white flash leakage** when the app theme is Light.

## Pillar 6: Customizable Live Room Quick Slots & Converged Controls

- **Merged Quality + Line Pill**: Playback controls default to one compact `Quality · Line` pill (`RoomQualityLinePanel`) that switches both in a single tray; Desktop retains an optional setting to split Quality and Line into two separate buttons.
- **Customizable Quick Slots**: The live room control bar exposes a concise, user-configurable set of quick-action slots (record, frame screenshot, mini window/PiP, cast, audio-only, live translation, sleep timer, switch room).
- **100% Menu Reachability**: Every action not pinned to a quick slot (and all secondary controls in landscape fullscreen) remains reachable inside the 4-group `RoomMenuPanel` (`Video & Playback`, `Chat & Record`, `Cast & External`, `Local Interaction`). Nothing may become unreachable in any orientation.

## Pillar 7: Three-Tier Follow List Density & 4x12 Settings Convergence

- **Three-Tier Follow List Density**: The Follow page supports three selectable density tiers so users can balance scan speed vs. visual preview:
  1. **Compact** (single-row high density; default representation for offline rooms to minimize visual noise),
  2. **Standard** (balanced cover + streamer avatar + title + status metadata),
  3. **Comfortable** (larger cover cards for browse-first layouts on phones, tablets, and desktops).
- **4 Groups x 12 Top-Level Settings**: Never add arbitrary top-level settings sections. All preferences map into the established **4 groups x 12 entries** (Appearance & Layout, Playback & Interaction, Platforms & Sources, Connectivity/Data/System), rendered in a single-scroll `248px` rail + centered `820px` pane on Desktop with full global search (`260+` items) and legacy deep-link compatibility.

## Pillar 8: Zero 3D Deformation on Video Surface & Interaction Redlines

- **Video Layer Redlines**:
  - **NEVER apply 3D perspective transforms** (`Matrix4.setEntry(3, 2, ...)`), skew, tilt, non-uniform stretching, `BackdropFilter` blur, or `ClipRRect` rounded-corner masking onto the live video surface (`VideoView` / `AndroidSurfaceViewOverlay` / mpv texture).
  - Size and position changes on video use compositor-only 2D transforms without tearing down or recreating the player instance.
  - Single-instance playback: live room, in-app mini window, and system PiP share the exact same `PlaybackSession` and mpv instance.
- **Mandatory Interaction Regression Checklist (v3.x / v6.0 Baseline)**:
  1. Single tap on phone video toggles controls only — it **never** resumes a paused stream; paused controls stay visible with a center play button.
  2. Taps inside control bars never trigger danmaku hit-testing.
  3. Double tap enters portrait fullscreen for portrait streams, landscape fullscreen otherwise, and exits when already fullscreen.
  4. Left vertical swipe adjusts brightness, right adjusts volume; lock button freezes all gestures.
  5. Back navigation chain is strictly: **Open Tray/Popup -> Fullscreen -> Normal Room -> Leave** (Android predictive back, Esc, and iOS swipe-back share the same chain).
  6. Switching quality or line never recreates the player; the last user selection always wins.
  7. Entering a room never alters system volume (unless global mute is enabled).

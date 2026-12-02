> 历史贡献方案：保留原作者分析。本轮资源管理、完整动画和回退合同已在V02.96重构，以任务README、record及实际代码为准。下文旧预算和实现描述不代表最终交付。

# Animated emoticons in the flying danmaku layer: cause and fix

Branch: `feat/fly-danmu-image-animated` (based on `c0932e89`).

## Symptom

GIF and animated emoticons play in the chat list, but the same picture in the
**flying danmaku layer** (the messages that cross the screen horizontally) shows
only its first frame.

## Root cause

The flying layer records a message into a static `ui.Picture` once and then only
translates and `drawPicture`s it. Both the decoder and the renderer were built
around one still picture:

1. **The decoder kept the first frame only.**
   In `apps/pure_live/lib/shared/danmaku/danmaku_overlay.dart`, `_EmoteImages`
   used `ResizeImage(provider, height: 96).resolve(...)` with a single
   `ImageStreamListener`. The callback cloned `info.image` (the current frame,
   which is the first frame for an animated stream) and removed the listener,
   so later frames were never observed. The cache was a
   `Map<String, ui.Image?>`, which cannot represent a frame sequence.

2. **The renderer froze the message into a bitmap.**
   `_record` drew text and emoticons into one `ui.PictureRecorder` and returned
   a single `ui.Picture`. `_DanmakuPainter._draw` then called
   `canvas.drawPicture` on every display frame, always drawing the same bitmap
   with no frame selection.

3. **Why the chat list plays and the flying layer does not.**
   The chat list uses `Image` with `gaplessPlayback: true` and a `frameBuilder`,
   so Flutter follows the animated stream. The gift line and the portrait chat
   stack do the same. The flying layer bypasses the `Image` widget and draws
   through Canvas and `ui.Picture`, which discards the animation stream. This
   is inherited from the 3.x `flame_barrage` static emoticon atlas.

## Options considered

### A. A separate widget layer for animated emoticons (recommended)

Keep text and still emoticons on the Canvas path. For an animated emoticon,
place a `Positioned` child in the overlay's `Stack`, driven by the same lane
clock as the message (`item.left(clock, width)` and `item.y`). This needs an
`isAnimated` signal on `ChatEmoteSegment` (or an extension check plus decoding)
and a second render path. It adds a widget layer and clock-synchronisation
work, but leaves still messages and the chat list untouched.

### B. Keep the first frame and document the limitation

The smallest change, but the flying layer would still not animate.

### C. Rebuild the flying layer around `RepaintBoundary` and `Image` widgets

The widest change and the largest regression surface.

## Implemented approach

The branch uses a variant of option A that avoids a widget per message and
avoids pre-rendering N pictures per message:

- `_EmoteImages` splits an animated network picture into `_EmoteFrames`
  (`List<ui.Image>` plus each frame's duration), shared per URL through an LRU.
- `_record` still records text and still emoticons into one `ui.Picture`. An
  animated emoticon becomes an `_AnimatedSlot` (x offset, size, frame
  reference); it is not baked into the picture.
- `_DanmakuPainter._draw` selects each slot's frame from the shared clock on
  every display frame, using that picture's own frame durations.
- Network bytes come from `AppImageCache.manager.getFileFromCache` /
  `downloadFile(url, authHeaders:)` and are decoded with
  `ui.instantiateImageCodec(bytes, targetHeight: 96)`. Bundled assets stay on
  the single-frame path.
- Still pictures keep the old path: one frame means `animated == false`, so
  they are drawn into the `ui.Picture` as before.
- The chat list, gift line and avatars are unchanged.

## Files

- `apps/pure_live/lib/shared/danmaku/danmaku_overlay.dart`: adds
  `_EmoteFrames` and `_AnimatedSlot`, frame extraction and the frame-bounded
  LRU in `_EmoteImages`, the static/animated split in `_record`, and animated
  slots in `_Rendered` and `_DanmakuPainter._draw`.
- `apps/pure_live/test/shared/danmaku_overlay_test.dart`: covers playback and
  frames that outlive the emoticon cache.

No `ChatEmoteSegment.isAnimated` field is added: the decoder decides from
`codec.frameCount`, so the model stays unchanged.

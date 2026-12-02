import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_player/live_player.dart';

class _Surface extends StatefulWidget {
  const new({required this.attached, required this.detached});
  final VoidCallback attached;
  final VoidCallback detached;
  @override
  State<_Surface> createState() => _SurfaceState();
}

class _SurfaceState extends State<_Surface> {
  @override
  void initState() {
    super.initState();
    widget.attached();
  }

  @override
  void dispose() {
    widget.detached();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(child: ColoredBox(color: Color(0xFFFF0000))),
      Expanded(child: ColoredBox(color: Color(0xFF0000FF))),
    ],
  );
}

void main() {
  testWidgets('horizontal reflection changes video pixels while retaining its surface and control direction', (
    tester,
  ) async {
    var attached = 0;
    var detached = 0;
    final mirrored = ValueNotifier(false);
    final surface = _Surface(attached: () => attached++, detached: () => detached++);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 100,
            height: 60,
            child: RepaintBoundary(
              key: const ValueKey('video-frame'),
              child: ValueListenableBuilder<bool>(
                valueListenable: mirrored,
                builder: (context, value, _) => Stack(
                  fit: StackFit.expand,
                  children: [
                    VideoReflection(mirrored: value, child: surface),
                    const Positioned(left: 2, top: 2, width: 8, height: 8, child: ColoredBox(color: Color(0xFF00FF00))),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Future<ByteData> pixels() async => (await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('video-frame')));
      final image = await boundary.toImage();
      final bytes = await image.toByteData();
      image.dispose();
      return bytes!;
    }))!;
    List<int> rgba(ByteData bytes, int x, int y) {
      final offset = (y * 100 + x) * 4;
      return [for (var n = 0; n < 4; n++) bytes.getUint8(offset + n)];
    }

    await tester.pump();
    final initial = await pixels();
    expect(rgba(initial, 20, 30), [255, 0, 0, 255]);
    expect(rgba(initial, 80, 30), [0, 0, 255, 255]);
    mirrored.value = true;
    await tester.pump();
    final reflected = await pixels();
    expect(rgba(reflected, 20, 30), [0, 0, 255, 255]);
    expect(rgba(reflected, 80, 30), [255, 0, 0, 255]);
    expect(rgba(reflected, 5, 5), [0, 255, 0, 255], reason: 'the overlay is outside the reflected video');
    expect(attached, 1);
    expect(detached, 0);
    mirrored.value = false;
    await tester.pump();
    expect(rgba(await pixels(), 20, 30), [255, 0, 0, 255]);
    expect(attached, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(detached, 1);
    mirrored.dispose();
  });
}

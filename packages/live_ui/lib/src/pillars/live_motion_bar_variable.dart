part of 'live_motion_bar.dart';

class _VariableSlidingSegment<T> extends StatefulWidget {
  const new({
    required this.options,
    required this.activeIdx,
    required this.onChanged,
    required this.thumbBg,
    required this.activeFg,
    required this.inactiveFg,
    required this.thumbRadius,
    required this.vPad,
    required this.hPad,
    required this.fontSize,
    required this.isDark,
    required this.borderColor,
  });

  final List<LiveSegmentOption<T>> options;
  final int activeIdx;
  final ValueChanged<T> onChanged;
  final Color thumbBg;
  final Color activeFg;
  final Color inactiveFg;
  final double thumbRadius;
  final double vPad;
  final double hPad;
  final double fontSize;
  final bool isDark;
  final Color borderColor;

  @override
  State<_VariableSlidingSegment<T>> createState() => _VariableSlidingSegmentState<T>();
}

class _VariableSlidingSegmentState<T> extends State<_VariableSlidingSegment<T>> {
  final GlobalKey _stackKey = GlobalKey();
  late List<GlobalKey> _itemKeys = List<GlobalKey>.generate(widget.options.length, (_) => GlobalKey());
  double? _left;
  double? _width;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didUpdateWidget(_VariableSlidingSegment<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.options.length != widget.options.length) {
      _itemKeys = List<GlobalKey>.generate(widget.options.length, (_) => GlobalKey());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  void _measure() {
    if (!mounted || widget.options.isEmpty) return;
    final idx = widget.activeIdx.clamp(0, _itemKeys.length - 1);
    final stackBox = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    final itemBox = _itemKeys[idx].currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null || itemBox == null || !stackBox.hasSize || !itemBox.hasSize) return;
    final nextL = itemBox.localToGlobal(Offset.zero, ancestor: stackBox).dx;
    final nextW = itemBox.size.width;
    if (_left == null || _width == null || (nextL - _left!).abs() > 0.4 || (nextW - _width!).abs() > 0.4) {
      setState(() {
        _left = nextL;
        _width = nextW;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    MediaQuery.textScalerOf(context);
    MediaQuery.sizeOf(context);
    final measured = _left != null && _width != null;
    return Stack(
      key: _stackKey,
      alignment: Alignment.centerLeft,
      children: [
        if (measured)
          LiveSpringValueBuilder(
            target: _left!,
            builder: (ctx, leftVal, _, _) => LiveSpringValueBuilder(
              target: _width!,
              builder: (ctx2, widthVal, _, _) => Positioned(
                left: leftVal,
                top: 0,
                bottom: 0,
                width: widthVal.clamp(12, 9999),
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: _ThumbBox(
                      color: widget.thumbBg,
                      radius: widget.thumbRadius,
                      isDark: widget.isDark,
                      borderColor: widget.borderColor,
                    ),
                  ),
                ),
              ),
            ),
          ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < widget.options.length; i++)
              KeyedSubtree(
                key: _itemKeys[i],
                child: _FocusableSegmentCell(
                  key: widget.options[i].key,
                  label: widget.options[i].label,
                  selected: i == widget.activeIdx,
                  borderRadius: BorderRadius.circular(widget.thumbRadius),
                  onActivate: () {
                    if (i != widget.activeIdx) {
                      LiveHaptics.tick(context);
                      widget.onChanged(widget.options[i].value);
                    }
                  },
                  child: DecoratedBox(
                    decoration: (!measured && i == widget.activeIdx)
                        ? BoxDecoration(color: widget.thumbBg, borderRadius: BorderRadius.circular(widget.thumbRadius))
                        : const BoxDecoration(),
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: widget.hPad, vertical: widget.vPad),
                      child: _SegmentLabel(
                        option: widget.options[i],
                        color: i == widget.activeIdx ? widget.activeFg : widget.inactiveFg,
                        bold: i == widget.activeIdx,
                        fontSize: widget.fontSize,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

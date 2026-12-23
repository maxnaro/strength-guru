import 'package:flutter/material.dart';

import 'sg_motion.dart';

class SGTabUnderline extends StatefulWidget {
  const SGTabUnderline({
    super.key,
    required this.index,
    required this.labels,
    required this.color,
    required this.child,
  });

  final int index;
  final List<GlobalKey> labels;
  final Color color;
  final Widget child;

  @override
  State<SGTabUnderline> createState() => _SGTabUnderlineState();
}

class _SGTabUnderlineState extends State<SGTabUnderline>
    with SingleTickerProviderStateMixin {
  final _surface = GlobalKey();
  late final _position = AnimationController(
    vsync: this,
    value: widget.index.toDouble(),
    upperBound: widget.labels.length - 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _jump();
  }

  @override
  void didUpdateWidget(SGTabUnderline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _jump();
    } else {
      _glide();
    }
  }

  void _jump() => _position.value = widget.index.toDouble();

  void _glide() => _position.animateTo(
    widget.index.toDouble(),
    duration: SGMotion.quick,
    curve: SGMotion.curve,
  );

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      key: _surface,
      foregroundPainter: _UnderlinePainter(
        position: _position,
        surface: _surface,
        labels: widget.labels,
        color: widget.color,
      ),
      child: widget.child,
    ),
  );
}

class _UnderlinePainter extends CustomPainter {
  _UnderlinePainter({
    required this.position,
    required this.surface,
    required this.labels,
    required this.color,
  }) : super(repaint: position);

  static const _thickness = 3.0;

  final Animation<double> position;
  final GlobalKey surface;
  final List<GlobalKey> labels;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final value = position.value;
    final from = _labelRect(value.floor());
    final to = _labelRect(value.ceil());
    if (from == null || to == null) return;
    final label = Rect.lerp(from, to, value - value.floor())!;
    canvas.drawRect(
      Rect.fromLTWH(label.left, label.top, label.width, _thickness),
      Paint()..color = color,
    );
  }

  Rect? _labelRect(int index) {
    final label = labels[index].currentContext?.findRenderObject();
    if (label is! RenderBox || !label.hasSize) return null;
    final origin = label.localToGlobal(
      Offset.zero,
      ancestor: surface.currentContext?.findRenderObject(),
    );
    return origin & label.size;
  }

  @override
  bool shouldRepaint(_UnderlinePainter old) =>
      old.color != color || old.labels != labels;
}

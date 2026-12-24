import 'package:flutter/material.dart';

import 'sg_motion.dart';

class SGTabUnderline extends StatefulWidget {
  const SGTabUnderline({
    super.key,
    required this.index,
    required this.count,
    required this.color,
    required this.child,
  });

  final int index;
  final int count;
  final Color color;
  final Widget child;

  @override
  State<SGTabUnderline> createState() => _SGTabUnderlineState();
}

class _SGTabUnderlineState extends State<SGTabUnderline>
    with SingleTickerProviderStateMixin {
  late final _position = AnimationController(
    vsync: this,
    value: widget.index.toDouble(),
    upperBound: widget.count - 1,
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
      foregroundPainter: _UnderlinePainter(
        position: _position,
        count: widget.count,
        textDirection: Directionality.of(context),
        color: widget.color,
      ),
      child: widget.child,
    ),
  );
}

class _UnderlinePainter extends CustomPainter {
  _UnderlinePainter({
    required this.position,
    required this.count,
    required this.textDirection,
    required this.color,
  }) : super(repaint: position);

  static const _thickness = 3.0;

  final Animation<double> position;
  final int count;
  final TextDirection textDirection;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width / count;
    final start = position.value * width;
    final left = switch (textDirection) {
      TextDirection.ltr => start,
      TextDirection.rtl => size.width - start - width,
    };
    canvas.drawRect(
      Rect.fromLTWH(left, 0, width, _thickness),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_UnderlinePainter old) =>
      old.color != color ||
      old.count != count ||
      old.textDirection != textDirection;
}

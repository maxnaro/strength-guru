import 'package:flutter/material.dart';

import 'sg_motion.dart';

class SGReveal extends StatefulWidget {
  const SGReveal({
    super.key,
    required this.trigger,
    required this.background,
    required this.child,
  });

  final Object trigger;
  final Color background;
  final Widget child;

  @override
  State<SGReveal> createState() => _SGRevealState();
}

class _SGRevealState extends State<SGReveal>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: SGMotion.quick,
    value: 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _uncover();
  }

  @override
  void didUpdateWidget(SGReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (MediaQuery.disableAnimationsOf(context)) {
      _uncover();
    } else if (oldWidget.trigger != widget.trigger) {
      _controller.forward(from: 0);
    }
  }

  void _uncover() => _controller.value = 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      foregroundPainter: _CoverPainter(
        revealed: _controller,
        color: widget.background,
      ),
      child: RepaintBoundary(child: widget.child),
    ),
  );
}

class _CoverPainter extends CustomPainter {
  _CoverPainter({required this.revealed, required this.color})
    : super(repaint: revealed);

  final Animation<double> revealed;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final strength = 1 - SGMotion.curve.transform(revealed.value);
    if (strength == 0) return;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = color.withValues(alpha: strength),
    );
  }

  @override
  bool shouldRepaint(_CoverPainter old) =>
      old.color != color || old.revealed != revealed;
}

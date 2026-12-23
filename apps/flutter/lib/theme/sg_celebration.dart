import 'dart:math' show max, pi, sin;

import 'package:flutter/material.dart';

import 'sg_motion.dart';

class SGCelebration extends StatefulWidget {
  const SGCelebration({
    super.key,
    required this.complete,
    required this.builder,
  });

  final bool complete;
  final Widget Function(BuildContext context, Animation<double> animation)
  builder;

  @override
  State<SGCelebration> createState() => _SGCelebrationState();
}

class _SGCelebrationState extends State<SGCelebration>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: SGMotion.celebration,
    value: 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _finish();
  }

  @override
  void didUpdateWidget(SGCelebration oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.complete || MediaQuery.disableAnimationsOf(context)) {
      _finish();
    } else if (!oldWidget.complete) {
      _controller.forward(from: 0);
    }
  }

  void _finish() => _controller.value = 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _controller);
}

class SGRipple extends StatelessWidget {
  const SGRipple({
    super.key,
    required this.animation,
    required this.index,
    required this.count,
    required this.child,
  });

  static const _stagger = .6;
  static const _span = .4;
  static const _growth = 1.5;

  final Animation<double> animation;
  final int index;
  final int count;
  final Widget child;

  double _scale(double progress) {
    final start = _stagger * index / max(1, count - 1);
    final local = ((progress - start) / _span).clamp(0.0, 1.0);
    return local == 1 ? 1 : 1 + _growth * sin(pi * local);
  }

  @override
  Widget build(BuildContext context) => MatrixTransition(
    animation: animation,
    onTransform: (progress) => Matrix4.diagonal3Values(1, _scale(progress), 1),
    child: child,
  );
}

class SGSettle extends StatelessWidget {
  const SGSettle({super.key, required this.animation, required this.child});

  static const _rise = 8.0;
  static const _window = Interval(0, .4, curve: SGMotion.curve);

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final settled = animation.drive(CurveTween(curve: _window));
    return FadeTransition(
      opacity: settled,
      alwaysIncludeSemantics: true,
      child: MatrixTransition(
        animation: settled,
        onTransform: (progress) =>
            Matrix4.translationValues(0, _rise * (1 - progress), 0),
        child: child,
      ),
    );
  }
}

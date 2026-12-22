import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

abstract final class SGMotion {
  static const press = Duration(milliseconds: 55);
  static const release = Duration(milliseconds: 130);
  static const quick = Duration(milliseconds: 150);
  static const panel = Duration(milliseconds: 230);
  static const disclosure = Duration(milliseconds: 250);
  static const page = Duration(milliseconds: 280);
  static const progress = Duration(milliseconds: 400);

  static const curve = Curves.easeOutCubic;

  static Duration of(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
}

class SGPageTransitionsBuilder extends PageTransitionsBuilder {
  const SGPageTransitionsBuilder();

  static const _widestSlide = 900.0;

  @override
  Duration get transitionDuration => SGMotion.page;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.sizeOf(context).width >= _widestSlide) {
      return child;
    }
    return SlideTransition(
      position: animation
          .drive(CurveTween(curve: SGMotion.curve))
          .drive(Tween(begin: const Offset(1, 0), end: Offset.zero)),
      textDirection: Directionality.of(context),
      child: child,
    );
  }
}

typedef BarFractions = Map<Object, double>;

class SGBarMotion extends StatefulWidget {
  const SGBarMotion({
    super.key,
    required this.fractions,
    required this.builder,
    this.shown,
  });

  final BarFractions fractions;
  final BarFractions? shown;
  final Widget Function(
    BuildContext context,
    Animation<double> Function(Object key) fraction,
  )
  builder;

  @override
  State<SGBarMotion> createState() => _SGBarMotionState();
}

class _SGBarMotionState extends State<SGBarMotion>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: SGMotion.progress,
  );
  BarFractions _from = {};
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _from = {...?widget.shown};
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _run();
    } else if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    }
  }

  @override
  void didUpdateWidget(SGBarMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_differs(oldWidget.fractions)) {
      _from = {
        for (final key in oldWidget.fractions.keys)
          key: _at(key, oldWidget.fractions, _controller.value),
      };
      _run();
    }
  }

  bool _differs(BarFractions other) =>
      widget.fractions.entries.any((bar) => (other[bar.key] ?? 0) != bar.value);

  double _at(Object key, BarFractions target, double progress) => lerpDouble(
    _from[key] ?? 0,
    target[key] ?? 0,
    SGMotion.curve.transform(progress),
  )!;

  void _run() {
    widget.shown
      ?..clear()
      ..addAll(widget.fractions);
    if (MediaQuery.disableAnimationsOf(context) || !_differs(_from)) {
      _controller.value = 1;
    } else {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(
    context,
    (key) => _controller
        .drive(CurveTween(curve: SGMotion.curve))
        .drive(
          Tween(begin: _from[key] ?? 0.0, end: widget.fractions[key] ?? 0.0),
        ),
  );
}

class SGBar extends StatelessWidget {
  const SGBar.horizontal({
    super.key,
    required this.fraction,
    required this.color,
    required Color this.track,
    required this.height,
  }) : width = double.infinity;

  const SGBar.vertical({
    super.key,
    required this.fraction,
    required this.color,
    required this.width,
    required this.height,
  }) : track = null;

  final Animation<double> fraction;
  final Color color;
  final Color? track;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(width, height),
    painter: _BarPainter(
      fraction: fraction,
      color: color,
      track: track,
      rtl: Directionality.of(context) == TextDirection.rtl,
    ),
  );
}

class _BarPainter extends CustomPainter {
  _BarPainter({
    required this.fraction,
    required this.color,
    required this.track,
    required this.rtl,
  }) : super(repaint: fraction);

  final Animation<double> fraction;
  final Color color;
  final Color? track;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final amount = fraction.value.clamp(0.0, 1.0);
    final fill = Paint()..color = color;
    if (track case final track?) {
      canvas.clipRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(size.height / 2),
        ),
      );
      canvas.drawRect(Offset.zero & size, Paint()..color = track);
      final width = size.width * amount;
      canvas.drawRect(
        Rect.fromLTWH(rtl ? size.width - width : 0, 0, width, size.height),
        fill,
      );
    } else if (amount > 0) {
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(0, size.height * (1 - amount), size.width, size.height),
          topLeft: const Radius.circular(3),
          topRight: const Radius.circular(3),
        ),
        fill,
      );
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.fraction != fraction ||
      old.color != color ||
      old.track != track ||
      old.rtl != rtl;
}

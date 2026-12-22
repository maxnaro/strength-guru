import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import 'tokens.dart';

abstract final class SGMotion {
  static const press = Duration(milliseconds: 55);
  static const release = Duration(milliseconds: 130);
  static const quick = Duration(milliseconds: 150);
  static const scroll = Duration(milliseconds: 180);
  static const dayChange = Duration(milliseconds: 220);
  static const panel = Duration(milliseconds: 230);
  static const disclosure = Duration(milliseconds: 250);
  static const page = Duration(milliseconds: 280);
  static const exerciseChange = Duration(milliseconds: 320);
  static const progress = Duration(milliseconds: 400);
  static const highlight = Duration(milliseconds: 640);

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
    this.grow = true,
  });

  final BarFractions fractions;
  final BarFractions? shown;
  final bool grow;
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
    _from = {...?widget.grow ? widget.shown : widget.fractions};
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

class SGCue {
  SGCue({this.settles = true, this.highlights = true});

  final bool settles;
  final bool highlights;
  bool _played = false;
}

class SGCueMotion extends StatefulWidget {
  const SGCueMotion({super.key, required this.cue, required this.child});

  final SGCue? cue;
  final Widget child;

  @override
  State<SGCueMotion> createState() => _SGCueMotionState();
}

class _SGCueMotionState extends State<SGCueMotion>
    with SingleTickerProviderStateMixin {
  static const _drop = 8.0;

  late final _controller = AnimationController(vsync: this, value: 1);
  SGCue? _playing;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _play();
  }

  @override
  void didUpdateWidget(SGCueMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    _play();
  }

  void _play() {
    final cue = widget.cue;
    if (MediaQuery.disableAnimationsOf(context)) {
      cue?._played = true;
      _controller.value = 1;
      return;
    }
    if (cue == null || cue._played) return;
    cue._played = true;
    _playing = cue;
    _controller
      ..duration = cue.highlights ? SGMotion.highlight : SGMotion.disclosure
      ..forward(from: 0);
  }

  double get _offset {
    if (_playing?.settles != true || _controller.isCompleted) return 0;
    final settled =
        _controller.value *
        _controller.duration!.inMilliseconds /
        SGMotion.disclosure.inMilliseconds;
    return -_drop * (1 - SGMotion.curve.transform(settled.clamp(0.0, 1.0)));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, child) =>
        Transform.translate(offset: Offset(0, _offset), child: child),
    child: RepaintBoundary(
      child: CustomPaint(
        foregroundPainter: _HighlightPainter(
          progress: _controller,
          color: _playing?.highlights == true ? pal(context).accent : null,
        ),
        child: widget.child,
      ),
    ),
  );
}

class _HighlightPainter extends CustomPainter {
  _HighlightPainter({required this.progress, required this.color})
    : super(repaint: color == null ? null : progress);

  static const _strength = .2;

  final Animation<double> progress;
  final Color? color;

  @override
  void paint(Canvas canvas, Size size) {
    final alpha =
        _strength * (1 - Curves.easeInCubic.transform(progress.value));
    if (color == null || alpha == 0) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Offset.zero & size,
        const Radius.circular(SGRadius.card),
      ),
      Paint()..color = color!.withValues(alpha: alpha),
    );
  }

  @override
  bool shouldRepaint(_HighlightPainter old) =>
      old.color != color || old.progress != progress;
}

class SGShift extends StatefulWidget {
  const SGShift({
    super.key,
    required this.id,
    required this.position,
    required this.child,
  });

  final Object id;
  final int position;
  final Widget child;

  @override
  State<SGShift> createState() => _SGShiftState();
}

class _SGShiftState extends State<SGShift> with SingleTickerProviderStateMixin {
  static const _distance = 16.0;

  late final _controller = AnimationController(
    vsync: this,
    duration: SGMotion.exerciseChange,
    value: 1,
  );
  double _from = 0;

  @override
  void didUpdateWidget(SGShift oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id == widget.id) return;
    _from = widget.position < oldWidget.position ? -_distance : _distance;
    if (MediaQuery.disableAnimationsOf(context)) {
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
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, child) => Transform.translate(
      offset: Offset(
        _from * (1 - SGMotion.curve.transform(_controller.value)),
        0,
      ),
      child: child,
    ),
    child: RepaintBoundary(child: widget.child),
  );
}

class SGDoneMark extends StatefulWidget {
  const SGDoneMark({
    super.key,
    required this.done,
    required this.size,
    required this.color,
  });

  final bool? done;
  final double size;
  final Color color;

  @override
  State<SGDoneMark> createState() => _SGDoneMarkState();
}

class _SGDoneMarkState extends State<SGDoneMark>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void didUpdateWidget(SGDoneMark oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.done == false &&
        widget.done == true &&
        !MediaQuery.disableAnimationsOf(context)) {
      (_controller ??= AnimationController(
        vsync: this,
        duration: SGMotion.disclosure,
      )).forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.done == true
      ? ScaleTransition(
          scale:
              _controller?.drive(CurveTween(curve: SGMotion.curve)) ??
              kAlwaysCompleteAnimation,
          child: Icon(SGIcons.check, size: widget.size, color: widget.color),
        )
      : const SizedBox.shrink();
}

class SGDisclosure extends StatelessWidget {
  const SGDisclosure({super.key, required this.open, required this.child});

  final bool open;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final content = open ? child : const SizedBox(width: double.infinity);
    if (MediaQuery.disableAnimationsOf(context)) return content;
    return AnimatedSize(
      duration: SGMotion.disclosure,
      curve: SGMotion.curve,
      alignment: Alignment.topCenter,
      child: content,
    );
  }
}

import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import 'tokens.dart';

abstract final class SGMotion {
  static const press = Duration(milliseconds: 55);
  static const release = Duration(milliseconds: 130);
  static const quick = Duration(milliseconds: 150);
  static const settle = Duration(milliseconds: 200);
  static const scroll = Duration(milliseconds: 180);
  static const dayChange = Duration(milliseconds: 220);
  static const panel = Duration(milliseconds: 230);
  static const disclosure = Duration(milliseconds: 250);
  static const page = Duration(milliseconds: 280);
  static const progress = Duration(milliseconds: 240);
  static const celebration = Duration(milliseconds: 600);
  static const highlightHold = Duration(milliseconds: 450);
  static const highlightFade = Duration(milliseconds: 150);

  static const curve = Curves.easeOutCubic;

  static Duration of(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;

  static AnimationStyle sheet(BuildContext context) => _overlay(context, panel);

  static AnimationStyle dialog(BuildContext context) =>
      _overlay(context, scroll);

  static AnimationStyle _overlay(BuildContext context, Duration opening) =>
      MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : AnimationStyle(
          duration: opening,
          reverseDuration: scroll,
          curve: curve,
          reverseCurve: curve.flipped,
        );
}

class SGPressScale extends StatelessWidget {
  const SGPressScale({super.key, required this.pressed, required this.child});

  static const _pressedScale = .96;

  final bool pressed;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedScale(
    scale: pressed && !MediaQuery.disableAnimationsOf(context)
        ? _pressedScale
        : 1,
    duration: SGMotion.of(context, pressed ? SGMotion.press : SGMotion.release),
    curve: SGMotion.curve,
    child: child,
  );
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
    this.growth,
  });

  final BarFractions fractions;
  final SGCue? growth;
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
    if (widget.growth == null) _from = widget.fractions;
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
    final growth = widget.growth;
    final settled = growth?._played ?? false;
    growth?._played = true;
    if (settled ||
        MediaQuery.disableAnimationsOf(context) ||
        !_differs(_from)) {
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

  void discard() => _played = true;
}

class SGCueMotion extends StatefulWidget {
  const SGCueMotion({super.key, required this.cue, required this.child});

  final SGCue? cue;
  final Widget child;

  @override
  State<SGCueMotion> createState() => _SGCueMotionState();
}

class _SGCueMotionState extends State<SGCueMotion>
    with TickerProviderStateMixin {
  static const _drop = 6.0;

  late final _settle = AnimationController(
    vsync: this,
    duration: SGMotion.settle,
    value: 1,
  );
  late final _tint = AnimationController(
    vsync: this,
    duration: SGMotion.highlightFade,
  );
  Timer? _hold;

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
      _hold?.cancel();
      _settle.value = 1;
      _tint.value = 0;
      return;
    }
    if (cue == null || cue._played) return;
    cue._played = true;
    if (cue.settles) _settle.forward(from: 0);
    if (cue.highlights) {
      _hold?.cancel();
      _tint.value = 1;
      _hold = Timer(SGMotion.highlightHold, _tint.reverse);
    }
  }

  @override
  void dispose() {
    _hold?.cancel();
    _settle.dispose();
    _tint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _settle,
    builder: (context, child) => Transform.translate(
      offset: Offset(0, -_drop * (1 - SGMotion.curve.transform(_settle.value))),
      child: child,
    ),
    child: RepaintBoundary(
      child: CustomPaint(
        foregroundPainter: _HighlightPainter(
          strength: _tint,
          color: pal(context).accent,
        ),
        child: widget.child,
      ),
    ),
  );
}

class _HighlightPainter extends CustomPainter {
  _HighlightPainter({required this.strength, required this.color})
    : super(repaint: strength);

  static const _opacity = .2;

  final Animation<double> strength;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (strength.value == 0) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Offset.zero & size,
        const Radius.circular(SGRadius.card),
      ),
      Paint()..color = color.withValues(alpha: _opacity * strength.value),
    );
  }

  @override
  bool shouldRepaint(_HighlightPainter old) =>
      old.color != color || old.strength != strength;
}

mixin _DoneTrigger<T extends StatefulWidget>
    on State<T>, SingleTickerProviderStateMixin<T> {
  AnimationController? _controller;

  bool? doneOf(T widget);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _settle();
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (doneOf(widget) != true || MediaQuery.disableAnimationsOf(context)) {
      _settle();
    } else if (doneOf(oldWidget) == false) {
      (_controller ??= AnimationController(
        vsync: this,
        duration: SGMotion.disclosure,
      )).forward(from: 0);
    }
  }

  void _settle() => _controller?.value = 1;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }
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
    with SingleTickerProviderStateMixin, _DoneTrigger<SGDoneMark> {
  @override
  bool? doneOf(SGDoneMark widget) => widget.done;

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

class SGDoneFill extends StatefulWidget {
  const SGDoneFill({
    super.key,
    required this.done,
    required this.pending,
    required this.complete,
    this.border,
    required this.child,
  });

  final bool? done;
  final Color pending;
  final Color complete;
  final BoxBorder? border;
  final Widget child;

  @override
  State<SGDoneFill> createState() => _SGDoneFillState();
}

class _SGDoneFillState extends State<SGDoneFill>
    with SingleTickerProviderStateMixin, _DoneTrigger<SGDoneFill> {
  @override
  bool? doneOf(SGDoneFill widget) => widget.done;

  @override
  Widget build(BuildContext context) {
    final progress = _controller ?? kAlwaysCompleteAnimation;
    final resting = widget.done == true ? widget.complete : widget.pending;
    return CustomPaint(
      painter: _GrowingFillPainter(
        progress: progress,
        pending: widget.pending,
        complete: widget.complete,
      ),
      child: AnimatedBuilder(
        animation: progress,
        builder: (context, child) => Container(
          decoration: BoxDecoration(
            color: progress.isCompleted ? resting : null,
            borderRadius: BorderRadius.circular(SGRadius.btn),
            border: widget.border,
          ),
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}

class _GrowingFillPainter extends CustomPainter {
  _GrowingFillPainter({
    required this.progress,
    required this.pending,
    required this.complete,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final Color pending;
  final Color complete;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress.isCompleted) return;
    final cell = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(SGRadius.btn),
    );
    final centre = size.center(Offset.zero);
    canvas.drawRRect(cell, Paint()..color = pending);
    canvas.save();
    canvas.clipRRect(cell);
    canvas.drawCircle(
      centre,
      centre.distance * SGMotion.curve.transform(progress.value),
      Paint()..color = complete,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GrowingFillPainter old) =>
      old.progress != progress ||
      old.pending != pending ||
      old.complete != complete;
}

class SGDrawnCheck extends StatefulWidget {
  const SGDrawnCheck({
    super.key,
    this.cue,
    required this.size,
    required this.color,
  });

  final SGCue? cue;
  final double size;
  final Color color;

  @override
  State<SGDrawnCheck> createState() => _SGDrawnCheckState();
}

class _SGDrawnCheckState extends State<SGDrawnCheck>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _play();
  }

  @override
  void didUpdateWidget(SGDrawnCheck oldWidget) {
    super.didUpdateWidget(oldWidget);
    _play();
  }

  void _play() {
    final cue = widget.cue;
    if (MediaQuery.disableAnimationsOf(context)) {
      cue?._played = true;
      _controller?.value = 1;
      return;
    }
    if (cue == null || cue._played) return;
    cue._played = true;
    (_controller ??= AnimationController(
      vsync: this,
      duration: SGMotion.disclosure,
    )).forward(from: 0);
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    clipper: _RevealClipper(
      _controller?.drive(CurveTween(curve: SGMotion.curve)) ??
          kAlwaysCompleteAnimation,
    ),
    child: Icon(SGIcons.check, size: widget.size, color: widget.color),
  );
}

class _RevealClipper extends CustomClipper<Rect> {
  _RevealClipper(this.revealed) : super(reclip: revealed);

  final Animation<double> revealed;

  @override
  Rect getClip(Size size) =>
      Offset.zero & Size(size.width * revealed.value, size.height);

  @override
  bool shouldReclip(_RevealClipper old) => old.revealed != revealed;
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

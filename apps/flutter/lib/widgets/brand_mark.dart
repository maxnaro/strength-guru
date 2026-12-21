import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../theme/tokens.dart';

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final ink = p.text;
    final paper = p.bg;
    return ColorFiltered(
      colorFilter: ColorFilter.matrix([
        paper.r - ink.r,
        0,
        0,
        0,
        ink.r * 255,
        0,
        paper.g - ink.g,
        0,
        0,
        ink.g * 255,
        0,
        0,
        paper.b - ink.b,
        0,
        ink.b * 255,
        0,
        0,
        0,
        1,
        0,
      ]),
      child: Image.asset(
        'assets/images/logo.png',
        width: height * 171 / 233,
        height: height,
        excludeFromSemantics: true,
      ),
    );
  }
}

class TrainingSplash extends StatelessWidget {
  const TrainingSplash({super.key});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return Scaffold(
      body: Center(
        child: LoadingMark(
          height: math.min(
            216.0,
            math.min(size.height * .32, size.width * .47),
          ),
          splash: true,
        ),
      ),
    );
  }
}

class LoadingMark extends StatefulWidget {
  const LoadingMark({super.key, this.height = 40, this.splash = false});

  final double height;
  final bool splash;

  @override
  State<LoadingMark> createState() => _LoadingMarkState();
}

class _LoadingMarkState extends State<LoadingMark>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController.unbounded(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.stop();
    } else if (!_motion.isAnimating) {
      _motion.repeat(
        min: 0,
        max: 1,
        period: const Duration(milliseconds: 1840),
      );
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final land = widget.splash && !kIsWeb;
    return Semantics(
      label: widget.splash ? 'Opening Strength Guru' : 'Loading',
      child: AnimatedBuilder(
        animation: _motion,
        builder: (context, child) {
          final ms = _motion.lastElapsedDuration?.inMilliseconds ?? 0;
          if (!_motion.isAnimating) return child!;
          if (land && ms < 320) {
            final scale = 2.5 - 1.5 * math.pow(ms / 320, 2);
            return Transform.scale(scale: scale.toDouble(), child: child);
          }
          if (!land && ms < 1550) return child!;
          final beat = ms < 1550 ? ms - 320 : (ms - 1550) % 1840;
          if (beat >= 400) return child!;
          final amplitude = ms < 1550 ? 7.0 : 1.6;
          final shift = amplitude * math.exp(-beat / 105) * math.sin(beat / 16);
          return Transform.translate(
            offset: Offset(ms < 1550 ? 0 : -shift, shift),
            child: child,
          );
        },
        child: BrandMark(height: widget.height),
      ),
    );
  }
}

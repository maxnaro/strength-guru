import 'dart:math' as math;

import 'package:flutter/widgets.dart';

class RelativeLayout extends StatelessWidget {
  const RelativeLayout({super.key, required this.child});

  final Widget child;

  static const _rootFontSize = 16.0;
  static const _compactSize = Size(320, 568);

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final rootScale = media.textScaler.scale(_rootFontSize) / _rootFontSize;
    final availableScale = math.min(
      media.size.width / _compactSize.width,
      media.size.height / _compactSize.height,
    );
    final scale = math.max(1.0, math.min(rootScale, availableScale));
    final size = media.size / scale;
    return FittedBox(
      fit: BoxFit.fill,
      child: SizedBox.fromSize(
        size: size,
        child: MediaQuery(
          data: media.copyWith(
            size: size,
            devicePixelRatio: media.devicePixelRatio * scale,
            padding: media.padding / scale,
            viewPadding: media.viewPadding / scale,
            viewInsets: media.viewInsets / scale,
            systemGestureInsets: media.systemGestureInsets / scale,
            textScaler: scale == 1
                ? media.textScaler
                : _LayoutTextScaler(media.textScaler, scale),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _LayoutTextScaler extends TextScaler {
  const _LayoutTextScaler(this.platform, this.layoutScale);

  final TextScaler platform;
  final double layoutScale;

  @override
  double scale(double fontSize) => platform.scale(fontSize) / layoutScale;

  @override
  double get textScaleFactor => scale(16) / 16;

  @override
  bool operator ==(Object other) =>
      other is _LayoutTextScaler &&
      other.platform == platform &&
      other.layoutScale == layoutScale;

  @override
  int get hashCode => Object.hash(platform, layoutScale);
}

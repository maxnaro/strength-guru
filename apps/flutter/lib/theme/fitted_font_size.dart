import 'package:flutter/widgets.dart';

const _smallestFontSize = 9.0;
const _fontSizeStep = .5;

bool textFits(
  BuildContext context,
  String text,
  TextStyle style,
  Size space, {
  int? maxLines,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: maxLines,
  )..layout(maxWidth: space.width);
  final fits = !painter.didExceedMaxLines && painter.height <= space.height;
  painter.dispose();
  return fits;
}

TextStyle fitTextStyle(
  BuildContext context,
  String text,
  TextStyle style,
  Size space, {
  int? maxLines,
}) {
  var fitted = style;
  while (fitted.fontSize! > _smallestFontSize &&
      !textFits(context, text, fitted, space, maxLines: maxLines)) {
    fitted = fitted.copyWith(fontSize: fitted.fontSize! - _fontSizeStep);
  }
  return fitted;
}

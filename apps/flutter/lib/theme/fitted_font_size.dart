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

class FittedText extends StatelessWidget {
  const FittedText(
    this.text, {
    super.key,
    required this.style,
    this.maxLines = 1,
  });

  final String text;
  final TextStyle style;
  final int maxLines;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) => Text(
      text,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: fitTextStyle(
        context,
        text,
        DefaultTextStyle.of(context).style.merge(style),
        bounds.biggest,
        maxLines: maxLines,
      ),
    ),
  );
}

double textWidth(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

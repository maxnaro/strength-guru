import 'package:flutter/material.dart';

import 'sg_motion.dart';

class SGRollingNumber extends StatefulWidget {
  const SGRollingNumber({
    super.key,
    required this.value,
    required this.text,
    required this.style,
    required this.rolls,
  });

  final num? value;
  final String text;
  final TextStyle style;
  final bool rolls;

  @override
  State<SGRollingNumber> createState() => _SGRollingNumberState();
}

class _SGRollingNumberState extends State<SGRollingNumber>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: SGMotion.quick,
    value: 1,
  )..addStatusListener(_dropOutgoingWhenDone);
  String? _outgoing;
  double _direction = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _settle();
  }

  @override
  void didUpdateWidget(SGRollingNumber oldWidget) {
    super.didUpdateWidget(oldWidget);
    final from = oldWidget.value;
    final to = widget.value;
    if (from == to) return;
    if (from == null ||
        to == null ||
        !widget.rolls ||
        MediaQuery.disableAnimationsOf(context)) {
      _settle();
    } else {
      _roll(oldWidget.text, to > from ? 1 : -1);
    }
  }

  void _roll(String outgoing, double direction) {
    _outgoing = outgoing;
    _direction = direction;
    _controller.forward(from: 0);
  }

  void _settle() {
    _outgoing = null;
    _controller.value = 1;
  }

  void _dropOutgoingWhenDone(AnimationStatus status) {
    if (status.isCompleted && _outgoing != null) {
      setState(() => _outgoing = null);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Animation<Offset> _slide({required Offset begin, required Offset end}) =>
      _controller
          .drive(CurveTween(curve: SGMotion.curve))
          .drive(Tween(begin: begin, end: end));

  Widget _leaving(String text) => Positioned.fill(
    child: ExcludeSemantics(
      child: SlideTransition(
        position: _slide(begin: Offset.zero, end: Offset(0, -_direction)),
        child: OverflowBox(
          maxWidth: double.infinity,
          child: Text(
            text,
            style: widget.style,
            maxLines: 1,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ClipRect(
    clipper: const _AboveAndBelowClipper(),
    clipBehavior: _outgoing == null ? Clip.none : Clip.hardEdge,
    child: Stack(
      children: [
        if (_outgoing case final outgoing?) _leaving(outgoing),
        SlideTransition(
          position: _slide(begin: Offset(0, _direction), end: Offset.zero),
          child: Text(widget.text, style: widget.style, maxLines: 1),
        ),
      ],
    ),
  );
}

class _AboveAndBelowClipper extends CustomClipper<Rect> {
  const _AboveAndBelowClipper();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(Rect.largest.left, 0, Rect.largest.right, size.height);

  @override
  bool shouldReclip(_AboveAndBelowClipper oldClipper) => false;
}

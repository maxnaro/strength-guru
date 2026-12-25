import 'dart:math' show max;

import 'package:flutter/material.dart';

import '../services/workout_layout.dart';
import '../theme/sg_motion.dart';
import '../theme/tokens.dart';

class WorkoutAction extends StatefulWidget {
  const WorkoutAction({
    super.key,
    required this.label,
    required this.color,
    required this.onTap,
    required this.child,
    this.selected,
    this.value,
  });

  final String label;
  final Color color;
  final VoidCallback? onTap;
  final Widget child;
  final bool? selected;
  final String? value;

  @override
  State<WorkoutAction> createState() => _WorkoutActionState();
}

class _WorkoutActionState extends State<WorkoutAction> {
  bool _pressed = false;

  void _highlight(bool pressed) {
    if (widget.onTap == null) {
      _pressed = pressed;
    } else {
      setState(() => _pressed = pressed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Semantics(
      container: true,
      button: true,
      label: widget.label,
      value: widget.value,
      selected: widget.selected,
      enabled: enabled,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(SGRadius.btn),
          onTap: widget.onTap,
          onHighlightChanged: _highlight,
          child: SGPressScale(
            pressed: enabled && _pressed,
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: enabled && _pressed
                    ? Color.alphaBlend(
                        Colors.black.withValues(alpha: .14),
                        widget.color,
                      )
                    : widget.color,
                borderRadius: BorderRadius.circular(SGRadius.btn),
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

class WorkoutTextAction extends StatelessWidget {
  const WorkoutTextAction({
    super.key,
    required this.text,
    required this.label,
    required this.onTap,
    this.compact = true,
  });

  static const _minWidth = 48.0;

  final String text;
  final String label;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final scale = workoutLayoutScale(MediaQuery.textScalerOf(context));
    final widest = max(_minWidth, MediaQuery.sizeOf(context).width / 6);
    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: _minWidth,
        maxWidth: compact ? widest : double.infinity,
      ),
      child: IntrinsicWidth(
        child: SizedBox(
          height: 44 * scale,
          child: WorkoutAction(
            label: label,
            color: p.surface2,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  text,
                  style: SGText.body(
                    14,
                    weight: FontWeight.w700,
                    color: onTap == null ? p.textDim : p.text,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

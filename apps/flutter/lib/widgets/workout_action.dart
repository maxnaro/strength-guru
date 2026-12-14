import 'package:flutter/material.dart';

/// Keeps the hit area still while the button face responds to a press.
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

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final enabled = widget.onTap != null;
    return Semantics(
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
          borderRadius: BorderRadius.circular(12),
          onTap: widget.onTap,
          onHighlightChanged: (down) => setState(() => _pressed = down),
          child: AnimatedScale(
            scale: enabled && _pressed && !reduced ? 0.96 : 1,
            duration: reduced
                ? Duration.zero
                : Duration(milliseconds: _pressed ? 55 : 130),
            curve: Curves.easeOutCubic,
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
                borderRadius: BorderRadius.circular(12),
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

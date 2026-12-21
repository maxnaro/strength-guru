import 'package:flutter/material.dart';

import 'tokens.dart';

/// A two-way choice with a single moving highlight behind fixed tap targets.
class SGToggle<T> extends StatelessWidget {
  const SGToggle({
    super.key,
    required this.first,
    required this.second,
    required this.selected,
    required this.onChanged,
  });

  final (T, String) first;
  final (T, String) second;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final atLeft = (selected == first.$1) != rtl;

    return Container(
      decoration: BoxDecoration(
        color: p.chipBg,
        borderRadius: BorderRadius.circular(SGRadius.btn),
      ),
      padding: const EdgeInsets.all(4),
      child: Stack(
        children: [
          Positioned.fill(
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: 0.5,
              child: AnimatedSlide(
                offset: atLeft ? Offset.zero : const Offset(1, 0),
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 150),
                curve: Curves.easeOutCubic,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(SGRadius.btn),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final (value, label) in [first, second])
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: selected == value,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onChanged(value),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 44),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Center(
                          child: Text(
                            label,
                            style: SGText.body(
                              13,
                              weight: FontWeight.w600,
                              color: selected == value ? p.text : p.textDim,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

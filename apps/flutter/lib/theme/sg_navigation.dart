import 'package:flutter/material.dart';

import 'tokens.dart';

const _destinations = [
  ('Workout', Icons.fitness_center, Icons.fitness_center),
  ('Plan', Icons.calendar_month_outlined, Icons.calendar_month),
  ('Progress', Icons.insights_outlined, Icons.insights),
  ('Profile', Icons.person_outline, Icons.person),
];

class SGTabBar extends StatelessWidget {
  const SGTabBar({
    super.key,
    required this.currentIndex,
    required this.onTabChanged,
  });

  final int currentIndex;
  final ValueChanged<int> onTabChanged;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.bg,
        border: Border(top: BorderSide(color: p.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Row(
            children: [
              for (final (index, destination) in _destinations.indexed)
                Expanded(
                  child: _NavigationItem(
                    destination: destination,
                    selected: currentIndex == index,
                    onTap: () => onTabChanged(index),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class SGNavigationRail extends StatelessWidget {
  const SGNavigationRail({
    super.key,
    required this.currentIndex,
    required this.onTabChanged,
  });

  final int currentIndex;
  final ValueChanged<int> onTabChanged;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Container(
      width: 150,
      decoration: BoxDecoration(
        color: p.bg,
        border: BorderDirectional(end: BorderSide(color: p.border)),
      ),
      child: SafeArea(
        right: false,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              for (final (index, destination) in _destinations.indexed)
                _NavigationItem(
                  destination: destination,
                  selected: currentIndex == index,
                  onTap: () => onTabChanged(index),
                  rail: true,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavigationItem extends StatelessWidget {
  const _NavigationItem({
    required this.destination,
    required this.selected,
    required this.onTap,
    this.rail = false,
  });

  final (String, IconData, IconData) destination;
  final bool selected;
  final VoidCallback onTap;
  final bool rail;

  @override
  Widget build(BuildContext context) {
    final (name, icon, selectedIcon) = destination;
    final p = pal(context);
    final color = selected ? p.accentText : p.textDim;
    const radius = BorderRadius.all(Radius.circular(SGRadius.btn));
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 150);
    final symbol = Icon(selected ? selectedIcon : icon, size: 20, color: color);
    final label = Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: SGText.body(
        rail ? 13 : 11,
        weight: selected ? FontWeight.w800 : FontWeight.w600,
        color: color,
      ),
    );
    final marker = AnimatedContainer(
      duration: duration,
      width: rail ? 3 : 18,
      height: rail ? 18 : 2,
      decoration: BoxDecoration(
        color: selected ? p.accent : Colors.transparent,
        borderRadius: BorderRadius.circular(2),
      ),
    );

    return Semantics(
      button: true,
      selected: selected,
      child: AnimatedContainer(
        duration: duration,
        decoration: BoxDecoration(
          color: selected ? p.chipBg : Colors.transparent,
          borderRadius: radius,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: rail
                  ? Row(
                      spacing: 8,
                      children: [
                        marker,
                        symbol,
                        Flexible(child: label),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 3,
                      children: [marker, symbol, label],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

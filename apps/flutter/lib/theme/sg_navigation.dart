import 'package:flutter/material.dart';

import '../widgets/brand_mark.dart';
import 'sg_tab_underline.dart';
import 'tokens.dart';

const _destinations = ['Workout', 'Plan', 'Progress', 'Profile'];

class SGTabBar extends StatefulWidget {
  const SGTabBar({
    super.key,
    required this.currentIndex,
    required this.onTabChanged,
  });

  final int currentIndex;
  final ValueChanged<int> onTabChanged;

  @override
  State<SGTabBar> createState() => _SGTabBarState();
}

class _SGTabBarState extends State<SGTabBar> {
  final _labels = [for (final _ in _destinations) GlobalKey()];

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Material(
      color: p.bg,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.symmetric(horizontal: 20),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: p.border)),
              ),
              child: SGTabUnderline(
                index: widget.currentIndex,
                labels: _labels,
                color: p.text,
                child: Row(
                  children: [
                    for (final (index, name) in _destinations.indexed)
                      Expanded(
                        child: _NavigationItem(
                          name: name,
                          selected: widget.currentIndex == index,
                          onTap: () => widget.onTabChanged(index),
                          labelKey: _labels[index],
                        ),
                      ),
                  ],
                ),
              ),
            ),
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
    this.footer,
  });

  final int currentIndex;
  final ValueChanged<int> onTabChanged;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Container(
      width: 225,
      decoration: BoxDecoration(
        border: BorderDirectional(end: BorderSide(color: p.border)),
      ),
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 32, 16, 0),
            sliver: SliverList.list(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    spacing: 8,
                    children: [
                      const BrandMark(height: 36),
                      Expanded(
                        child: Text(
                          'Strength Guru',
                          style: SGText.display(18, color: p.text),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 58),
                for (final (index, name) in _destinations.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _NavigationItem(
                      name: name,
                      selected: currentIndex == index,
                      onTap: () => onTabChanged(index),
                      rail: true,
                    ),
                  ),
              ],
            ),
          ),
          if (footer != null)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  child: footer,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NavigationItem extends StatelessWidget {
  const _NavigationItem({
    required this.name,
    required this.selected,
    required this.onTap,
    this.rail = false,
    this.labelKey,
  });

  final String name;
  final bool selected;
  final VoidCallback onTap;
  final bool rail;
  final Key? labelKey;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final label = Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: SGText.body(
        rail ? 17 : 14,
        weight: FontWeight.w700,
        color: selected ? (rail ? p.accentText : p.text) : p.textDim,
      ),
    );
    const radius = BorderRadius.all(Radius.circular(SGRadius.btn));

    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: rail && selected ? p.surface : Colors.transparent,
        borderRadius: rail ? radius : null,
        child: InkWell(
          borderRadius: rail ? radius : null,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 50),
            child: rail
                ? Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: label,
                    ),
                  )
                : Center(
                    heightFactor: 1,
                    child: Padding(
                      key: labelKey,
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      child: FittedBox(fit: BoxFit.scaleDown, child: label),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

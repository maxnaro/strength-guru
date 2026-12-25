import 'package:flutter/material.dart';

import '../providers.dart';
import '../services/workout_layout.dart';
import '../theme/tokens.dart';

class DayControl extends StatelessWidget {
  const DayControl({
    super.key,
    required this.day,
    required this.numWeeks,
    this.deload = false,
    required this.onPrevious,
    required this.onNext,
    required this.onChoose,
  });

  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  static final _arrowStyle = IconButton.styleFrom(
    minimumSize: const Size.square(workoutRowExtent),
  );

  final DayKey day;
  final int numWeeks;
  final bool deload;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onChoose;

  int get _position => day.weekIdx * 7 + day.dayIdx;

  @override
  Widget build(BuildContext context) => Material(
    color: pal(context).bg,
    child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal: workoutInset(MediaQuery.sizeOf(context).width),
      ),
      child: Row(
        children: [
          IconButton(
            style: _arrowStyle,
            tooltip: 'Previous day',
            icon: const Icon(Icons.chevron_left),
            onPressed: _position == 0 ? null : onPrevious,
          ),
          Expanded(child: _chooser(context)),
          IconButton(
            style: _arrowStyle,
            tooltip: 'Next day',
            icon: const Icon(Icons.chevron_right),
            onPressed: _position == numWeeks * 7 - 1 ? null : onNext,
          ),
        ],
      ),
    ),
  );

  Widget _chooser(BuildContext context) {
    final p = pal(context);
    return Semantics(
      container: true,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(SGRadius.btn),
        onTap: onChoose,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: dayControlExtent),
          child: Center(
            heightFactor: 1,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                spacing: 6,
                children: [
                  Text(
                    '${_days[day.dayIdx]} · Week ${day.weekIdx + 1}'
                    '${deload ? ' · Deload' : ''}',
                    style: SGText.body(
                      15,
                      weight: FontWeight.w700,
                      color: p.text,
                    ),
                  ),
                  Icon(Icons.expand_more, size: 16, color: p.textDim),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

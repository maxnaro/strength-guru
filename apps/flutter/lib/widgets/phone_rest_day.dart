import 'package:flutter/material.dart';

import '../db/database.dart';
import '../services/workout_layout.dart';
import '../theme/sg_atoms.dart';
import '../theme/tokens.dart';
import 'history_day_sets.dart';
import 'workout_header.dart';

class PhoneRestDay extends StatelessWidget {
  const PhoneRestDay({
    super.key,
    required this.history,
    required this.onNextTrainingDay,
  });

  final List<SetEntry> history;
  final VoidCallback onNextTrainingDay;

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: CustomScrollView(
      primary: false,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.all(
            workoutInset(MediaQuery.sizeOf(context).width),
          ),
          sliver: history.isEmpty
              ? SliverFillRemaining(hasScrollBody: false, child: _rest(context))
              : SliverToBoxAdapter(
                  child: HistoryDaySets(
                    entries: history,
                    header: _title(context, HistoryDaySets.title),
                  ),
                ),
        ),
      ],
    ),
  );

  Widget _title(BuildContext context, String title) =>
      PhoneTitleRow(title: Text(title, style: PhoneTitleRow.style(context)));

  Widget _rest(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _title(context, 'Rest day'),
      const Spacer(),
      SGButton.soft(
        label: 'Next training day',
        color: pal(context).accent,
        onTap: onNextTrainingDay,
      ),
    ],
  );
}

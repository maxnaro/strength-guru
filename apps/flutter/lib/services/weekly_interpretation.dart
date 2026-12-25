import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import 'api.dart';

typedef WeeklyInterpretationState = ({
  WeekKey? waiting,
  Map<WeekKey, String> answers,
});

final weeklyInterpretationProvider =
    NotifierProvider<WeeklyInterpretation, WeeklyInterpretationState>(
      WeeklyInterpretation.new,
    );

class WeeklyInterpretation extends Notifier<WeeklyInterpretationState> {
  @override
  WeeklyInterpretationState build() => (waiting: null, answers: const {});

  Future<void> request(WeekKey week, String summary) async {
    state = (waiting: week, answers: state.answers);
    try {
      final response = await ref
          .read(apiProvider)
          .json('POST', 'ai/weekly-review', body: {'summary': summary});
      if (!ref.mounted) return;
      state = (
        waiting: null,
        answers: {...state.answers, week: response['interpretation'] as String},
      );
    } finally {
      if (ref.mounted) state = (waiting: null, answers: state.answers);
    }
  }
}

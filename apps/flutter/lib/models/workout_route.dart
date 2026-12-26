import '../providers.dart';

typedef WorkoutSelection = ({String slotId, int? setIndex});

class WorkoutRoute {
  static const _nextSet = 'next';

  const WorkoutRoute(this.uri);

  final Uri uri;

  int get tab => switch (uri.pathSegments.firstOrNull) {
    'plan' || 'plans' => 1,
    'progress' => 2,
    'profile' || 'settings' => 3,
    _ => 0,
  };

  Uri? get retiredDestination => switch (uri.pathSegments.firstOrNull) {
    'today' ||
    'overview' ||
    'history' => Uri(path: '/', query: uri.hasQuery ? uri.query : null),
    _ => null,
  };

  Uri? get reopenDestination =>
      tab == 0 && panel == null && (uri.path == '/' || uri.path == '/log')
      ? session(null)
      : null;

  String? get mesoId => uri.queryParameters['meso'];
  String? get panel => switch (uri.path) {
    '/guide' => 'guide',
    '/swap' => 'swap',
    _ => null,
  };
  String? get panelSlot => panel == null ? null : uri.queryParameters['slot'];

  Uri openPanel(String panel, DayKey day, String slotId) => Uri(
    path: '/$panel',
    queryParameters: {
      ...session(day, slot: set?.slotId, set: set?.setIndex).queryParameters,
      'slot': slotId,
    },
  );

  int? _index(String key, String legacy, int limit) {
    final value = int.tryParse(
      uri.queryParameters[key] ?? uri.queryParameters[legacy] ?? '',
    );
    return value != null && value >= 0 && value < limit ? value : null;
  }

  DayKey? day(String meso, int weeks, DayKey? today) {
    final week = _index('w', 'week', weeks) ?? today?.weekIdx;
    final day = _index('d', 'day', 7) ?? today?.dayIdx;
    return week == null || day == null ? null : DayKey(meso, week, day);
  }

  WorkoutSelection? get set {
    final value =
        uri.queryParameters['set'] ??
        (panel == null ? uri.queryParameters['slot'] : null);
    if (value == null || value.isEmpty) return null;
    final parts = value.split(':');
    if (parts.length > 1 && parts[1] == _nextSet) {
      return (slotId: parts.first, setIndex: null);
    }
    final index = parts.length == 1 ? 0 : int.tryParse(parts[1]);
    if (index == null || index < 0) return null;
    return (slotId: parts.first, setIndex: index);
  }

  static Uri session(DayKey? day, {String? slot, int? set}) => Uri(
    path: '/',
    queryParameters: day == null
        ? null
        : {
            'meso': day.mesoId,
            'w': '${day.weekIdx}',
            'd': '${day.dayIdx}',
            if (slot != null) 'set': '$slot:${set ?? _nextSet}',
          },
  );
}

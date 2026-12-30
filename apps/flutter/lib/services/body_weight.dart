import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import 'api.dart';
import 'body_weight_native.dart'
    if (dart.library.js_interop) 'body_weight_web.dart';

enum WeightUnit {
  kg(1),
  lb(0.45359237);

  const WeightUnit(this.kilogramsPerUnit);

  final double kilogramsPerUnit;
}

String isoDay(DateTime date) => date.toIso8601String().substring(0, 10);

class BodyWeightMeasurement {
  BodyWeightMeasurement({
    required DateTime date,
    required this.value,
    required this.unit,
  }) : date = DateTime(date.year, date.month, date.day);

  final DateTime date;
  final double value;
  final WeightUnit unit;

  double get kilograms => value * unit.kilogramsPerUnit;

  String get amount =>
      '${value == value.truncateToDouble() ? value.toInt() : value} ${unit.name}';

  Map<String, Object> toJson() => {
    'date': isoDay(date),
    'value': value,
    'unit': unit.name,
  };

  static BodyWeightMeasurement? fromJson(Object? json) {
    if (json case {
      'date': final String date,
      'value': final num value,
      'unit': final String unit,
    }) {
      final day = DateTime.tryParse(date);
      final known = WeightUnit.values.asNameMap()[unit];
      if (day == null || known == null) return null;
      return BodyWeightMeasurement(
        date: day,
        value: value.toDouble(),
        unit: known,
      );
    }
    return null;
  }
}

class BodyWeightLog {
  BodyWeightLog({
    this.enabled = false,
    Iterable<BodyWeightMeasurement> measurements = const [],
  }) : measurements = measurements.sortedBy((entry) => entry.date);

  factory BodyWeightLog.fromJson(Object? json) {
    if (json case {
      'enabled': true,
      'measurements': final List<Object?> entries,
    }) {
      return BodyWeightLog(
        enabled: true,
        measurements: entries.map(BodyWeightMeasurement.fromJson).nonNulls,
      );
    }
    return BodyWeightLog();
  }

  final bool enabled;
  final List<BodyWeightMeasurement> measurements;

  Map<String, Object> toJson() => enabled
      ? {
          'enabled': true,
          'measurements': [for (final entry in measurements) entry.toJson()],
        }
      : {};

  BodyWeightLog without(DateTime? date) => BodyWeightLog(
    enabled: enabled,
    measurements: measurements.where((entry) => entry.date != date),
  );

  BodyWeightLog withEntry(BodyWeightMeasurement added) => BodyWeightLog(
    enabled: enabled,
    measurements: [...without(added.date).measurements, added],
  );

  String toCsv() => [
    'date,value,unit',
    for (final entry in measurements)
      '${isoDay(entry.date)},${entry.value},${entry.unit.name}',
    '',
  ].join('\n');
}

class BodyWeightStore {
  const BodyWeightStore({required this.readValue, required this.writeValue});

  final Future<Object?> Function() readValue;
  final Future<void> Function(Map<String, Object>) writeValue;

  Future<BodyWeightLog> read() async =>
      BodyWeightLog.fromJson(await readValue());

  Future<void> write(BodyWeightLog log) => writeValue(log.toJson());
}

final bodyWeightStoreProvider = Provider<BodyWeightStore>((ref) {
  final sync = ref.watch(syncClientProvider);
  if (sync != null) {
    const key = 'body-weight';
    return BodyWeightStore(
      readValue: () => sync.readDraft(key),
      writeValue: (value) => sync.writeDraft(key, value),
    );
  }

  return localBodyWeightStore(ref.watch(accountIdProvider));
});

class BodyWeight extends AsyncNotifier<BodyWeightLog> {
  @override
  Future<BodyWeightLog> build() => ref.watch(bodyWeightStoreProvider).read();

  Future<void> turnOn() =>
      _change((log) => log.enabled ? log : BodyWeightLog(enabled: true));

  Future<void> turnOff() => _change((_) => BodyWeightLog());

  Future<void> save(BodyWeightMeasurement entry, {DateTime? replacing}) =>
      _change((log) => log.without(replacing).withEntry(entry));

  Future<void> delete(DateTime date) => _change((log) => log.without(date));

  Future<void> _change(BodyWeightLog Function(BodyWeightLog) change) async {
    final store = ref.read(bodyWeightStoreProvider);
    final next = change(await store.read());
    await store.write(next);
    state = AsyncData(next);
  }
}

final bodyWeightProvider = AsyncNotifierProvider<BodyWeight, BodyWeightLog>(
  BodyWeight.new,
  retry: (_, _) => null,
);

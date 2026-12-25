import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef ReservedHeightProvider = NotifierProvider<ReservedHeight, double>;

final loggingAreaHeightProvider = ReservedHeightProvider(ReservedHeight.new);
final dayControlHeightProvider = ReservedHeightProvider(ReservedHeight.new);

class ReservedHeight extends Notifier<double> {
  Object? _owner;

  @override
  double build() => 0;

  void reserve(Object owner, double height) {
    if (!ref.mounted) return;
    _owner = owner;
    state = height;
  }

  void release(Object owner) {
    if (ref.mounted && identical(_owner, owner)) state = 0;
  }
}

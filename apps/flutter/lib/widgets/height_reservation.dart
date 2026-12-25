import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/reserved_height.dart';

class HeightReservation extends ConsumerStatefulWidget {
  const HeightReservation({
    super.key,
    required this.provider,
    required this.height,
    required this.child,
  });

  final ReservedHeightProvider provider;
  final double? height;
  final Widget child;

  @override
  ConsumerState<HeightReservation> createState() => _HeightReservationState();
}

class _HeightReservationState extends ConsumerState<HeightReservation> {
  late final ReservedHeight _reserved;

  @override
  void initState() {
    super.initState();
    _reserved = ref.read(widget.provider.notifier);
    _update();
  }

  @override
  void didUpdateWidget(HeightReservation previous) {
    super.didUpdateWidget(previous);
    if (previous.height != widget.height) _update();
  }

  @override
  void dispose() {
    scheduleMicrotask(() => _reserved.release(this));
    super.dispose();
  }

  void _update() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    switch (widget.height) {
      case final height?:
        _reserved.reserve(this, height);
      case null:
        _reserved.release(this);
    }
  });

  @override
  Widget build(BuildContext context) => widget.child;
}

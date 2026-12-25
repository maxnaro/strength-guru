import 'package:flutter/widgets.dart';

class KeyboardBuilder extends StatefulWidget {
  const KeyboardBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, bool keyboardOpen) builder;

  @override
  State<KeyboardBuilder> createState() => _KeyboardBuilderState();
}

class _KeyboardBuilderState extends State<KeyboardBuilder>
    with WidgetsBindingObserver {
  late bool _open;

  bool get _covered => View.of(context).viewInsets.bottom > 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _open = _covered;
  }

  @override
  void didChangeMetrics() {
    if (_open != _covered) setState(() => _open = _covered);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _open);
}

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

bool get usePlatformEditor => Platform.isAndroid || Platform.isIOS;

class PlatformEditor {
  void focus() => _channel?.invokeMethod<void>('focus');

  PlatformEditor({
    required this.onChange,
    required this.onFocus,
    required this.onSubmit,
  });
  final ValueChanged<String> onChange;
  final ValueChanged<bool> onFocus;
  final ValueChanged<String> onSubmit;
  MethodChannel? _channel;
  Map<String, Object> _options = {};

  void _attach(int id) {
    _channel = MethodChannel('sg/editor/$id')
      ..setMethodCallHandler((call) async {
        switch (call.method) {
          case 'change':
            final text = call.arguments as String;
            // Never echo a keystroke back into the editor and reset its selection.
            _options['text'] = text;
            onChange(text);
          case 'focus':
            onFocus(call.arguments as bool);
          case 'submit':
            onSubmit(call.arguments as String);
        }
      });
  }

  Widget build(Map<String, Object> options) {
    if (!mapEquals(_options, options)) {
      final update = {...options};
      if (_options['text'] == options['text']) update.remove('text');
      _channel?.invokeMethod<void>('update', update);
      _options = options;
    }
    const codec = StandardMessageCodec();
    return Platform.isIOS
        ? UiKitView(
            viewType: 'sg/editor',
            creationParams: options,
            creationParamsCodec: codec,
            onPlatformViewCreated: _attach,
          )
        : AndroidView(
            viewType: 'sg/editor',
            creationParams: options,
            creationParamsCodec: codec,
            onPlatformViewCreated: _attach,
          );
  }

  void dispose() => _channel?.setMethodCallHandler(null);
}

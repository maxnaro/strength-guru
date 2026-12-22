import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

const usePlatformEditor = true;

class PlatformEditor {
  void focus() => _element?.focus();

  PlatformEditor({
    required this.onChange,
    required this.onFocus,
    required this.onSubmit,
  });
  final ValueChanged<String> onChange;
  final ValueChanged<bool> onFocus;
  final ValueChanged<String> onSubmit;
  final _listeners = <StreamSubscription<web.Event>>[];
  web.HTMLElement? _element;
  web.ResizeObserver? _autofocusObserver;
  late Map<String, Object> _options;

  String get _text {
    final element = _element!;
    return element.isA<web.HTMLInputElement>()
        ? (element as web.HTMLInputElement).value
        : (element as web.HTMLTextAreaElement).value;
  }

  void attach(Object node) {
    final element = _element = node as web.HTMLElement;
    _update(element);
    _listeners.addAll([
      element.onInput.listen((_) => onChange(_text)),
      element.onFocus.listen((_) => onFocus(true)),
      element.onBlur.listen((_) => onFocus(false)),
      element.onKeyDown.listen((event) {
        if (_options['lines'] == 1 &&
            event.key == 'Enter' &&
            !event.isComposing) {
          element.blur();
          onSubmit(_text);
        }
      }),
    ]);
    if (_options['autofocus'] == true) {
      // Flutter can create the element several frames before attaching it.
      _autofocusObserver = web.ResizeObserver(
        (
              JSArray<web.ResizeObserverEntry> entries,
              web.ResizeObserver observer,
            ) {
              if (!element.isConnected ||
                  element.offsetWidth == 0 ||
                  element.offsetHeight == 0) {
                return;
              }
              observer.disconnect();
              if (_element != element) return;
              element.focus();
              if (_options['selectAll'] == true &&
                  element.isA<web.HTMLInputElement>()) {
                (element as web.HTMLInputElement).select();
              }
            }
            .toJS,
      )..observe(element);
    }
  }

  void _update(web.HTMLElement element) {
    final text = _options['text'] as String;
    if (_text != text) {
      if (element.isA<web.HTMLInputElement>()) {
        (element as web.HTMLInputElement).value = text;
      } else {
        (element as web.HTMLTextAreaElement).value = text;
      }
    }
    final rgb = (_options['color'] as int) & 0xffffff;
    final size = (_options['size'] as double).clamp(16.0, double.infinity);
    element.setAttribute('aria-label', _options['label'] as String);
    element.setAttribute(
      'inputmode',
      _options['decimal'] == true
          ? 'decimal'
          : _options['numeric'] == true
          ? 'numeric'
          : 'text',
    );
    element.style.cssText =
        '''
      width:100%; height:100%; box-sizing:border-box; padding:0; margin:0;
      background:transparent; border:0; outline:none; resize:none;
      font: ${_options['bold'] == true ? 700 : 400} ${size}px/1.3 system-ui;
      color:#${rgb.toRadixString(16).padLeft(6, '0')};
      text-align:${_options['center'] == true ? 'center' : 'start'};
      user-select:text; -webkit-user-select:text; touch-action:auto;
    ''';
  }

  Widget build(Map<String, Object> options) {
    _options = options;
    if (_element != null) _update(_element!);
    return HtmlElementView.fromTagName(
      tagName: options['lines'] == 1 ? 'input' : 'textarea',
      onElementCreated: attach,
    );
  }

  void dispose() {
    _autofocusObserver?.disconnect();
    for (final listener in _listeners) {
      listener.cancel();
    }
    _element = null;
  }
}

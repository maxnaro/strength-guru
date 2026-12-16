@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';

import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/widgets/editor_web.dart';
import 'package:web/web.dart' as web;

void main() {
  test(
    'autofocus waits for a detached input and selects the prefilled value',
    () async {
      final focused = Completer<void>();
      final editor = PlatformEditor(
        onChange: (_) {},
        onFocus: (active) {
          if (active) focused.complete();
        },
        onSubmit: (_) {},
      );
      addTearDown(editor.dispose);
      editor.build({
        'text': '12',
        'lines': 1,
        'label': 'Reps',
        'size': 16.0,
        'color': 0xff000000,
        'autofocus': true,
        'selectAll': true,
      });
      final input = web.HTMLInputElement();
      editor.attach(input);
      final frame = Completer<void>();
      web.window.requestAnimationFrame(((num _) => frame.complete()).toJS);
      await frame.future;
      web.document.body!.append(input);
      addTearDown(() => input.remove());
      await focused.future.timeout(const Duration(seconds: 3));
      expect(input.selectionStart, 0);
      expect(input.selectionEnd, 2);
    },
  );

  test('browser selection survives rebuilds and external changes sync', () {
    String? changed;
    String? submitted;
    final editor = PlatformEditor(
      onChange: (text) => changed = text,
      onFocus: (_) {},
      onSubmit: (text) => submitted = text,
    );
    addTearDown(editor.dispose);
    void rebuild(String text) {
      editor.build({
        'text': text,
        'lines': 1,
        'label': 'Exercise',
        'size': 16.0,
        'color': 0xff000000,
      });
    }

    rebuild('Bench');
    final input = web.HTMLInputElement();
    web.document.body!.append(input);
    addTearDown(() => input.remove());
    editor.attach(input);
    expect(input.value, 'Bench');
    input.focus();
    input.value = 'Bench press';
    input.setSelectionRange(2, 4);
    input.dispatchEvent(web.Event('input'));
    expect(changed, 'Bench press');
    rebuild(changed!);
    expect(input.selectionStart, 2);
    expect(input.selectionEnd, 4);
    input.dispatchEvent(
      web.KeyboardEvent('keydown', web.KeyboardEventInit(key: 'Enter')),
    );
    expect(submitted, changed);
    rebuild('');
    expect(input.value, isEmpty);
  });
}

import 'dart:js_interop';

import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:web/web.dart' as web;

// The workout router owns browser history. Material routes still manage dialogs.
void configureWorkoutLocation() => setUrlStrategy(null);

Uri workoutLocation() => Uri.base;

// History state survives reloads but isn't carried into a shared link.
const _internalEntry = 'strength-guru:navigation';

bool restoredWorkoutLocation() =>
    web.window.history.state.dartify() == _internalEntry;

void writeWorkoutLocation(Uri location, {bool replace = false}) {
  final target = Uri.base.resolveUri(location);
  if (target == Uri.base) return;
  final state = _internalEntry.toJS;
  if (replace) {
    web.window.history.replaceState(state, '', target.toString());
  } else {
    web.window.history.pushState(state, '', target.toString());
  }
}

void Function() watchWorkoutLocation(void Function() changed) {
  final listener = ((web.Event _) => changed()).toJS;
  web.window.addEventListener('popstate', listener);
  return () => web.window.removeEventListener('popstate', listener);
}

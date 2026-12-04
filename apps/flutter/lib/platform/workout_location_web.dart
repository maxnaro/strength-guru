import 'dart:js_interop';

import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:web/web.dart' as web;

// The workout router owns browser history. Material routes still manage dialogs.
void configureWorkoutLocation() => setUrlStrategy(null);

Uri workoutLocation() => Uri.base;

void writeWorkoutLocation(Uri location, {bool replace = false}) {
  final target = Uri.base.resolveUri(location);
  if (target == Uri.base) return;
  if (replace) {
    web.window.history.replaceState(null, '', target.toString());
  } else {
    web.window.history.pushState(null, '', target.toString());
  }
}

void Function() watchWorkoutLocation(void Function() changed) {
  final listener = ((web.Event _) => changed()).toJS;
  web.window.addEventListener('popstate', listener);
  return () => web.window.removeEventListener('popstate', listener);
}

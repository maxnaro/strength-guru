import 'dart:js_interop';

import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:web/web.dart' as web;

// The workout router owns browser history. Material routes still manage dialogs.
void configureWorkoutLocation() => setUrlStrategy(null);

Uri workoutLocation() {
  final current = Uri.base;
  final mount = Uri.parse(web.document.baseURI).path;
  final path = current.path.startsWith(mount)
      ? '/${current.path.substring(mount.length)}'
      : current.path;
  return current.replace(path: path);
}

void writeWorkoutLocation(Uri location, {bool replace = false}) {
  final target = Uri.parse(web.document.baseURI)
      .resolve(location.toString().replaceFirst(RegExp(r'^/'), ''));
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

import 'dart:js_interop';

import 'package:web/web.dart' as web;

@JS('sgSetTheme')
external void _setBrowserTheme(JSString mode);

class AccountBrowser {
  AccountBrowser(void Function({String? signedOut}) changed) {
    _storageListener = ((web.StorageEvent event) {
      if (event.key == null ||
          event.key == 'strength-guru-account-session' ||
          event.key == 'strength-guru-logout-pending') {
        changed();
      }
    }).toJS;
    web.window.addEventListener('storage', _storageListener);
    try {
      _channel = web.BroadcastChannel('strength-guru-account');
      _channel!.onmessage = ((web.MessageEvent event) {
        final data = event.data.dartify();
        final id = data is Map ? data['signedOut'] : null;
        if (id is String) changed(signedOut: id);
      }).toJS;
    } catch (_) {
      // Storage events still communicate account changes between tabs.
    }
  }

  late final JSFunction _storageListener;
  web.BroadcastChannel? _channel;

  String? read(String key) {
    try {
      return web.window.localStorage.getItem(key);
    } catch (_) {
      return null;
    }
  }

  void write(String key, String? value) {
    try {
      if (value == null) {
        web.window.localStorage.removeItem(key);
      } else {
        web.window.localStorage.setItem(key, value);
      }
    } catch (_) {
      // An online session still works when local storage is unavailable.
    }
  }

  void applyTheme(String mode) {
    try {
      _setBrowserTheme(mode.toJS);
    } catch (_) {
      // Theme preference is optional; Flutter still renders the selected theme.
    }
  }

  void notifySignOut(String id) {
    _channel?.postMessage({'signedOut': id}.jsify());
  }

  void navigate(String url) => web.window.location.assign(url);

  void dispose() {
    web.window.removeEventListener('storage', _storageListener);
    _channel?.close();
  }
}

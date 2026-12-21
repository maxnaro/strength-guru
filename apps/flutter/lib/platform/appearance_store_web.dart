import 'package:flutter/material.dart';

import '../theme/appearance_settings.dart';
import 'account_browser.dart';

class AppearanceStore {
  final _browser = AccountBrowser(({String? signedOut}) {});

  SGAppearance get initial => SGAppearance.read(_browser.read);

  Future<SGAppearance?> restore() async => null;

  Future<void> write(SGAppearance value) async {
    value.write(_browser.write);
    for (final brightness in Brightness.values) {
      final palette = value.paletteFor(brightness);
      _browser.write(
        'sg-${brightness.name}-bg',
        accentHex(palette.bg).toLowerCase(),
      );
      _browser.write(
        'sg-${brightness.name}-text',
        accentHex(palette.text).toLowerCase(),
      );
    }
    _browser.applyTheme(value.browserMode);
  }

  void dispose() => _browser.dispose();
}

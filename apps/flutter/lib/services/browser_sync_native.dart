import 'package:strength_guru_core/sync/client.dart';

import '../db/database.dart';
import 'browser_sync.dart';

BrowserSync openBrowserSync(
  AppDatabase db,
  ApiClient api,
  void Function() invalidated,
) => throw UnsupportedError('Browser sync is only available on the web.');

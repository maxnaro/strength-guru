import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:strength_guru_core/sync/client.dart';

final apiOrigin = Uri.base.hasAuthority
    ? Uri.base
    : Uri.parse(
        const String.fromEnvironment(
          'SERVER_URL',
          defaultValue: 'http://localhost:8080',
        ),
      );

final accountIdProvider = Provider<String?>((ref) => null);
final accountOwnerProvider = Provider<bool>((_) => false);

final apiProvider = Provider<ApiClient>((ref) {
  final api = ApiClient(apiOrigin);
  ref.onDispose(api.close);
  return api;
});

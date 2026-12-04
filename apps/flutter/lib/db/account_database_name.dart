import 'dart:convert';

String accountDatabaseName(String accountId) =>
    'strength_guru_account_${base64Url.encode(utf8.encode(accountId))}';

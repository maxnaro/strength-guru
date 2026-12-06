class AccountBrowser {
  AccountBrowser(void Function({String? signedOut}) changed);

  String? read(String key) => null;
  void write(String key, String? value) {}
  void applyTheme(String mode) {}
  void notifySignOut(String id) {}
  void navigate(String url) {}
  void dispose() {}
}

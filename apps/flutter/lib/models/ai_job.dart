import 'meso_import_data.dart';

enum AiJobKind {
  generate('New plan', 'Plan ready', 'Plan generation failed'),
  csv('CSV import', 'Import ready', 'CSV import failed'),
  fix('Plan fixes', 'Plan fixes ready', 'Plan fixes failed'),
  revision('Plan changes', 'Changes ready', 'Plan changes failed');

  const AiJobKind(this.title, this.ready, this.failed);

  final String title;
  final String ready;
  final String failed;

  static AiJobKind? named(Object? name) =>
      values.where((kind) => kind.name == name).firstOrNull;
}

class JobView {
  JobView({this.onProgress, this.onReasoning});

  final void Function(int, int)? onProgress;
  final void Function(String)? onReasoning;
  String? workflow;
  bool _closed = false;

  bool get closed => _closed;

  void close() => _closed = true;
}

class JobLeft implements Exception {
  const JobLeft();
}

typedef SavedRevision = ({
  MesoImportData original,
  List<String> requests,
  MesoImportData? proposal,
  String request,
});

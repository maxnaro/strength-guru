import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' show ClientException;
import 'package:uuid/uuid.dart';
import 'package:strength_guru_core/services/llm_service.dart' as core;

import '../models/ai_job.dart';
import '../models/meso_import_data.dart';
import '../models/plan_advisory.dart';

import 'package:strength_guru_core/sync/client.dart';
import 'package:strength_guru_core/sync/protocol.dart';

import 'browser_sync.dart';

export '../models/ai_job.dart';
export 'package:strength_guru_core/services/llm_service.dart' show LlmException;

class LlmService {
  static const defaultUrl = '/api/v1';
  LlmService(this._api, this._drafts);

  final ApiClient _api;
  final BrowserSync? _drafts;
  final _workflows = Expando<String>();
  final _retryJobs = <String, String>{};
  final _views = <JobView>{};
  void Function()? onTracked;

  bool get runsInBackground => _drafts != null;

  bool isWatched(String workflow) {
    _views.removeWhere((view) => view.closed);
    return _views.any((view) => view.workflow == workflow);
  }

  static List<Map<String, dynamic>> splitJsonObjects(String text) =>
      core.LlmService.splitJsonObjects(text);
  static MesoImportData mergeFixedDaysForTest(
    MesoImportData original,
    MesoImportData fixed,
  ) => core.LlmService.mergeFixedDaysForTest(original, fixed);

  Future<MesoImportData> interpretPlan(
    String csvContent, {
    String? apiUrl,
    JobView? view,
  }) => _start(AiJobKind.csv, {'csv': csvContent}, view: view);
  Future<MesoImportData> interpretDescription(
    String description,
    int numWeeks, {
    required String apiUrl,
    String experienceLevel = 'intermediate',
    String goal = 'mix',
    int? trainingDays,
    String sportContext = '',
    List<({String name, String group})> exerciseLibrary = const [],
    MesoImportData? priorMeso,
    String basisMode = 'inspiration',
    JobView? view,
  }) => _start(AiJobKind.generate, {
    'description': description,
    'numWeeks': numWeeks,
    'experienceLevel': experienceLevel,
    'goal': goal,
    'trainingDays': trainingDays,
    'sportContext': sportContext,
    'exerciseLibrary': [
      for (final e in exerciseLibrary) {'name': e.name, 'group': e.group},
    ],
    'priorMeso': priorMeso?.toJson(),
    'basisMode': basisMode,
  }, view: view);
  Future<MesoImportData> fixPlanAdvisories(
    MesoImportData data,
    List<PlanAdvisory> advisories, {
    required String apiUrl,
    String experienceLevel = 'intermediate',
    String goal = 'mix',
    String sportContext = '',
    String description = '',
    String? revisionRequest,
    List<({String name, String group})> exerciseLibrary = const [],
    SavedRevision? revision,
    MesoImportData? revisedDraft,
    String? replaces,
    JobView? view,
  }) => _start(
    revisionRequest == null ? AiJobKind.fix : AiJobKind.revision,
    {
      'data': {
        ...data.toJson(),
        if (revisionRequest != null) 'skippedDayLabels': data.skippedDayLabels,
      },
      'revisionRequest': ?revisionRequest,
      'advisories': [
        for (final a in advisories)
          {'severity': a.severity.name, 'scope': a.scope, 'message': a.message},
      ],
      'experienceLevel': experienceLevel,
      'goal': goal,
      'sportContext': sportContext,
      'description': description,
      'exerciseLibrary': [
        for (final e in exerciseLibrary) {'name': e.name, 'group': e.group},
      ],
    },
    view: view,
    replaces: replaces,
    revision: revision == null
        ? null
        : {
            'parent': revisedDraft == null ? null : _workflows[revisedDraft],
            'original': _encodePlan(revision.original),
            'requests': revision.requests,
            'proposal': switch (revision.proposal) {
              final proposal? => _encodePlan(proposal),
              null => null,
            },
            'request': revision.request,
          },
  );

  Future<MesoImportData> _start(
    AiJobKind kind,
    Map<String, dynamic> input, {
    JobView? view,
    Map<String, dynamic>? revision,
    String? replaces,
  }) async {
    final drafts = _drafts;
    final serverKind = kind == AiJobKind.revision ? 'fix' : kind.name;
    if (drafts == null) {
      final job = await _api.json(
        'POST',
        'jobs',
        body: {'kind': serverKind, 'input': input},
      );
      return resumeJob(job['id'] as String, view);
    }
    final encodedInput = jsonEncode(input);
    final signature = jsonEncode([serverKind, drafts.epoch, encodedInput]);
    var id = _retryJobs[signature];
    if (id == null) {
      for (final row in await drafts.listDrafts('request:')) {
        final request = row['value'];
        if (request is Map<String, dynamic> &&
            request['kind'] == serverKind &&
            request['epoch'] == drafts.epoch &&
            jsonEncode(request['input']) == encodedInput) {
          id = request['id'] as String;
          break;
        }
      }
    }
    final isNew = id == null;
    id ??= const Uuid().v4();
    if (view != null) _watch(view, id);
    await drafts.writeDraft('track:$id', {
      'kind': kind.name,
      'input': input,
      'notify': true,
      'revision': ?revision,
    });
    if (isNew) {
      await drafts.writeDraft('request:$id', {
        'id': id,
        'epoch': drafts.epoch,
        'kind': serverKind,
        'input': input,
      });
    }
    if (revision?['parent'] case final String parent) {
      await drafts.writeDraft('review:$parent', revision!['original']);
    }
    if (replaces != null && replaces != id) await discardWorkflow(replaces);
    _retryJobs[signature] = id;
    onTracked?.call();
    try {
      final plan = await resumeWorkflow(id, view);
      _retryJobs.remove(signature);
      return plan;
    } on core.LlmException {
      _retryJobs.remove(signature);
      rethrow;
    }
  }

  void _watch(JobView view, String workflow) {
    view.workflow = workflow;
    _views.add(view);
  }

  Future<MesoImportData> resumeWorkflow(
    String workflowId, [
    JobView? view,
  ]) async {
    if (view != null) _watch(view, workflowId);
    try {
      final plan = await _loadWorkflow(workflowId, view);
      _workflows[plan] = workflowId;
      await _markSeen(workflowId, view);
      return plan;
    } on core.LlmException {
      await _markSeen(workflowId, view);
      rethrow;
    } on ProtocolException catch (error) {
      if (isFinalJobError(error)) await _markSeen(workflowId, view);
      rethrow;
    }
  }

  Future<MesoImportData> _loadWorkflow(String id, JobView? view) async {
    final drafts = _drafts!;
    final review = await drafts.readDraft('review:$id');
    if (review is Map<String, dynamic>) return _decodePlan(review);
    return resumeJob(await drafts.submitJob(id), view);
  }

  Future<void> _markSeen(String id, JobView? view) async {
    if (view != null && !view.closed) await silence(id);
  }

  Future<bool> silence(String id) async {
    final track = await _drafts!.readDraft('track:$id');
    if (track is! Map<String, dynamic> || track['notify'] != true) return false;
    await _drafts.writeDraft('track:$id', {...track, 'notify': false});
    return true;
  }

  Future<MesoImportData> retryWorkflow(
    String id,
    JobView view, {
    required bool restart,
  }) async {
    final track = restart ? await _drafts!.readDraft('track:$id') : null;
    final kind = track is Map<String, dynamic>
        ? AiJobKind.named(track['kind'])
        : null;
    if (kind == null) return resumeWorkflow(id, view);
    _retryJobs.removeWhere((_, workflow) => workflow == id);
    return _start(
      kind,
      Map<String, dynamic>.from(track['input'] as Map),
      view: view,
      replaces: id,
    );
  }

  Future<SavedRevision?> savedRevision(String id) async {
    final track = await _drafts!.readDraft('track:$id');
    final saved = track is Map<String, dynamic> ? track['revision'] : null;
    if (saved is! Map<String, dynamic>) return null;
    final original = _decodePlan(saved['original'] as Map<String, dynamic>);
    if (saved['parent'] case final String parent) _workflows[original] = parent;
    return (
      original: original,
      requests: (saved['requests'] as List).cast<String>(),
      proposal: switch (saved['proposal']) {
        final Map<String, dynamic> plan => _decodePlan(plan),
        _ => null,
      },
      request: saved['request'] as String,
    );
  }

  Future<void> acceptRevision(
    MesoImportData original,
    MesoImportData revised,
  ) async {
    final id = _workflows[original];
    if (id == null) return;
    await _drafts!.writeDraft('review:$id', _encodePlan(revised));
    _workflows[revised] = id;
  }

  Future<void> completeImport(MesoImportData plan) async {
    final id = _workflows[plan];
    if (id != null) await clearWorkflow(id);
  }

  Future<void> discardWorkflow(String id) async {
    final job = await _drafts!.readDraft('active:$id');
    await clearWorkflow(id);
    if (job is! String) return;
    try {
      await _api.request('DELETE', 'jobs/$job');
    } catch (_) {}
  }

  Future<void> clearWorkflow(String id) async {
    await Future.wait([
      for (final prefix in ['track', 'request', 'active', 'review'])
        _drafts!.writeDraft('$prefix:$id', null),
    ]);
    _retryJobs.removeWhere((_, workflow) => workflow == id);
  }

  static bool isFinalJobError(ProtocolException error) => const {
    'ai_unavailable',
    'dataset_changed',
    'invalid_job',
    'job_id_reused',
    'not_found',
  }.contains(error.code);

  Future<MesoImportData> resumeJob(String id, [JobView? view]) async {
    String? lastStatus;
    while (true) {
      if (view?.closed ?? false) throw const JobLeft();
      final Map<String, dynamic> job;
      try {
        job = await _api.json('GET', 'jobs/$id');
      } on ClientException {
        await Future<void>.delayed(const Duration(seconds: 2));
        continue;
      } on TimeoutException {
        continue;
      }
      if (view?.closed ?? false) throw const JobLeft();
      final status = job['progress'] as String;
      if (status != lastStatus) {
        view?.onReasoning?.call('$status\n');
        final match = RegExp(r'(\d+)/(\d+)').firstMatch(status);
        if (match != null) {
          view?.onProgress?.call(int.parse(match[1]!), int.parse(match[2]!));
        }
        lastStatus = status;
      }
      if (job['state'] == 'complete') {
        if (isFromAnotherDataset(job)) {
          throw core.LlmException(
            'This job belongs to a previous training dataset.',
          );
        }
        return _decodePlan(Map<String, dynamic>.from(job['result'] as Map));
      }
      if (job['state'] == 'failed' || job['state'] == 'cancelled') {
        throw core.LlmException(job['error'] as String? ?? 'AI job cancelled.');
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
  }

  bool isFromAnotherDataset(Map<String, dynamic> job) =>
      _drafts != null &&
      job['dataset_epoch'] != null &&
      job['dataset_epoch'] != _drafts.epoch;

  Map<String, dynamic> _encodePlan(MesoImportData plan) => {
    ...plan.toJson(),
    'skippedDayLabels': plan.skippedDayLabels,
    'advisories': [
      for (final a in plan.advisories)
        {
          'severity': a.severity.name,
          'scope': a.scope,
          'message': a.message,
          'source': a.source,
        },
    ],
  };

  MesoImportData _decodePlan(Map<String, dynamic> raw) {
    final plan = MesoImportData.fromJson(raw);
    plan.advisories.addAll(
      (raw['advisories'] as List? ?? []).map(
        (v) => PlanAdvisory(
          severity: AdvisorySeverity.values.byName(v['severity'] as String),
          scope: v['scope'] as String,
          message: v['message'] as String,
          source: v['source'] as String?,
        ),
      ),
    );
    return plan;
  }
}

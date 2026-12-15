import 'dart:async';
import 'dart:convert';

import 'package:uuid/uuid.dart';
import 'package:strength_guru_core/services/llm_service.dart' as core;

import '../models/meso_import_data.dart';
import '../models/plan_advisory.dart';

import 'package:strength_guru_core/sync/client.dart';

import 'browser_sync.dart';

export 'package:strength_guru_core/services/llm_service.dart' show LlmException;

class LlmService {
  static const defaultUrl = '/api/v1';
  LlmService(this._api, this._drafts);

  final ApiClient _api;
  final BrowserSync? _drafts;
  final _workflows = Expando<String>();
  final _retryJobs = <String, String>{};
  static List<Map<String, dynamic>> splitJsonObjects(String text) =>
      core.LlmService.splitJsonObjects(text);
  static MesoImportData mergeFixedDaysForTest(
    MesoImportData original,
    MesoImportData fixed,
  ) => core.LlmService.mergeFixedDaysForTest(original, fixed);

  Future<MesoImportData> interpretPlan(
    String csvContent, {
    String? apiUrl,
    void Function(int, int)? onProgress,
  }) => _start('csv', {'csv': csvContent}, onProgress: onProgress);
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
    void Function(int, int)? onProgress,
    void Function(String)? onReasoning,
  }) => _start(
    'generate',
    {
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
    },
    onProgress: onProgress,
    onReasoning: onReasoning,
  );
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
    void Function(String)? onReasoning,
  }) => _start(
    'fix',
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
    onReasoning: onReasoning,
    previewOnly: revisionRequest != null,
  );

  Future<MesoImportData> _start(
    String kind,
    Map<String, dynamic> input, {
    void Function(int, int)? onProgress,
    void Function(String)? onReasoning,
    bool previewOnly = false,
  }) async {
    final drafts = _drafts;
    if (drafts == null || previewOnly) {
      final job = await _api.json(
        'POST',
        'jobs',
        body: {
          'kind': kind,
          'input': input,
          if (drafts != null) 'epoch': drafts.epoch,
        },
      );
      return resumeJob(
        job['id'] as String,
        onProgress: onProgress,
        onReasoning: onReasoning,
      );
    }
    final encodedInput = jsonEncode(input);
    final signature = jsonEncode([kind, drafts.epoch, encodedInput]);
    var id = _retryJobs[signature];
    if (id == null) {
      for (final row in await drafts.listDrafts('request:')) {
        final request = row['value'];
        if (request is Map<String, dynamic> &&
            request['kind'] == kind &&
            request['epoch'] == drafts.epoch &&
            jsonEncode(request['input']) == encodedInput) {
          id = request['id'] as String;
          break;
        }
      }
    }
    if (id == null) {
      id = const Uuid().v4();
      await drafts.writeDraft('request:$id', {
        'id': id,
        'epoch': drafts.epoch,
        'kind': kind,
        'input': input,
      });
    }
    _retryJobs[signature] = id;
    try {
      final plan = await resumeWorkflow(
        id,
        onProgress: onProgress,
        onReasoning: onReasoning,
      );
      _retryJobs.remove(signature);
      return plan;
    } on core.LlmException {
      _retryJobs.remove(signature);
      rethrow;
    }
  }

  Future<MesoImportData> resumeWorkflow(
    String workflowId, {
    void Function(int, int)? onProgress,
    void Function(String)? onReasoning,
  }) async {
    final drafts = _drafts!;
    final review = await drafts.readDraft('review:$workflowId');
    final MesoImportData plan;
    if (review is Map<String, dynamic>) {
      plan = _decodePlan(review);
    } else {
      final jobId = await drafts.submitJob(workflowId);
      plan = await resumeJob(
        jobId,
        onProgress: onProgress,
        onReasoning: onReasoning,
      );
    }
    _workflows[plan] = workflowId;
    return plan;
  }

  Future<void> acceptRevision(
    MesoImportData original,
    MesoImportData revised,
  ) async {
    final id = _workflows[original];
    if (id == null) return;
    await _drafts!.writeDraft('review:$id', {
      ...revised.toJson(),
      'skippedDayLabels': revised.skippedDayLabels,
      'advisories': [
        for (final a in revised.advisories)
          {
            'severity': a.severity.name,
            'scope': a.scope,
            'message': a.message,
            'source': a.source,
          },
      ],
    });
    _workflows[revised] = id;
  }

  Future<void> completeImport(MesoImportData plan) async {
    final id = _workflows[plan];
    if (id != null) await clearWorkflow(id);
  }

  Future<void> clearWorkflow(String id) async {
    await Future.wait([
      for (final prefix in ['request', 'active', 'review'])
        _drafts!.writeDraft('$prefix:$id', null),
    ]);
    _retryJobs.removeWhere((_, workflow) => workflow == id);
  }

  Future<MesoImportData> resumeJob(
    String id, {
    void Function(int, int)? onProgress,
    void Function(String)? onReasoning,
  }) async {
    String? lastStatus;
    while (true) {
      final job = await _api.json('GET', 'jobs/$id');
      final status = job['progress'] as String;
      if (status != lastStatus) {
        onReasoning?.call('$status\n');
        final match = RegExp(r'(\d+)/(\d+)').firstMatch(status);
        if (match != null) {
          onProgress?.call(int.parse(match[1]!), int.parse(match[2]!));
        }
        lastStatus = status;
      }
      if (job['state'] == 'complete') {
        if (_drafts != null &&
            job['dataset_epoch'] != null &&
            job['dataset_epoch'] != _drafts.epoch) {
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

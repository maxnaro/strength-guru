import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/models/meso_import_data.dart';
import 'package:strength_guru/services/ai_job_monitor.dart';
import 'package:strength_guru/services/llm_service.dart';
import 'package:strength_guru_core/sync/protocol.dart';

import 'ai_job_fakes.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late FakeDrafts drafts;
  late LlmService llm;
  late AiJobMonitor monitor;
  late List<AiJobOutcome> finished;

  setUp(() {
    drafts = FakeDrafts();
    llm = LlmService(drafts.api, drafts);
    finished = [];
    monitor = AiJobMonitor(drafts.api, drafts, llm, finished.add);
  });
  tearDown(() => monitor.close());

  Future<String> leaveJob() async {
    final view = JobView();
    final job = llm.interpretPlan('Squat,3x8', view: view);
    final left = expectLater(job, throwsA(isA<JobLeft>()));
    while (drafts.submitted == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    view.close();
    await left;
    return view.workflow!;
  }

  test(
    'announces a job that finishes after its screen is left, once',
    () async {
      final workflow = await leaveJob();
      await monitor.poll();
      expect(finished, isEmpty);
      drafts.complete('job-1');
      await monitor.poll();
      await monitor.poll();
      expect(finished, [
        (workflow: workflow, kind: AiJobKind.csv, failed: false),
      ]);
    },
  );

  test('stays quiet about a job that someone is watching', () async {
    final workflow = await leaveJob();
    drafts.complete('job-1');
    final view = JobView();
    await llm.resumeWorkflow(workflow, view);
    await monitor.poll();
    view.close();
    await monitor.poll();
    expect(finished, isEmpty);
  });

  test('ignores jobs saved before announcements existed', () async {
    drafts.values['active:old'] = 'old-job';
    drafts.complete('old-job');
    await monitor.poll();
    expect(finished, isEmpty);
  });

  test('waits for the connection to return', () async {
    await leaveJob();
    drafts
      ..complete('job-1')
      ..offline = true;
    await monitor.poll();
    expect(finished, isEmpty);
    drafts.offline = false;
    await monitor.poll();
    expect(finished, hasLength(1));
  });

  test('announces a request the server refuses', () async {
    drafts.submitError = const ProtocolException(
      'ai_unavailable',
      'No AI',
      503,
    );
    drafts.values['track:refused'] = {'kind': 'generate', 'notify': true};
    await monitor.poll();
    expect(finished.single.failed, isTrue);
  });

  test('waits until the app is visible', () async {
    addTearDown(
      () => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
    );
    await leaveJob();
    drafts.complete('job-1');
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
    ]) {
      binding.handleAppLifecycleStateChanged(state);
    }
    await monitor.poll();
    expect(finished, isEmpty);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await monitor.poll();
    expect(finished, hasLength(1));
  });

  test('does not bring back a job cleared during a check', () async {
    final workflow = await leaveJob();
    drafts.complete('job-1');
    final check = monitor.poll();
    await llm.clearWorkflow(workflow);
    await check;
    expect(finished, isEmpty);
    expect(drafts.values, isEmpty);
  });

  test('restarting a failed job submits its input again', () async {
    final workflow = await leaveJob();
    drafts.fail('job-1');
    final view = JobView();
    await expectLater(
      llm.resumeWorkflow(workflow, view),
      throwsA(isA<LlmException>()),
    );
    final retry = JobView();
    final restarted = llm.retryWorkflow(workflow, retry, restart: true);
    while (drafts.submitted == 1) {
      await Future<void>.delayed(Duration.zero);
    }
    drafts.complete('job-2');
    expect((await restarted).name, 'Finished plan');
    expect(retry.workflow, isNot(workflow));
    expect(drafts.values.keys, isNot(contains('track:$workflow')));
  });

  test('a revision keeps its draft, requests and earlier proposal', () async {
    final view = JobView();
    final original = MesoImportData.fromJson(planJson('Draft'));
    final job = llm.fixPlanAdvisories(
      original,
      const [],
      apiUrl: '',
      revisionRequest: 'Fewer sets',
      revision: (
        original: original,
        requests: ['Use leg press'],
        proposal: MesoImportData.fromJson(planJson('Draft', 'Leg Press')),
        request: 'Fewer sets',
      ),
      view: view,
    );
    final left = expectLater(job, throwsA(isA<JobLeft>()));
    while (drafts.submitted == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    view.close();
    await left;
    final saved = (await llm.savedRevision(view.workflow!))!;
    expect(saved.original.name, 'Draft');
    expect(saved.requests, ['Use leg press']);
    expect(saved.proposal!.days.single.exercises.single.name, 'Leg Press');
    expect(saved.request, 'Fewer sets');
  });
}

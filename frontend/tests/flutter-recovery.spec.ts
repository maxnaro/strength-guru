import { expect } from '@playwright/test';
import { test } from './fixtures';

test.skip(!process.env.STAGING_FLUTTER_WEB_ROOT, 'Set the staged Flutter web root to test archive recovery.');

test('recovers archived job IDs once in the signed-in account', async ({ page, context }) => {
  const session = await (await context.request.get('/api/v1/auth/session')).json();
  await page.route('**/archive-recovery-probe', route => route.fulfill({
    contentType: 'text/html',
    body: '<script src="/replica-bridge.js"></script>',
  }));
  await page.goto('/archive-recovery-probe');
  const results = await page.evaluate(async session => {
    const { StrengthGuruReplica: replica } = window as unknown as {
      StrengthGuruReplica: {
        open(
          id: string,
          changed: () => void,
          invalidated: () => void,
        ): {
          readDraft(key: string): Promise<string>;
          writeDraft(key: string, value: string | null): Promise<void>;
          recoverArchivedJobs(ids: string): Promise<number>;
          close(): void;
        };
      };
    };
    const select = (id = session.accountId) => {
      localStorage.setItem('strength-guru-account-session', JSON.stringify({
        session: { ...session, accountId: id },
        verifiedAt: Date.now(),
      }));
      return replica.open(id, () => {}, () => {});
    };
    const account = select();
    const ids = JSON.stringify(['saved-job', 'saved-job', 'existing-request']);
    const request = JSON.stringify({ id: 'existing-request', input: { days: 4 } });
    await account.writeDraft('request:existing-request', request);
    const adopted = await Promise.all([account.recoverArchivedJobs(ids), account.recoverArchivedJobs(ids)]);
    const active = await account.readDraft('active:saved-job');
    const keptRequest = await account.readDraft('request:existing-request');
    const duplicateActive = await account.readDraft('active:existing-request');
    await account.writeDraft('active:saved-job', null);
    const adoptedAgain = await account.recoverArchivedJobs(ids);
    const retainedDeletion = await account.readDraft('active:saved-job');
    account.close();
    const otherAccount = select('separate-account');
    const recoveredInOtherAccount = await otherAccount.recoverArchivedJobs(JSON.stringify(['saved-job']));
    otherAccount.close();
    return { adopted, active, keptRequest, duplicateActive, adoptedAgain, retainedDeletion, recoveredInOtherAccount };
  }, session);
  expect(results).toEqual({
    adopted: [1, 0],
    active: '"saved-job"',
    keptRequest: '{"id":"existing-request","input":{"days":4}}',
    duplicateActive: 'null',
    adoptedAgain: 0,
    retainedDeletion: 'null',
    recoveredInOtherAccount: 1,
  });
});

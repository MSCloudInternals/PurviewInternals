const fs = require('node:fs/promises');
const os = require('node:os');
const path = require('node:path');
const { chromium, expect, test } = require('playwright/test');
const { launchCaptureProfile } = require('../../build/capture-purview-browser-endpoints');

const diagnostic = 'PURVIEW_CAPTURE_PROFILE_LOCK: Chromium could not acquire the capture profile lock. Close the browser using the user data directory and retry, or use another dedicated capture profile. Leave lock files in place.';
const lockSummary = 'browserType.launchPersistentContext: Failed to create a ProcessSingleton for your profile directory. This usually means that the profile is already in use by another instance of Chromium.';

function failingLauncher(error) {
  return {
    async launchPersistentContext() {
      throw error;
    },
  };
}

test('reports a fixed diagnostic for an explicit singleton lock failure', async () => {
  const original = new Error(lockSummary + '\r\nBrowser logs: /synthetic/profile --marker=private-value');
  const error = await launchCaptureProfile(failingLauncher(original), '/synthetic/profile', {}).catch(error => error);
  expect(error.message).toBe(diagnostic);
  expect(error.stack).not.toContain('private-value');
  expect(error.cause).toBeUndefined();
});

test('preserves the original error for other launch failures', async () => {
  for (const summary of [
    "browserType.launchPersistentContext: Executable doesn't exist",
    'browserType.launchPersistentContext: Permission denied',
    'browserType.launchPersistentContext: Target page, context or browser has been closed',
    'browserType.launchPersistentContext: Timeout 10000ms exceeded',
    'browserType.launchPersistentContext: Opening in existing browser session. This usually means that the profile is already in use by another instance of Chromium.',
    'browserType.launchPersistentContext: Failed to launch Chromium\nCall log: --marker="' + lockSummary + '"',
  ]) {
    const original = new Error(summary);
    await expect(launchCaptureProfile(failingLauncher(original), '/synthetic/profile', {})).rejects.toBe(original);
  }
});

test('reports a lock while a neutral Chromium profile is open', async () => {
  test.skip(process.env.PURVIEW_CAPTURE_PROFILE_LOCK_SMOKE !== '1', 'Requires an opt-in local Chromium installation');
  const userDataDir = await fs.mkdtemp(path.join(os.tmpdir(), 'purview-profile-lock-'));
  const options = { channel: 'chromium', headless: true, timeout: 10000 };
  let owner;
  let contender;
  try {
    owner = await launchCaptureProfile(chromium, userDataDir, options).catch(() => {
      throw new Error('Could not launch the first local Chromium instance for the smoke test.');
    });
    let reportedLock = false;
    try {
      contender = await launchCaptureProfile(chromium, userDataDir, options);
    } catch (error) {
      reportedLock = error.message === diagnostic;
    }
    expect(reportedLock).toBe(true);
    expect(owner.pages()[0].url()).toBe('about:blank');
    await owner.close();
    contender = await launchCaptureProfile(chromium, userDataDir, options).catch(() => {
      throw new Error('Could not reopen the disposable profile after Chromium closed.');
    });
  } finally {
    try {
      await contender?.close();
    } finally {
      try {
        await owner?.close();
      } finally {
        await fs.rm(userDataDir, { recursive: true, force: true });
      }
    }
  }
});

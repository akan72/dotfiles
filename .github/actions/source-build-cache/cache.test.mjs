import assert from 'node:assert/strict';
import test from 'node:test';
import { runCache } from './cache.mjs';

const key = 'dotfiles-src-v1-macos-26-ARM64-20261217.001-' + 'a'.repeat(64);
const paths = ['/home/test/.local/share/dotfiles-src', '/home/test/.local/state/dotfiles-security/sources'];

test('a miss is followed by a save and an exact restore', async () => {
  let saved;
  const toolkit = {
    restoreCache(...args) {
      assert.deepEqual(args, [paths, key]);
      return saved;
    },
    saveCache(...args) {
      assert.deepEqual(args, [paths, key]);
      saved = args[1];
      return 1;
    },
  };
  assert.equal(await runCache(toolkit, '/home/test', 'restore', key), false);
  await runCache(toolkit, '/home/test', 'save', key);
  assert.equal(await runCache(toolkit, '/home/test', 'restore', key), true);
});

test('refuses invalid inputs and stale keys', async () => {
  await assert.rejects(runCache({}, '/', 'restore', 'dotfiles-src-v1-'), /fingerprint/);
  await assert.rejects(runCache({}, '/', 'erase', key), /operation/);
  const stale = { restoreCache: () => key + '-old' };
  await assert.rejects(runCache(stale, '/', 'restore', key), /Unexpected/);
});

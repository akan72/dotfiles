import { join } from 'node:path';

export async function runCache(toolkit, home, operation, key) {
  if (!/^dotfiles-src-v1-[A-Za-z0-9._-]+-[a-f0-9]{64}$/.test(key)) {
    throw new Error('Missing or invalid source fingerprint');
  }
  // No user-provided paths, glob patterns or fallback keys. Other dotfiles
  // state (especially login data) must never be included in the archive.
  const paths = [
    join(home, '.local/share/dotfiles-src'),
    join(home, '.local/state/dotfiles-security/sources'),
  ];
  if (operation === 'restore') {
    const restored = await toolkit.restoreCache(paths, key);
    if (restored !== undefined && restored !== key) throw new Error('Unexpected cache key');
    return restored === key;
  }
  if (operation !== 'save') throw new Error('Unknown cache operation');
  const id = await toolkit.saveCache(paths, key);
  if (id < 0) console.warn('::warning::Source builds were not saved');
}

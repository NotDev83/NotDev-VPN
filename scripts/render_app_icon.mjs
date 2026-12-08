// Compatibility entry point for older local build commands.
// All icon outputs are generated from the two current JPG sources by Pillow.
import { spawnSync } from 'node:child_process';
import { resolve } from 'node:path';

const root = resolve(import.meta.dirname, '..');
const result = spawnSync('python', [resolve(root, 'scripts/generate_app_icons.py')], {
  cwd: root,
  stdio: 'inherit',
  shell: process.platform === 'win32',
});
if (result.error) throw result.error;
if (result.status !== 0) process.exit(result.status ?? 1);

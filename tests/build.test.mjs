import { test } from 'node:test';
import { strict as assert } from 'node:assert';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { readFile, mkdtemp, cp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';

const run = promisify(execFile);

test('build stamps the release version and creates the served page', async () => {
  const temp = await mkdtemp(join(tmpdir(), 'nginx-ec2-'));
  try {
    await cp(resolve(import.meta.dirname, '../src'), join(temp, 'src'), { recursive: true });
    await cp(resolve(import.meta.dirname, '../scripts'), join(temp, 'scripts'), { recursive: true });
    await run(process.execPath, [join(temp, 'scripts/build.mjs')], {
      env: { ...process.env, APP_VERSION: 'test-123' }
    });
    const html = await readFile(join(temp, 'dist/index.html'), 'utf8');
    const version = JSON.parse(await readFile(join(temp, 'dist/version.json'), 'utf8'));
    assert.match(html, /test-123/);
    assert.doesNotMatch(html, /__BUILD_VERSION__/);
    assert.equal(version.version, 'test-123');
  } finally {
    await rm(temp, { recursive: true, force: true });
  }
});

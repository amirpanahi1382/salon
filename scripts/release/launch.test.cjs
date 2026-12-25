const { test } = require('node:test');
const assert = require('node:assert/strict');
const { mkdtempSync, writeFileSync, rmSync } = require('node:fs');
const { tmpdir } = require('node:os');
const { join, resolve } = require('node:path');
const { spawnSync } = require('node:child_process');
for (const [label, mode, values] of [
  ['unknown service', 'worker', {}],
  ['receipt deletion', 'maintenance', { ACTIVATION_RECEIPT_AUTOMATIC_CLEANUP_ENABLED: 'true' }],
  ['provider credentials', 'api', { BALE_SAFIR_API_ACCESS_KEY: 'synthetic-only' }],
  ['missing identity requirement', 'api', { CANONICAL_DATABASE_REQUIRED: 'false' }],
]) test(`launcher rejects ${label} before any child or database work`, () => {
  const directory = mkdtempSync(join(tmpdir(), 'salon-launch-'));
  try {
    const file = join(directory, 'runtime.json');
    writeFileSync(file, JSON.stringify(values), { mode: 0o600 });
    const result = spawnSync(process.execPath, [resolve('infra/production/launch.cjs'), mode], {
      env: { PATH: process.env.PATH, RUNTIME_SECRET_FILE: file }, encoding: 'utf8', timeout: 5000,
    });
    assert.equal(result.status, 1);
    assert.equal(result.stdout, '');
    assert.equal(result.stderr, 'Runtime configuration refused\n');
  } finally { rmSync(directory, { recursive: true, force: true }); }
});

const fs = require('node:fs');
const { spawn } = require('node:child_process');
const targets = {
  api: ['node', 'apps/api/dist/main.js'],
  maintenance: ['node', 'apps/worker/dist/maintenance-main.js'],
  migrate: ['node', 'infra/production/migrate.cjs'],
};
try {
  const mode = process.argv[2];
  if (!targets[mode]) throw new Error('Invalid service');
  const values = JSON.parse(fs.readFileSync(process.env.RUNTIME_SECRET_FILE || '/run/secrets/runtime', 'utf8'));
  if (!values || Array.isArray(values) || Object.values(values).some(v => typeof v !== 'string')) throw new Error('Invalid runtime file');
  const env = { ...process.env, ...values, NODE_ENV: 'production' };
  delete env.API_BIND_HOST; // Container is private on its Docker network. Only Caddy publishes ports.
  env.SWAGGER_ENABLED = 'false';
  if (['true','1'].includes(env.ACTIVATION_RECEIPT_AUTOMATIC_CLEANUP_ENABLED)) throw new Error('Receipt deletion is not allowed');
  env.ACTIVATION_RECEIPT_AUTOMATIC_CLEANUP_ENABLED = 'false';
  if (env.BALE_SAFIR_API_ACCESS_KEY || env.BALE_SAFIR_BOT_ID) throw new Error('Provider credentials are not allowed in this manual rollout');
  if (mode !== 'migrate' && env.CANONICAL_DATABASE_REQUIRED !== 'true') throw new Error('Database identity proof required');
  const [command, ...args] = targets[mode];
  const child = spawn(command, args, { env, stdio: 'inherit' });
  for (const signal of ['SIGINT', 'SIGTERM']) process.on(signal, () => child.kill(signal));
  child.on('exit', code => process.exit(code ?? 1));
  child.on('error', () => { process.stderr.write('Runtime child failed\n'); process.exit(1); });
} catch {
  process.stderr.write('Runtime configuration refused\n');
  process.exit(1);
}

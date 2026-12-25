import 'reflect-metadata';
import { NestFactory } from '@nestjs/core';
import { loadConfig } from '@salon/config';
import { assertCanonicalDatabase, createPrismaClient } from '@salon/database';
import { MaintenanceModule } from './maintenance.module';

async function main() {
  const config = loadConfig();
  if (!config.CANONICAL_DATABASE_REQUIRED || config.ACTIVATION_RECEIPT_AUTOMATIC_CLEANUP_ENABLED ||
      config.BALE_SAFIR_API_ACCESS_KEY || config.BALE_SAFIR_BOT_ID) {
    throw new Error('Unsupported maintenance configuration');
  }
  // Verify before initializing any processor or its timer.
  const proof = createPrismaClient(config.DATABASE_URL, { connectionLimit: 1 });
  try {
    await assertCanonicalDatabase(proof, {
      databaseName: config.CANONICAL_DATABASE_NAME ?? '',
      systemIdentifier: config.CANONICAL_SYSTEM_IDENTIFIER ?? '',
      databaseComment: config.CANONICAL_DATABASE_COMMENT ?? '',
    });
  } finally {
    await proof.$disconnect();
  }
  const app = await NestFactory.createApplicationContext(MaintenanceModule, { logger: false, abortOnError: false });
  process.stdout.write('Maintenance started: receipt quarantine and VIP upload recovery only\n');
  let stopping = false;
  for (const signal of ['SIGINT', 'SIGTERM'] as const) {
    process.once(signal, () => {
      if (stopping) return;
      stopping = true;
      void app.close().then(() => process.exit(0)).catch(() => process.exit(1));
    });
  }
}
void main().catch(() => { process.stderr.write('Maintenance startup failed\n'); process.exit(1); });

const { spawnSync } = require('node:child_process');
const { PrismaClient } = require('/app/packages/database/node_modules/@prisma/client');
async function main() {
  const db = new PrismaClient();
  try {
    const [identity] = await db.$queryRawUnsafe('SELECT current_user AS role, current_database() AS name');
    if (identity.role !== 'salon_migrator' || identity.name !== process.env.CANONICAL_DATABASE_NAME) throw new Error('Migration identity mismatch');
    const { assertCanonicalDatabase } = require('/app/packages/database/dist');
    await assertCanonicalDatabase(db, { databaseName: process.env.CANONICAL_DATABASE_NAME, systemIdentifier: process.env.CANONICAL_SYSTEM_IDENTIFIER, databaseComment: process.env.CANONICAL_DATABASE_COMMENT });
    const child = spawnSync(process.execPath, ['/app/packages/database/node_modules/prisma/build/index.js', 'migrate', 'deploy'], { cwd: '/app/packages/database', stdio: 'inherit', env: process.env });
    if (child.status !== 0) throw new Error('Migration failed');
    await db.$transaction(async (tx) => {
    for (const sql of [
      'GRANT USAGE ON SCHEMA public TO salon_app',
      'GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO salon_app',
      'GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO salon_app',
      'REVOKE ALL ON audit_logs, _prisma_migrations FROM salon_app, PUBLIC',
      "DO $$ DECLARE c text; BEGIN FOR c IN SELECT attname FROM pg_attribute WHERE attrelid='audit_logs'::regclass AND attnum > 0 AND NOT attisdropped LOOP EXECUTE format('REVOKE UPDATE (%I) ON audit_logs FROM salon_app', c); END LOOP; END $$",
      'GRANT SELECT, INSERT ON audit_logs TO salon_app',
      'REVOKE CREATE ON SCHEMA public FROM salon_app, PUBLIC',
    ]) await tx.$executeRawUnsafe(sql);
    const [acl] = await tx.$queryRawUnsafe("SELECT has_table_privilege('salon_app','users','SELECT') AND has_table_privilege('salon_app','audit_logs','INSERT') AND NOT has_table_privilege('salon_app','audit_logs','UPDATE,DELETE,TRUNCATE') AND NOT has_table_privilege('salon_app','_prisma_migrations','SELECT') AND NOT has_schema_privilege('salon_app','public','CREATE') AND NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid='audit_logs'::regclass AND attnum > 0 AND NOT attisdropped AND has_column_privilege('salon_app','audit_logs',attname,'UPDATE')) AND NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='salon_app' AND (rolsuper OR rolcreatedb OR rolcreaterole OR rolreplication OR rolbypassrls)) AND NOT EXISTS (SELECT 1 FROM pg_auth_members WHERE member=(SELECT oid FROM pg_roles WHERE rolname='salon_app')) AS ok");
    if (!acl.ok) throw new Error('Runtime ACL mismatch');
    });
    process.stdout.write('Migrations and runtime ACL verified\n');
  } finally { await db.$disconnect(); }
}
main().catch(() => { process.stderr.write('Migration or ACL verification failed\n'); process.exit(1); });

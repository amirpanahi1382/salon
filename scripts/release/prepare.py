#!/usr/bin/env python3
"""Create private deployment files or enroll the identity of this Compose database."""
import argparse, json, re, secrets, subprocess
from pathlib import Path
root = Path(__file__).resolve().parents[2]
p = argparse.ArgumentParser()
p.add_argument('action', choices=['create','enroll'])
p.add_argument('--directory', type=Path, default=root/'infra/production/private')
p.add_argument('--env-file', type=Path, default=root/'infra/production/deploy.env')
p.add_argument('--project', default='salon-production')
p.add_argument('--domain', default='api.example.invalid')
p.add_argument('--revision', default='unpublished')
a = p.parse_args()
private = a.directory.resolve()
def write(name, value):
    path = private/name
    path.write_text(value)
    # Parent is 0700. Mounted files must be readable by the non-root container user.
    path.chmod(0o644)
def json_write(name, value): write(name, json.dumps(value, indent=2)+'\n')
if a.action == 'create':
    if not re.fullmatch(r'[a-z][a-z0-9-]{2,45}',a.project): p.error('invalid project')
    if not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9_.-]{0,80}',a.revision): p.error('invalid revision tag')
    if not re.fullmatch(r'[a-zA-Z0-9.-]+',a.domain) or '.' not in a.domain: p.error('invalid domain')
    if private.exists() or a.env_file.exists(): p.error('target already exists; preserve its secrets')
    private.mkdir(parents=True, mode=0o700)
    for key in ['operator_password','app_password','migrator_password','minio_root_password','minio_app_password']:
        write(key,secrets.token_urlsafe(36))
    write('minio_root_user','root'+secrets.token_hex(8))
    write('minio_app_user','app'+secrets.token_hex(8))
    database=a.project.replace('-','_')
    comment='salon-production:'+secrets.token_hex(12)
    def url(role): return 'postgresql://'+role+':'+(private/('app_password' if role=='salon_app' else 'migrator_password')).read_text()+'@postgres:5432/'+database
    common={'CANONICAL_DATABASE_REQUIRED':'true','CANONICAL_DATABASE_NAME':database,'CANONICAL_DATABASE_COMMENT':comment,'CANONICAL_SYSTEM_IDENTIFIER':'ENROLL_BEFORE_START','DATABASE_URL':url('salon_app'),'REDIS_URL':'redis://unused:6379','MINIO_ENDPOINT':'minio','MINIO_PORT':'9000','MINIO_USE_SSL':'false','MINIO_ACCESS_KEY':(private/'minio_app_user').read_text(),'MINIO_SECRET_KEY':(private/'minio_app_password').read_text(),'MINIO_BUCKET':'salon-private','JWT_SECRET':secrets.token_urlsafe(48),'TRUSTED_PROXY_HOPS':'1','TRUSTED_PROXY_IPS':'172.30.0.10','PUBLIC_REGISTRATION_MODE':'phone','PHONE_SIGNUP_ENABLED':'false','AGREEMENT_ACCEPTANCE_ENABLED':'false','MANUAL_TRANSFER_ENABLED':'false','ACTIVATION_RECEIPT_AUTOMATIC_CLEANUP_ENABLED':'false','DATABASE_CONNECTION_LIMIT':'10'}
    json_write('api.json',common)
    maintenance={**common,'JWT_SECRET':secrets.token_urlsafe(48),'DATABASE_CONNECTION_LIMIT':'2'}
    json_write('maintenance.json',maintenance)
    json_write('migrate.json',{k:v for k,v in common.items() if k.startswith('CANONICAL_')} | {'DATABASE_URL':url('salon_migrator')})
    a.env_file.parent.mkdir(parents=True,exist_ok=True)
    a.env_file.write_text('DEPLOY_PROJECT='+a.project+'\nDATABASE_NAME='+database+'\nDATABASE_COMMENT='+comment+'\nMINIO_BUCKET=salon-private\nAPI_DOMAIN='+a.domain+'\nAPP_REVISION='+a.revision+'\nSECRETS_DIR='+str(private)+'\n')
    a.env_file.chmod(0o600)
    print('Private deployment files created. Enroll identity after starting the new database.')
else:
    expected=json.loads((private/'api.json').read_text())
    command=['docker','compose','--env-file',str(a.env_file),'-f',str(root/'infra/production/compose.yml'),'exec','-T','postgres','psql','-U','salon_operator','-d',expected['CANONICAL_DATABASE_NAME'],'-Atc',"SELECT row_to_json(i) FROM canonical_database_identity() i"]
    result=subprocess.run(command,capture_output=True,text=True)
    if result.returncode: raise SystemExit('Could not enroll the selected Compose database')
    identity=json.loads(result.stdout)
    if identity['database_name'] != expected['CANONICAL_DATABASE_NAME'] or identity['database_comment'] != expected['CANONICAL_DATABASE_COMMENT']: raise SystemExit('Database identity differs from the private deployment files')
    for name in ['api.json','maintenance.json','migrate.json']:
        value=json.loads((private/name).read_text());old=value['CANONICAL_SYSTEM_IDENTIFIER']
        if old not in ['ENROLL_BEFORE_START',identity['system_identifier']]: raise SystemExit('Refusing to replace an enrolled identity')
        value['CANONICAL_SYSTEM_IDENTIFIER']=identity['system_identifier'];json_write(name,value)
    print('Selected database identity enrolled. No credentials printed.')

#!/usr/bin/env python3
"""Encrypted, quiescent Compose backups. Extraction never imports into a database."""
import argparse
import hashlib
import json
import os
import re
import shutil
import stat
import subprocess
import tempfile
import tarfile
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
RESTIC = 'restic/restic:0.20.0@sha256:93999df80d4ac6cb148e82d2ef1fe6a81996f17ff535e772723538211b31555a'
TAR = 'alpine:3.20'
SECRETS = ('operator_password', 'app_password', 'migrator_password', 'api.json',
           'maintenance.json', 'migrate.json', 'minio_root_user', 'minio_root_password',
           'minio_app_user', 'minio_app_password')


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def run(args, *, env=None, output=None, step="docker operation", input_file=None):
    result = subprocess.run(args, env=env, stdout=output or subprocess.PIPE,
                            stderr=subprocess.PIPE, stdin=input_file, timeout=3600)
    categories = [(b'permission denied', 'PERMISSION_DENIED'),
                  (b'input/output error', 'FILE_IO_ERROR'),
                  (b'unable to open config file', 'REPOSITORY_CONFIG'),
                  (b'wrong password', 'WRONG_PASSWORD'),
                  (b'unknown flag', 'UNSUPPORTED_FLAG'),
                  (b'invalid argument', 'INVALID_ARGUMENT')]
    diagnostics = (result.stderr + (result.stdout or b'')).lower()
    reason = next((name for token, name in categories if token in diagnostics), 'COMMAND_FAILED')
    require(result.returncode == 0, step + ' failed: ' + reason + '; raw diagnostics suppressed')
    return result.stdout.decode() if output is None else ''


def digest(path):
    value = hashlib.sha256()
    with path.open('rb') as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b''):
            value.update(chunk)
    return value.hexdigest()


def metadata(path):
    values = {}
    for line in path.read_text().splitlines():
        if line.strip() and not line.startswith('#'):
            key, value = line.split('=', 1)
            require(re.fullmatch(r'[A-Z_]+', key), 'Invalid deployment metadata')
            values[key] = value
    require(re.fullmatch(r'[a-z][a-z0-9-]{2,45}', values.get('DEPLOY_PROJECT', '')),
            'Invalid deployment project')
    return values


def container(compose, env, service, project):
    ids = run(compose + ['ps', '-a', '-q', service], env=env).split()
    require(len(ids) == 1, 'Expected exactly one ' + service + ' container')
    value = json.loads(run(['docker', 'inspect', ids[0]]))[0]
    labels = value['Config']['Labels']
    require(labels.get('com.docker.compose.project') == project and
            labels.get('com.docker.compose.service') == service, 'Container identity mismatch')
    return value


def restic(args, repository, password, mounts=(), *, readonly=False, input_file=None):
    command = ['docker', 'run', '--rm', '-i', '--pull=never', '--network', 'none',
               '--read-only', '--tmpfs', '/tmp', '--user', f'{os.getuid()}:{os.getgid()}', '--cap-drop', 'ALL',
               '--security-opt', 'no-new-privileges:true',
               '--mount', f'type=bind,src={repository},dst=/repository' + (',readonly' if readonly else ''),
               '--mount', f'type=bind,src={password},dst=/run/secrets/password,readonly']
    for source, target, read_only in mounts:
        command += ['--mount', f'type=bind,src={source},dst={target}' + (',readonly' if read_only else '')]
    return run(command + [RESTIC, '--repo', '/repository', '--password-file',
                         '/run/secrets/password', '--cache-dir', '/tmp/cache'] + args, step='restic ' + ('restore' if args[0] == '--no-lock' else args[0]), input_file=input_file)


def capture(args, repository, password):
    values = metadata(args.env_file)
    project = values['DEPLOY_PROJECT']
    private = Path(values['SECRETS_DIR']).resolve()
    require(not repository.is_relative_to(private), 'Repository must be outside runtime secrets')
    expected = json.loads((private / 'api.json').read_text())
    require(expected.get('CANONICAL_DATABASE_REQUIRED') == 'true' and
            expected.get('CANONICAL_SYSTEM_IDENTIFIER', '').isdigit(), 'Enroll database identity first')
    compose = ['docker', 'compose', '--env-file', str(args.env_file), '-f',
               str(ROOT / 'infra/production/compose.yml')]
    env = {**os.environ, **values}  # The explicitly selected metadata wins over inherited shell values.
    pg = container(compose, env, 'postgres', project)
    require(pg['State']['Running'], 'PostgreSQL must be running')
    for service in ('api', 'maintenance', 'minio'):
        require(not container(compose, env, service, project)['State']['Running'],
                'Stop API, maintenance and MinIO before capture')
    objects = container(compose, env, 'minio', project)
    volumes = [m for m in objects['Mounts'] if m['Destination'] == '/data' and m['Type'] == 'volume']
    require(len(volumes) == 1, 'Expected one MinIO data volume')
    volume = json.loads(run(['docker', 'volume', 'inspect', volumes[0]['Name']]))[0]
    require(volume.get('Labels', {}).get('com.docker.compose.project') == project,
            'Object volume identity mismatch')
    db = expected['CANONICAL_DATABASE_NAME']
    psql = compose + ['exec', '-T', 'postgres', 'psql', '-U', 'salon_operator', '-d', db, '-At',
                      '-v', 'ON_ERROR_STOP=1', '-c']
    identity = json.loads(run(psql + ['SELECT row_to_json(i) FROM canonical_database_identity() i'], env=env))
    require(identity == {'database_name': db,
                         'system_identifier': expected['CANONICAL_SYSTEM_IDENTIFIER'],
                         'database_comment': expected['CANONICAL_DATABASE_COMMENT']}, 'Database identity mismatch')
    require(run(psql + ["SELECT count(*) FROM pg_stat_activity WHERE datname=current_database() "
                        "AND pid<>pg_backend_pid() AND backend_type='client backend' "
                        "AND (usename='salon_app' OR xact_start IS NOT NULL)"], env=env).strip() == '0',
            'Database clients are still active')
    require(run(psql + ['SELECT count(*) FROM _prisma_migrations WHERE finished_at IS NULL '
                        'AND rolled_back_at IS NULL'], env=env).strip() == '0', 'Unfinished migration')
    # No service is stopped, started or reconfigured by this script.
    with tempfile.TemporaryDirectory(prefix='salon-backup-', dir=private) as temporary:
        bundle = Path(temporary)
        (bundle / 'runtime').mkdir(mode=0o700)
        for name in SECRETS:
            shutil.copyfile(private / name, bundle / 'runtime' / name)
            (bundle / 'runtime' / name).chmod(0o600)
        shutil.copyfile(args.env_file, bundle / 'deploy.env')
        with (bundle / 'postgres.dump').open('wb') as output:
            run(compose + ['exec', '-T', 'postgres', 'pg_dump', '-U', 'salon_operator',
                           '-d', db, '-Fc'], env=env, output=output, step='postgres dump')
        with (bundle / 'objects.tar').open('wb') as output:
            run(['docker', 'run', '--rm', '--pull=never', '--network', 'none', '--read-only',
                 '--cap-drop', 'ALL', '--cap-add', 'DAC_OVERRIDE', '--security-opt', 'no-new-privileges:true', '--mount',
                 f'type=volume,src={volume["Name"]},dst=/data,readonly', TAR,
                 'tar', '-C', '/data', '-cf', '-', '.'], output=output, step='object archive')
        files = {str(p.relative_to(bundle)): digest(p) for p in bundle.rglob('*') if p.is_file()}
        manifest = {'format': 1, 'captured_at': datetime.now(timezone.utc).isoformat(),
                    'project': project, 'database_identity': identity,
                    'postgres_image': pg['Config']['Image'], 'minio_image': objects['Config']['Image'],
                    'files': files}
        (bundle / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
        if not (repository / 'config').exists():
            require(not any(repository.iterdir()), 'Refusing to initialize a nonempty directory')
            restic(['init'], repository, password)
        with tarfile.open(bundle / 'payload.tar', 'w') as archive:
            for name in sorted(files) + ['manifest.json']:
                archive.add(bundle / name, arcname=name, recursive=False)
        with (bundle / 'payload.tar').open('rb') as source:
            result = restic(['backup', '--stdin', '--stdin-filename', 'bundle.tar',
                             '--host', project, '--json'], repository, password, input_file=source)
        summaries = [json.loads(line) for line in result.splitlines() if line.startswith('{')]
        snapshot = next(v['snapshot_id'] for v in summaries if v.get('message_type') == 'summary')
        restic(['check', '--read-data'], repository, password)
    print('Encrypted backup verified; snapshot=' + snapshot)


def extract(args, repository, password):
    require(re.fullmatch(r'[a-f0-9]{8,64}', args.snapshot or ''), 'Use an explicit snapshot ID')
    require(args.destination is not None, 'Destination is required')
    target = args.destination.resolve()
    require(not target.exists() and not target.is_relative_to(repository) and not target.is_relative_to(ROOT),
            'Use a fresh destination outside the repository and checkout')
    target.mkdir(mode=0o700, parents=True)
    restic(['--no-lock', 'restore', args.snapshot, '--target', '/restore', '--verify'], repository,
           password, [(target, '/restore', False)], readonly=True)
    bundle = target / 'bundle'
    allowed = {'deploy.env', 'postgres.dump', 'objects.tar', 'manifest.json'} | {'runtime/' + n for n in SECRETS}
    bundle.mkdir(mode=0o700)
    (bundle / 'runtime').mkdir(mode=0o700)
    with tarfile.open(target / 'bundle.tar', 'r') as archive:
        members = archive.getmembers()
        require(len(members) == len(allowed) and {m.name for m in members} == allowed
                and all(m.isfile() for m in members), 'Unexpected archive contents')
        for member in members:
            path = bundle / member.name
            with archive.extractfile(member) as source, path.open('xb') as destination:
                shutil.copyfileobj(source, destination)
            path.chmod(0o600)
    (target / 'bundle.tar').unlink()
    manifest = json.loads((bundle / 'manifest.json').read_text())
    allowed = {'deploy.env', 'postgres.dump', 'objects.tar'} | {'runtime/' + n for n in SECRETS}
    require(manifest.get('format') == 1 and set(manifest['files']) == allowed, 'Unknown backup format')
    for name, checksum in manifest['files'].items():
        path = bundle / name
        require(path.resolve().is_relative_to(bundle) and path.is_file() and not path.is_symlink()
                and digest(path) == checksum, 'Restored bundle checksum mismatch')
    print('Restore extraction and bundle checksums verified; no database or bucket was changed')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['capture', 'extract'])
    parser.add_argument('--env-file', type=Path)
    parser.add_argument('--repository', type=Path, required=True)
    parser.add_argument('--password-file', type=Path, required=True)
    parser.add_argument('--snapshot')
    parser.add_argument('--destination', type=Path)
    args = parser.parse_args()
    repository, password = args.repository.resolve(), args.password_file.resolve()
    require(not repository.is_relative_to(ROOT) and not password.is_relative_to(ROOT),
            'Keep backup storage and password outside the source checkout')
    require(password.is_file() and password.stat().st_size >= 32 and
            stat.S_IMODE(password.stat().st_mode) & 0o077 == 0,
            'Supply a private password file of at least 32 bytes')
    require(not password.is_relative_to(repository), 'Keep the backup password outside the repository')
    run(['docker', 'image', 'inspect', RESTIC])
    if args.action == 'capture':
        require(args.env_file is not None, 'Deployment metadata is required')
        run(['docker', 'image', 'inspect', TAR])
        repository.mkdir(mode=0o700, parents=True, exist_ok=True)
        require(stat.S_IMODE(repository.stat().st_mode) & 0o077 == 0, 'Repository directory must be private')
        args.env_file = args.env_file.resolve()
        capture(args, repository, password)
    else:
        require(repository.is_dir(), 'Repository is missing')
        extract(args, repository, password)


if __name__ == '__main__':
    try:
        main()
    except (Exception, KeyboardInterrupt) as error:
        # Never forward Docker, database, storage or secret-file diagnostics.
        message = str(error) if isinstance(error, RuntimeError) else 'Operation failed; raw diagnostics suppressed'
        raise SystemExit(message)

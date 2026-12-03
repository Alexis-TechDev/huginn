"""Migrate only the Phase 3F restored databases, never source databases."""
import json, os, subprocess
from phase3f_recovery import DEST, CONTAINER, ROOT, crypt, run, inventory, sql
manifest_path = sorted(DEST.glob('phase3f-*-manifest.json'))[-1]
manifest = json.loads(manifest_path.read_text())
assert manifest['container'] == CONTAINER
password = crypt(__import__('pathlib').Path(manifest['rehearsal_password']['file']).read_bytes(),True).decode()
for folder in ('app','db/migrate'):
    run(['cp',str(ROOT/folder)+ '/.','dfs1b-checks:/app/'+folder])
results = {}
for source,info in manifest['backups'].items():
    target = info['restored_database']
    assert target.startswith('rehearsal_')
    before = info['inventory']
    env = dict(os.environ,DATABASE_HOST=CONTAINER,DATABASE_NAME=target,DATABASE_PASSWORD=password)
    command = ['exec','-e','DATABASE_HOST','-e','DATABASE_NAME','-e','DATABASE_PASSWORD','dfs1b-checks','sh','-lc',
      'export APP_SECRET_TOKEN=$(cat /tmp/test-secret); bundle exec rails db:migrate && bundle exec rails runner spec/phase3f_migration_check.rb']
    process = subprocess.run(['docker','--context','desktop-linux',*command],env=env,capture_output=True)
    output = process.stdout.decode() + process.stderr.decode()
    if process.returncode:
        (ROOT/'.tmp').mkdir(exist_ok=True)
        (ROOT/'.tmp/phase3f-migration-error.log').write_text(output.replace(password,'[REDACTED]'))
        raise RuntimeError('Migration check failed; redacted diagnostic saved locally')
    after = inventory(CONTAINER,target)
    changed = [table for table,digest in before.items() if table not in ('schema_migrations','ar_internal_metadata') and after.get(table) != digest]
    if changed: raise RuntimeError('Existing table content changed: '+','.join(changed))
    results[source]={'tables_before':len(before),'tables_after':len(after),'existing_rows_unchanged':True,
      'migration_count':int(sql(CONTAINER,target,'SELECT count(*) FROM schema_migrations')),'checks':output.splitlines()[-1]}
    print('PASS migrations and original table preservation:',source,results[source],flush=True)
(ROOT/'.tmp').mkdir(exist_ok=True)
(ROOT/'.tmp/phase3f-migration-results.json').write_text(json.dumps(results,indent=2))

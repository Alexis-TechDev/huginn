"""One consolidated Phase 3F regression pass; no live transports."""
import json, secrets, subprocess, time, argparse, sys
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
LOG=ROOT/'.tmp/phase3f-regression'
LOG.mkdir(parents=True,exist_ok=True)
D=['docker','--context','desktop-linux']
for file in ('app/models/agents/customer_source_agent.rb','app/services/lead_intelligence/alerts.rb','app/services/lead_intelligence/communication_gateway.rb'):
    subprocess.run([*D,'cp',str(ROOT/file),'dfs1b-checks:/app/'+file],check=True,capture_output=True)
names=['customer_source','customer_intent','lead_discovery','feed_scanner','lead_alert','follow_up','property_operations','outreach']
checks=[(n,'bundle exec rails runner spec/'+n+'_docker_check.rb') for n in names]
checks += [(n,'RECOVERY_CHECK='+n+' bundle exec rails runner spec/recovery_ollama_replay.rb') for n in ('ollama_lead','live_operations')]
run_file=LOG/'run-id.json'
if '--resume-at' in sys.argv:
    # Newer runs persist the paired-process fixture identity for safe resumption.
    run_id=json.loads(run_file.read_text()) if run_file.exists() else None
    if run_id is None and sys.argv[sys.argv.index('--resume-at')+1] in ('hub-ingest','hub-recover'):
        raise SystemExit('Cannot resume a paired Hub check without its saved fixture identity')
else:
    run_id=secrets.token_hex(6)
    run_file.write_text(json.dumps(run_id))
run_id=run_id or 'unused-after-hub'
checks += [('hub-'+step,'PHASE3_RUN='+run_id+' PHASE3_STEP='+step+' bundle exec rails runner spec/integration_hub_docker_check.rb') for step in ('ingest','recover')]
checks += [
 ('mailbox-seed','MAIL_RESTART=seed bundle exec rails runner spec/mailbox_ingestion_docker_check.rb'),
 ('mailbox-recover','bundle exec rails runner spec/mailbox_restart_docker_check.rb'),
 ('ai','bundle exec rails runner spec/ai_management_docker_check.rb'),
 ('communication','bundle exec rails runner spec/communication_gateway_docker_check.rb'),
 ('communication-recover','COMM_RECOVER=true bundle exec rails runner spec/communication_gateway_docker_check.rb'),
 ('composed-flow','bundle exec rails runner spec/phase3f_flow_check.rb'),
 ('proxy','bundle exec rails runner spec/phase3f_proxy_check.rb')]
parser=argparse.ArgumentParser()
parser.add_argument('--resume-at', choices=[name for name,_ in checks])
args=parser.parse_args()
results=json.loads((LOG/'results.json').read_text()) if args.resume_at else []
if args.resume_at:
    position=[name for name,_ in checks].index(args.resume_at)
    results=[r for r in results if r['check'] in [name for name,_ in checks[:position]]]
    checks=checks[position:]
for name,command in checks:
    start=time.monotonic()
    p=subprocess.run([*D,'exec','dfs1b-checks','sh','-lc','export APP_SECRET_TOKEN=$(cat /tmp/test-secret); '+command],capture_output=True)
    output=p.stdout.decode(errors='replace')+p.stderr.decode(errors='replace')
    (LOG/(name+'.log')).write_text(output,encoding='utf-8')
    result={'check':name,'exit':p.returncode,'seconds':round(time.monotonic()-start,2),'passed_groups':sum(l.startswith('PASS') for l in output.splitlines())}
    results.append(result)
    print(json.dumps(result),flush=True)
    (LOG/'results.json').write_text(json.dumps(results,indent=2))
    if p.returncode: raise SystemExit('Consolidated pass stopped at '+name+'; inspect local log, fix, resume remaining checks only')

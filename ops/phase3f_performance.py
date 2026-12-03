"""Read-only localhost probes plus rollback-only authenticated request timings."""
import json, os, secrets, subprocess, time, urllib.request
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
D=['docker','--context','desktop-linux']
project='dfs3f-perf-'+secrets.token_hex(5)
base=[*D,'compose','-p',project,'-f',str(ROOT/'ops/sellbird/compose.yml')]
results={}
def command(args):
    p=subprocess.run(args,capture_output=True)
    if p.returncode: raise RuntimeError('Performance command failed: '+args[0])
    return p.stdout.decode()
def probe(label):
    requests=[]
    for _ in range(5):
        started=time.monotonic()
        with urllib.request.urlopen('http://127.0.0.1:3902/users/sign_in',timeout=30) as response:
            assert response.status==200
            response.read()
        requests.append(round((time.monotonic()-started)*1000,2))
    raw=command([*D,'exec','dfs1b-checks','sh','-lc','export APP_SECRET_TOKEN=$(cat /tmp/test-secret); bundle exec rails runner spec/phase3f_latency_check.rb'])
    results[label]={'loopback_sign_in_get_ms':requests,'isolated_rails_requests':json.loads(raw.splitlines()[-1]),
      'resources':command([*D,'stats','--no-stream','--format','{{.Name}}|{{.CPUPerc}}|{{.MemUsage}}|{{.PIDs}}']).splitlines()}
    print('PASS responsiveness measured:',label,flush=True)
try:
    probe('baseline')
    command([*base,'up','-d','--wait','--wait-timeout','180'])
    for business in ('devforge','properties'):
        cid=command([*base,'ps','-q',business]).strip()
        config=json.loads(command([*D,'inspect',cid]))[0]
        assert config['HostConfig']['NetworkMode']=='none' and not config['HostConfig']['PortBindings']
    probe('two_isolated_sellbird_services')
    command([*base,'kill','-s','SIGKILL','devforge'])
    with urllib.request.urlopen('http://127.0.0.1:3902/users/sign_in',timeout=30) as response: assert response.status==200
    command([*base,'up','-d','--wait','--wait-timeout','180'])
    results['interruption']='Rails available after isolated DevForge kill; both services healthy after restart'
    print('PASS controlled service failure and healthy recovery',flush=True)
finally:
    command([*base,'down','--volumes']) # only this random, disposable project
    (ROOT/'.tmp/phase3f-performance.json').write_text(json.dumps(results,indent=2))

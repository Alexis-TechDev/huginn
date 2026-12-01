"""Exercise disposable business volumes and remove only this run's Compose project."""
import json
import os
from pathlib import Path
import secrets
import subprocess

FILE = Path(__file__).with_name("compose.yml")
project = "dfs3b-check-" + secrets.token_hex(6)
base = ["docker", "compose", "-p", project, "-f", str(FILE)]
settings = dict(os.environ, DEVFORGE_DRAFTS_ENABLED="1", PROPERTIES_DRAFTS_ENABLED="0")


def compose(*args, data=None):
    return subprocess.run([*base, *args], input=data, stdout=subprocess.PIPE, check=True, env=settings).stdout


def inside(business, script, data=None):
    return compose("exec", "-T", business, "python", "-B", "-c", script, data=data)


def request(business, op, **fields):
    payload = json.dumps(dict(op=op, **fields)).encode()
    return json.loads(compose("exec", "-T", business, "python", "-B", "relay.py", "request", data=payload))


def isolation(business):
    cid = compose("ps", "-q", business).decode().strip()
    record = json.loads(subprocess.check_output(["docker", "inspect", cid]))[0]
    host = record["HostConfig"]
    assert host["NetworkMode"] == "none" and host["ReadonlyRootfs"] and not host["Privileged"]
    assert "ALL" in host["CapDrop"] and "no-new-privileges:true" in host["SecurityOpt"]
    assert not host["PortBindings"] and host["PidsLimit"] == 32 and host["Memory"] > 0
    volumes = [(m["Type"], m.get("Name"), m["Destination"]) for m in record["Mounts"] if m["Type"] != "tmpfs"]
    assert volumes == [("volume", project + "_" + business + "_state", "/state")]
    inside(business, """import errno, os, socket, importlib.util
from pathlib import Path
assert os.getuid() > 0 and set(os.listdir('/sys/class/net')) == {'lo'}
assert socket.socket().connect_ex(('192.0.2.1',25)) == errno.ENETUNREACH
assert len(Path('/proc/net/route').read_text().splitlines()) == 1
assert all(importlib.util.find_spec('sellbird.' + m) is None for m in ('dashboard','agents','integrations','mcp_server','heartbeat'))
assert not any(k.startswith(('SMTP_', 'IMAP_', 'OPENAI_', 'ANTHROPIC_', 'DATABASE_', 'CLAUDE_', 'GMAIL_')) for k in os.environ)
""")
    return cid


def up():
    compose("up", "-d", "--wait", "--wait-timeout", "180")


try:
    up()
    for business in ("devforge", "properties"):
        isolation(business)
    print("PASS healthy startup, separate volumes and UIDs, network deny and absent sender modules", flush=True)
    assert request("properties", "list") == {"error": "disabled"}
    assert request("devforge", "list", token="wrong") == {"error": "unauthorized"}
    settings["PROPERTIES_DRAFTS_ENABLED"] = "1"
    up()
    identity_reader = "import json,relay; print(json.loads(relay.IDENTITY.read_text())['token'])"
    foreign_token = inside("devforge", identity_reader).decode().strip()
    assert request("properties", "list", token=foreign_token) == {"error": "unauthorized"}
    del foreign_token
    for business in ("devforge", "properties"):
        for op in ("send", "approve", "tools/call", "autopilot"):
            assert request(business, op) == {"error": "forbidden"}
        assert request(business, "propose", reference="same", subject="Fixture", body=business, to_email="x@example.invalid") == {"error": "invalid"}
        result = request(business, "propose", reference="same", subject="Fixture", body=business)
        assert result["status"] == "pending_review" and len(result["signature"]) == 64
        signature_check = """import hashlib,hmac,json,sys,relay
r=json.load(sys.stdin)
identity=json.loads(relay.IDENTITY.read_text())
payload=json.dumps(['dfs-local-proposal-v1',relay.BUSINESS,'same',r['id'],'Fixture',relay.BUSINESS]).encode()
print(hmac.compare_digest(r['signature'],hmac.new(bytes.fromhex(identity['key']),payload,hashlib.sha256).hexdigest()))"""
        assert inside(business, signature_check, json.dumps(result).encode()).strip() == b"True"
        assert request(business, "propose", reference="same", subject="Fixture", body=business) == {"error": "reference_in_use"}
    print("PASS disabled connection, cross-token denial, command allowlist, signed pending-only proposals and deduplication", flush=True)
    compose("kill", "-s", "SIGKILL", "devforge")
    assert request("properties", "health")["healthy"]
    up()
    for business in ("devforge", "properties"):
        isolation(business)
        rows = request(business, "list")["drafts"]
        assert [(r["body"], r["status"]) for r in rows] == [(business, "pending_review")]
        inside(business, """import sqlite3,relay
with sqlite3.connect(relay.DATABASE) as db:
    assert db.execute("select count(*) from outbox where to_email != '' or status != 'pending_review'").fetchone() == (0,)
""")
    print("PASS abrupt failure contained, restart preserved tenant-only drafts and egress denial", flush=True)
    ids = [compose("ps", "-q", b).decode().strip() for b in ("devforge", "properties")]
    compose("stop", "-t", "10")
    for cid in ids:
        assert subprocess.check_output(["docker","inspect","--format","{{.State.ExitCode}}",cid]).strip() == b"0"
    print("PASS graceful shutdown of both services", flush=True)
finally:
    compose("down", "--volumes")

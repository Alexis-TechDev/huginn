"""Local-only Sellbird pending-draft profile. No upstream dispatcher is installed."""
import asyncio
import hashlib
import hmac
import json
import os
from pathlib import Path
import re
import secrets
import signal
import socket
import sys

SOCKET = "/tmp/sellbird.sock"
HOME = Path("/state/private")
IDENTITY = HOME / "identity.json"
BUSINESS = os.environ["BUSINESS"]
ENABLED = os.environ.get("ENABLED") == "1"
DATABASE = HOME / "sellbird.db"


def load_identity():
    if os.getuid() != {"devforge": 20001, "properties": 20002}[BUSINESS]:
        raise RuntimeError("workspace user mismatch")
    HOME.mkdir(mode=0o700, exist_ok=True)
    if not IDENTITY.exists():
        if DATABASE.exists():
            raise RuntimeError("existing workspace requires its identity")
        temp = IDENTITY.with_suffix(".new")
        temp.write_text(json.dumps(dict(business=BUSINESS, token=secrets.token_hex(32), key=secrets.token_hex(32))))
        temp.replace(IDENTITY)
    identity = json.loads(IDENTITY.read_text())
    if identity["business"] != BUSINESS:
        raise RuntimeError("workspace volume mismatch")
    return identity


async def dispatch(request, identity, store):
    if not isinstance(request, dict) or not isinstance(request.get("token"), str):
        return {"error": "unauthorized"}
    if not secrets.compare_digest(request["token"].encode(), identity["token"].encode()):
        return {"error": "unauthorized"}
    operation = request.get("op")
    if operation == "health":
        await store.get_outbox(status="pending_review", limit=1)
        return {"business": BUSINESS, "healthy": True, "enabled": ENABLED}
    if not ENABLED:
        return {"error": "disabled"}
    if operation == "list" and set(request) == {"op", "token"}:
        rows = await store.get_outbox(status="pending_review", limit=50)
        return {"drafts": [{k: row[k] for k in ("id", "subject", "body", "status", "prospect_id")} for row in rows]}
    if operation != "propose":
        return {"error": "forbidden"}
    if set(request) != {"op", "token", "reference", "subject", "body"}:
        return {"error": "invalid"}
    ref, subject, body = (request[k] for k in ("reference", "subject", "body"))
    if not isinstance(ref, str) or not re.fullmatch(r"[a-zA-Z0-9_-]{1,100}", ref):
        return {"error": "invalid"}
    if not all(isinstance(v, str) and v.strip() and len(v) <= limit for v, limit in ((subject, 200), (body, 4000))):
        return {"error": "invalid"}
    item = await store.add_outbox_item(prospect_id=ref, campaign_id="dfs-proposal", kind="sequence",
                                       to_email="", subject=subject, body=body, send_at="", status="pending_review")
    if item is None:
        return {"error": "reference_in_use"}
    proof = hmac.new(bytes.fromhex(identity["key"]), json.dumps(
        ["dfs-local-proposal-v1", BUSINESS, ref, item, subject, body], ensure_ascii=True
    ).encode(), hashlib.sha256).hexdigest()
    return {"id": item, "status": "pending_review", "signature": proof}


async def serve():
    from sellbird.state import StateManager
    os.umask(0o077)
    identity = load_identity()
    store = StateManager(str(DATABASE))
    await store.init_db()
    async def handle(reader, writer):
        try:
            wire = await asyncio.wait_for(reader.readline(), timeout=2)
            response = await dispatch(json.loads(wire), identity, store)
        except (ValueError, TimeoutError, UnicodeError):
            response = {"error": "invalid"}
        except Exception:
            response = {"error": "unavailable"}
        try:
            writer.write(json.dumps(response).encode() + b"\n")
            await writer.drain()
        finally:
            writer.close()
    stopped = asyncio.Event()
    loop = asyncio.get_running_loop()
    for sig in (signal.SIGTERM, signal.SIGINT):
        loop.add_signal_handler(sig, stopped.set)
    Path(SOCKET).unlink(missing_ok=True)
    async with await asyncio.start_unix_server(handle, SOCKET, limit=32768):
        await stopped.wait()


def call(request):
    with socket.socket(socket.AF_UNIX) as client:
        client.settimeout(30)
        client.connect(SOCKET)
        client.sendall(json.dumps(request).encode() + b"\n")
        with client.makefile("rb") as stream:
            return json.loads(stream.readline())


if __name__ == "__main__":
    if sys.argv[1:] == ["health"]:
        result = call({"op": "health", "token": json.loads(IDENTITY.read_text())["token"]})
        sys.exit(0 if result.get("healthy") else 1)
    if sys.argv[1:] == ["request"]:
        raw = sys.stdin.buffer.read(32769)
        if len(raw) > 32768:
            raise SystemExit("Request too large")
        request = json.loads(raw)
        if not isinstance(request, dict):
            raise SystemExit("Expected a JSON object")
        request.setdefault("token", json.loads(IDENTITY.read_text())["token"])
        print(json.dumps(call(request)))
        sys.exit(0)
    if sys.argv[1:]:
        raise SystemExit("Expected health or request")
    asyncio.run(serve())

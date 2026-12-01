"""Generate the synthetic Rails test vector through the pinned Sellbird event sender."""
import asyncio
import importlib.util
import json
from pathlib import Path
import subprocess
import sys
from types import SimpleNamespace
from unittest.mock import patch

PIN = "8c743f1c475f61f7b2c04e50501cf6938a126ed6"
root = Path(sys.argv[1]).resolve()
git = ["git", "-c", f"safe.directory={root.as_posix()}", "-C", str(root)]
if subprocess.check_output([*git, "rev-parse", "HEAD"], text=True).strip() != PIN:
    raise SystemExit("Unexpected upstream revision")
subprocess.run([*git, "diff", "--quiet", "HEAD", "--", "sellbird/events.py"], check=True)
spec = importlib.util.spec_from_file_location("upstream_events", root / "sellbird/events.py")
events = importlib.util.module_from_spec(spec)
spec.loader.exec_module(events)
timestamp = 1800000000
event = events.envelope({
    "id": "evt_fixture1", "type": "reply.received", "created_at": "2027-01-15T08:00:00",
    "data": {"person": {"id": "p1"}, "conversation_id": "t1", "campaign_id": "c1",
             "intent": "interested", "text": "Synthetic reply about a café website.", "needs_you": False},
})


class Capture:
    async def post(self, url, *, content, headers):
        assert events.verify_signature("phase2-public-vector", content, headers["Sellbird-Signature"], now=timestamp)
        self.vector = {"now": timestamp, "raw": content.decode(), "headers": headers}
        return SimpleNamespace(status_code=204)


client = Capture()
with patch.object(events.time, "time", return_value=timestamp):
    result = asyncio.run(events._post(client, "https://unused.invalid", "phase2-public-vector", event))
assert result == (204, "")
wire = json.dumps(client.vector, sort_keys=True, indent=2) + "\n"
path = Path(__file__).with_name("reply_wire.json")
if sys.argv[2:] == ["--write"]:
    path.write_bytes(wire.encode("ascii"))
elif path.read_text(encoding="ascii") != wire:
    raise SystemExit("Upstream wire contract differs")
print("PASS pinned Sellbird envelope, UTF-8 bytes, HMAC and mock HTTP 204")

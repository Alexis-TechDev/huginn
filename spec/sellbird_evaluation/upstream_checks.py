"""Run pinned Sellbird's event and MCP suites with temporary identity and mock services."""
import ipaddress
import os
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(sys.argv[1]).resolve()
git = ["git", "-c", f"safe.directory={root.as_posix()}", "-C", str(root)]
if subprocess.check_output([*git, "rev-parse", "HEAD"], text=True).strip() != "8c743f1c475f61f7b2c04e50501cf6938a126ed6":
    raise SystemExit("Unexpected upstream revision")
subprocess.run([*git, "diff", "--quiet", "HEAD"], check=True)


def restrict_network(event, args):
    if event in ("subprocess.Popen", "os.system"):
        raise PermissionError("External processes disabled during evaluation")
    if event in ("socket.connect", "socket.sendto", "socket.getaddrinfo"):
        address = args[0] if event == "socket.getaddrinfo" else args[1]
        host = address[0] if isinstance(address, tuple) else address
        if host == "localhost":
            return
        try:
            if ipaddress.ip_address(host).is_loopback:
                return
        except ValueError:
            pass
        raise PermissionError("External networking disabled during evaluation")


with tempfile.TemporaryDirectory(prefix="dfs-sellbird-tests-") as temp:
    system = {k: os.environ[k] for k in ("SystemRoot", "WINDIR", "COMSPEC", "LANG") if k in os.environ}
    os.environ.clear()
    os.environ.update(system, HOME=temp, USERPROFILE=temp, APPDATA=temp, LOCALAPPDATA=temp,
                      TMP=temp, TEMP=temp, SELLBIRD_HOME=temp, PYTEST_DISABLE_PLUGIN_AUTOLOAD="1",
                      PYTHON_KEYRING_BACKEND="keyring.backends.null.Keyring")
    os.chdir(root)
    sys.path.insert(0, str(root))
    sys.addaudithook(restrict_network)
    import pytest

    result = pytest.main(["-q", "-p", "pytest_asyncio.plugin", "-p", "no:cacheprovider",
                          "--tb=line", "tests/test_events.py", "tests/test_mcp_server.py"])
sys.exit(result)

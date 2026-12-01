"""Build only the reviewed Sellbird storage profile for linux/amd64."""
import argparse
import hashlib
import io
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile

PIN = "8c743f1c475f61f7b2c04e50501cf6938a126ed6"
HERE = Path(__file__).resolve().parent
parser = argparse.ArgumentParser()
parser.add_argument("upstream", type=Path)
parser.add_argument("--wheel-dir", type=Path, help="Use an existing verified offline wheelhouse")
parser.add_argument("--no-cache", action="store_true", help="Rebuild each layer to verify reproducibility")
args = parser.parse_args()
source = args.upstream.resolve()
git = ["git", "-c", f"safe.directory={source.as_posix()}", "-C", str(source)]
modules = ["__init__", "legacy", "paths", "state", "storage", "startups", "deals",
           "models/__init__", "models/campaign", "models/company", "models/conversation", "models/prospect"]
files = {name: (HERE / name).read_bytes().replace(b"\r\n", b"\n") for name in ("Dockerfile", "relay.py", "requirements.lock")}
for name in ["LICENSE", "NOTICE"] + [f"sellbird/{m}.py" for m in modules]:
    files[name] = subprocess.check_output([*git, "cat-file", "blob", f"{PIN}:{name}"])

with tempfile.TemporaryDirectory() as scratch:
    wheels = args.wheel_dir or Path(scratch)
    if not args.wheel_dir:
        subprocess.run([sys.executable, "-m", "pip", "--isolated", "download", "--require-hashes",
                        "--index-url", "https://pypi.org/simple", "--disable-pip-version-check",
                        "--only-binary=:all:", "--implementation", "cp", "--python-version", "312",
                        "--platform", "manylinux2014_x86_64", "--abi", "cp312", "-r", str(HERE / "requirements.lock"),
                        "-d", str(wheels)], check=True)
    expected = {line.split("--hash=sha256:")[1] for line in files["requirements.lock"].decode().splitlines()}
    for wheel in wheels.glob("*.whl"):
        data = wheel.read_bytes()
        digest = hashlib.sha256(data).hexdigest()
        if digest in expected:
            files["wheels/" + wheel.name] = data
            expected.remove(digest)
    if expected:
        raise SystemExit("Missing pinned wheel")
    archive = io.BytesIO()
    with tarfile.open(fileobj=archive, mode="w") as tar:
        for name, data in sorted(files.items()):
            info = tarfile.TarInfo(name)
            info.size = len(data)
            tar.addfile(info, io.BytesIO(data))
    cache_flags = ["--no-cache"] if args.no_cache else []
    subprocess.run(["docker", "build", *cache_flags, "--platform", "linux/amd64", "--network=none",
                    "--output", "type=image,rewrite-timestamp=true",
                    "--build-arg", "SOURCE_DATE_EPOCH=0", "--provenance=false",
                    "-t", "dfs-sellbird-isolated:8c743f1", "-"], input=archive.getvalue(), check=True)

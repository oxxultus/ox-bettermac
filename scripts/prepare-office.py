"""Apply BetterMac's renderer patch in the build directory, never in Cargo's cache."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

patch = Path("Core/Files/office2pdf.patch").resolve()
target = Path(sys.argv[1])
target.mkdir(parents=True, exist_ok=True)
packages = json.loads(subprocess.check_output([
    "cargo", "metadata", "--locked", "--manifest-path", "Core/Files/Cargo.toml",
    "--format-version", "1", "--filter-platform", "aarch64-apple-darwin",
]))["packages"]
office, = (p for p in packages if p["name"] == "office2pdf" and p["version"] == "0.12.1")
digest = hashlib.sha256(patch.read_bytes()).hexdigest()[:16]
patched = target / ("office2pdf-" + office["version"] + "-" + digest)
if not patched.is_dir():
    with tempfile.TemporaryDirectory(dir=target) as tmp:
        source = Path(tmp) / "source"
        shutil.copytree(Path(office["manifest_path"]).parent, source)
        subprocess.run(["patch", "-p1", "-i", str(patch)], cwd=source, check=True, stdout=sys.stderr)
        source.rename(patched)
print("paths=" + json.dumps([str(patched)], ensure_ascii=False))

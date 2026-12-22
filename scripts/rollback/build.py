#!/usr/bin/env python3
"""Build or audit the script-only rootless package. Never install it here."""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path, PurePosixPath
import runpy
import subprocess
import tarfile
import tempfile

HERE = Path(__file__).resolve().parent
VERSION = "1.5.19-3"
NAME = f"com.mios.tweak_{VERSION}_iphoneos-arm64.deb"
HELPER = "var/jb/usr/libexec/mios-rollback"


def inputs():
    control = (HERE / "control").read_bytes()
    if not control.startswith(("Package: com.mios.tweak\nName: MiOS Rollback\nVersion: " +
                               VERSION + "\nArchitecture: iphoneos-arm64\n").encode()):
        raise ValueError("Unexpected package identity")
    script = (HERE / "rollback.sh").read_bytes()
    if (script.count(b"\nphase=utility\n") != 1 or
            not script.startswith(b"#!/var/jb/bin/sh\n") or
            f" le '{VERSION}'".encode() not in script):
        raise ValueError("Unexpected rollback dispatcher")
    files = {"DEBIAN/control": (control, 0o644), HELPER: (script, 0o755)}
    for stage in ("preinst", "postinst"):
        fixed = script.replace(b"\nphase=utility\n", f"\nphase={stage}\n".encode())
        files["DEBIAN/" + stage] = fixed, 0o755
    return files


def audit(path):
    archive = path.read_bytes()
    members = runpy.run_path(str(HERE.parent / "check-package.py"))["ar_members"](archive)
    if list(members) != ["debian-binary", "control.tar.xz", "data.tar.xz"] or members["debian-binary"] != b"2.0\n":
        raise ValueError("Unexpected Debian archive members")
    expected = inputs()
    actual = {}
    for member, prefix in (("control.tar.xz", "DEBIAN/"), ("data.tar.xz", "")):
        seen = set()
        directories = {str(p) for name in expected if name.startswith(prefix)
                       for p in PurePosixPath(name[len(prefix):]).parents}
        if not prefix:
            directories = {str(p) for p in PurePosixPath(HELPER).parents}
        with tarfile.open(fileobj=io.BytesIO(members[member]), mode="r:xz") as tar:
            for entry in tar:
                name = str(PurePosixPath(entry.name))
                if name in seen or entry.uid or entry.gid:
                    raise ValueError("Duplicate or unexpected ownership: " + name)
                seen.add(name)
                if entry.isdir() and name in directories and entry.mode == 0o755:
                    continue
                key = prefix + name
                if not entry.isreg() or key not in expected or key in actual:
                    raise ValueError("Unexpected file or link: " + name)
                if key.startswith("DEBIAN/") != bool(prefix):
                    raise ValueError("File in wrong archive: " + name)
                actual[key] = tar.extractfile(entry).read(), entry.mode
    if actual != expected:
        raise ValueError("Wrong installer or payload contents/modes")
    return {"package": path.name, "version": VERSION, "sha256": hashlib.sha256(archive).hexdigest(),
            "control": ["control", "preinst", "postinst"], "payload": ["/" + HELPER],
            "native_binaries": 0, "active_filters": 0, "device_tested": False}


def build(destination):
    with tempfile.TemporaryDirectory() as temporary:
        root = Path(temporary) / "pkg"
        for name, (payload, mode) in inputs().items():
            file = root / name
            file.parent.mkdir(exist_ok=True, parents=True)
            file.write_bytes(payload)
            file.chmod(mode)
            if mode == 0o755:
                subprocess.run(["/bin/sh", "-n", str(file)], check=True)
        for directory in (root, *root.rglob("*")):
            if directory.is_dir():
                directory.chmod(0o755)
            os.utime(directory, (1700000000, 1700000000))
        candidate = Path(temporary) / NAME
        subprocess.run(["dpkg-deb", "--root-owner-group", "-Zxz", "--build", str(root), str(candidate)],
                       env=dict(os.environ, SOURCE_DATE_EPOCH="1700000000"), check=True, stdout=subprocess.PIPE)
        report = audit(candidate)
        destination.mkdir(parents=True, exist_ok=True)
        with (destination / NAME).open("xb") as target:
            target.write(candidate.read_bytes())
        return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    args = parser.add_mutually_exclusive_group(required=True)
    args.add_argument("--out", type=Path, help="directory for a new file, existing package never overwritten")
    args.add_argument("--check", type=Path, help="compare an existing archive with these sources")
    options = parser.parse_args()
    print(json.dumps(build(options.out) if options.out else audit(options.check), indent=2))

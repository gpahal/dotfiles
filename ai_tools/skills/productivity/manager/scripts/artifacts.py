"""Hash explicitly staged inputs and share immutable, content-addressed files between workers."""

import fcntl
import hashlib
import json
import os
from pathlib import Path
import stat
import tempfile


def require(ok, reason):
    if not ok:
        raise SystemExit(reason)


def file_hash(path, output=None):
    require(not path.name.startswith(".env"), "Exclude environment files")
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(fd, "rb") as stream:
        before = os.fstat(fd)
        require(stat.S_ISREG(before.st_mode), "Expected a regular file")
        h = hashlib.sha256()
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
            if output:
                output.write(block)
        after = path.lstat()
        require((before.st_ino, before.st_ctime_ns) == (after.st_ino, after.st_ctime_ns),
                "Input changed during hashing")
    return h.hexdigest()


def fingerprint(directory, description):
    """The caller prepares a frozen snapshot, including any relevant ignored and untracked inputs."""
    spec = json.loads(description)
    require(isinstance(spec, dict) and spec.get("deterministic") is True, "Only deterministic work can be shared")
    require(all(spec.get(k) for k in ("argv", "toolchain", "platform", "dependencies"))
            and isinstance(spec.get("settings"), dict), "Incomplete computation description")
    root = Path(directory)
    require(root.is_dir() and not root.is_symlink(), "Expected a snapshot directory")
    inputs = []

    def walk(folder):
        for path in sorted(folder.iterdir()):
            mode = path.lstat().st_mode
            require(path.name != ".git" and not path.name.startswith(".env")
                    and (stat.S_ISDIR(mode) or stat.S_ISREG(mode)), "Unsafe snapshot entry")
            inputs.append([str(path.relative_to(root)), mode, file_hash(path) if stat.S_ISREG(mode) else None])
            if stat.S_ISDIR(mode):
                walk(path)

    walk(root)
    require(inputs, "Empty snapshot")
    return hashlib.sha256(json.dumps([spec, inputs], sort_keys=True).encode()).hexdigest()


def directory(root, create=False):
    scratch = root / ".scratch"
    parent = scratch.lstat()
    require(stat.S_ISDIR(parent.st_mode) and parent.st_uid == os.getuid() and not parent.st_mode & 0o022,
            "Unsafe scratch directory")
    store = scratch / "manager-artifacts"
    if create:
        store.mkdir(mode=0o700, exist_ok=True)
    info = store.lstat()
    require(stat.S_ISDIR(info.st_mode) and info.st_uid == os.getuid() and not info.st_mode & 0o077,
            "Unsafe artifact directory")
    return store


def location(root, digest):
    require(len(digest) == 64 and all(c in "0123456789abcdef" for c in digest), "Expected SHA-256")
    return directory(root) / digest


def private_file(info):
    return stat.S_ISREG(info.st_mode) and info.st_uid == os.getuid() and stat.S_IMODE(info.st_mode) == 0o400


def stamp(path):
    info = path.lstat()
    require(private_file(info), "Expected a private read-only artifact")
    return [info.st_dev, info.st_ino, info.st_ctime_ns, info.st_size]


def verify(root, digest):
    path = location(root, digest)
    stamp(path)
    require(file_hash(path) == digest, "Artifact digest mismatch")
    return path


def publish(root, source):
    store = directory(root, create=True)
    with tempfile.NamedTemporaryFile(dir=store, delete=False) as tmp:
        try:
            digest = file_hash(Path(source), tmp)
            tmp.flush()
            os.fchmod(tmp.fileno(), 0o400)
            os.fsync(tmp.fileno())
            target = store / digest
            # Serialize only publishers of this digest. Keep a valid inode so existing
            # acceptances stay valid, but atomically repair a corrupt or missing file.
            lock = os.open(store / (digest + ".lock"), os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600)
            try:
                fcntl.flock(lock, fcntl.LOCK_EX)
                try:
                    info = target.lstat()
                except FileNotFoundError:
                    info = None
                if info is None or not private_file(info) or file_hash(target) != digest:
                    os.replace(tmp.name, target)
            finally:
                os.close(lock)
        finally:
            Path(tmp.name).unlink(missing_ok=True)
    return digest

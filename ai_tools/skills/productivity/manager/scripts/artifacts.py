"""Hash explicitly staged inputs and share immutable, content-addressed files between workers."""

import contextlib
import errno
import fcntl
import grp
import hashlib
import json
import os
from pathlib import Path
import pwd
import secrets
import stat


def require(ok, reason):
    if not ok:
        raise SystemExit(reason)


def only_owner_writes(fd):
    """Whether only the owner can write to an open directory descriptor. On Linux, group write is
    allowed when there is no extended access ACL and every enumerated group record for the GID is
    the owner's private primary group: under Ubuntu's umask 002 every directory a tool creates is
    group-writable. On macOS, a directory without the group-write bit is checked only by mode bits."""
    info = os.fstat(fd)
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o002:
        return False
    if not info.st_mode & 0o020:
        return True
    if not hasattr(os, "getxattr"):
        return False
    try:
        os.getxattr(fd, "system.posix_acl_access")
        return False
    except OSError as error:
        if error.errno != getattr(errno, "ENODATA", None):
            return False
    try:
        owner = pwd.getpwuid(info.st_uid)
        group = grp.getgrgid(info.st_gid)
    except KeyError:
        return False
    matches = [g for g in grp.getgrall() if g.gr_gid == info.st_gid]
    if (owner.pw_gid != info.st_gid or len(matches) != 1
            or not all(g.gr_name == owner.pw_name and set(g.gr_mem) <= {owner.pw_name} for g in (group, *matches))):
        return False
    users = pwd.getpwall()
    return (any(u.pw_uid == info.st_uid and u.pw_gid == info.st_gid for u in users)
            and all(u.pw_uid == info.st_uid for u in users if u.pw_gid == info.st_gid))


def file_hash(path, output=None, dir_fd=None):
    require(not os.path.basename(os.fspath(path)).startswith(".env"), "Exclude environment files")
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=dir_fd)
    with os.fdopen(fd, "rb") as stream:
        before = os.fstat(fd)
        require(stat.S_ISREG(before.st_mode), "Expected a regular file")
        h = hashlib.sha256()
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
            if output:
                output.write(block)
        after = os.lstat(path, dir_fd=dir_fd)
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


def check_digest(digest):
    require(len(digest) == 64 and all(c in "0123456789abcdef" for c in digest), "Expected SHA-256")


@contextlib.contextmanager
def open_store(root, create=False):
    scratch = root / ".scratch"
    parent = os.open(scratch, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        require(only_owner_writes(parent), "Unsafe scratch directory")
        if create:
            try:
                os.mkdir("manager-artifacts", 0o700, dir_fd=parent)
            except FileExistsError:
                pass
        store_fd = os.open("manager-artifacts", os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=parent)
    finally:
        os.close(parent)
    try:
        info = os.fstat(store_fd)
        require(stat.S_ISDIR(info.st_mode) and info.st_uid == os.getuid() and not info.st_mode & 0o077,
                "Unsafe artifact directory")
        yield store_fd, scratch / "manager-artifacts"
    finally:
        os.close(store_fd)


def private_file(info):
    return stat.S_ISREG(info.st_mode) and info.st_uid == os.getuid() and stat.S_IMODE(info.st_mode) == 0o400


def artifact_info(store_fd, digest):
    info = os.lstat(digest, dir_fd=store_fd)
    require(private_file(info), "Expected a private read-only artifact")
    return info


def stamp(root, digest):
    check_digest(digest)
    with open_store(root) as (store_fd, _):
        info = artifact_info(store_fd, digest)
        return [info.st_dev, info.st_ino, info.st_ctime_ns, info.st_size]


def verify(root, digest):
    check_digest(digest)
    with open_store(root) as (store_fd, store_path):
        artifact_info(store_fd, digest)
        require(file_hash(digest, dir_fd=store_fd) == digest, "Artifact digest mismatch")
        return store_path / digest


def publish(root, source):
    with open_store(root, create=True) as (store_fd, _):
        tmp_name = f".tmp-{os.getpid()}-{secrets.token_hex(8)}"
        tmp_fd = os.open(tmp_name, os.O_RDWR | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=store_fd)
        try:
            with os.fdopen(tmp_fd, "wb") as tmp:
                digest = file_hash(Path(source), tmp)
                tmp.flush()
                os.fchmod(tmp.fileno(), 0o400)
                os.fsync(tmp.fileno())
            # Serialize only publishers of this digest. Keep a valid inode so existing
            # acceptances stay valid, but atomically repair a corrupt or missing file.
            lock = os.open(digest + ".lock", os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600, dir_fd=store_fd)
            try:
                fcntl.flock(lock, fcntl.LOCK_EX)
                try:
                    info = os.lstat(digest, dir_fd=store_fd)
                except FileNotFoundError:
                    info = None
                if info is None or not private_file(info) or file_hash(digest, dir_fd=store_fd) != digest:
                    os.replace(tmp_name, digest, src_dir_fd=store_fd, dst_dir_fd=store_fd)
            finally:
                os.close(lock)
        finally:
            try:
                os.unlink(tmp_name, dir_fd=store_fd)
            except FileNotFoundError:
                pass
    return digest

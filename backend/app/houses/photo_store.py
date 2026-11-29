"""Photo files on disk, in PHOTO_DIR (default backend/storage/photos, outside Git).

File names are random UUIDs only: never a House ID, a name or a phone number.
A new file is written to a hidden temp file in the same folder, flushed to disk,
then renamed into place, so a half-written photo never has a real name.
"""

import os
import re
import uuid
from collections.abc import AsyncIterator
from pathlib import Path

from app.config import get_settings
from app.db import after_commit

NAME_RE = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")


class TooLarge(Exception):
    pass


def photo_dir() -> Path:
    folder = get_settings().photo_dir
    folder.mkdir(parents=True, exist_ok=True, mode=0o700)
    return folder


def path_for(name: str) -> Path:
    if not isinstance(name, str) or not NAME_RE.fullmatch(name):
        raise ValueError("not a photo file name")
    return photo_dir() / name


def write(data: bytes) -> str:
    """Store bytes under a new random name and return that name."""
    folder, name = photo_dir(), str(uuid.uuid4())
    tmp = folder / f".{name}.tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, folder / name)
    except BaseException:
        tmp.unlink(missing_ok=True)
        raise
    return name


def read(name: str) -> bytes | None:
    try:
        return path_for(name).read_bytes()
    except FileNotFoundError:
        return None


def remove(name: str) -> None:
    path_for(name).unlink(missing_ok=True)


def remove_after_commit(conn, names) -> None:
    """Remove these files once the request's transaction has committed."""
    for name in names:
        after_commit(conn, lambda name=name: remove(name))


def stored_names() -> set[str]:
    """Photo files in PHOTO_DIR (UUID names only; temp files and others ignored)."""
    return {p.name for p in photo_dir().iterdir() if p.is_file() and NAME_RE.fullmatch(p.name)}


def stale_temp_files(older_than) -> list[Path]:
    """Hidden temp files left by an interrupted upload (older than a datetime)."""
    return [
        p for p in photo_dir().iterdir()
        if p.is_file() and p.name.startswith(".") and p.name.endswith(".tmp")
        and p.stat().st_mtime < older_than.timestamp()
    ]


async def read_capped(chunks: AsyncIterator[bytes], cap: int) -> bytes:
    """Read a request body, but stop as soon as it is bigger than cap."""
    data = bytearray()
    async for chunk in chunks:
        data += chunk
        if len(data) > cap:
            raise TooLarge
    return bytes(data)

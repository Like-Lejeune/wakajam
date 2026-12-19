"""Stockage des vidéos sur disque et lecture par plages (Range) pour le lecteur vidéo."""

import os
import re
import uuid
from pathlib import Path

from fastapi import HTTPException, Request, UploadFile, status
from fastapi.responses import Response, StreamingResponse

from app.core.config import settings

CHUNK = 1024 * 1024
ALLOWED_TYPES = {"video/mp4", "video/quicktime", "video/webm", "video/x-matroska"}
EXT_BY_TYPE = {"video/mp4": ".mp4", "video/quicktime": ".mov", "video/webm": ".webm", "video/x-matroska": ".mkv"}


def media_root() -> Path:
    root = Path(settings.media_dir).resolve()
    root.mkdir(parents=True, exist_ok=True)
    return root


def resolve(rel_path: str) -> Path:
    """Chemin absolu d'un fichier stocké, sans possibilité de sortir du dossier média."""
    root = media_root()
    path = (root / rel_path).resolve()
    if root not in path.parents:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Chemin invalide")
    return path


async def save_video(upload: UploadFile, axis_id: int) -> tuple[str, int]:
    """Écrit le fichier par morceaux (sans tout charger en mémoire). Renvoie (chemin relatif, taille)."""
    ctype = (upload.content_type or "").split(";")[0].strip()
    if ctype not in ALLOWED_TYPES:
        raise HTTPException(status.HTTP_415_UNSUPPORTED_MEDIA_TYPE, "Vidéo MP4, MOV, WebM ou MKV attendue")
    rel = f"videos/axis-{axis_id}/{uuid.uuid4().hex}{EXT_BY_TYPE[ctype]}"
    path = resolve(rel)
    path.parent.mkdir(parents=True, exist_ok=True)
    limit = settings.max_video_mb * 1024 * 1024
    size = 0
    try:
        with open(path, "wb") as f:
            while chunk := await upload.read(CHUNK):
                size += len(chunk)
                if size > limit:
                    raise HTTPException(
                        status.HTTP_413_REQUEST_ENTITY_TOO_LARGE, f"Vidéo trop lourde (maximum {settings.max_video_mb} Mo)"
                    )
                f.write(chunk)
    except BaseException:
        path.unlink(missing_ok=True)
        raise
    if size == 0:
        path.unlink(missing_ok=True)
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Fichier vide")
    return rel, size


def delete_file(rel_path: str) -> None:
    try:
        resolve(rel_path).unlink(missing_ok=True)
    except HTTPException:
        pass


_RANGE = re.compile(r"bytes=(\d*)-(\d*)$")


def range_response(request: Request, path: Path, content_type: str) -> Response:
    """Réponse 200 ou 206 selon l'en-tête Range, pour permettre l'avance rapide dans la vidéo."""
    if not path.is_file():
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Fichier vidéo introuvable")
    size = path.stat().st_size
    headers = {"Accept-Ranges": "bytes", "Content-Type": content_type}

    header = request.headers.get("range")
    start, end = 0, size - 1
    partial = False
    if header:
        m = _RANGE.match(header.strip())
        if not m or (not m.group(1) and not m.group(2)):
            return Response(status_code=416, headers={"Content-Range": f"bytes */{size}"})
        if m.group(1):
            start = int(m.group(1))
            end = int(m.group(2)) if m.group(2) else size - 1
        else:  # suffixe : les N derniers octets
            start = max(0, size - int(m.group(2)))
        end = min(end, size - 1)
        if start > end or start >= size:
            return Response(status_code=416, headers={"Content-Range": f"bytes */{size}"})
        partial = True

    length = end - start + 1

    def body():
        with open(path, "rb") as f:
            f.seek(start)
            remaining = length
            while remaining > 0:
                chunk = f.read(min(CHUNK, remaining))
                if not chunk:
                    break
                remaining -= len(chunk)
                yield chunk

    headers["Content-Length"] = str(length)
    if partial:
        headers["Content-Range"] = f"bytes {start}-{end}/{size}"
    return StreamingResponse(body(), status_code=206 if partial else 200, headers=headers)


def disk_usage_ok() -> bool:
    return os.access(media_root(), os.W_OK)

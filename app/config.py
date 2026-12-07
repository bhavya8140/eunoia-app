import os
from pathlib import Path
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit

BACKEND_DIR = Path(__file__).resolve().parent.parent
DATABASE_PATH = BACKEND_DIR / "eunoia.db"

_raw_database_url = (
    os.getenv("EUNOIA_DATABASE_URL")
    or os.getenv("DATABASE_URL")
)

if _raw_database_url:
    if _raw_database_url.startswith("postgres://"):
        _raw_database_url = _raw_database_url.replace(
            "postgres://", "postgresql+asyncpg://", 1
        )
    elif _raw_database_url.startswith("postgresql://"):
        _raw_database_url = _raw_database_url.replace(
            "postgresql://", "postgresql+asyncpg://", 1
        )
    # Neon URLs may include channel_binding=require, which asyncpg does not accept.
    # Remove only that libpq-specific option while preserving all other query parameters.
    _parts = urlsplit(_raw_database_url)
    _query_items = parse_qsl(_parts.query, keep_blank_values=True)
    _sslmode = next((value.lower() for key, value in _query_items if key.lower() == "sslmode"), None)
    _query = [
        (key, value) for key, value in _query_items
        if key.lower() not in {"channel_binding", "sslmode"}
    ]
    _raw_database_url = urlunsplit((
        _parts.scheme, _parts.netloc, _parts.path, urlencode(_query), _parts.fragment
    ))
    DATABASE_URL = _raw_database_url
    # asyncpg uses the "ssl" connect argument, not libpq's "sslmode" URL option.
    DATABASE_CONNECT_ARGS = {}
    if _sslmode in {"require", "verify-ca", "verify-full"}:
        DATABASE_CONNECT_ARGS["ssl"] = _sslmode
    elif _sslmode == "disable":
        DATABASE_CONNECT_ARGS["ssl"] = False
    elif _sslmode in {"allow", "prefer"}:
        DATABASE_CONNECT_ARGS["ssl"] = _sslmode
else:
    DATABASE_URL = f"sqlite+aiosqlite:///{DATABASE_PATH.as_posix()}"
    DATABASE_CONNECT_ARGS = {"check_same_thread": False}

APP_NAME = "Eunoia"
APP_VERSION = "1.0.0"

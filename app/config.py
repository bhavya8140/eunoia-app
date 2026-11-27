import os
from pathlib import Path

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
    DATABASE_URL = _raw_database_url
else:
    DATABASE_URL = f"sqlite+aiosqlite:///{DATABASE_PATH.as_posix()}"

APP_NAME = "Eunoia"
APP_VERSION = "1.0.0"

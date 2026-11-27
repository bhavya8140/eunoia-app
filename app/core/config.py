import os
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parents[3]
BACKEND_ROOT = PROJECT_ROOT / "backend"

class Settings:
    APP_NAME: str = "Eunoia"
    APP_VERSION: str = "1.0.0"
    DATABASE_URL: str = os.getenv(
        "DATABASE_URL",
        f"sqlite+aiosqlite:///{(BACKEND_ROOT / 'eunoia.db').as_posix()}"
    )
    SECRET_KEY: str = os.getenv(
        "SECRET_KEY",
        "CHANGE_THIS_BEFORE_PRODUCTION"
    )
    ACCESS_TOKEN_EXPIRE_MINUTES: int = 30

settings = Settings()

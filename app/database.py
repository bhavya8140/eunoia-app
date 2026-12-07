import asyncio
import logging

from sqlalchemy import text
from sqlalchemy.exc import DBAPIError
from sqlalchemy.ext.asyncio import create_async_engine, async_sessionmaker, AsyncSession
from sqlalchemy.orm import DeclarativeBase
from app.config import DATABASE_URL, DATABASE_CONNECT_ARGS


logger = logging.getLogger(__name__)


class Base(DeclarativeBase):
    pass


engine = create_async_engine(
    DATABASE_URL,
    echo=False,
    connect_args=DATABASE_CONNECT_ARGS,
    pool_pre_ping=True,
    pool_recycle=300,
)

AsyncSessionLocal = async_sessionmaker(
    bind=engine,
    class_=AsyncSession,
    expire_on_commit=False
)


async def init_db():
    # Import models so SQLAlchemy registers every table.
    from app import models

    # Neon/hosted Postgres can close a connection during a cold start.
    # Retry transient connection failures instead of failing the whole API boot.
    for attempt in range(5):
        try:
            async with engine.begin() as connection:
                if connection.dialect.name == "postgresql":
                    await connection.execute(
                        text("ALTER TABLE users ADD COLUMN IF NOT EXISTS google_sub VARCHAR(255)")
                    )
                    await connection.execute(
                        text("CREATE UNIQUE INDEX IF NOT EXISTS ix_users_google_sub ON users (google_sub)")
                    )

                await connection.run_sync(Base.metadata.create_all)
            return
        except DBAPIError:
            await engine.dispose()
            if attempt == 4:
                logger.exception("Database initialization failed after 5 attempts")
                raise
            delay = min(2 ** attempt, 8)
            logger.warning(
                "Database initialization attempt %s/5 failed; retrying in %s seconds",
                attempt + 1,
                delay,
                exc_info=True,
            )
            await asyncio.sleep(delay)


async def get_db():
    async with AsyncSessionLocal() as session:
        yield session


async def close_db():
    await engine.dispose()

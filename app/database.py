from sqlalchemy import text
from sqlalchemy.ext.asyncio import create_async_engine, async_sessionmaker, AsyncSession
from sqlalchemy.orm import DeclarativeBase
from app.config import DATABASE_URL


class Base(DeclarativeBase):
    pass


engine = create_async_engine(
    DATABASE_URL,
    echo=False,
    connect_args={"check_same_thread": False}
    if DATABASE_URL.startswith("sqlite") else {}
)

AsyncSessionLocal = async_sessionmaker(
    bind=engine,
    class_=AsyncSession,
    expire_on_commit=False
)


async def init_db():
    # Import models so SQLAlchemy registers every table.
    from app import models

    async with engine.begin() as connection:
        # Non-destructive compatibility migration for existing Neon databases.
        # The previous users table predates Google sign-in and has no google_sub.
        if connection.dialect.name == "postgresql":
            await connection.execute(
                text("ALTER TABLE users ADD COLUMN IF NOT EXISTS google_sub VARCHAR(255)")
            )
            await connection.execute(
                text("CREATE UNIQUE INDEX IF NOT EXISTS ix_users_google_sub ON users (google_sub)")
            )

        await connection.run_sync(Base.metadata.create_all)


async def get_db():
    async with AsyncSessionLocal() as session:
        yield session


async def close_db():
    await engine.dispose()

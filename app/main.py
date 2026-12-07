import os
from contextlib import asynccontextmanager
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.database import init_db, close_db
from app.routers.auth import router as auth_router
from app.routers.workspaces import router as workspace_router
from app.routers.messages import router as message_router
from app.routers.privacy import router as privacy_router
from app.routers.intelligence import router as intelligence_router

@asynccontextmanager
async def lifespan(app: FastAPI):
    await init_db()
    yield
    await close_db()

app = FastAPI(
    title="Eunoia API",
    description="Communication and collaboration platform",
    version="1.0.0",
    lifespan=lifespan
)


_allowed_origins = [
    origin.strip()
    for origin in os.getenv("EUNOIA_ALLOWED_ORIGINS", "").split(",")
    if origin.strip()
]

_allowed_origins.extend([
    "http://localhost",
    "http://127.0.0.1",
])

app.add_middleware(
    CORSMiddleware,
    allow_origins=list(set(_allowed_origins)),
    allow_origin_regex=r"^http://(localhost|127\.0\.0\.1)(:\d+)?$",
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(auth_router)
app.include_router(workspace_router)
app.include_router(message_router)
app.include_router(privacy_router)
app.include_router(intelligence_router)

@app.get("/")
async def root():
    return {"application": "Eunoia", "status": "running"}

@app.get("/health")
async def health():
    return {"status": "healthy"}

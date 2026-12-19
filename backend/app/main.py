from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.middleware.gzip import GZipMiddleware

from app.api.routes import annotations, auth, axes, billing, me, organizations, survey, telemetry
from app.core.config import settings

app = FastAPI(title="WakaJam — API", version="0.6.0")

app.add_middleware(GZipMiddleware, minimum_size=1000)  # paquets hors ligne plus légers
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(auth.router)
app.include_router(me.router)
app.include_router(axes.router)
app.include_router(annotations.router)
app.include_router(survey.router)
app.include_router(telemetry.router)
app.include_router(billing.router)
app.include_router(organizations.router)


@app.get("/health")
def health():
    return {"status": "ok"}

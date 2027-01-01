"""Score de conduite (méthode v1, à ajuster avec les données du pilote).

Calculé à partir des points enregistrés par le téléphone pendant un trajet sur un axe :
- distance : somme des écarts de PK entre deux points proches dans le temps ;
- excès de vitesse : temps passé au-dessus de la limite + tolérance (10 %, au moins 5 km/h),
  regroupé en épisodes d'au moins EPISODE_MIN_S secondes ;
- freinages brusques : décélération plus forte que HARSH_BRAKE_MS2, comptés une fois par
  fenêtre de BRAKE_GAP_S secondes.

Score sur 100 : 100 − pénalité d'excès (part du temps en excès) − pénalité par épisode
(rapportée aux 100 km) − pénalité de freinage (rapportée aux 100 km, sur au moins 30 km), borné entre 0 et 100.
Un trajet de moins de MIN_DISTANCE_KM n'a pas de score : trop court pour être juste.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import datetime

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models import Annotation, Segment, TrackPoint, Trip
from app.models.enums import AnnotationCategory, AnnotationStatus

HARSH_BRAKE_MS2 = -3.5
BRAKE_GAP_S = 5.0
EPISODE_MIN_S = 5.0
MAX_GAP_S = 10.0  # au-delà, deux points ne sont pas reliés (tunnel, arrêt de l'enregistrement)
MIN_DISTANCE_KM = 2.0
# Les épisodes et freinages sont rapportés aux 100 km, mais sur au moins 30 km :
# sur un trajet court, un seul freinage ne doit pas faire tomber le score à zéro.
MIN_BASIS_KM = 30.0

PENALTY_PER_PCT_OVER = 0.8
PENALTY_PER_EPISODE_100KM = 2.0
PENALTY_PER_BRAKE_100KM = 3.0


def tolerance(limit: int) -> float:
    return max(5.0, limit * 0.1)


@dataclass
class SpeedingEpisode:
    pk_start_m: float
    pk_end_m: float
    max_speed_kmh: float
    limit_kmh: int
    duration_s: float


@dataclass
class TripScore:
    trip_id: str
    axis_id: int
    started_at: datetime
    distance_km: float = 0.0
    duration_s: float = 0.0
    over_s: float = 0.0
    harsh_brakes: int = 0
    episodes: list[SpeedingEpisode] = field(default_factory=list)
    score: int | None = None

    @property
    def over_pct(self) -> float:
        return 100 * self.over_s / self.duration_s if self.duration_s else 0.0


class LimitResolver:
    """Limite en vigueur à un PK, dans un sens : zone de limitation, sinon dernier panneau
    dépassé, sinon limite du tronçon. Même règle que l'application mobile."""

    def __init__(self, db: Session, axis_id: int):
        self.zones: list[tuple[float, float, str, int]] = []
        self.signs: list[tuple[float, str, int]] = []
        anns = db.scalars(select(Annotation).where(
            Annotation.axis_id == axis_id,
            Annotation.category == AnnotationCategory.limitation_vitesse,
            Annotation.status == AnnotationStatus.validee,
        ))
        for a in anns:
            v = (a.attributes or {}).get("limit_kmh")
            if not isinstance(v, (int, float)):
                continue
            if a.pk_end_m is not None:
                self.zones.append((a.pk_m, a.pk_end_m, a.direction, round(v)))
            else:
                self.signs.append((a.pk_m, a.direction, round(v)))
        self.segments = [(s.pk_start_m, s.pk_end_m, s.speed_limit_kmh) for s in db.scalars(
            select(Segment).where(Segment.axis_id == axis_id).order_by(Segment.pk_start_m))]

    @staticmethod
    def _applies(direction: str, travel: str) -> bool:
        return direction == "both" or direction == travel

    def limit(self, pk: float, travel: str) -> int | None:
        for start, end, d, v in self.zones:
            if self._applies(d, travel) and start <= pk <= end:
                return v
        best, best_behind = None, float("inf")
        for spk, d, v in self.signs:
            if not self._applies(d, travel):
                continue
            behind = pk - spk if travel == "forward" else spk - pk
            if 0 <= behind < best_behind:
                best, best_behind = v, behind
        if best is not None:
            return best
        for start, end, v in self.segments:
            if start <= pk < end:
                return v
        return None


def score_trip(db: Session, trip: Trip, limits: LimitResolver | None = None) -> TripScore:
    limits = limits or LimitResolver(db, trip.axis_id)
    travel = trip.direction if trip.direction in ("forward", "backward") else "forward"
    pts = db.scalars(select(TrackPoint).where(TrackPoint.trip_id == trip.id).order_by(TrackPoint.recorded_at)).all()
    res = TripScore(trip_id=str(trip.id), axis_id=trip.axis_id, started_at=trip.started_at)

    run: dict | None = None
    last_brake: datetime | None = None
    prev = None
    for p in pts:
        if p.accel_long_min is not None and p.accel_long_min <= HARSH_BRAKE_MS2:
            if last_brake is None or (p.recorded_at - last_brake).total_seconds() >= BRAKE_GAP_S:
                res.harsh_brakes += 1
                last_brake = p.recorded_at
        if prev is not None and prev.pk_m is not None and p.pk_m is not None:
            dt = (p.recorded_at - prev.recorded_at).total_seconds()
            if 0 < dt <= MAX_GAP_S:
                res.duration_s += dt
                res.distance_km += abs(p.pk_m - prev.pk_m) / 1000
                lim = limits.limit(p.pk_m, travel)
                speed = p.speed_kmh
                over = lim is not None and speed is not None and speed > lim + tolerance(lim)
                if over:
                    res.over_s += dt
                    if run is None:
                        run = {"start": prev.pk_m, "end": p.pk_m, "max": speed, "limit": lim, "dur": dt}
                    else:
                        run["end"] = p.pk_m
                        run["max"] = max(run["max"], speed)
                        run["limit"] = min(run["limit"], lim)
                        run["dur"] += dt
                if not over:
                    _close(res, run)
                    run = None
            else:
                _close(res, run)
                run = None
        prev = p
    _close(res, run)

    if res.distance_km >= MIN_DISTANCE_KM:
        per100 = 100 / max(res.distance_km, MIN_BASIS_KM)
        penalty = (PENALTY_PER_PCT_OVER * res.over_pct
                   + PENALTY_PER_EPISODE_100KM * len(res.episodes) * per100
                   + PENALTY_PER_BRAKE_100KM * res.harsh_brakes * per100)
        res.score = max(0, min(100, round(100 - penalty)))
    return res


def _close(res: TripScore, run: dict | None) -> None:
    if run and run["dur"] >= EPISODE_MIN_S:
        lo, hi = sorted((run["start"], run["end"]))
        res.episodes.append(SpeedingEpisode(pk_start_m=lo, pk_end_m=hi, max_speed_kmh=round(run["max"], 1),
                                            limit_kmh=run["limit"], duration_s=run["dur"]))


def combine(scores: list[TripScore]) -> int | None:
    """Score d'une période : moyenne des trajets notés, pondérée par la distance."""
    rated = [s for s in scores if s.score is not None]
    total = sum(s.distance_km for s in rated)
    if not rated or total == 0:
        return None
    return round(sum(s.score * s.distance_km for s in rated) / total)

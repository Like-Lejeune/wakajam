import type { TrackPoint } from "./api/types";

export interface TrackPosition {
  lon: number;
  lat: number;
  pk: number | null;
  speedKmh: number | null;
}

/** Tolérance hors des bornes de la trace avant de dire « pas de position ». */
const EDGE_TOLERANCE_MS = 3000;
/** Au-delà de cet écart entre deux points GPS, on ne devine pas la position. */
const MAX_GAP_MS = 15000;

/** Position interpolée sur la trace à l'instant `offsetMs` de la vidéo (trace triée par offset). */
export function positionAt(track: TrackPoint[], offsetMs: number): TrackPosition | null {
  if (track.length === 0) return null;
  const first = track[0];
  const last = track[track.length - 1];
  if (offsetMs < first.offset_ms - EDGE_TOLERANCE_MS || offsetMs > last.offset_ms + EDGE_TOLERANCE_MS) return null;
  if (offsetMs <= first.offset_ms) return toPos(first);
  if (offsetMs >= last.offset_ms) return toPos(last);

  // Recherche dichotomique du segment [i, i+1] qui contient offsetMs
  let lo = 0;
  let hi = track.length - 1;
  while (hi - lo > 1) {
    const mid = (lo + hi) >> 1;
    if (track[mid].offset_ms <= offsetMs) lo = mid;
    else hi = mid;
  }
  const a = track[lo];
  const b = track[hi];
  const span = b.offset_ms - a.offset_ms;
  if (span > MAX_GAP_MS) return null;
  const t = span === 0 ? 0 : (offsetMs - a.offset_ms) / span;
  const mix = (x: number | null, y: number | null) => (x == null || y == null ? (x ?? y) : x + t * (y - x));
  return {
    lon: a.lon + t * (b.lon - a.lon),
    lat: a.lat + t * (b.lat - a.lat),
    pk: mix(a.pk_m, b.pk_m),
    speedKmh: mix(a.speed_kmh, b.speed_kmh),
  };
}

function toPos(p: TrackPoint): TrackPosition {
  return { lon: p.lon, lat: p.lat, pk: p.pk_m, speedKmh: p.speed_kmh };
}

export function formatClock(ms: number): string {
  const s = Math.max(0, Math.floor(ms / 1000));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const sec = s % 60;
  const mm = String(m).padStart(2, "0");
  const ss = String(sec).padStart(2, "0");
  return h > 0 ? `${h}:${mm}:${ss}` : `${mm}:${ss}`;
}

export function formatSize(bytes: number | null): string {
  if (!bytes) return "—";
  if (bytes >= 1e9) return `${(bytes / 1e9).toFixed(1)} Go`;
  if (bytes >= 1e6) return `${Math.round(bytes / 1e6)} Mo`;
  return `${Math.max(1, Math.round(bytes / 1e3))} Ko`;
}

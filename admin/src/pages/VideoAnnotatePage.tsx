import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { Link, useNavigate, useParams } from "react-router-dom";
import { api } from "../api/client";
import type { Annotation, AnnotationInput, LineFeature, SurveyVideoDetail } from "../api/types";
import { useAuth } from "../auth/AuthContext";
import { CATEGORY_LABELS, STATUS_COLORS, formatPk, isReviewer } from "../categories";
import AnnotationDetails from "../components/AnnotationDetails";
import AnnotationForm from "../components/AnnotationForm";
import AxisMap, { type Draft } from "../components/AxisMap";
import { formatClock, positionAt, type TrackPosition } from "../track";

type Mode = { kind: "watch" } | { kind: "create"; offsetMs: number } | { kind: "edit"; id: string };

/** Annotation depuis une vidéo de relevé : la carte suit la lecture. */
export default function VideoAnnotatePage() {
  const { user } = useAuth();
  const navigate = useNavigate();
  const params = useParams();
  const axisId = Number(params.axisId);
  const videoId = params.videoId!;

  const videoEl = useRef<HTMLVideoElement>(null);
  const [video, setVideo] = useState<SurveyVideoDetail | null>(null);
  // L'adresse de lecture reste fixe : la changer rechargerait la vidéo au début.
  const [streamUrl, setStreamUrl] = useState<string | null>(null);
  const resumeAt = useRef<number | null>(null);
  const [line, setLine] = useState<LineFeature | null>(null);
  const [annotations, setAnnotations] = useState<Annotation[]>([]);
  const [currentMs, setCurrentMs] = useState(0);
  const [playing, setPlaying] = useState(false);
  const [follow, setFollow] = useState(true);
  const [shiftMs, setShiftMs] = useState(0); // recalage en cours, pas encore enregistré
  const [mode, setMode] = useState<Mode>({ kind: "watch" });
  const [draft, setDraft] = useState<Draft | null>(null);
  const [pickingEnd, setPickingEnd] = useState(false);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [focus, setFocus] = useState<{ lon: number; lat: number } | null>(null);
  const [error, setError] = useState<string | null>(null);
  const lastFollow = useRef(0);

  const loadVideo = useCallback(
    () =>
      api.getVideo(videoId).then((d) => {
        setVideo(d);
        setStreamUrl((u) => u ?? d.stream_url);
      }),
    [videoId],
  );

  /** Le lien de lecture expire au bout de deux heures : on en redemande un et on reprend au même instant. */
  async function refreshStream() {
    const el = videoEl.current;
    resumeAt.current = el ? el.currentTime : null;
    try {
      const d = await api.getVideo(videoId);
      setVideo(d);
      setStreamUrl(d.stream_url);
    } catch (e) {
      setError((e as Error).message);
    }
  }
  const loadAnnotations = useCallback(
    () => api.listAnnotations({ axis_id: axisId }).then(setAnnotations),
    [axisId],
  );

  useEffect(() => {
    Promise.all([loadVideo(), api.axisGeojson(axisId).then(setLine), loadAnnotations()]).catch((e: Error) =>
      setError(e.message),
    );
  }, [axisId, loadVideo, loadAnnotations]);

  const position: TrackPosition | null = useMemo(
    () => (video ? positionAt(video.track, currentMs + shiftMs) : null),
    [video, currentMs, shiftMs],
  );

  // La carte suit la lecture (au plus une fois par seconde, pour rester fluide)
  useEffect(() => {
    if (!follow || !position || mode.kind !== "watch") return;
    const now = Date.now();
    if (now - lastFollow.current < 1000) return;
    lastFollow.current = now;
    setFocus({ lon: position.lon, lat: position.lat });
  }, [position, follow, mode.kind]);

  const trackLine = useMemo(
    () => (video ? video.track.map((p) => [p.lon, p.lat] as [number, number]) : null),
    [video],
  );
  const videoAnnotations = useMemo(
    () =>
      annotations
        .filter((a) => a.survey_video_id === videoId && a.video_offset_ms != null)
        .sort((a, b) => a.video_offset_ms! - b.video_offset_ms!),
    [annotations, videoId],
  );
  const selected = annotations.find((a) => a.id === selectedId) ?? null;

  function seek(ms: number) {
    const el = videoEl.current;
    if (!el) return;
    el.currentTime = Math.max(0, ms / 1000);
    setCurrentMs(el.currentTime * 1000);
  }

  function togglePlay() {
    const el = videoEl.current;
    if (!el) return;
    if (el.paused) void el.play();
    else el.pause();
  }

  const annotateHere = useCallback(() => {
    const el = videoEl.current;
    if (!position || !el) return;
    el.pause();
    setSelectedId(null);
    setMode({ kind: "create", offsetMs: Math.round(el.currentTime * 1000) });
    setDraft({ lon: position.lon, lat: position.lat });
    setPickingEnd(false);
  }, [position]);

  // Raccourcis clavier (sauf pendant la saisie dans un champ)
  useEffect(() => {
    function onKey(e: KeyboardEvent) {
      const t = e.target as HTMLElement;
      if (t.closest("input, textarea, select")) return;
      const el = videoEl.current;
      if (!el) return;
      if (e.key === " ") {
        e.preventDefault();
        togglePlay();
      } else if (e.key === "ArrowLeft") seek(el.currentTime * 1000 - 2000);
      else if (e.key === "ArrowRight") seek(el.currentTime * 1000 + 2000);
      else if (e.key === ",") seek(el.currentTime * 1000 - 200);
      else if (e.key === ".") seek(el.currentTime * 1000 + 200);
      else if (e.key.toLowerCase() === "a" && mode.kind === "watch") annotateHere();
    }
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [annotateHere, mode.kind]);

  function onMapClick(lon: number, lat: number) {
    if (mode.kind === "watch") return; // en lecture, on annote depuis la vidéo
    if (pickingEnd) {
      setDraft((d) => (d ? { ...d, endLon: lon, endLat: lat } : d));
      setPickingEnd(false);
    } else {
      setDraft((d) => (d ? { ...d, lon, lat } : { lon, lat }));
    }
  }

  function onSelect(id: string) {
    if (mode.kind !== "watch") return;
    setSelectedId(id);
    const a = annotations.find((x) => x.id === id);
    if (a?.survey_video_id === videoId && a.video_offset_ms != null) seek(a.video_offset_ms);
  }

  function cancel() {
    setMode({ kind: "watch" });
    setDraft(null);
    setPickingEnd(false);
  }

  async function save(input: AnnotationInput, submit: boolean) {
    let saved: Annotation;
    if (mode.kind === "edit") {
      const { axis_id: _a, end_lon: _e1, end_lat: _e2, survey_video_id: _v, video_offset_ms: _o, ...rest } = input;
      void [_a, _e1, _e2, _v, _o];
      saved = await api.updateAnnotation(mode.id, rest);
    } else {
      saved = await api.createAnnotation(input);
    }
    if (submit && (saved.status === "brouillon" || saved.status === "rejetee")) saved = await api.submit(saved.id);
    cancel();
    setSelectedId(saved.id);
    await loadAnnotations();
  }

  async function saveShift() {
    if (!shiftMs) return;
    try {
      await api.resyncVideo(videoId, shiftMs);
      setShiftMs(0);
      await loadVideo();
    } catch (e) {
      setError((e as Error).message);
    }
  }

  async function removeVideo() {
    if (!confirm("Supprimer cette vidéo ? Les annotations sont conservées.")) return;
    try {
      await api.deleteVideo(videoId);
      navigate(`/axes/${axisId}`);
    } catch (e) {
      setError((e as Error).message);
    }
  }

  if (!user) return null;

  return (
    <div className="map-page video-page">
      <aside className="sidebar">
        <p>
          <Link to={`/axes/${axisId}`}>← Carte de l'axe</Link>
        </p>
        {error && <p className="error">{error}</p>}
        {video && (
          <>
            <video
              ref={videoEl}
              src={streamUrl ?? undefined}
              className="player"
              preload="metadata"
              onTimeUpdate={(e) => setCurrentMs(e.currentTarget.currentTime * 1000)}
              onSeeked={(e) => setCurrentMs(e.currentTarget.currentTime * 1000)}
              onPlay={() => setPlaying(true)}
              onPause={() => setPlaying(false)}
              onError={() => {
                if (resumeAt.current === null) void refreshStream();
              }}
              onLoadedMetadata={(e) => {
                if (resumeAt.current !== null) {
                  e.currentTarget.currentTime = resumeAt.current;
                  resumeAt.current = null;
                }
                const d = e.currentTarget.duration;
                if (Number.isFinite(d) && !video.duration_ms) api.setVideoDuration(videoId, d * 1000).catch(() => {});
              }}
              controls
            />
            <div className="row between small">
              <span>
                {formatClock(currentMs)}
                {position?.pk != null && ` · ${formatPk(position.pk)}`}
                {position?.speedKmh != null && ` · ${Math.round(position.speedKmh)} km/h`}
              </span>
              {!position && <span className="warning-inline">Pas de position GPS à cet instant</span>}
            </div>

            {mode.kind === "watch" && (
              <>
                <div className="row">
                  <button onClick={togglePlay}>{playing ? "Pause" : "Lecture"}</button>
                  <button className="primary" disabled={!position} onClick={annotateHere}>
                    Annoter ici (A)
                  </button>
                  <label className="check small">
                    <input type="checkbox" checked={follow} onChange={(e) => setFollow(e.target.checked)} />
                    La carte suit
                  </label>
                </div>
                <p className="muted small">
                  Espace : lecture/pause · ← → : 2 s · , . : 0,2 s · A : annoter
                </p>

                <details className="sync">
                  <summary>Caler la trace sur l'image {shiftMs !== 0 && `(${shiftMs > 0 ? "+" : ""}${shiftMs / 1000} s)`}</summary>
                  <p className="muted small">
                    Mettez la vidéo en pause sur un repère visible (pont, carrefour), puis déplacez le point orange jusqu'à
                    ce repère.
                  </p>
                  <div className="row">
                    <button className="small" onClick={() => setShiftMs((s) => s - 1000)}>◀ 1 s</button>
                    <button className="small" onClick={() => setShiftMs((s) => s - 200)}>◀ 0,2 s</button>
                    <button className="small" onClick={() => setShiftMs((s) => s + 200)}>0,2 s ▶</button>
                    <button className="small" onClick={() => setShiftMs((s) => s + 1000)}>1 s ▶</button>
                  </div>
                  <div className="row">
                    <button className="small primary" disabled={!shiftMs} onClick={saveShift}>
                      Enregistrer le calage
                    </button>
                    <button className="small link" disabled={!shiftMs} onClick={() => setShiftMs(0)}>
                      Annuler
                    </button>
                  </div>
                </details>
              </>
            )}
          </>
        )}

        {mode.kind !== "watch" && draft ? (
          <AnnotationForm
            axisId={axisId}
            draft={draft}
            existing={mode.kind === "edit" ? annotations.find((a) => a.id === mode.id) ?? null : null}
            pickingEnd={pickingEnd}
            onPickEnd={setPickingEnd}
            onClearEnd={() => setDraft((d) => (d ? { lon: d.lon, lat: d.lat } : d))}
            onSave={save}
            onCancel={cancel}
            videoLink={mode.kind === "create" ? { survey_video_id: videoId, video_offset_ms: mode.offsetMs } : null}
          />
        ) : selected ? (
          <>
            <AnnotationDetails
              annotation={selected}
              user={user}
              onEdit={() => {
                setMode({ kind: "edit", id: selected.id });
                setDraft({ lon: selected.lon, lat: selected.lat });
              }}
              onChanged={(a) => {
                if (!a) setSelectedId(null);
                loadAnnotations();
              }}
            />
            <button className="link" onClick={() => setSelectedId(null)}>
              ← Annotations de la vidéo
            </button>
          </>
        ) : (
          <>
            <h3>Annotations de cette vidéo ({videoAnnotations.length})</h3>
            <ul className="ann-list">
              {videoAnnotations.map((a) => (
                <li
                  key={a.id}
                  onClick={() => {
                    setSelectedId(a.id);
                    seek(a.video_offset_ms!);
                  }}
                >
                  <span className="dot" style={{ background: STATUS_COLORS[a.status] }} />
                  <span>{CATEGORY_LABELS[a.category]}</span>
                  <span className="muted small">{formatClock(a.video_offset_ms!)}</span>
                </li>
              ))}
              {videoAnnotations.length === 0 && <li className="muted">Aucune annotation pour le moment.</li>}
            </ul>
            {isReviewer(user.role) && (
              <button className="link danger" onClick={removeVideo}>
                Supprimer la vidéo
              </button>
            )}
          </>
        )}
      </aside>
      <AxisMap
        axis={line}
        segments={null}
        annotations={annotations}
        selectedId={selectedId}
        draft={draft}
        onMapClick={onMapClick}
        onSelect={onSelect}
        focus={focus}
        track={trackLine}
        cursor={position ? { lon: position.lon, lat: position.lat } : null}
      />
    </div>
  );
}

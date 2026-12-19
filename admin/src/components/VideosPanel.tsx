import { useEffect, useState, type ChangeEvent, type FormEvent } from "react";
import { Link } from "react-router-dom";
import { api, uploadForm } from "../api/client";
import type { SurveyVideo } from "../api/types";
import { formatPk } from "../categories";
import { formatClock, formatSize } from "../track";

/** Vidéos de relevé d'un axe : liste et envoi. */
export default function VideosPanel({ axisId }: { axisId: number }) {
  const [videos, setVideos] = useState<SurveyVideo[]>([]);
  const [open, setOpen] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const load = () =>
    api
      .listVideos(axisId)
      .then(setVideos)
      .catch((e: Error) => setError(e.message));

  useEffect(() => {
    load();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [axisId]);

  return (
    <section className="videos">
      <div className="row between">
        <h3>Vidéos de relevé</h3>
        <button className="small" onClick={() => setOpen((o) => !o)}>
          {open ? "Fermer" : "Envoyer une vidéo"}
        </button>
      </div>
      {error && <p className="error">{error}</p>}
      {open && (
        <UploadForm
          axisId={axisId}
          onDone={() => {
            setOpen(false);
            load();
          }}
        />
      )}
      <ul className="ann-list">
        {videos.map((v) => (
          <li key={v.id}>
            <Link to={`/axes/${axisId}/videos/${v.id}`} className="grow">
              {new Date(v.started_at).toLocaleString("fr-FR")} · {v.direction === "forward" ? "aller" : "retour"}
            </Link>
            <span className="muted small">
              {v.duration_ms ? formatClock(v.duration_ms) : formatSize(v.size_bytes)}
              {v.pk_min != null && v.pk_max != null && ` · ${formatPk(v.pk_min)} → ${formatPk(v.pk_max)}`}
              {v.track_points === 0 && " · sans trace GPS"}
            </span>
          </li>
        ))}
        {videos.length === 0 && <li className="muted">Aucune vidéo pour cet axe.</li>}
      </ul>
    </section>
  );
}

/** Convertit une date locale du navigateur en valeur pour <input type="datetime-local">. */
function toLocalInput(d: Date): string {
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}`;
}

function UploadForm({ axisId, onDone }: { axisId: number; onDone: () => void }) {
  const [video, setVideo] = useState<File | null>(null);
  const [track, setTrack] = useState<File | null>(null);
  const [direction, setDirection] = useState<"forward" | "backward">("forward");
  const [startedAt, setStartedAt] = useState("");
  const [guess, setGuess] = useState<string | null>(null);
  const [progress, setProgress] = useState<number | null>(null);
  const [error, setError] = useState<string | null>(null);

  function onVideo(e: ChangeEvent<HTMLInputElement>) {
    const f = e.target.files?.[0] ?? null;
    setVideo(f);
    setGuess(null);
    if (!f) return;
    // Sur un téléphone, la date du fichier est en général la FIN de l'enregistrement :
    // on propose début = date du fichier − durée, à vérifier.
    const el = document.createElement("video");
    const url = URL.createObjectURL(f);
    el.preload = "metadata";
    el.onloadedmetadata = () => {
      const start = new Date(f.lastModified - el.duration * 1000);
      if (!Number.isNaN(start.getTime())) {
        setStartedAt(toLocalInput(start));
        setGuess(`Heure proposée d'après le fichier (durée ${formatClock(el.duration * 1000)}) : à vérifier.`);
      }
      URL.revokeObjectURL(url);
    };
    el.onerror = () => URL.revokeObjectURL(url);
    el.src = url;
  }

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    if (!video || !startedAt) return;
    const form = new FormData();
    form.append("axis_id", String(axisId));
    form.append("direction", direction);
    form.append("started_at", new Date(startedAt).toISOString());
    form.append("video", video);
    if (track) form.append("track", track);
    setError(null);
    setProgress(0);
    try {
      await uploadForm<SurveyVideo>("/survey-videos", form, setProgress);
      onDone();
    } catch (err) {
      setError((err as Error).message);
    } finally {
      setProgress(null);
    }
  }

  return (
    <form className="panel-form card" onSubmit={onSubmit}>
      <label>
        Vidéo (MP4, MOV, WebM)
        <input type="file" accept="video/mp4,video/quicktime,video/webm,video/x-matroska" onChange={onVideo} required />
      </label>
      <label>
        Trace GPS (.gpx ou .json, facultatif)
        <input type="file" accept=".gpx,.json" onChange={(e) => setTrack(e.target.files?.[0] ?? null)} />
      </label>
      <label>
        Sens de circulation
        <select value={direction} onChange={(e) => setDirection(e.target.value as "forward" | "backward")}>
          <option value="forward">Aller (PK croissants)</option>
          <option value="backward">Retour (PK décroissants)</option>
        </select>
      </label>
      <label>
        Heure de la première image
        <input type="datetime-local" step={1} value={startedAt} onChange={(e) => setStartedAt(e.target.value)} required />
      </label>
      {guess && <p className="muted small">{guess}</p>}
      {progress !== null && (
        <div className="progress">
          <div style={{ width: `${Math.round(progress * 100)}%` }} />
          <span>{Math.round(progress * 100)} %</span>
        </div>
      )}
      {error && <p className="error">{error}</p>}
      <button className="primary" disabled={!video || !startedAt || progress !== null}>
        Envoyer
      </button>
    </form>
  );
}

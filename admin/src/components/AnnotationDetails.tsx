import { useEffect, useState } from "react";
import { api } from "../api/client";
import type { Annotation, HistoryEntry, User } from "../api/types";
import { CATEGORY_FIELDS, CATEGORY_LABELS, DIRECTION_LABELS, STATUS_COLORS, STATUS_LABELS, formatPk, isReviewer } from "../categories";

const ACTION_LABELS: Record<string, string> = {
  create: "Création",
  update: "Modification",
  submit: "Soumission",
  validate: "Validation",
  reject: "Rejet",
};

interface Props {
  annotation: Annotation;
  user: User;
  onEdit: () => void;
  onChanged: (a: Annotation | null) => void;
}

export default function AnnotationDetails({ annotation: a, user, onEdit, onChanged }: Props) {
  const [history, setHistory] = useState<HistoryEntry[] | null>(null);
  const [comment, setComment] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    setHistory(null);
    setComment("");
    setError(null);
  }, [a.id, a.version, a.status]);

  const mine = a.author_id === user.id;
  const reviewer = isReviewer(user.role);
  const canEdit = reviewer || (mine && (a.status === "brouillon" || a.status === "rejetee"));
  const canSubmit = canEdit && (a.status === "brouillon" || a.status === "rejetee");
  const canReview = reviewer && (a.status === "soumise" || a.status === "a_verifier");

  async function run(fn: () => Promise<Annotation | void>, removed = false) {
    setBusy(true);
    setError(null);
    try {
      const res = await fn();
      onChanged(removed ? null : (res as Annotation));
    } catch (err) {
      setError((err as Error).message);
    } finally {
      setBusy(false);
    }
  }

  const labels = Object.fromEntries((CATEGORY_FIELDS[a.category] ?? []).map((f) => [f.key, f.label]));

  return (
    <div className="details">
      <h3>{CATEGORY_LABELS[a.category]}</h3>
      <p>
        <span className="badge" style={{ background: STATUS_COLORS[a.status] }}>
          {STATUS_LABELS[a.status]}
        </span>{" "}
        <span className="muted">
          {formatPk(a.pk_m)}
          {a.pk_end_m != null && ` → ${formatPk(a.pk_end_m)}`} · v{a.version}
        </span>
      </p>
      <dl>
        <dt>Sens</dt>
        <dd>{DIRECTION_LABELS[a.direction]}</dd>
        {Object.entries(a.attributes).map(([k, v]) => (
          <div key={k} className="dl-row">
            <dt>{labels[k] ?? k}</dt>
            <dd>{v === true ? "Oui" : String(v)}</dd>
          </div>
        ))}
        {a.voice_note && (
          <>
            <dt>Précision lue</dt>
            <dd>{a.voice_note}</dd>
          </>
        )}
        {a.review_comment && (
          <>
            <dt>Commentaire de revue</dt>
            <dd>{a.review_comment}</dd>
          </>
        )}
      </dl>

      {error && <p className="error">{error}</p>}

      <div className="row">
        {canEdit && (
          <button onClick={onEdit} disabled={busy}>
            Modifier
          </button>
        )}
        {canSubmit && (
          <button className="primary" disabled={busy} onClick={() => run(() => api.submit(a.id))}>
            Soumettre
          </button>
        )}
        {canEdit && (
          <button
            className="link danger"
            disabled={busy}
            onClick={() => confirm("Supprimer cette annotation ?") && run(() => api.deleteAnnotation(a.id), true)}
          >
            Supprimer
          </button>
        )}
      </div>

      {canReview && (
        <div className="review">
          <label>
            Commentaire (obligatoire pour un rejet)
            <textarea rows={2} value={comment} onChange={(e) => setComment(e.target.value)} />
          </label>
          <div className="row">
            <button className="primary" disabled={busy} onClick={() => run(() => api.validate(a.id, comment))}>
              Valider
            </button>
            <button
              className="danger"
              disabled={busy || !comment.trim()}
              onClick={() => run(() => api.reject(a.id, comment.trim()))}
            >
              Rejeter
            </button>
          </div>
        </div>
      )}

      <div className="history">
        {history === null ? (
          <button className="link" onClick={() => api.history(a.id).then(setHistory).catch((e: Error) => setError(e.message))}>
            Voir l'historique
          </button>
        ) : (
          <ol>
            {history.map((h, i) => (
              <li key={i}>
                <strong>{ACTION_LABELS[h.action] ?? h.action}</strong> · v{h.version} ·{" "}
                <span className="muted">{new Date(h.changed_at).toLocaleString("fr-FR")}</span>
              </li>
            ))}
          </ol>
        )}
      </div>
    </div>
  );
}

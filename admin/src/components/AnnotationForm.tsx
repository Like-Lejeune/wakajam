import { useEffect, useState, type FormEvent } from "react";
import type { Annotation, AnnotationInput, Category, Direction } from "../api/types";
import {
  CATEGORIES,
  CATEGORY_FIELDS,
  CATEGORY_LABELS,
  DIRECTION_LABELS,
  REQUIRED_FIELDS,
  ZONE_CATEGORIES,
  type FieldDef,
} from "../categories";
import type { Draft } from "./AxisMap";

interface Props {
  axisId: number;
  draft: Draft;
  existing: Annotation | null;
  pickingEnd: boolean;
  onPickEnd: (on: boolean) => void;
  onClearEnd: () => void;
  onSave: (input: AnnotationInput, submit: boolean) => Promise<void>;
  onCancel: () => void;
  /** Lien vers l'instant de la vidéo de relevé, pour une annotation faite depuis la vidéo. */
  videoLink?: { survey_video_id: string; video_offset_ms: number } | null;
}

export default function AnnotationForm(props: Props) {
  const { existing, draft } = props;
  const [category, setCategory] = useState<Category>(existing?.category ?? "virage");
  const [direction, setDirection] = useState<Direction>(existing?.direction ?? "both");
  const [attrs, setAttrs] = useState<Record<string, unknown>>(existing?.attributes ?? {});
  const [voiceNote, setVoiceNote] = useState(existing?.voice_note ?? "");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    setCategory(existing?.category ?? "virage");
    setDirection(existing?.direction ?? "both");
    setAttrs(existing?.attributes ?? {});
    setVoiceNote(existing?.voice_note ?? "");
    setError(null);
  }, [existing]);

  const fields = CATEGORY_FIELDS[category] ?? [];
  const isZone = ZONE_CATEGORIES.has(category);
  const hasEnd = draft.endLon != null && draft.endLat != null;

  function setAttr(key: string, value: unknown) {
    setAttrs((a) => {
      const next = { ...a };
      if (value === "" || value === null || value === undefined || value === false) delete next[key];
      else next[key] = value;
      return next;
    });
  }

  async function save(e: FormEvent | null, submit: boolean) {
    e?.preventDefault();
    const missing = (REQUIRED_FIELDS[category] ?? []).filter((k) => attrs[k] === undefined);
    if (missing.length) {
      setError("Champ obligatoire manquant : " + fields.filter((f) => missing.includes(f.key)).map((f) => f.label).join(", "));
      return;
    }
    // Garde seulement les attributs de la catégorie choisie
    const keep = new Set(fields.map((f) => f.key));
    const cleanAttrs = Object.fromEntries(Object.entries(attrs).filter(([k]) => keep.has(k)));
    setBusy(true);
    setError(null);
    try {
      await props.onSave(
        {
          axis_id: props.axisId,
          category,
          lon: draft.lon,
          lat: draft.lat,
          end_lon: isZone && hasEnd ? draft.endLon : null,
          end_lat: isZone && hasEnd ? draft.endLat : null,
          direction,
          attributes: cleanAttrs,
          voice_note: voiceNote.trim() || null,
          ...(props.videoLink ?? {}),
        },
        submit,
      );
    } catch (err) {
      setError((err as Error).message);
    } finally {
      setBusy(false);
    }
  }

  return (
    <form className="panel-form" onSubmit={(e) => save(e, false)}>
      <h3>{existing ? "Modifier l'annotation" : "Nouvelle annotation"}</h3>
      <p className="muted small">
        Position : {draft.lat.toFixed(6)}, {draft.lon.toFixed(6)} — cliquer sur la carte pour la déplacer.
      </p>

      <label>
        Catégorie
        <select value={category} onChange={(e) => setCategory(e.target.value as Category)}>
          {CATEGORIES.map((c) => (
            <option key={c} value={c}>
              {CATEGORY_LABELS[c]}
            </option>
          ))}
        </select>
      </label>

      {fields.map((f) => (
        <Field key={f.key} def={f} value={attrs[f.key]} onChange={(v) => setAttr(f.key, v)} />
      ))}

      {isZone && (
        <div className="zone">
          <span>Zone (facultatif) :</span>
          {hasEnd ? (
            <>
              <span className="muted small">fin définie</span>
              <button type="button" className="link" onClick={props.onClearEnd}>
                Retirer la fin
              </button>
            </>
          ) : (
            <button
              type="button"
              className={props.pickingEnd ? "small active" : "small"}
              onClick={() => props.onPickEnd(!props.pickingEnd)}
            >
              {props.pickingEnd ? "Cliquez la fin sur la carte…" : "Définir la fin de zone"}
            </button>
          )}
        </div>
      )}

      <label>
        Sens concerné
        <select value={direction} onChange={(e) => setDirection(e.target.value as Direction)}>
          {(Object.keys(DIRECTION_LABELS) as Direction[]).map((d) => (
            <option key={d} value={d}>
              {DIRECTION_LABELS[d]}
            </option>
          ))}
        </select>
      </label>

      <label>
        Précision lue par le guide (facultatif, 120 caractères)
        <input value={voiceNote} maxLength={120} onChange={(e) => setVoiceNote(e.target.value)} placeholder="Ex. : sortie de camions" />
      </label>

      {existing?.review_comment && existing.status === "rejetee" && (
        <p className="warning">Motif du rejet : {existing.review_comment}</p>
      )}
      {error && <p className="error">{error}</p>}

      <div className="row">
        <button type="submit" disabled={busy}>
          Enregistrer en brouillon
        </button>
        <button type="button" className="primary" disabled={busy} onClick={() => save(null, true)}>
          Enregistrer et soumettre
        </button>
        <button type="button" className="link" onClick={props.onCancel}>
          Annuler
        </button>
      </div>
    </form>
  );
}

function Field({ def, value, onChange }: { def: FieldDef; value: unknown; onChange: (v: unknown) => void }) {
  switch (def.type) {
    case "number":
      return (
        <label>
          {def.label}
          <input
            type="number"
            min={def.min}
            max={def.max}
            step={def.step}
            value={typeof value === "number" ? value : ""}
            onChange={(e) => onChange(e.target.value === "" ? null : Number(e.target.value))}
          />
        </label>
      );
    case "bool":
      return (
        <label className="check">
          <input type="checkbox" checked={value === true} onChange={(e) => onChange(e.target.checked)} />
          {def.label}
        </label>
      );
    case "text":
      return (
        <label>
          {def.label}
          <input maxLength={def.maxLength} value={typeof value === "string" ? value : ""} onChange={(e) => onChange(e.target.value)} />
        </label>
      );
    case "select":
      return (
        <label>
          {def.label}
          <select value={typeof value === "string" ? value : ""} onChange={(e) => onChange(e.target.value)}>
            {def.options.map((o) => (
              <option key={o.value} value={o.value}>
                {o.label}
              </option>
            ))}
          </select>
        </label>
      );
  }
}

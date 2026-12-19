import { useCallback, useEffect, useMemo, useState } from "react";
import { Link, useParams, useSearchParams } from "react-router-dom";
import { api } from "../api/client";
import type { Annotation, AnnotationInput, AnnotationStatus, Axis, FeatureCollection, LineFeature } from "../api/types";
import { useAuth } from "../auth/AuthContext";
import { CATEGORY_LABELS, STATUS_COLORS, STATUS_LABELS, formatPk } from "../categories";
import AnnotationDetails from "../components/AnnotationDetails";
import AnnotationForm from "../components/AnnotationForm";
import AxisMap, { type Draft } from "../components/AxisMap";
import VideosPanel from "../components/VideosPanel";

type Mode = { kind: "idle" } | { kind: "create" } | { kind: "edit"; id: string };

const ALL_STATUSES = Object.keys(STATUS_LABELS) as AnnotationStatus[];

export default function AxisMapPage() {
  const { user } = useAuth();
  const axisId = Number(useParams().axisId);
  const [params, setParams] = useSearchParams();
  const statusFilter = (params.get("statut") as AnnotationStatus | null) ?? null;

  const [axis, setAxis] = useState<Axis | null>(null);
  const [line, setLine] = useState<LineFeature | null>(null);
  const [segments, setSegments] = useState<FeatureCollection | null>(null);
  const [annotations, setAnnotations] = useState<Annotation[]>([]);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [mode, setMode] = useState<Mode>({ kind: "idle" });
  const [draft, setDraft] = useState<Draft | null>(null);
  const [pickingEnd, setPickingEnd] = useState(false);
  const [focus, setFocus] = useState<{ lon: number; lat: number } | null>(null);
  const [error, setError] = useState<string | null>(null);

  const loadAnnotations = useCallback(
    () =>
      api
        .listAnnotations({ axis_id: axisId, status: statusFilter ?? undefined })
        .then(setAnnotations)
        .catch((e: Error) => setError(e.message)),
    [axisId, statusFilter],
  );

  useEffect(() => {
    Promise.all([api.getAxis(axisId), api.axisGeojson(axisId), api.segments(axisId)])
      .then(([a, l, s]) => {
        setAxis(a);
        setLine(l);
        setSegments(s);
      })
      .catch((e: Error) => setError(e.message));
  }, [axisId]);

  useEffect(() => {
    loadAnnotations();
  }, [loadAnnotations]);

  const selected = useMemo(() => annotations.find((a) => a.id === selectedId) ?? null, [annotations, selectedId]);

  function onMapClick(lon: number, lat: number) {
    if (mode.kind === "idle") {
      setSelectedId(null);
      setMode({ kind: "create" });
      setDraft({ lon, lat });
      setPickingEnd(false);
      return;
    }
    if (pickingEnd) {
      setDraft((d) => (d ? { ...d, endLon: lon, endLat: lat } : d));
      setPickingEnd(false);
    } else {
      setDraft((d) => (d ? { ...d, lon, lat } : { lon, lat }));
    }
  }

  function onSelect(id: string) {
    if (mode.kind !== "idle") return; // pas de changement de sélection pendant la saisie
    setSelectedId(id);
  }

  function startEdit(a: Annotation) {
    setMode({ kind: "edit", id: a.id });
    setDraft({ lon: a.lon, lat: a.lat });
    setPickingEnd(false);
  }

  function cancel() {
    setMode({ kind: "idle" });
    setDraft(null);
    setPickingEnd(false);
  }

  async function save(input: AnnotationInput, submit: boolean) {
    let saved: Annotation;
    if (mode.kind === "edit") {
      const { axis_id: _ignored, end_lon: _e1, end_lat: _e2, ...rest } = input;
      void _ignored;
      void _e1;
      void _e2;
      saved = await api.updateAnnotation(mode.id, rest);
    } else {
      saved = await api.createAnnotation(input);
    }
    if (submit && (saved.status === "brouillon" || saved.status === "rejetee")) saved = await api.submit(saved.id);
    cancel();
    setSelectedId(saved.id);
    await loadAnnotations();
  }

  function setStatusFilter(s: AnnotationStatus | null) {
    const next = new URLSearchParams(params);
    if (s) next.set("statut", s);
    else next.delete("statut");
    setParams(next, { replace: true });
  }

  if (!user) return null;

  const counts = annotations.reduce<Record<string, number>>((acc, a) => ((acc[a.status] = (acc[a.status] ?? 0) + 1), acc), {});

  return (
    <div className="map-page">
      <aside className="sidebar">
        <p>
          <Link to="/axes">← Axes</Link>
        </p>
        <h2>{axis?.name ?? "…"}</h2>
        {axis && (
          <p className="muted small">
            {axis.code} · {axis.length_m ? `${(axis.length_m / 1000).toFixed(1)} km` : ""} · {axis.segment_count} tronçons
          </p>
        )}
        {error && <p className="error">{error}</p>}

        {mode.kind !== "idle" && draft ? (
          <AnnotationForm
            axisId={axisId}
            draft={draft}
            existing={mode.kind === "edit" ? annotations.find((a) => a.id === mode.id) ?? null : null}
            pickingEnd={pickingEnd}
            onPickEnd={setPickingEnd}
            onClearEnd={() => setDraft((d) => (d ? { lon: d.lon, lat: d.lat } : d))}
            onSave={save}
            onCancel={cancel}
          />
        ) : selected ? (
          <>
            <AnnotationDetails
              annotation={selected}
              user={user}
              onEdit={() => startEdit(selected)}
              onChanged={(a) => {
                if (!a) setSelectedId(null);
                loadAnnotations();
              }}
            />
            <button className="link" onClick={() => setSelectedId(null)}>
              ← Retour à la liste
            </button>
          </>
        ) : (
          <>
            <p className="hint">Cliquez sur la carte, au bord de la route, pour ajouter une annotation.</p>
            <div className="filters">
              <button className={statusFilter === null ? "chip active" : "chip"} onClick={() => setStatusFilter(null)}>
                Toutes
              </button>
              {ALL_STATUSES.map((s) => (
                <button
                  key={s}
                  className={statusFilter === s ? "chip active" : "chip"}
                  style={{ borderColor: STATUS_COLORS[s] }}
                  onClick={() => setStatusFilter(s)}
                >
                  {STATUS_LABELS[s]}
                  {statusFilter === null && counts[s] ? ` (${counts[s]})` : ""}
                </button>
              ))}
            </div>
            <ul className="ann-list">
              {annotations.map((a) => (
                <li
                  key={a.id}
                  onClick={() => {
                    setSelectedId(a.id);
                    setFocus({ lon: a.lon, lat: a.lat });
                  }}
                >
                  <span className="dot" style={{ background: STATUS_COLORS[a.status] }} />
                  <span>{CATEGORY_LABELS[a.category]}</span>
                  <span className="muted small">{formatPk(a.pk_m)}</span>
                </li>
              ))}
              {annotations.length === 0 && <li className="muted">Aucune annotation.</li>}
            </ul>
            <VideosPanel axisId={axisId} />
          </>
        )}
      </aside>
      <AxisMap
        axis={line}
        segments={segments}
        annotations={annotations}
        selectedId={selectedId}
        draft={draft}
        onMapClick={onMapClick}
        onSelect={onSelect}
        focus={focus}
      />
    </div>
  );
}

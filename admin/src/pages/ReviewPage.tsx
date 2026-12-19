import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { api } from "../api/client";
import type { Annotation, Axis } from "../api/types";
import { CATEGORY_LABELS, formatPk } from "../categories";

interface Row {
  axis: Axis;
  pending: Annotation[];
}

/** File de validation : annotations soumises ou à vérifier, par axe. */
export default function ReviewPage() {
  const [rows, setRows] = useState<Row[] | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    (async () => {
      try {
        const axes = await api.listAxes();
        const result = await Promise.all(
          axes.map(async (axis) => {
            const [soumises, aVerifier] = await Promise.all([
              api.listAnnotations({ axis_id: axis.id, status: "soumise" }),
              api.listAnnotations({ axis_id: axis.id, status: "a_verifier" }),
            ]);
            return { axis, pending: [...aVerifier, ...soumises] };
          }),
        );
        setRows(result);
      } catch (e) {
        setError((e as Error).message);
      }
    })();
  }, []);

  const total = rows?.reduce((n, r) => n + r.pending.length, 0) ?? 0;

  return (
    <div className="page">
      <h2>Validation</h2>
      {error && <p className="error">{error}</p>}
      {rows === null ? (
        <p className="muted">Chargement…</p>
      ) : total === 0 ? (
        <p className="muted">Rien à valider pour le moment.</p>
      ) : (
        rows
          .filter((r) => r.pending.length > 0)
          .map(({ axis, pending }) => (
            <section key={axis.id} className="card">
              <h3>
                {axis.name} <span className="muted">({pending.length})</span>
              </h3>
              <p>
                <Link to={`/axes/${axis.id}?statut=soumise`}>Ouvrir la carte des annotations soumises</Link>
              </p>
              <table>
                <thead>
                  <tr>
                    <th>Catégorie</th>
                    <th>Position</th>
                    <th>Statut</th>
                    <th>Soumise le</th>
                  </tr>
                </thead>
                <tbody>
                  {pending.map((a) => (
                    <tr key={a.id}>
                      <td>{CATEGORY_LABELS[a.category]}</td>
                      <td>{formatPk(a.pk_m)}</td>
                      <td>{a.status === "a_verifier" ? "À vérifier" : "Soumise"}</td>
                      <td>{new Date(a.updated_at).toLocaleString("fr-FR")}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </section>
          ))
      )}
    </div>
  );
}

import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { ApiError, api } from "../api/client";
import type { FleetReport } from "../api/types";
import { useFleet } from "./FleetContext";

function thisMonth(): string {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}`;
}

const num = (v: number | null | undefined, digits = 0) =>
  v === null || v === undefined ? "—" : v.toLocaleString("fr-FR", { maximumFractionDigits: digits, minimumFractionDigits: digits });

function scoreClass(s: number | null): string {
  if (s === null) return "";
  if (s >= 80) return "score good";
  if (s >= 60) return "score mid";
  return "score low";
}

export default function ReportPage() {
  const { org } = useFleet();
  const [month, setMonth] = useState(thisMonth());
  const [report, setReport] = useState<FleetReport | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [needPay, setNeedPay] = useState(false);
  const [loading, setLoading] = useState(false);

  useEffect(() => {
    if (!org) return;
    setLoading(true);
    setError(null);
    setNeedPay(false);
    api
      .fleetReport(org.id, month)
      .then(setReport)
      .catch((err) => {
        setReport(null);
        if (err instanceof ApiError && err.status === 402) setNeedPay(true);
        setError(err instanceof Error ? err.message : String(err));
      })
      .finally(() => setLoading(false));
  }, [org, month]);

  if (!org) return <div className="page"><Link to="/flotte">Créez d'abord votre flotte.</Link></div>;

  const monthLabel = new Date(`${month}-01T12:00:00`).toLocaleDateString("fr-FR", { month: "long", year: "numeric" });

  return (
    <div className="page">
      <div className="row between">
        <div>
          <h2>Rapport de conduite</h2>
          <p className="muted small">
            {org.name} · {monthLabel}
          </p>
        </div>
        <div className="row no-print">
          <label>
            Mois
            <input type="month" value={month} max={thisMonth()} onChange={(e) => e.target.value && setMonth(e.target.value)} />
          </label>
          <button onClick={() => window.print()} disabled={!report}>
            Imprimer
          </button>
        </div>
      </div>

      {loading && <p className="muted">Calcul du rapport…</p>}
      {error && (
        <p className="error">
          {error} {needPay && <Link to="/flotte/abonnement">Voir les formules</Link>}
        </p>
      )}

      {report && (
        <>
          <div className="stats">
            <div className="card stat">
              <span className="muted small">Score de la flotte</span>
              <strong className={scoreClass(report.fleet_score)}>{report.fleet_score ?? "—"}</strong>
              <span className="muted small">sur 100, pondéré par la distance</span>
            </div>
            <div className="card stat">
              <span className="muted small">Distance sur les axes</span>
              <strong>{num(report.total_distance_km)} km</strong>
              <span className="muted small">{report.total_trips} trajet(s)</span>
            </div>
            <div className="card stat">
              <span className="muted small">Excès de vitesse</span>
              <strong>{report.drivers.reduce((a, d) => a + (d.speeding_episodes ?? 0), 0)}</strong>
              <span className="muted small">épisodes de 5 secondes ou plus</span>
            </div>
          </div>

          <div className="card">
            <h3>Par chauffeur</h3>
            <table>
              <thead>
                <tr>
                  <th>Chauffeur</th>
                  <th>Véhicule</th>
                  <th className="num">Trajets</th>
                  <th className="num">Distance</th>
                  <th className="num">Heures</th>
                  <th className="num">Temps en excès</th>
                  <th className="num">Excès</th>
                  <th className="num">Freinages brusques</th>
                  <th className="num">Score</th>
                </tr>
              </thead>
              <tbody>
                {report.drivers.length === 0 && (
                  <tr>
                    <td colSpan={9} className="muted">
                      Aucun chauffeur dans la flotte. <Link to="/flotte/chauffeurs">Ajouter des chauffeurs</Link>
                    </td>
                  </tr>
                )}
                {report.drivers.map((d) => (
                  <tr key={d.user_id}>
                    <td>
                      {d.full_name ?? d.phone}
                      <div className="muted small">{d.phone}</div>
                    </td>
                    <td>{d.vehicles.join(", ") || <span className="muted">—</span>}</td>
                    {d.shared ? (
                      <>
                        <td className="num">{d.trips}</td>
                        <td className="num">{num(d.distance_km, 1)} km</td>
                        <td className="num">{num(d.driving_hours, 1)}</td>
                        <td className="num">{num(d.over_speed_pct, 1)} %</td>
                        <td className="num">{d.speeding_episodes}</td>
                        <td className="num">{d.harsh_brakes}</td>
                        <td className="num">
                          <span className={scoreClass(d.score)}>{d.score ?? "—"}</span>
                        </td>
                      </>
                    ) : (
                      <td colSpan={7} className="muted small">
                        N'a pas accepté de partager son score avec la flotte (réglage dans l'application WakaJam).
                      </td>
                    )}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>

          <div className="card">
            <h3>Tronçons où la flotte dépasse le plus la limite</h3>
            {report.spots.length === 0 ? (
              <p className="muted">Aucun excès de vitesse ce mois-ci.</p>
            ) : (
              <table>
                <thead>
                  <tr>
                    <th>Axe</th>
                    <th>Tronçon</th>
                    <th className="num">Excès</th>
                    <th className="num">Chauffeurs</th>
                  </tr>
                </thead>
                <tbody>
                  {report.spots.map((s) => (
                    <tr key={`${s.axis_id}-${s.pk_start_km}`}>
                      <td>{s.axis_name}</td>
                      <td>
                        PK {s.pk_start_km} à {s.pk_end_km}
                      </td>
                      <td className="num">{s.episodes}</td>
                      <td className="num">{s.drivers}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </div>

          <details className="card method">
            <summary>Comment le score est calculé</summary>
            <p className="small">
              Chaque trajet sur un axe part de 100. On retire des points pour la part du temps passé au-dessus de la limite
              (au-delà de 10 % de tolérance, 5 km/h au moins), pour chaque excès d'au moins 5 secondes et pour chaque
              freinage brusque, ces deux derniers rapportés à la distance parcourue. Un trajet de moins de 2 km n'est pas
              noté. Le score du mois est la moyenne des trajets, pondérée par la distance. Les limites viennent des
              panneaux et zones relevés par WakaJam sur chaque axe. Méthode de départ, ajustée avec les retours du pilote.
            </p>
          </details>
        </>
      )}
    </div>
  );
}

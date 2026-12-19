import { useEffect, useState, type ChangeEvent, type FormEvent } from "react";
import { Link } from "react-router-dom";
import { api } from "../api/client";
import type { Axis } from "../api/types";
import { useAuth } from "../auth/AuthContext";
import { extractAxisLine } from "../geojson";

export default function AxesPage() {
  const { user } = useAuth();
  const [axes, setAxes] = useState<Axis[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [busyId, setBusyId] = useState<number | null>(null);

  const load = () =>
    api
      .listAxes()
      .then(setAxes)
      .catch((e: Error) => setError(e.message));

  useEffect(() => {
    load();
  }, []);

  async function resegment(id: number) {
    if (!confirm("Redécouper l'axe en tronçons ? Les annotations gardent leur position.")) return;
    setBusyId(id);
    try {
      await api.resegment(id);
      await load();
    } catch (e) {
      setError((e as Error).message);
    } finally {
      setBusyId(null);
    }
  }

  return (
    <div className="page">
      <h2>Axes</h2>
      {error && <p className="error">{error}</p>}
      <table>
        <thead>
          <tr>
            <th>Code</th>
            <th>Nom</th>
            <th className="num">Longueur</th>
            <th className="num">Tronçons</th>
            <th className="num">Version du paquet</th>
            <th />
          </tr>
        </thead>
        <tbody>
          {axes.map((a) => (
            <tr key={a.id}>
              <td>{a.code}</td>
              <td>
                <Link to={`/axes/${a.id}`}>{a.name}</Link>
              </td>
              <td className="num">{a.length_m ? `${(a.length_m / 1000).toFixed(1)} km` : "—"}</td>
              <td className="num">{a.segment_count}</td>
              <td className="num">{a.package_version}</td>
              <td className="actions">
                <Link to={`/axes/${a.id}`}>Annoter</Link>
                {user?.role === "admin" && (
                  <button className="link" disabled={busyId === a.id} onClick={() => resegment(a.id)}>
                    Redécouper
                  </button>
                )}
              </td>
            </tr>
          ))}
          {axes.length === 0 && (
            <tr>
              <td colSpan={6} className="muted">
                Aucun axe pour le moment.
              </td>
            </tr>
          )}
        </tbody>
      </table>
      {user?.role === "admin" && <CreateAxis onCreated={load} />}
    </div>
  );
}

function CreateAxis({ onCreated }: { onCreated: () => void }) {
  const [code, setCode] = useState("");
  const [name, setName] = useState("");
  const [coords, setCoords] = useState<[number, number][] | null>(null);
  const [reverse, setReverse] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function onFile(e: ChangeEvent<HTMLInputElement>) {
    setError(null);
    setCoords(null);
    const file = e.target.files?.[0];
    if (!file) return;
    try {
      setCoords(extractAxisLine(JSON.parse(await file.text())));
    } catch (err) {
      setError(`Fichier illisible : ${(err as Error).message}`);
    }
  }

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    if (!coords) return;
    setBusy(true);
    setError(null);
    try {
      const line = reverse ? [...coords].reverse() : coords;
      await api.createAxis({ code: code.trim(), name: name.trim(), coordinates: line });
      setCode("");
      setName("");
      setCoords(null);
      onCreated();
    } catch (err) {
      setError((err as Error).message);
    } finally {
      setBusy(false);
    }
  }

  const first = coords ? (reverse ? coords[coords.length - 1] : coords[0]) : null;

  return (
    <form className="card form-grid" onSubmit={onSubmit}>
      <h3>Nouvel axe</h3>
      <p className="muted">
        Importer le tracé au format GeoJSON (par exemple exporté depuis overpass turbo ou geojson.io). Le PK 0 est au
        premier point du tracé.
      </p>
      <label>
        Code
        <input value={code} onChange={(e) => setCode(e.target.value)} placeholder="YDE-PILOTE" required />
      </label>
      <label>
        Nom
        <input value={name} onChange={(e) => setName(e.target.value)} placeholder="Tronçon pilote" required />
      </label>
      <label>
        Tracé (.geojson)
        <input type="file" accept=".geojson,.json,application/geo+json,application/json" onChange={onFile} />
      </label>
      {coords && (
        <>
          <p className="muted">
            {coords.length} points. PK 0 : {first?.[1].toFixed(5)}, {first?.[0].toFixed(5)}
          </p>
          <label className="check">
            <input type="checkbox" checked={reverse} onChange={(e) => setReverse(e.target.checked)} />
            Inverser le sens (le PK 0 passe à l'autre extrémité)
          </label>
        </>
      )}
      {error && <p className="error">{error}</p>}
      <button className="primary" disabled={!coords || busy}>
        {busy ? "Création…" : "Créer et découper"}
      </button>
    </form>
  );
}

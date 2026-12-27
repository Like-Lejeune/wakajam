import { useCallback, useEffect, useMemo, useState, type FormEvent } from "react";
import { Link } from "react-router-dom";
import { ApiError, api } from "../api/client";
import type { Member, Vehicle } from "../api/types";
import { useFleet } from "./FleetContext";

export default function VehiclesPage() {
  const { org, overview, reload } = useFleet();
  const [vehicles, setVehicles] = useState<Vehicle[]>([]);
  const [members, setMembers] = useState<Member[]>([]);
  const [plate, setPlate] = useState("");
  const [label, setLabel] = useState("");
  const [driver, setDriver] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [needPay, setNeedPay] = useState(false);
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    if (!org) return;
    const [v, m] = await Promise.all([api.vehicles(org.id), api.members(org.id)]);
    setVehicles(v);
    setMembers(m);
  }, [org]);

  useEffect(() => {
    load().catch((e) => setError(String(e.message ?? e)));
  }, [load]);

  const byId = useMemo(() => new Map(members.map((m) => [m.user_id, m])), [members]);

  async function run(fn: () => Promise<unknown>) {
    setError(null);
    setNeedPay(false);
    try {
      await fn();
      await Promise.all([load(), reload()]);
    } catch (err) {
      if (err instanceof ApiError && err.status === 402) setNeedPay(true);
      setError(err instanceof Error ? err.message : String(err));
    }
  }

  async function onAdd(e: FormEvent) {
    e.preventDefault();
    if (!org) return;
    setBusy(true);
    await run(async () => {
      await api.addVehicle(org.id, { plate: plate.trim(), label: label.trim() || null, driver_phone: driver.trim() || null });
      setPlate("");
      setLabel("");
      setDriver("");
    });
    setBusy(false);
  }

  if (!org) return <div className="page"><Link to="/flotte">Créez d'abord votre flotte.</Link></div>;

  return (
    <div className="page">
      <div className="row between">
        <h2>Véhicules</h2>
        <span className="muted">
          {overview?.active_vehicles ?? 0} actif(s) sur {overview?.paid_vehicles ?? 0} payé(s)
        </span>
      </div>

      <form className="card row" onSubmit={onAdd}>
        <label>
          Immatriculation
          <input value={plate} onChange={(e) => setPlate(e.target.value)} placeholder="CE 123 AB" required minLength={3} />
        </label>
        <label className="grow">
          Nom du véhicule (facultatif)
          <input value={label} onChange={(e) => setLabel(e.target.value)} placeholder="Bus 12 – Yaoundé–Douala" />
        </label>
        <label>
          Téléphone du chauffeur (facultatif)
          <input value={driver} onChange={(e) => setDriver(e.target.value)} inputMode="tel" />
        </label>
        <button className="primary" disabled={busy}>
          Ajouter
        </button>
      </form>
      {error && (
        <p className="error">
          {error} {needPay && <Link to="/flotte/abonnement">Ajouter des véhicules à l'abonnement</Link>}
        </p>
      )}
      <p className="muted small">
        Le chauffeur doit avoir un compte WakaJam avec ce numéro, vérifié par un bip depuis l'application. Il devient chauffeur de la flotte et
        reçoit le premium tant que l'abonnement est actif.
      </p>

      <table>
        <thead>
          <tr>
            <th>Immatriculation</th>
            <th>Véhicule</th>
            <th>Chauffeur</th>
            <th>État</th>
            <th />
          </tr>
        </thead>
        <tbody>
          {vehicles.length === 0 && (
            <tr>
              <td colSpan={5} className="muted">
                Aucun véhicule pour l'instant.
              </td>
            </tr>
          )}
          {vehicles.map((v) => {
            const d = v.driver_id ? byId.get(v.driver_id) : undefined;
            return (
              <tr key={v.id}>
                <td>
                  <strong>{v.plate}</strong>
                </td>
                <td>{v.label ?? <span className="muted">—</span>}</td>
                <td>
                  {d ? `${d.full_name ?? ""} ${d.phone}`.trim() : <span className="muted">Aucun</span>}{" "}
                  <button
                    className="link small"
                    onClick={() => {
                      const phone = window.prompt("Téléphone du chauffeur (vide pour retirer le chauffeur)", d?.phone ?? "");
                      if (phone !== null) run(() => api.updateVehicle(org.id, v.id, { driver_phone: phone.trim() }));
                    }}
                  >
                    Changer
                  </button>
                </td>
                <td>{v.is_active ? "Actif" : <span className="muted">À l'arrêt</span>}</td>
                <td className="actions">
                  <button
                    className="link"
                    onClick={() => run(() => api.updateVehicle(org.id, v.id, { is_active: !v.is_active }))}
                  >
                    {v.is_active ? "Mettre à l'arrêt" : "Remettre en service"}
                  </button>
                  <button
                    className="link danger"
                    onClick={() => {
                      if (window.confirm(`Retirer ${v.plate} de la flotte ?`)) run(() => api.deleteVehicle(org.id, v.id));
                    }}
                  >
                    Retirer
                  </button>
                </td>
              </tr>
            );
          })}
        </tbody>
      </table>
      <p className="muted small">
        Un véhicule à l'arrêt libère sa place dans l'abonnement. Pour qu'un chauffeur n'ait plus le premium de la
        flotte, retirez-le dans « Chauffeurs ».
      </p>
    </div>
  );
}

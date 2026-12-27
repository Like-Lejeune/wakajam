import { useCallback, useEffect, useState, type FormEvent } from "react";
import { Link } from "react-router-dom";
import { api } from "../api/client";
import type { Member, MemberRole } from "../api/types";
import { useAuth } from "../auth/AuthContext";
import { ROLE_FR, useFleet } from "./FleetContext";

export default function DriversPage() {
  const { user } = useAuth();
  const { org, reload } = useFleet();
  const [members, setMembers] = useState<Member[]>([]);
  const [phone, setPhone] = useState("");
  const [role, setRole] = useState<MemberRole>("chauffeur");
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    if (org) setMembers(await api.members(org.id));
  }, [org]);

  useEffect(() => {
    load().catch((e) => setError(String(e.message ?? e)));
  }, [load]);

  async function run(fn: () => Promise<unknown>) {
    setError(null);
    try {
      await fn();
      await Promise.all([load(), reload()]);
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    }
  }

  async function onAdd(e: FormEvent) {
    e.preventDefault();
    if (!org) return;
    await run(async () => {
      await api.addMember(org.id, phone.trim(), role);
      setPhone("");
    });
  }

  if (!org) return <div className="page"><Link to="/flotte">Créez d'abord votre flotte.</Link></div>;

  const drivers = members.filter((m) => m.role === "chauffeur");
  const staff = members.filter((m) => m.role !== "chauffeur");

  return (
    <div className="page">
      <h2>Chauffeurs et gestionnaires</h2>
      <form className="card row" onSubmit={onAdd}>
        <label className="grow">
          Numéro de téléphone (compte WakaJam)
          <input value={phone} onChange={(e) => setPhone(e.target.value)} inputMode="tel" required />
        </label>
        <label>
          Rôle
          <select value={role} onChange={(e) => setRole(e.target.value as MemberRole)}>
            <option value="chauffeur">Chauffeur</option>
            <option value="gestionnaire">Gestionnaire</option>
          </select>
        </label>
        <button className="primary">Ajouter</button>
      </form>
      {error && <p className="error">{error}</p>}
      <p className="muted small">
        Le chauffeur s'inscrit dans l'application WakaJam, puis vérifie son numéro (Menu → Vérifier mon numéro : un bip
        gratuit). Vous l'ajoutez ensuite ici. Un gestionnaire voit et gère la flotte comme vous.
      </p>

      <div className="card">
        <h3>Chauffeurs ({drivers.length})</h3>
        <p className="muted small">
          Le rapport mensuel ne montre les chiffres d'un chauffeur que s'il a accepté, dans l'application, de partager son
          score avec sa flotte.
        </p>
        <MemberTable members={drivers} onRemove={(m) => run(() => api.removeMember(org.id, m.user_id))} />
      </div>
      <div className="card">
        <h3>Propriétaires et gestionnaires</h3>
        <MemberTable
          members={staff}
          selfId={user?.id}
          onRemove={(m) => run(() => api.removeMember(org.id, m.user_id))}
        />
      </div>
    </div>
  );
}

function MemberTable({ members, selfId, onRemove }: { members: Member[]; selfId?: string; onRemove: (m: Member) => void }) {
  if (members.length === 0) return <p className="muted">Personne pour l'instant.</p>;
  return (
    <table>
      <thead>
        <tr>
          <th>Nom</th>
          <th>Téléphone</th>
          <th>Rôle</th>
          <th />
        </tr>
      </thead>
      <tbody>
        {members.map((m) => (
          <tr key={m.user_id}>
            <td>{m.full_name ?? <span className="muted">—</span>}</td>
            <td>{m.phone}</td>
            <td>{ROLE_FR[m.role]}</td>
            <td className="actions">
              {m.user_id !== selfId && (
                <button
                  className="link danger"
                  onClick={() => {
                    if (window.confirm(`Retirer ${m.full_name ?? m.phone} de la flotte ?`)) onRemove(m);
                  }}
                >
                  Retirer
                </button>
              )}
            </td>
          </tr>
        ))}
      </tbody>
    </table>
  );
}

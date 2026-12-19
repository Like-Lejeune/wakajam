import { useEffect, useState, type FormEvent } from "react";
import { api } from "../api/client";
import type { Role, User } from "../api/types";
import { ROLE_LABELS } from "../categories";

export default function UsersPage() {
  const [users, setUsers] = useState<User[]>([]);
  const [error, setError] = useState<string | null>(null);

  const load = () =>
    api
      .listUsers()
      .then(setUsers)
      .catch((e: Error) => setError(e.message));

  useEffect(() => {
    load();
  }, []);

  return (
    <div className="page">
      <h2>Comptes</h2>
      {error && <p className="error">{error}</p>}
      <table>
        <thead>
          <tr>
            <th>Nom</th>
            <th>Téléphone</th>
            <th>Rôle</th>
            <th>Actif</th>
          </tr>
        </thead>
        <tbody>
          {users.map((u) => (
            <tr key={u.id}>
              <td>{u.full_name ?? "—"}</td>
              <td>{u.phone}</td>
              <td>{ROLE_LABELS[u.role]}</td>
              <td>{u.is_active ? "Oui" : "Non"}</td>
            </tr>
          ))}
        </tbody>
      </table>
      <CreateUser onCreated={load} />
    </div>
  );
}

function CreateUser({ onCreated }: { onCreated: () => void }) {
  const [phone, setPhone] = useState("");
  const [name, setName] = useState("");
  const [role, setRole] = useState<Role>("agent");
  const [password, setPassword] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await api.createUser({ phone: phone.trim(), full_name: name.trim() || null, role, password });
      setPhone("");
      setName("");
      setPassword("");
      onCreated();
    } catch (err) {
      setError((err as Error).message);
    } finally {
      setBusy(false);
    }
  }

  return (
    <form className="card form-grid" onSubmit={onSubmit}>
      <h3>Nouveau compte</h3>
      <label>
        Nom
        <input value={name} onChange={(e) => setName(e.target.value)} />
      </label>
      <label>
        Téléphone
        <input value={phone} onChange={(e) => setPhone(e.target.value)} required minLength={6} />
      </label>
      <label>
        Rôle
        <select value={role} onChange={(e) => setRole(e.target.value as Role)}>
          {(Object.keys(ROLE_LABELS) as Role[]).map((r) => (
            <option key={r} value={r}>
              {ROLE_LABELS[r]}
            </option>
          ))}
        </select>
      </label>
      <label>
        Mot de passe provisoire (8 caractères minimum)
        <input type="password" value={password} onChange={(e) => setPassword(e.target.value)} required minLength={8} autoComplete="new-password" />
      </label>
      {error && <p className="error">{error}</p>}
      <button className="primary" disabled={busy}>
        Créer le compte
      </button>
    </form>
  );
}

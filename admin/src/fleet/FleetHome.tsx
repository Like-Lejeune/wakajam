import { useState, type FormEvent } from "react";
import { Link } from "react-router-dom";
import { api } from "../api/client";
import { ROLE_FR, dateFr, useFleet } from "./FleetContext";

function CreateFleet() {
  const { select, reload } = useFleet();
  const [name, setName] = useState("");
  const [phone, setPhone] = useState("");
  const [email, setEmail] = useState("");
  const [niu, setNiu] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const org = await api.createOrganization({
        name: name.trim(),
        contact_phone: phone.trim() || null,
        contact_email: email.trim() || null,
        tax_id: niu.trim() || null,
      });
      select(org.id);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    } finally {
      setBusy(false);
    }
  }

  return (
    <form className="card form-grid" onSubmit={onSubmit}>
      <h2>Créer votre flotte</h2>
      <p className="muted">
        Agence de voyage, transporteur, entreprise : ajoutez ensuite vos véhicules et vos chauffeurs. Chaque chauffeur
        reçoit le premium WakaJam, et vous suivez sa conduite chaque mois.
      </p>
      <label>
        Nom de l'entreprise
        <input value={name} onChange={(e) => setName(e.target.value)} required minLength={2} />
      </label>
      <div className="row">
        <label className="grow">
          Téléphone de contact
          <input value={phone} onChange={(e) => setPhone(e.target.value)} inputMode="tel" />
        </label>
        <label className="grow">
          E-mail
          <input type="email" value={email} onChange={(e) => setEmail(e.target.value)} />
        </label>
      </div>
      <label>
        NIU (pour les factures, facultatif)
        <input value={niu} onChange={(e) => setNiu(e.target.value)} />
      </label>
      {error && <p className="error">{error}</p>}
      <button className="primary" disabled={busy}>
        {busy ? "Création…" : "Créer la flotte"}
      </button>
    </form>
  );
}

export default function FleetHome() {
  const { loading, orgs, driverOf, org, overview, select } = useFleet();
  const [creating, setCreating] = useState(false);

  if (loading) return <div className="page muted">Chargement…</div>;

  if (!org || creating) {
    return (
      <div className="page">
        {driverOf.length > 0 && !creating && (
          <div className="hint">
            Vous êtes chauffeur chez {driverOf.map((o) => o.name).join(", ")}. Votre espace de chauffeur est dans
            l'application WakaJam : le premium y est déjà actif. Pour gérer votre propre flotte, créez-la ci-dessous.
          </div>
        )}
        <CreateFleet />
        {creating && (
          <button className="link" onClick={() => setCreating(false)}>
            Annuler
          </button>
        )}
      </div>
    );
  }

  const sub = overview?.subscription;
  const free = overview ? overview.paid_vehicles - overview.active_vehicles : 0;
  const daysLeft = sub ? Math.ceil((new Date(sub.ends_at).getTime() - Date.now()) / 86_400_000) : 0;

  return (
    <div className="page">
      <div className="row between">
        <div>
          <h2>{org.name}</h2>
          <p className="muted small">Vous êtes {ROLE_FR[org.role].toLowerCase()}.</p>
        </div>
        <div className="row">
          {orgs.length > 1 && (
            <label>
              Flotte
              <select value={org.id} onChange={(e) => select(e.target.value)}>
                {orgs.map((o) => (
                  <option key={o.id} value={o.id}>
                    {o.name}
                  </option>
                ))}
              </select>
            </label>
          )}
          <button className="small" onClick={() => setCreating(true)}>
            Nouvelle flotte
          </button>
        </div>
      </div>

      {!sub ? (
        <div className="card cta">
          <h3>Activez votre abonnement flotte</h3>
          <p>
            Choisissez le nombre de véhicules, payez par MTN MoMo ou Orange Money, et ajoutez vos véhicules aussitôt.
            Les trois premières agences du pilote ont deux mois offerts : écrivez-nous.
          </p>
          <Link className="button primary" to="/flotte/abonnement">
            Choisir une formule
          </Link>
        </div>
      ) : (
        daysLeft <= 7 && (
          <div className="warning">
            Votre abonnement se termine dans {daysLeft} jour{daysLeft > 1 ? "s" : ""}.{" "}
            <Link to="/flotte/abonnement">Le prolonger</Link>
          </div>
        )
      )}

      <div className="stats">
        <div className="card stat">
          <span className="muted small">Abonnement</span>
          <strong>{sub ? sub.plan_name.replace(/\s*\(.*\)/, "") : "Aucun"}</strong>
          <span className="muted small">{sub ? `jusqu'au ${dateFr(sub.ends_at)}` : "—"}</span>
        </div>
        <div className="card stat">
          <span className="muted small">Véhicules</span>
          <strong>
            {overview?.active_vehicles ?? 0} / {overview?.paid_vehicles ?? 0}
          </strong>
          <span className="muted small">{free > 0 ? `${free} place${free > 1 ? "s" : ""} libre${free > 1 ? "s" : ""}` : "actifs / payés"}</span>
        </div>
        <div className="card stat">
          <span className="muted small">Chauffeurs</span>
          <strong>{overview?.drivers ?? 0}</strong>
          <span className="muted small">avec le premium inclus</span>
        </div>
      </div>

      <div className="tiles">
        <Link to="/flotte/vehicules" className="card tile">
          <h3>Véhicules</h3>
          <p className="muted small">Immatriculations, chauffeur attitré, véhicules à l'arrêt.</p>
        </Link>
        <Link to="/flotte/chauffeurs" className="card tile">
          <h3>Chauffeurs et gestionnaires</h3>
          <p className="muted small">Ajoutez-les par leur numéro de téléphone WakaJam.</p>
        </Link>
        <Link to="/flotte/rapport" className="card tile">
          <h3>Rapport du mois</h3>
          <p className="muted small">Score de conduite, excès de vitesse, freinages, tronçons à risque.</p>
        </Link>
        <Link to="/flotte/abonnement" className="card tile">
          <h3>Abonnement</h3>
          <p className="muted small">Formule, nombre de véhicules, paiement mobile money.</p>
        </Link>
      </div>
    </div>
  );
}

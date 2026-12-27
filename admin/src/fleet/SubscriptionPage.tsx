import { useEffect, useRef, useState, type FormEvent } from "react";
import { Link } from "react-router-dom";
import { api } from "../api/client";
import type { Payment, Plan, Quote } from "../api/types";
import { dateFr, useFleet, xaf } from "./FleetContext";

const PLAN_TEXT: Record<string, { title: string; items: string[] }> = {
  essentiel: {
    title: "Essentiel",
    items: ["Premium pour chaque chauffeur", "Score de conduite par chauffeur", "Rapport mensuel", "3 mois d'historique"],
  },
  pro: {
    title: "Pro",
    items: [
      "Tout Essentiel",
      "Positions et trajets en direct (bientôt)",
      "Alertes au gestionnaire (bientôt)",
      "12 mois d'historique, assistance 7 j/7",
    ],
  },
};

const PROVIDERS = [
  { id: "mtn_momo", label: "MTN Mobile Money" },
  { id: "orange_money", label: "Orange Money" },
  // Paiement simulé : seulement en développement, ou si VITE_PAYMENTS_SIMULATION=true (le serveur doit l'accepter aussi)
  ...(import.meta.env.DEV || import.meta.env.VITE_PAYMENTS_SIMULATION === "true"
    ? [{ id: "simulation", label: "Simulation (essai, sans argent)" }]
    : []),
];

export default function SubscriptionPage() {
  const { org, overview, reload } = useFleet();
  const [plans, setPlans] = useState<Plan[]>([]);
  const [tier, setTier] = useState<"essentiel" | "pro">("essentiel");
  const [yearly, setYearly] = useState(false);
  const [quantity, setQuantity] = useState(1);
  const [quote, setQuote] = useState<Quote | null>(null);
  const [provider, setProvider] = useState("mtn_momo");
  const [phone, setPhone] = useState("");
  const [payment, setPayment] = useState<Payment | null>(null);
  const [error, setError] = useState<string | null>(null);
  const timer = useRef<number | null>(null);

  const code = `flotte_${tier}_${yearly ? "an" : "mois"}`;
  const plan = plans.find((p) => p.code === code);

  useEffect(() => {
    api.plans("organisation").then((ps) => setPlans(ps.filter((p) => p.org_type === "flotte")));
  }, []);

  useEffect(() => {
    if (overview) setQuantity(Math.max(1, overview.paid_vehicles, overview.active_vehicles));
  }, [overview]);

  useEffect(() => {
    if (!plan) return;
    api.quote(plan.code, quantity).then(setQuote).catch(() => setQuote(null));
  }, [plan, quantity]);

  useEffect(() => () => {
    if (timer.current) window.clearInterval(timer.current);
  }, []);

  function follow(p: Payment) {
    setPayment(p);
    if (p.status !== "en_attente") return;
    const started = Date.now();
    timer.current = window.setInterval(async () => {
      try {
        const next = await api.payment(p.id);
        setPayment(next);
        if (next.status !== "en_attente" || Date.now() - started > 180_000) {
          if (timer.current) window.clearInterval(timer.current);
          timer.current = null;
          if (next.status === "reussi") await reload();
        }
      } catch {
        /* réseau : on réessaie au prochain tour */
      }
    }, 3000);
  }

  async function onPay(e: FormEvent) {
    e.preventDefault();
    if (!org || !plan) return;
    setError(null);
    try {
      const p = await api.checkout({ plan_code: plan.code, provider, phone: phone.replace(/\s/g, ""), organization_id: org.id, quantity });
      follow(p);
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    }
  }

  if (!org) return <div className="page"><Link to="/flotte">Créez d'abord votre flotte.</Link></div>;

  const sub = overview?.subscription;
  const waiting = payment?.status === "en_attente";

  return (
    <div className="page">
      <h2>Abonnement</h2>
      {sub ? (
        <div className="card">
          <strong>{sub.plan_name}</strong> · {sub.quantity} véhicule(s) · jusqu'au {dateFr(sub.ends_at)}
          <p className="muted small">
            Un nouveau paiement pour la même formule prolonge l'abonnement d'une période ; le nombre de véhicules passe au
            plus grand des deux.
          </p>
        </div>
      ) : (
        <p className="muted">Pas encore d'abonnement. Les véhicules s'ajoutent dès que le paiement est confirmé.</p>
      )}

      <div className="plans">
        {(["essentiel", "pro"] as const).map((t) => {
          const p = plans.find((x) => x.code === `flotte_${t}_${yearly ? "an" : "mois"}`);
          return (
            <button key={t} type="button" className={`card plan ${tier === t ? "selected" : ""}`} onClick={() => setTier(t)}>
              <h3>Flotte {PLAN_TEXT[t].title}</h3>
              <p className="price">
                {p ? xaf(p.price_xaf) : "—"} <span className="muted small">/ véhicule / {yearly ? "an" : "mois"}</span>
              </p>
              <ul>
                {PLAN_TEXT[t].items.map((i) => (
                  <li key={i}>{i}</li>
                ))}
              </ul>
            </button>
          );
        })}
      </div>

      <form className="card form-grid" onSubmit={onPay}>
        <label className="check">
          <input type="checkbox" checked={yearly} onChange={(e) => setYearly(e.target.checked)} />
          Payer à l'année (12 mois pour le prix de 10)
        </label>
        <label>
          Nombre de véhicules
          <input type="number" min={1} max={10000} value={quantity} onChange={(e) => setQuantity(Math.max(1, Number(e.target.value) || 1))} />
          <span className="muted small">Remise de 10 % dès 10 véhicules, 20 % dès 50.</span>
        </label>
        {quote && (
          <p className="total">
            Total : <strong>{xaf(quote.amount_xaf)}</strong>
            {quote.discount_percent > 0 && <span className="muted small"> (remise de {quote.discount_percent} % comprise)</span>}
          </p>
        )}
        <div className="row">
          <label>
            Paiement
            <select value={provider} onChange={(e) => setProvider(e.target.value)}>
              {PROVIDERS.map((p) => (
                <option key={p.id} value={p.id}>
                  {p.label}
                </option>
              ))}
            </select>
          </label>
          <label className="grow">
            Numéro qui paie
            <input value={phone} onChange={(e) => setPhone(e.target.value)} inputMode="tel" required minLength={8} />
          </label>
        </div>
        {error && <p className="error">{error}</p>}
        <button className="primary" disabled={!plan || waiting}>
          {waiting ? "En attente de confirmation…" : `Payer ${quote ? xaf(quote.amount_xaf) : ""}`}
        </button>
        {payment && (
          <div className={payment.status === "reussi" ? "hint" : payment.status === "echoue" ? "warning" : "hint"}>
            {payment.status === "en_attente" &&
              (payment.instructions ?? "Validez la demande de paiement sur le téléphone, avec votre code secret.")}
            {payment.status === "reussi" && (
              <>
                Paiement confirmé. Abonnement actif
                {payment.subscription_ends_at ? ` jusqu'au ${dateFr(payment.subscription_ends_at)}` : ""}.{" "}
                <Link to="/flotte/vehicules">Ajouter les véhicules</Link>
              </>
            )}
            {payment.status === "echoue" && <>Paiement non abouti : {payment.failure_reason ?? "refusé"}.</>}
          </div>
        )}
      </form>
      <p className="muted small">
        Prix hors taxes. Pour une facture ou un paiement par virement (abonnement annuel), écrivez à contact@psikalab.space.
      </p>
    </div>
  );
}

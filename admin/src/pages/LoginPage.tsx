import { useEffect, useState, type FormEvent } from "react";
import { api, type BipCheck } from "../api/client";
import logo from "../assets/wakajam-logo.svg";
import { useAuth } from "../auth/AuthContext";

type Mode = "login" | "register" | "reset";

const fmt = (p: string) => (/^\d{9}$/.test(p) ? `${p.slice(0, 3)} ${p.slice(3, 5)} ${p.slice(5, 7)} ${p.slice(7)}` : p);

/** Connexion pour tous : l'équipe WakaJam arrive sur l'administration, les gérants de flotte sur leur espace.
 *  Inscription libre (nom, numéro, mot de passe, conditions) ; mot de passe oublié par un bip gratuit. */
export default function LoginPage() {
  const { login, signIn } = useAuth();
  const [mode, setMode] = useState<Mode>("login");
  const [phone, setPhone] = useState("");
  const [fullName, setFullName] = useState("");
  const [password, setPassword] = useState("");
  const [terms, setTerms] = useState(false);
  const [bip, setBip] = useState<BipCheck | null>(null);
  const [bipState, setBipState] = useState<string>("en_attente");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  // Pendant le bip : on interroge le serveur toutes les 3 secondes
  useEffect(() => {
    if (!bip || bipState !== "en_attente") return;
    const t = window.setInterval(() => {
      api.bipState(bip).then((r) => setBipState(r.state)).catch(() => undefined);
    }, 3000);
    return () => window.clearInterval(t);
  }, [bip, bipState]);

  function switchMode(m: Mode) {
    setMode(m);
    setBip(null);
    setBipState("en_attente");
    setPassword("");
    setError(null);
  }

  async function run(fn: () => Promise<void>) {
    setBusy(true);
    setError(null);
    try {
      await fn();
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    } finally {
      setBusy(false);
    }
  }

  const confirmed = bipState === "confirmee";

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    await run(async () => {
      if (mode === "login") return login(phone.trim(), password);
      if (mode === "register") {
        if (!terms) throw new Error("Acceptez les conditions d'utilisation pour continuer.");
        const { access_token } = await api.register({ phone, full_name: fullName.trim(), password, accept_terms: true });
        return signIn(access_token);
      }
      if (!bip) {
        setBip(await api.passwordBip(phone));
        setBipState("en_attente");
        return;
      }
      const { access_token } = await api.resetPassword({ check_id: bip.check_id, secret: bip.secret, new_password: password });
      await signIn(access_token);
    });
  }

  const title = mode === "login" ? "Espace WakaJam" : mode === "register" ? "Créer un compte" : "Mot de passe oublié";
  const showPhone = mode !== "reset" || !bip;
  const showPassword = mode !== "reset" || confirmed;
  const action =
    mode === "login" ? "Se connecter" : mode === "register" ? "Créer mon compte" : !bip ? "Continuer" : confirmed ? "Changer le mot de passe" : null;

  return (
    <div className="center">
      <form className="card login" onSubmit={onSubmit}>
        <img src={logo} alt="WakaJam" className="login-logo" />
        <h1>{title}</h1>
        <p className="muted small">
          {mode === "login" && "Agences et transporteurs : gérez votre flotte. Équipe WakaJam : administration."}
          {mode === "register" && "Gratuit. Le même compte sert dans l'application WakaJam."}
          {mode === "reset" && !bip && "Prouvez que ce numéro est le vôtre avec un bip gratuit."}
          {mode === "reset" && bip && confirmed && "Bip reçu. Choisissez votre nouveau mot de passe."}
        </p>

        {mode === "register" && (
          <label>
            Nom et prénom
            <input value={fullName} onChange={(e) => setFullName(e.target.value)} autoComplete="name" required minLength={2} />
          </label>
        )}
        {showPhone && (
          <label>
            Téléphone
            <input
              value={phone}
              onChange={(e) => setPhone(e.target.value)}
              autoComplete={mode === "login" ? "username" : "tel"}
              inputMode="tel"
              placeholder="6XX XX XX XX"
              required
            />
          </label>
        )}

        {mode === "reset" && bip && !confirmed && (
          <div className="bip">
            {bipState === "expiree" ? (
              <>
                <p>Le délai est dépassé, aucun bip n'a été reçu.</p>
                <button type="button" onClick={() => switchMode("reset")}>
                  Recommencer
                </button>
              </>
            ) : (
              <>
                <p className="small">Depuis le {fmt(bip.phone)}, bipez le :</p>
                <p className="bip-number">{fmt(bip.bip_number)}</p>
                <p className="small muted">L'appel est coupé tout de suite : c'est gratuit.</p>
                <p className="small">
                  <span className="spinner" /> En attente de votre bip…
                </p>
                {bip.simulation && (
                  <button type="button" className="link small" onClick={() => api.simulateBip(bip).then((r) => setBipState(r.state))}>
                    Serveur de démonstration : simuler le bip
                  </button>
                )}
              </>
            )}
          </div>
        )}

        {showPassword && (
          <label>
            {mode === "login" ? "Mot de passe" : mode === "register" ? "Choisissez un mot de passe" : "Nouveau mot de passe"}
            <input
              type="password"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              autoComplete={mode === "login" ? "current-password" : "new-password"}
              minLength={mode === "login" ? undefined : 8}
              required
            />
            {mode !== "login" && <span className="muted small">8 caractères au moins</span>}
          </label>
        )}

        {mode === "register" && (
          <label className="check">
            <input type="checkbox" checked={terms} onChange={(e) => setTerms(e.target.checked)} />
            <span>
              J'accepte les conditions d'utilisation : WakaJam est une aide, le conducteur reste responsable ; nom et
              numéro servent à identifier le compte ; trajets et score ne sont partagés qu'avec mon accord.
            </span>
          </label>
        )}

        {error && <p className="error">{error}</p>}
        {action && (
          <button className="primary" disabled={busy}>
            {busy ? "Un instant…" : action}
          </button>
        )}

        {mode === "login" ? (
          <>
            <button type="button" className="link" onClick={() => switchMode("register")}>
              Pas encore de compte ? Créer un compte
            </button>
            <button type="button" className="link small" onClick={() => switchMode("reset")}>
              Mot de passe oublié
            </button>
          </>
        ) : (
          <button type="button" className="link" onClick={() => switchMode("login")}>
            J'ai déjà un compte : me connecter
          </button>
        )}
      </form>
    </div>
  );
}

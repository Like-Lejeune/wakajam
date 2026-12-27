import { useEffect, useState, type FormEvent } from "react";
import { api } from "../api/client";
import logo from "../assets/wakajam-logo.svg";
import { useAuth } from "../auth/AuthContext";

type Mode = "login" | "register" | "reset";

/** Connexion pour tous : l'équipe WakaJam arrive sur l'administration, les gérants de flotte sur leur espace.
 *  Inscription : nom, numéro vérifié par un code SMS, mot de passe, conditions acceptées. */
export default function LoginPage() {
  const { login, signIn } = useAuth();
  const [mode, setMode] = useState<Mode>("login");
  const [phone, setPhone] = useState("");
  const [fullName, setFullName] = useState("");
  const [password, setPassword] = useState("");
  const [terms, setTerms] = useState(false);
  const [code, setCode] = useState("");
  const [sentTo, setSentTo] = useState<string | null>(null);
  const [debugCode, setDebugCode] = useState<string | null>(null);
  const [resendLeft, setResendLeft] = useState(0);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    if (resendLeft <= 0) return;
    const t = window.setTimeout(() => setResendLeft((n) => n - 1), 1000);
    return () => window.clearTimeout(t);
  }, [resendLeft]);

  function switchMode(m: Mode) {
    setMode(m);
    setSentTo(null);
    setCode("");
    setPassword("");
    setError(null);
    setDebugCode(null);
  }

  async function sendCode() {
    const res = await api.requestCode(sentTo ?? phone, mode === "register" ? "inscription" : "mot_de_passe");
    setSentTo(res.phone);
    setDebugCode(res.debug_code);
    setCode("");
    setResendLeft(res.resend_in);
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

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    await run(async () => {
      if (mode === "login") return login(phone.trim(), password);
      if (!sentTo) {
        if (mode === "register" && !terms) throw new Error("Acceptez les conditions d'utilisation pour continuer.");
        return sendCode();
      }
      const { access_token } =
        mode === "register"
          ? await api.register({ phone: sentTo, full_name: fullName.trim(), password, code: code.trim(), accept_terms: true })
          : await api.resetPassword({ phone: sentTo, code: code.trim(), new_password: password });
      await signIn(access_token);
    });
  }

  const title =
    mode === "login" ? "Espace WakaJam" : mode === "register" ? (sentTo ? "Vérifier votre numéro" : "Créer un compte") : "Mot de passe oublié";
  const action =
    mode === "login"
      ? "Se connecter"
      : !sentTo
        ? "Recevoir le code par SMS"
        : mode === "register"
          ? "Créer mon compte"
          : "Changer le mot de passe";

  return (
    <div className="center">
      <form className="card login" onSubmit={onSubmit}>
        <img src={logo} alt="WakaJam" className="login-logo" />
        <h1>{title}</h1>
        <p className="muted small">
          {mode === "login" && "Agences et transporteurs : gérez votre flotte. Équipe WakaJam : administration."}
          {mode === "register" && !sentTo && "Votre numéro sera vérifié par SMS. Le même compte sert dans l'application WakaJam."}
          {mode === "reset" && !sentTo && "Recevez un code par SMS pour choisir un nouveau mot de passe."}
          {sentTo && `Code envoyé par SMS au ${sentTo}.`}
        </p>

        {!sentTo && (
          <>
            {mode === "register" && (
              <label>
                Nom et prénom
                <input value={fullName} onChange={(e) => setFullName(e.target.value)} autoComplete="name" required minLength={2} />
              </label>
            )}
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
          </>
        )}

        {sentTo && (
          <label>
            Code à 6 chiffres
            <input
              className="code-input"
              value={code}
              onChange={(e) => setCode(e.target.value.replace(/\D/g, "").slice(0, 6))}
              autoComplete="one-time-code"
              inputMode="numeric"
              pattern="[0-9]{6}"
              required
              autoFocus
            />
            {debugCode && <span className="small muted">Serveur de démonstration : code {debugCode}</span>}
          </label>
        )}

        {(mode === "login" || (mode === "register" && !sentTo) || (mode === "reset" && sentTo)) && (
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

        {mode === "register" && !sentTo && (
          <label className="check">
            <input type="checkbox" checked={terms} onChange={(e) => setTerms(e.target.checked)} />
            <span>
              J'accepte les conditions d'utilisation : WakaJam est une aide, le conducteur reste responsable ; nom et
              numéro servent à identifier le compte ; trajets et score ne sont partagés qu'avec mon accord.
            </span>
          </label>
        )}

        {error && <p className="error">{error}</p>}
        <button className="primary" disabled={busy}>
          {busy ? "Un instant…" : action}
        </button>

        {sentTo && (
          <div className="row between">
            <button type="button" className="link small" disabled={busy || resendLeft > 0} onClick={() => run(sendCode)}>
              {resendLeft > 0 ? `Renvoyer le code (${resendLeft} s)` : "Renvoyer le code"}
            </button>
            <button type="button" className="link small" onClick={() => { setSentTo(null); setError(null); }}>
              Changer de numéro
            </button>
          </div>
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

import { useState, type FormEvent } from "react";
import logo from "../assets/wakajam-logo.svg";
import { useAuth } from "../auth/AuthContext";

/** Connexion pour tous : l'équipe WakaJam arrive sur l'administration, les gérants de flotte sur leur espace. */
export default function LoginPage() {
  const { login, register } = useAuth();
  const [mode, setMode] = useState<"login" | "register">("login");
  const [phone, setPhone] = useState("");
  const [fullName, setFullName] = useState("");
  const [password, setPassword] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      if (mode === "login") await login(phone.trim(), password);
      else await register(phone.trim(), fullName.trim(), password);
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="center">
      <form className="card login" onSubmit={onSubmit}>
        <img src={logo} alt="WakaJam" className="login-logo" />
        <h1>{mode === "login" ? "Espace WakaJam" : "Créer un compte"}</h1>
        <p className="muted small">
          {mode === "login"
            ? "Agences et transporteurs : gérez votre flotte. Équipe WakaJam : administration."
            : "Pour gérer votre flotte. Le même compte sert dans l'application WakaJam."}
        </p>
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
            required
          />
        </label>
        <label>
          Mot de passe
          <input
            type="password"
            value={password}
            onChange={(e) => setPassword(e.target.value)}
            autoComplete={mode === "login" ? "current-password" : "new-password"}
            minLength={mode === "register" ? 8 : undefined}
            required
          />
          {mode === "register" && <span className="muted small">8 caractères au moins</span>}
        </label>
        {error && <p className="error">{error}</p>}
        <button className="primary" disabled={busy}>
          {busy ? "Un instant…" : mode === "login" ? "Se connecter" : "Créer mon compte"}
        </button>
        <button
          type="button"
          className="link"
          onClick={() => {
            setMode(mode === "login" ? "register" : "login");
            setError(null);
          }}
        >
          {mode === "login" ? "Pas encore de compte ? Créer un compte" : "J'ai déjà un compte : me connecter"}
        </button>
      </form>
    </div>
  );
}

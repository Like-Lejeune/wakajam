import { NavLink, Navigate, Route, Routes } from "react-router-dom";
import logo from "./assets/wakajam-logo.svg";
import { useAuth } from "./auth/AuthContext";
import { ROLE_LABELS, isReviewer } from "./categories";
import AxesPage from "./pages/AxesPage";
import AxisMapPage from "./pages/AxisMapPage";
import LoginPage from "./pages/LoginPage";
import ReviewPage from "./pages/ReviewPage";
import UsersPage from "./pages/UsersPage";
import VideoAnnotatePage from "./pages/VideoAnnotatePage";

export default function App() {
  const { user, loading, logout } = useAuth();

  if (loading) return <div className="center muted">Chargement…</div>;
  if (!user) return <LoginPage />;

  return (
    <div className="layout">
      <header className="topbar">
        <img src={logo} alt="WakaJam" className="brand-logo" />
        <nav>
          <NavLink to="/axes">Axes</NavLink>
          {isReviewer(user.role) && <NavLink to="/validation">Validation</NavLink>}
          {user.role === "admin" && <NavLink to="/comptes">Comptes</NavLink>}
        </nav>
        <span className="spacer" />
        <span className="muted">
          {user.full_name ?? user.phone} · {ROLE_LABELS[user.role]}
        </span>
        <button className="link" onClick={logout}>
          Déconnexion
        </button>
      </header>
      <main>
        <Routes>
          <Route path="/axes" element={<AxesPage />} />
          <Route path="/axes/:axisId" element={<AxisMapPage />} />
          <Route path="/axes/:axisId/videos/:videoId" element={<VideoAnnotatePage />} />
          <Route path="/validation" element={isReviewer(user.role) ? <ReviewPage /> : <Navigate to="/axes" />} />
          <Route path="/comptes" element={user.role === "admin" ? <UsersPage /> : <Navigate to="/axes" />} />
          <Route path="*" element={<Navigate to="/axes" replace />} />
        </Routes>
      </main>
    </div>
  );
}

import { NavLink, Navigate, Route, Routes } from "react-router-dom";
import logo from "./assets/wakajam-logo.svg";
import { useAuth } from "./auth/AuthContext";
import { ROLE_LABELS, isReviewer } from "./categories";
import DriversPage from "./fleet/DriversPage";
import { FleetProvider } from "./fleet/FleetContext";
import FleetHome from "./fleet/FleetHome";
import ReportPage from "./fleet/ReportPage";
import SubscriptionPage from "./fleet/SubscriptionPage";
import VehiclesPage from "./fleet/VehiclesPage";
import AxesPage from "./pages/AxesPage";
import AxisMapPage from "./pages/AxisMapPage";
import LoginPage from "./pages/LoginPage";
import ReviewPage from "./pages/ReviewPage";
import UsersPage from "./pages/UsersPage";
import VideoAnnotatePage from "./pages/VideoAnnotatePage";

/** Pages de l'espace flotte (gérants d'agences et transporteurs, et l'équipe WakaJam membre d'une flotte). */
const fleetRoutes = (
  <>
    <Route path="/flotte" element={<FleetHome />} />
    <Route path="/flotte/vehicules" element={<VehiclesPage />} />
    <Route path="/flotte/chauffeurs" element={<DriversPage />} />
    <Route path="/flotte/rapport" element={<ReportPage />} />
    <Route path="/flotte/abonnement" element={<SubscriptionPage />} />
  </>
);

function TopBar({ children, roleLabel }: { children: React.ReactNode; roleLabel?: string }) {
  const { user, logout } = useAuth();
  return (
    <header className="topbar no-print">
      <img src={logo} alt="WakaJam" className="brand-logo" />
      <nav>{children}</nav>
      <span className="spacer" />
      <span className="muted who">
        {user?.full_name ?? user?.phone} · {roleLabel ?? (user ? ROLE_LABELS[user.role] : "")}
      </span>
      <button className="link" onClick={logout}>
        Déconnexion
      </button>
    </header>
  );
}

export default function App() {
  const { user, loading } = useAuth();

  if (loading) return <div className="center muted">Chargement…</div>;
  if (!user) return <LoginPage />;

  if (user.role === "conducteur") {
    return (
      <FleetProvider>
        <div className="layout">
          <TopBar roleLabel="Espace flotte">
            <NavLink to="/flotte" end>
              Ma flotte
            </NavLink>
            <NavLink to="/flotte/vehicules">Véhicules</NavLink>
            <NavLink to="/flotte/chauffeurs">Chauffeurs</NavLink>
            <NavLink to="/flotte/rapport">Rapport</NavLink>
            <NavLink to="/flotte/abonnement">Abonnement</NavLink>
          </TopBar>
          <main>
            <Routes>
              {fleetRoutes}
              <Route path="*" element={<Navigate to="/flotte" replace />} />
            </Routes>
          </main>
        </div>
      </FleetProvider>
    );
  }

  return (
    <FleetProvider>
      <div className="layout">
        <TopBar>
          <NavLink to="/axes">Axes</NavLink>
          {isReviewer(user.role) && <NavLink to="/validation">Validation</NavLink>}
          {user.role === "admin" && <NavLink to="/comptes">Comptes</NavLink>}
          <NavLink to="/flotte">Flottes</NavLink>
        </TopBar>
        <main>
          <Routes>
            <Route path="/axes" element={<AxesPage />} />
            <Route path="/axes/:axisId" element={<AxisMapPage />} />
            <Route path="/axes/:axisId/videos/:videoId" element={<VideoAnnotatePage />} />
            <Route path="/validation" element={isReviewer(user.role) ? <ReviewPage /> : <Navigate to="/axes" />} />
            <Route path="/comptes" element={user.role === "admin" ? <UsersPage /> : <Navigate to="/axes" />} />
            {fleetRoutes}
            <Route path="*" element={<Navigate to="/axes" replace />} />
          </Routes>
        </main>
      </div>
    </FleetProvider>
  );
}

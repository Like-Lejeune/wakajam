import { createContext, useCallback, useContext, useEffect, useMemo, useState, type ReactNode } from "react";
import { api } from "../api/client";
import type { FleetOverview, MyOrganization } from "../api/types";

const KEY = "wakajam_flotte";

interface FleetState {
  loading: boolean;
  /** Flottes que ce compte gère (propriétaire ou gestionnaire). */
  orgs: MyOrganization[];
  /** Flottes où ce compte est seulement chauffeur. */
  driverOf: MyOrganization[];
  org: MyOrganization | null;
  overview: FleetOverview | null;
  select: (id: string) => void;
  reload: () => Promise<void>;
}

const Ctx = createContext<FleetState | null>(null);

function remembered(): string | null {
  try {
    return localStorage.getItem(KEY);
  } catch {
    return null;
  }
}

export function FleetProvider({ children }: { children: ReactNode }) {
  const [loading, setLoading] = useState(true);
  const [all, setAll] = useState<MyOrganization[]>([]);
  const [selected, setSelected] = useState<string | null>(remembered());
  const [overview, setOverview] = useState<FleetOverview | null>(null);

  const orgs = useMemo(() => all.filter((o) => o.type === "flotte" && o.role !== "chauffeur"), [all]);
  const driverOf = useMemo(() => all.filter((o) => o.type === "flotte" && o.role === "chauffeur"), [all]);
  const org = orgs.find((o) => o.id === selected) ?? orgs[0] ?? null;

  const reload = useCallback(async () => {
    const mine = await api.myOrganizations();
    setAll(mine);
    const managed = mine.filter((o) => o.type === "flotte" && o.role !== "chauffeur");
    const current = managed.find((o) => o.id === selected) ?? managed[0];
    setOverview(current ? await api.fleetOverview(current.id) : null);
  }, [selected]);

  useEffect(() => {
    reload().finally(() => setLoading(false));
  }, [reload]);

  const select = useCallback((id: string) => {
    setSelected(id);
    try {
      localStorage.setItem(KEY, id);
    } catch {
      /* préférence non gardée : sans conséquence */
    }
  }, []);

  const value = useMemo(
    () => ({ loading, orgs, driverOf, org, overview, select, reload }),
    [loading, orgs, driverOf, org, overview, select, reload],
  );
  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}

export function useFleet(): FleetState {
  const c = useContext(Ctx);
  if (!c) throw new Error("useFleet hors de FleetProvider");
  return c;
}

export const xaf = (n: number) => `${n.toLocaleString("fr-FR")} FCFA`;
export const dateFr = (iso: string) =>
  new Date(iso).toLocaleDateString("fr-FR", { day: "numeric", month: "long", year: "numeric" });
export const ROLE_FR = { proprietaire: "Propriétaire", gestionnaire: "Gestionnaire", chauffeur: "Chauffeur" } as const;

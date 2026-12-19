import type { AnnotationStatus, Category, Direction, Role } from "./api/types";

export const CATEGORY_LABELS: Record<Category, string> = {
  limitation_vitesse: "Limitation de vitesse",
  virage: "Virage",
  pont: "Pont",
  village: "Village / zone habitée",
  ecole: "École",
  marche: "Marché",
  nid_de_poule: "Nids-de-poule",
  chaussee_degradee: "Chaussée dégradée",
  danger: "Danger",
  station_service: "Station-service",
  aire_repos: "Aire de repos",
  hopital: "Hôpital",
  gendarmerie: "Poste de gendarmerie",
  autre: "Autre",
};

export const CATEGORIES = Object.keys(CATEGORY_LABELS) as Category[];

/** Catégories qui peuvent couvrir une zone (point de début et point de fin). */
export const ZONE_CATEGORIES: ReadonlySet<Category> = new Set<Category>([
  "limitation_vitesse",
  "village",
  "ecole",
  "marche",
  "chaussee_degradee",
  "nid_de_poule",
]);

export type FieldDef =
  | { key: string; label: string; type: "number"; min?: number; max?: number; step?: number }
  | { key: string; label: string; type: "bool" }
  | { key: string; label: string; type: "text"; maxLength?: number }
  | { key: string; label: string; type: "select"; options: { value: string; label: string }[] };

const advised: FieldDef = { key: "advised_kmh", label: "Vitesse conseillée (km/h)", type: "number", min: 5, max: 130, step: 5 };

/** Champs propres à chaque catégorie, enregistrés dans `attributes`. */
export const CATEGORY_FIELDS: Partial<Record<Category, FieldDef[]>> = {
  limitation_vitesse: [{ key: "limit_kmh", label: "Limite (km/h)", type: "number", min: 5, max: 130, step: 5 }],
  virage: [
    {
      key: "side",
      label: "Côté",
      type: "select",
      options: [
        { value: "", label: "—" },
        { value: "droite", label: "À droite" },
        { value: "gauche", label: "À gauche" },
      ],
    },
    { key: "dangerous", label: "Virage dangereux", type: "bool" },
    advised,
  ],
  pont: [{ key: "narrow", label: "Pont étroit", type: "bool" }, advised],
  chaussee_degradee: [advised],
  danger: [{ key: "label", label: "Nature du danger (lue à voix haute)", type: "text", maxLength: 60 }],
};

export const REQUIRED_FIELDS: Partial<Record<Category, string[]>> = {
  limitation_vitesse: ["limit_kmh"],
};

export const STATUS_LABELS: Record<AnnotationStatus, string> = {
  brouillon: "Brouillon",
  soumise: "Soumise",
  validee: "Validée",
  rejetee: "Rejetée",
  a_verifier: "À vérifier",
};

export const STATUS_COLORS: Record<AnnotationStatus, string> = {
  brouillon: "#8a8f98",
  soumise: "#d98e04",
  validee: "#1b8a5a",
  rejetee: "#c0392b",
  a_verifier: "#7b4bc4",
};

export const DIRECTION_LABELS: Record<Direction, string> = {
  both: "Les deux sens",
  forward: "Sens des PK croissants",
  backward: "Sens des PK décroissants",
};

export const ROLE_LABELS: Record<Role, string> = {
  admin: "Administrateur",
  superviseur: "Superviseur",
  agent: "Agent",
  conducteur: "Conducteur",
};

export function formatPk(m: number): string {
  return `PK ${(m / 1000).toFixed(3).replace(".", ",")}`;
}

export function isReviewer(role: Role | undefined): boolean {
  return role === "admin" || role === "superviseur";
}

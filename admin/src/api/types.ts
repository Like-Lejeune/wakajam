export type Role = "admin" | "superviseur" | "agent" | "conducteur";

export type AnnotationStatus = "brouillon" | "soumise" | "validee" | "rejetee" | "a_verifier";

export type Category =
  | "limitation_vitesse"
  | "virage"
  | "pont"
  | "village"
  | "ecole"
  | "marche"
  | "nid_de_poule"
  | "chaussee_degradee"
  | "danger"
  | "station_service"
  | "aire_repos"
  | "hopital"
  | "gendarmerie"
  | "autre";

export type Direction = "forward" | "backward" | "both";

export interface User {
  id: string;
  phone: string;
  full_name: string | null;
  role: Role;
  is_active: boolean;
}

export interface Axis {
  id: number;
  code: string;
  name: string;
  length_m: number | null;
  package_version: number;
  segment_count: number;
}

export interface Annotation {
  id: string;
  axis_id: number;
  segment_id: number | null;
  category: Category;
  lon: number;
  lat: number;
  pk_m: number;
  pk_end_m: number | null;
  direction: Direction;
  attributes: Record<string, unknown>;
  voice_note: string | null;
  photo_url: string | null;
  survey_video_id: string | null;
  video_offset_ms: number | null;
  source: "agent" | "automatique" | "communaute";
  status: AnnotationStatus;
  author_id: string | null;
  validator_id: string | null;
  validated_at: string | null;
  review_comment: string | null;
  version: number;
  created_at: string;
  updated_at: string;
}

export interface AnnotationInput {
  axis_id: number;
  category: Category;
  lon: number;
  lat: number;
  end_lon?: number | null;
  end_lat?: number | null;
  direction: Direction;
  attributes: Record<string, unknown>;
  voice_note?: string | null;
  survey_video_id?: string | null;
  video_offset_ms?: number | null;
}

export interface TrackPoint {
  offset_ms: number;
  lon: number;
  lat: number;
  pk_m: number | null;
  distance_to_axis_m: number | null;
  speed_kmh: number | null;
}

export interface SurveyVideo {
  id: string;
  axis_id: number;
  direction: "forward" | "backward";
  original_filename: string | null;
  content_type: string | null;
  size_bytes: number | null;
  started_at: string;
  duration_ms: number | null;
  recorded_by: string | null;
  track_points: number;
  pk_min: number | null;
  pk_max: number | null;
  annotations: number;
  created_at: string;
}

export interface SurveyVideoDetail extends SurveyVideo {
  stream_url: string;
  track: TrackPoint[];
}

export interface HistoryEntry {
  version: number;
  action: string;
  changed_by: string | null;
  changed_at: string;
  snapshot: Record<string, unknown>;
}

export interface LineFeature {
  type: "Feature";
  geometry: { type: "LineString"; coordinates: [number, number][] };
  properties: Record<string, unknown>;
}

export interface FeatureCollection {
  type: "FeatureCollection";
  features: LineFeature[];
}

// ---------- Espace flotte ----------

export type MemberRole = "proprietaire" | "gestionnaire" | "chauffeur";

export interface Organization {
  id: string;
  type: "flotte" | "assureur" | "partenaire" | "institution" | "integrateur";
  name: string;
  contact_phone: string | null;
  contact_email: string | null;
  tax_id: string | null;
}

export interface MyOrganization extends Organization {
  role: MemberRole;
}

export interface FleetOverview {
  organization: Organization;
  role: MemberRole;
  subscription: { plan_code: string; plan_name: string; quantity: number; ends_at: string; features: string[] } | null;
  paid_vehicles: number;
  active_vehicles: number;
  drivers: number;
}

export interface Member {
  user_id: string;
  phone: string;
  full_name: string | null;
  role: MemberRole;
}

export interface Vehicle {
  id: number;
  plate: string;
  label: string | null;
  driver_id: string | null;
  is_active: boolean;
}

export interface DriverReport {
  user_id: string;
  full_name: string | null;
  phone: string;
  vehicles: string[];
  shared: boolean;
  trips: number | null;
  distance_km: number | null;
  driving_hours: number | null;
  score: number | null;
  speeding_episodes: number | null;
  over_speed_pct: number | null;
  harsh_brakes: number | null;
}

export interface FleetReport {
  month: string;
  drivers: DriverReport[];
  spots: { axis_id: number; axis_name: string; pk_start_km: number; pk_end_km: number; episodes: number; drivers: number }[];
  fleet_score: number | null;
  total_distance_km: number;
  total_trips: number;
}

export interface Plan {
  code: string;
  name: string;
  audience: "particulier" | "organisation";
  org_type: string | null;
  price_xaf: number;
  per_unit: boolean;
  unit_label: string | null;
  period_days: number;
  features: string[];
}

export interface Quote {
  plan_code: string;
  quantity: number;
  unit_price_xaf: number;
  discount_percent: number;
  amount_xaf: number;
}

export interface Payment {
  id: string;
  plan_code: string;
  provider: string;
  amount_xaf: number;
  quantity: number;
  status: "en_attente" | "reussi" | "echoue";
  failure_reason?: string | null;
  instructions?: string | null;
  subscription_ends_at?: string | null;
}

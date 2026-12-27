import type {
  Annotation,
  AnnotationInput,
  AnnotationStatus,
  Axis,
  Category,
  FeatureCollection,
  HistoryEntry,
  LineFeature,
  Role,
  SurveyVideo,
  SurveyVideoDetail,
  User,
  FleetOverview,
  FleetReport,
  Member,
  MemberRole,
  MyOrganization,
  Organization,
  Payment,
  Plan,
  Quote,
  Vehicle,
} from "./types";

export interface BipCheck {
  check_id: string;
  secret: string;
  phone: string;
  bip_number: string;
  expires_in: number;
  simulation: boolean;
}

export const API_URL: string = import.meta.env.VITE_API_URL ?? "http://localhost:8000";

const TOKEN_KEY = "wakajam_admin_token";

export function getToken(): string | null {
  try {
    return sessionStorage.getItem(TOKEN_KEY);
  } catch {
    return null;
  }
}

export function setToken(token: string | null): void {
  try {
    if (token) sessionStorage.setItem(TOKEN_KEY, token);
    else sessionStorage.removeItem(TOKEN_KEY);
  } catch {
    /* stockage indisponible : la session reste en mémoire seulement */
  }
}

export class ApiError extends Error {
  constructor(
    public status: number,
    message: string,
  ) {
    super(message);
  }
}

let onUnauthorized: (() => void) | null = null;
export function setUnauthorizedHandler(fn: () => void): void {
  onUnauthorized = fn;
}

async function request<T>(method: string, path: string, body?: unknown): Promise<T> {
  const headers: Record<string, string> = {};
  const token = getToken();
  if (token) headers.Authorization = `Bearer ${token}`;
  if (body !== undefined) headers["Content-Type"] = "application/json";

  const res = await fetch(`${API_URL}${path}`, {
    method,
    headers,
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  if (res.status === 401 && path !== "/auth/login") {
    setToken(null);
    onUnauthorized?.();
  }
  if (!res.ok) {
    let message = `Erreur ${res.status}`;
    try {
      const data = await res.json();
      if (typeof data.detail === "string") message = data.detail;
      else if (Array.isArray(data.detail)) message = data.detail.map((d: { msg: string }) => d.msg).join(" ; ");
    } catch {
      /* corps non JSON */
    }
    throw new ApiError(res.status, message);
  }
  if (res.status === 204) return undefined as T;
  return (await res.json()) as T;
}

function qs(params: Record<string, string | number | boolean | undefined | null>): string {
  const q = new URLSearchParams();
  for (const [k, v] of Object.entries(params)) if (v !== undefined && v !== null && v !== "") q.set(k, String(v));
  const s = q.toString();
  return s ? `?${s}` : "";
}

export const api = {
  login: (phone: string, password: string) =>
    request<{ access_token: string }>("POST", "/auth/login", { phone, password }),
  me: () => request<User>("GET", "/auth/me"),
  register: (body: { phone: string; full_name: string; password: string; accept_terms: boolean }) =>
    request<{ access_token: string }>("POST", "/auth/register", body),
  passwordBip: (phone: string) => request<BipCheck>("POST", "/auth/password/bip", { phone }),
  bipState: (c: BipCheck) =>
    request<{ state: "en_attente" | "confirmee" | "expiree" | "utilisee" }>(
      "GET", `/auth/bip/${c.check_id}?secret=${encodeURIComponent(c.secret)}`),
  simulateBip: (c: BipCheck) =>
    request<{ state: string }>("POST", `/auth/bip/${c.check_id}/simulate`, { secret: c.secret }),
  resetPassword: (body: { check_id: string; secret: string; new_password: string }) =>
    request<{ access_token: string }>("POST", "/auth/password/reset", body),

  listUsers: () => request<User[]>("GET", "/users"),
  createUser: (body: { phone: string; full_name: string | null; role: Role; password: string }) =>
    request<User>("POST", "/users", body),

  listAxes: () => request<Axis[]>("GET", "/axes"),
  getAxis: (id: number) => request<Axis>("GET", `/axes/${id}`),
  axisGeojson: (id: number) => request<LineFeature>("GET", `/axes/${id}/geojson`),
  segments: (id: number) => request<FeatureCollection>("GET", `/axes/${id}/segments`),
  createAxis: (body: { code: string; name: string; coordinates: [number, number][] }) =>
    request<Axis>("POST", "/axes", { ...body, segment_now: true }),
  resegment: (id: number) => request<Axis>("POST", `/axes/${id}/segment`),

  listAnnotations: (p: { axis_id: number; status?: AnnotationStatus; category?: Category; mine?: boolean }) =>
    request<Annotation[]>("GET", `/annotations${qs({ ...p, limit: 2000 })}`),
  createAnnotation: (body: AnnotationInput) => request<Annotation>("POST", "/annotations", body),
  updateAnnotation: (id: string, body: Partial<AnnotationInput>) =>
    request<Annotation>("PATCH", `/annotations/${id}`, body),
  deleteAnnotation: (id: string) => request<void>("DELETE", `/annotations/${id}`),
  submit: (id: string) => request<Annotation>("POST", `/annotations/${id}/submit`),
  validate: (id: string, comment?: string) =>
    request<Annotation>("POST", `/annotations/${id}/validate`, { comment: comment || null }),
  reject: (id: string, comment: string) => request<Annotation>("POST", `/annotations/${id}/reject`, { comment }),
  history: (id: string) => request<HistoryEntry[]>("GET", `/annotations/${id}/history`),

  listVideos: (axisId: number) => request<SurveyVideo[]>("GET", `/survey-videos?axis_id=${axisId}`),
  getVideo: (id: string) => request<SurveyVideoDetail>("GET", `/survey-videos/${id}`),
  resyncVideo: (id: string, shiftMs: number) =>
    request<SurveyVideo>("POST", `/survey-videos/${id}/resync`, { shift_ms: Math.round(shiftMs) }),
  setVideoDuration: (id: string, durationMs: number) =>
    request<SurveyVideo>("PUT", `/survey-videos/${id}/duration`, { duration_ms: Math.round(durationMs) }),
  deleteVideo: (id: string) => request<void>("DELETE", `/survey-videos/${id}`),

  // Espace flotte
  myOrganizations: () => request<MyOrganization[]>("GET", "/organizations/mine"),
  createOrganization: (body: { name: string; contact_phone?: string | null; contact_email?: string | null; tax_id?: string | null }) =>
    request<Organization>("POST", "/organizations", { type: "flotte", ...body }),
  fleetOverview: (orgId: string) => request<FleetOverview>("GET", `/organizations/${orgId}/overview`),
  members: (orgId: string) => request<Member[]>("GET", `/organizations/${orgId}/members`),
  addMember: (orgId: string, phone: string, role: MemberRole) =>
    request<Member>("POST", `/organizations/${orgId}/members`, { phone, role }),
  removeMember: (orgId: string, userId: string) => request<void>("DELETE", `/organizations/${orgId}/members/${userId}`),
  vehicles: (orgId: string) => request<Vehicle[]>("GET", `/organizations/${orgId}/vehicles`),
  addVehicle: (orgId: string, body: { plate: string; label?: string | null; driver_phone?: string | null }) =>
    request<Vehicle>("POST", `/organizations/${orgId}/vehicles`, body),
  updateVehicle: (orgId: string, id: number, body: { label?: string | null; driver_phone?: string | null; is_active?: boolean }) =>
    request<Vehicle>("PATCH", `/organizations/${orgId}/vehicles/${id}`, body),
  deleteVehicle: (orgId: string, id: number) => request<void>("DELETE", `/organizations/${orgId}/vehicles/${id}`),
  fleetReport: (orgId: string, month: string) =>
    request<FleetReport>("GET", `/organizations/${orgId}/report${qs({ month })}`),
  plans: (audience?: "particulier" | "organisation") => request<Plan[]>("GET", `/plans${qs({ audience })}`),
  quote: (code: string, quantity: number) => request<Quote>("GET", `/plans/${code}/quote${qs({ quantity })}`),
  checkout: (body: { plan_code: string; provider: string; phone: string; organization_id: string; quantity: number }) =>
    request<Payment>("POST", "/billing/checkout", body),
  payment: (id: string) => request<Payment>("GET", `/billing/payments/${id}`),
};

/** Envoi multipart avec progression (les vidéos pèsent souvent plusieurs centaines de Mo). */
export function uploadForm<T>(path: string, form: FormData, onProgress?: (ratio: number) => void): Promise<T> {
  return new Promise((resolve, reject) => {
    const xhr = new XMLHttpRequest();
    xhr.open("POST", `${API_URL}${path}`);
    const token = getToken();
    if (token) xhr.setRequestHeader("Authorization", `Bearer ${token}`);
    xhr.upload.onprogress = (e) => {
      if (e.lengthComputable) onProgress?.(e.loaded / e.total);
    };
    xhr.onerror = () => reject(new ApiError(0, "Connexion interrompue pendant l'envoi"));
    xhr.onload = () => {
      let data: unknown = null;
      try {
        data = JSON.parse(xhr.responseText);
      } catch {
        /* réponse vide */
      }
      if (xhr.status >= 200 && xhr.status < 300) return resolve(data as T);
      if (xhr.status === 401) {
        setToken(null);
        onUnauthorized?.();
      }
      const detail = (data as { detail?: unknown } | null)?.detail;
      reject(new ApiError(xhr.status, typeof detail === "string" ? detail : `Erreur ${xhr.status}`));
    };
    xhr.send(form);
  });
}

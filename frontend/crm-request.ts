import { workspaceDeadline } from "./workspace-request";

export type Lead = {
  id: string;
  title: string | null;
  source: string;
  score: number;
  priority: string;
  status: string;
  received_at: string;
  version: string;
};
export type Stage = { key: string; label: string; status: string };
type Activity = { kind: string; text: string; by: string; at: string };
type GeographicCorrection = {
  dimension: string;
  place: { label: string };
  reason: string;
  observed_at: string;
  policy_revision: number;
};

export type Detail = Lead & {
  source_url: string | null;
  evidence: string;
  intent: string | null;
  qualification: Record<string, string | number>;
  recorded_location?: string | null;
  geography?: {
    status: string;
    reason: string;
    market?: string | null;
    dimension?: string | null;
    policy_revision?: number;
    evidence?: {
      dimension: string;
      place: { label: string } | null;
      excerpt: string;
      context?: string;
      stance?: string;
      verification: string;
      provenance: string;
    }[];
    reviewer_correction?: GeographicCorrection | null;
    reviewer_interpretations?: GeographicCorrection[];
  };
  owner: string;
  reviewer: string;
  followup_at: string | null;
  activity: Activity[];
  stages: Stage[];
  legacy_path: string;
};
export type List = {
  total: number;
  leads: Lead[];
  page: number;
  per_page: number;
  stages: Stage[];
  priorities: string[];
};
export type Board = {
  total: number;
  columns: { key: string; label: string; total: number; leads: Lead[] }[];
  stages: Stage[];
  priorities: string[];
};

const object = (v: unknown): v is Record<string, unknown> =>
  typeof v === "object" && v !== null && !Array.isArray(v);
const str = (v: unknown): v is string => typeof v === "string";
const nullable = (v: unknown) => v === null || str(v);
const integer = (v: unknown): v is number =>
  typeof v === "number" && Number.isSafeInteger(v);
const count = (v: unknown): v is number => integer(v) && v >= 0;
const array = (v: unknown, predicate: (item: unknown) => boolean) =>
  Array.isArray(v) && v.every(predicate);
const lead = (v: unknown) =>
  object(v) &&
  str(v.id) &&
  /^\d+$/.test(v.id) &&
  nullable(v.title) &&
  integer(v.score) &&
  [v.source, v.status, v.priority, v.version, v.received_at].every(str);
const stage = (v: unknown) =>
  object(v) && [v.key, v.label, v.status].every(str);
const activity = (v: unknown) =>
  object(v) && [v.kind, v.text, v.by, v.at].every(str);
const geographicEvidence = (v: unknown) =>
  object(v) &&
  [v.dimension, v.excerpt, v.verification, v.provenance].every(str) &&
  (v.context === undefined || str(v.context)) &&
  (v.stance === undefined || str(v.stance)) &&
  (v.place === null || (object(v.place) && str(v.place.label)));
const geographicCorrection = (v: unknown) =>
  object(v) &&
  [v.dimension, v.reason, v.observed_at].every(str) &&
  object(v.place) &&
  str(v.place.label) &&
  count(v.policy_revision);
const geography = (v: unknown) =>
  object(v) &&
  [v.status, v.reason].every(str) &&
  (v.market === undefined || nullable(v.market)) &&
  (v.dimension === undefined || nullable(v.dimension)) &&
  (v.policy_revision === undefined || count(v.policy_revision)) &&
  (v.evidence === undefined || array(v.evidence, geographicEvidence)) &&
  (v.reviewer_interpretations === undefined ||
    array(v.reviewer_interpretations, geographicCorrection)) &&
  (v.reviewer_correction == null ||
    geographicCorrection(v.reviewer_correction));
const httpUrl = (v: unknown) => {
  if (v === null) return true;
  if (!str(v)) return false;
  try {
    const url = new URL(v);
    return (
      ["https:", "http:"].includes(url.protocol) &&
      !url.username &&
      !url.password
    );
  } catch {
    return false;
  }
};

export function parseCrm(
  value: unknown,
  business: string,
  view: "leads" | "pipeline" | "lead",
  crm: string,
  id: string | null,
) {
  if (!object(value) || value.business !== business)
    throw new Error("invalid_response");
  if (view === "lead") {
    const row = value.lead;
    if (
      !object(row) ||
      !lead(row) ||
      row.id !== id ||
      !httpUrl(row.source_url) ||
      ![row.evidence, row.owner, row.reviewer].every(str) ||
      !nullable(row.intent) ||
      !nullable(row.followup_at) ||
      (row.recorded_location !== undefined &&
        !nullable(row.recorded_location)) ||
      (row.geography !== undefined && !geography(row.geography)) ||
      !object(row.qualification) ||
      !Object.values(row.qualification).every(
        (v) => str(v) || typeof v === "number",
      ) ||
      !array(row.activity, activity) ||
      !array(row.stages, stage) ||
      row.legacy_path !== `${crm}/${id}?${new URLSearchParams({ business })}`
    )
      throw new Error("invalid_response");
    return row as Detail;
  }
  if (
    !count(value.total) ||
    !array(value.stages, stage) ||
    !array(value.priorities, str)
  )
    throw new Error("invalid_response");
  if (view === "pipeline") {
    if (
      !array(
        value.columns,
        (v) =>
          object(v) &&
          str(v.key) &&
          str(v.label) &&
          count(v.total) &&
          Array.isArray(v.leads) &&
          v.leads.length <= 8 &&
          v.leads.every(lead),
      )
    )
      throw new Error("invalid_response");
    return value as Board;
  }
  if (
    !count(value.page) ||
    value.page < 1 ||
    value.per_page !== 20 ||
    !Array.isArray(value.leads) ||
    value.leads.length > 20 ||
    !value.leads.every(lead)
  )
    throw new Error("invalid_response");
  return value as List;
}

export async function crmRequest(
  path: string,
  timeoutMs: string | undefined,
  signal: AbortSignal,
  init?: RequestInit,
) {
  const deadline = AbortSignal.timeout(workspaceDeadline(timeoutMs));
  try {
    const response = await fetch(path, {
      ...init,
      headers: { Accept: "application/json", ...init?.headers },
      credentials: "same-origin",
      cache: "no-store",
      signal: AbortSignal.any([signal, deadline]),
    });
    if (response.status === 401 || response.redirected)
      throw new Error("expired");
    if (!response.ok) throw new Error(`http_${response.status}`);
    return (await response.json()) as unknown;
  } catch (error) {
    if (crmAccessFailure(error)) throw error;
    if (deadline.aborted && !signal.aborted) throw new Error("timeout");
    throw error;
  }
}

export function crmAccessFailure(error: unknown) {
  const code = error instanceof Error ? error.message : "";
  if (code === "expired" || code === "http_403" || code === "http_404")
    return code;
  return null;
}

export function crmError(error: unknown) {
  switch (error instanceof Error ? error.message : "") {
    case "expired":
      return "Your session expired. Sign in to continue.";
    case "http_403":
      return "You no longer have access to this workspace.";
    case "http_404":
      return "This lead is unavailable in the current workspace.";
    case "http_409":
      return "This lead changed since you opened it. Reload before editing.";
    case "http_422":
      return "The update could not be accepted. Check your inputs and reload if needed.";
    case "http_429":
      return "Too many requests. Wait a moment and try again.";
    case "timeout":
      return "The request timed out. Reload to confirm the current state.";
    case "invalid_response":
      return "The workspace response could not be verified.";
    default:
      return "The CRM request failed. Check your connection and try again.";
  }
}

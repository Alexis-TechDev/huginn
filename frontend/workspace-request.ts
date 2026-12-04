import { useEffect, useRef, useState } from "react";

type Lead = {
  title: string | null;
  source: string;
  score: number;
  priority: string;
  status: string;
  path: string;
};
export type Overview = {
  total: number;
  hot: number;
  warm: number;
  followups: number;
  recent: Lead[];
};
type Identity = {
  username: string;
  workspaces: { key: string; name: string }[];
};
type Data = Identity & { selected: string | null; overview: Overview | null };
type State =
  | {
      kind:
        | "loading"
        | "expired"
        | "denied"
        | "error"
        | "network"
        | "timeout"
        | "invalid";
    }
  | { kind: "ready"; data: Data };

const record = (value: unknown): value is Record<string, unknown> =>
  typeof value === "object" && value !== null && !Array.isArray(value);
const count = (value: unknown) =>
  typeof value === "number" && Number.isSafeInteger(value) && value >= 0;

function validLead(
  value: unknown,
  selected: string,
  crm: string,
): value is Lead {
  if (
    !record(value) ||
    (value.title !== null && typeof value.title !== "string") ||
    typeof value.source !== "string" ||
    typeof value.priority !== "string" ||
    typeof value.status !== "string" ||
    !Number.isSafeInteger(value.score) ||
    typeof value.path !== "string"
  )
    return false;
  const prefix = `${crm}/`;
  if (!value.path.startsWith(prefix)) return false;
  const [id, query] = value.path.slice(prefix.length).split("?");
  return (
    /^\d+$/.test(id) &&
    query === new URLSearchParams({ business: selected }).toString() &&
    value.path === `${prefix}${id}?${query}`
  );
}

function validOverview(
  value: unknown,
  requested: string,
  crm: string,
): value is Data {
  if (
    !record(value) ||
    typeof value.username !== "string" ||
    !Array.isArray(value.workspaces)
  )
    return false;
  const keys = new Set<string>();
  for (const item of value.workspaces) {
    if (
      !record(item) ||
      typeof item.key !== "string" ||
      !item.key ||
      typeof item.name !== "string" ||
      keys.has(item.key)
    )
      return false;
    keys.add(item.key);
  }
  if (!keys.size)
    return !requested && value.selected === null && value.overview === null;
  const selected = value.selected;
  if (
    typeof selected !== "string" ||
    !keys.has(selected) ||
    (requested && requested !== selected)
  )
    return false;
  const overview = value.overview;
  return (
    record(overview) &&
    [overview.total, overview.hot, overview.warm, overview.followups].every(
      count,
    ) &&
    Array.isArray(overview.recent) &&
    overview.recent.length <= 8 &&
    overview.recent.every((lead) => validLead(lead, selected, crm))
  );
}

const requestedBusiness = () =>
  new URLSearchParams(location.search).get("business") ?? "";

function updateUrl(key: string, replace = false) {
  const url = new URL(location.href);
  if (key) url.searchParams.set("business", key);
  else url.searchParams.delete("business");
  if (url.href !== location.href) {
    if (replace) history.replaceState(history.state, "", url);
    else history.pushState(null, "", url);
  }
}

export function workspaceDeadline(timeoutMs?: string) {
  const configured = Number(timeoutMs);
  return Number.isInteger(configured) &&
    configured >= 100 &&
    configured <= 120000
    ? configured
    : 15000;
}

export function useWorkspace(
  endpoint: string,
  crm: string,
  timeoutMs?: string,
) {
  const sequence = useRef(0);
  const [request, setRequest] = useState(() => ({
    key: requestedBusiness(),
    id: 0,
  }));
  const [state, setState] = useState<State>({ kind: "loading" });
  const [identity, setIdentity] = useState<Identity | null>(null);
  const deadline = workspaceDeadline(timeoutMs);

  function load(key: string) {
    setState({ kind: "loading" });
    setRequest({ key, id: ++sequence.current });
  }

  useEffect(() => {
    const synchronize = () => load(requestedBusiness());
    window.addEventListener("popstate", synchronize);
    return () => window.removeEventListener("popstate", synchronize);
  }, []);

  useEffect(() => {
    const controller = new AbortController();
    const current = () =>
      request.id === sequence.current && !controller.signal.aborted;
    const timer = window.setTimeout(() => {
      if (!current()) return;
      setState({ kind: "timeout" });
      controller.abort();
    }, deadline);

    void (async () => {
      try {
        const url = new URL(endpoint, location.origin);
        if (request.key) url.searchParams.set("business", request.key);
        const reply = await fetch(url, {
          headers: { Accept: "application/json" },
          credentials: "same-origin",
          cache: "no-store",
          signal: controller.signal,
        });
        if (!current()) return;
        if (reply.status === 401 || reply.redirected) {
          setIdentity(null);
          setState({ kind: "expired" });
        } else if (reply.status === 403) {
          setState({ kind: "denied" });
        } else if (!reply.ok) {
          setState({ kind: "error" });
        } else {
          const data: unknown = await reply.json();
          if (!current()) return;
          if (!validOverview(data, request.key, crm)) {
            setState({ kind: "invalid" });
            return;
          }
          if (!request.key && data.selected) updateUrl(data.selected, true);
          setIdentity({ username: data.username, workspaces: data.workspaces });
          setState({ kind: "ready", data });
        }
      } catch (error) {
        if (current())
          setState({
            kind: error instanceof SyntaxError ? "invalid" : "network",
          });
      } finally {
        window.clearTimeout(timer);
      }
    })();

    return () => {
      window.clearTimeout(timer);
      controller.abort();
    };
  }, [endpoint, crm, deadline, request]);

  return {
    state,
    identity,
    switchWorkspace(key: string, leaveDetail = false) {
      if (leaveDetail) {
        const url = new URL(location.href);
        url.searchParams.set("page", "leads");
        url.searchParams.delete("id");
        url.searchParams.set("business", key);
        history.pushState(null, "", url);
      }
      updateUrl(key);
      load(key);
    },
    retry: () => load(requestedBusiness()),
  };
}

import { Component, useEffect, useRef, useState, type ReactNode } from "react";
import { createRoot } from "react-dom/client";
import { Card, Filter, Metric, Notice, Table } from "./components";

type Lead = {
  title: string;
  source: string;
  score: number;
  priority: string;
  status: string;
  path: string;
};
type Overview = {
  total: number;
  hot: number;
  warm: number;
  followups: number;
  recent: Lead[];
};
type Data = {
  username: string;
  workspaces: { key: string; name: string }[];
  selected: string | null;
  overview: Overview | null;
};
type State =
  | { kind: "loading" | "expired" | "denied" | "error" }
  | { kind: "ready"; data: Data };
type Links = {
  overview: string;
  crm: string;
  signIn: string;
  signOut: string;
  account: string;
  agents: string;
  scenarios: string;
  events: string;
};
const iconPaths = {
  overview: "M3 3h7v7H3z M14 3h7v7h-7z M3 14h7v7H3z M14 14h7v7h-7z",
  leads: "M4 5h16v14H4z M8 9h8 M8 14h8",
  discovery:
    "M12 2v4 M12 18v4 M2 12h4 M18 12h4 M16 12a4 4 0 1 1-8 0 4 4 0 0 1 8 0",
  approvals: "M5 12l4 4L19 6 M4 4h16v16H4z",
  agents: "M4 16l4-8 4 8 4-8 4 8",
  folder: "M3 6h7l2 2h9v11H3z",
  clock: "M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0 M12 7v5l3 2",
};
function Icon({ name }: { name: keyof typeof iconPaths }) {
  return (
    <svg
      aria-hidden="true"
      width="20"
      height="20"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.6"
      strokeLinecap="round"
      strokeLinejoin="round"
    >
      <path d={iconPaths[name]} />
    </svg>
  );
}

function Workspace({ links }: { links: Links }) {
  const query = new URLSearchParams(location.search);
  const [business, setBusiness] = useState(query.get("business") ?? "");
  const [attempt, setAttempt] = useState(0);
  const [state, setState] = useState<State>({ kind: "loading" });
  const [identity, setIdentity] = useState<Pick<
    Data,
    "username" | "workspaces"
  > | null>(null);
  const [filter, setFilter] = useState("");
  const drawer = useRef<HTMLDialogElement>(null);
  const csrf = document.querySelector<HTMLMetaElement>(
    'meta[name="csrf-token"]',
  )?.content;

  useEffect(() => {
    const request = new AbortController();
    const url = new URL(links.overview, location.origin);
    if (business) url.searchParams.set("business", business);
    void (async () => {
      try {
        const reply = await fetch(url, {
          headers: { Accept: "application/json" },
          credentials: "same-origin",
          signal: request.signal,
        });
        if (request.signal.aborted) return;
        if (reply.status === 401 || reply.redirected) {
          setIdentity(null);
          setState({ kind: "expired" });
          return;
        }
        if (reply.status === 403) {
          setState({ kind: "denied" });
          return;
        }
        if (!reply.ok) throw new Error("Overview unavailable");
        const data: Data = await reply.json();
        if (request.signal.aborted) return;
        setIdentity({ username: data.username, workspaces: data.workspaces });
        setState({ kind: "ready", data });
      } catch {
        if (!request.signal.aborted) setState({ kind: "error" });
      }
    })();
    return () => request.abort();
  }, [business, attempt, links.overview]);

  useEffect(() => {
    const desktop = matchMedia("(min-width: 62.001rem)");
    const closeDrawer = () => {
      if (desktop.matches && drawer.current?.open) drawer.current.close();
    };
    desktop.addEventListener("change", closeDrawer);
    return () => desktop.removeEventListener("change", closeDrawer);
  }, []);

  const selected =
    state.kind === "ready" ? (state.data.selected ?? "") : business;
  const current = identity?.workspaces.find((item) => item.key === selected);
  const scopedLink = (section?: string) => {
    const params = new URLSearchParams();
    if (current) params.set("business", current.key);
    if (section) params.set("section", section);
    return params.size ? `${links.crm}?${params}` : links.crm;
  };
  function switchWorkspace(key: string) {
    const url = new URL(location.href);
    if (key) url.searchParams.set("business", key);
    else url.searchParams.delete("business");
    history.replaceState(null, "", url);
    setFilter("");
    setState({ kind: "loading" });
    if (key === business) setAttempt((count) => count + 1);
    setBusiness(key);
  }
  const navigation = (
    <nav aria-label="Main navigation" className="navigation">
      <p>Workspace</p>
      <a href={location.pathname + location.search} aria-current="page">
        <Icon name="overview" /> Overview
      </a>
      <a href={scopedLink("Pipeline")}>
        <Icon name="leads" /> Lead management
      </a>
      <a href={scopedLink("Discovery")}>
        <Icon name="discovery" /> Live discovery
      </a>
      <a href={scopedLink("Approvals")}>
        <Icon name="approvals" /> Approvals
      </a>
      <a href={scopedLink("Followups")}>
        <Icon name="clock" /> Follow-ups
      </a>
      <p>Automation</p>
      <a href={links.agents}>
        <Icon name="agents" /> Agents
      </a>
      <a href={links.scenarios}>
        <Icon name="folder" /> Scenarios
      </a>
      <a href={links.events}>
        <Icon name="clock" /> Events
      </a>
    </nav>
  );
  const brand = (
    <div className="brand">
      <img src="/dfs-brand/icon-192.png" width="38" height="38" alt="" />
      <span>
        DFS Lead Intelligence<small>DFS DevForge</small>
      </span>
    </div>
  );
  const data = state.kind === "ready" ? state.data.overview : null;
  const rows =
    data?.recent.filter((lead) =>
      [lead.title, lead.source, lead.status, lead.priority]
        .join(" ")
        .toLowerCase()
        .includes(filter.trim().toLowerCase()),
    ) ?? [];
  return (
    <div className="shell">
      <a className="skip" href="#workspace-main">
        Skip to content
      </a>
      <aside className="sidebar">
        {brand}
        {navigation}
        <p className="tagline">Forge Skills. Build Solutions.</p>
      </aside>
      <dialog ref={drawer} className="drawer" aria-labelledby="drawer-title">
        <div className="drawer-head">
          <h2 id="drawer-title">Navigation</h2>
          <button
            className="button"
            autoFocus
            onClick={() => drawer.current?.close()}
          >
            Close
          </button>
        </div>
        {navigation}
      </dialog>
      <div className="shell-body">
        <header className="topbar">
          <button
            className="button mobile-menu"
            onClick={() => drawer.current?.showModal()}
          >
            Menu
          </button>
          <div className="workspace-select">
            <label htmlFor="active-workspace">Workspace</label>
            <select
              id="active-workspace"
              value={current?.key ?? ""}
              disabled={
                !identity?.workspaces.length || state.kind === "loading"
              }
              onChange={(event) => switchWorkspace(event.target.value)}
            >
              {!current && (
                <option value="" disabled>
                  Select a workspace
                </option>
              )}
              {identity?.workspaces.map((item) => (
                <option key={item.key} value={item.key}>
                  {item.name}
                </option>
              ))}
            </select>
          </div>
          {identity && (
            <details className="account">
              <summary>{identity.username}</summary>
              <div>
                <a href={links.account}>Account settings</a>
                {csrf && (
                  <form action={links.signOut} method="post">
                    <input type="hidden" name="_method" value="delete" />
                    <input
                      type="hidden"
                      name="authenticity_token"
                      value={csrf}
                    />
                    <button type="submit">Sign out</button>
                  </form>
                )}
              </div>
            </details>
          )}
        </header>
        <main id="workspace-main" tabIndex={-1} className="content">
          <div className="page-head">
            <div>
              <p className="eyebrow">{current?.name ?? "Business workspace"}</p>
              <h1>Lead overview</h1>
              <p>Review lead activity and open your existing CRM tools.</p>
            </div>
            <a className="button primary" href={scopedLink()}>
              Open existing CRM <span aria-hidden="true">↗</span>
            </a>
          </div>
          {state.kind === "loading" && (
            <Notice title="Loading overview">
              <p>Retrieving workspace data…</p>
            </Notice>
          )}
          {state.kind === "expired" && (
            <Notice title="Session expired" error>
              <p>Sign in to access your workspace.</p>
              <a className="button" href={links.signIn}>
                Sign in
              </a>
            </Notice>
          )}
          {state.kind === "denied" && (
            <Notice title="Workspace unavailable" error>
              <p>Your account does not have access to this workspace.</p>
              <button className="button" onClick={() => switchWorkspace("")}>
                Open my workspace
              </button>
            </Notice>
          )}
          {state.kind === "error" && (
            <Notice title="Could not load overview" error>
              <p>Retry the request or open the existing CRM.</p>
              <button
                className="button"
                onClick={() => {
                  setState({ kind: "loading" });
                  setAttempt((count) => count + 1);
                }}
              >
                Retry
              </button>
            </Notice>
          )}
          {state.kind === "ready" && !data && (
            <Notice title="No workspace assigned">
              <p>Ask your administrator to grant business access.</p>
            </Notice>
          )}
          {data && (
            <>
              <div className="metrics grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
                <Metric
                  label="Total leads"
                  value={data.total}
                  detail="Visible in this workspace"
                />
                <Metric
                  label="Hot leads"
                  value={data.hot}
                  detail="High-priority records"
                />
                <Metric
                  label="Warm leads"
                  value={data.warm}
                  detail="Warm-priority records"
                />
                <Metric
                  label="Follow-ups"
                  value={data.followups}
                  detail="Leads with a scheduled date"
                />
              </div>
              <Card>
                <div className="panel-head">
                  <div>
                    <h2>Recent leads</h2>
                    <p>Newest records in this workspace</p>
                  </div>
                  {!!data.recent.length && (
                    <Filter value={filter} onChange={setFilter} />
                  )}
                </div>
                {rows.length ? (
                  <Table
                    headings={["Lead", "Source", "Priority", "Score", "Stage"]}
                  >
                    {rows.map((lead) => (
                      <tr key={lead.path}>
                        <td>
                          <a href={lead.path}>
                            {lead.title || "Untitled lead"}
                          </a>
                        </td>
                        <td>{lead.source}</td>
                        <td>
                          <span className="badge">{lead.priority}</span>
                        </td>
                        <td>{lead.score}</td>
                        <td>{lead.status.replaceAll("_", " ")}</td>
                      </tr>
                    ))}
                  </Table>
                ) : (
                  <p className="empty" role="status">
                    {data.recent.length
                      ? "No recent leads match your filter."
                      : "No leads yet in this workspace."}
                  </p>
                )}
              </Card>
            </>
          )}
        </main>
      </div>
    </div>
  );
}

class WorkspaceBoundary extends Component<
  { children: ReactNode; fallback: string },
  { failed: boolean }
> {
  state = { failed: false };
  static getDerivedStateFromError() {
    return { failed: true };
  }
  render() {
    return this.state.failed ? (
      <main className="boot-fallback">
        <Notice title="Workspace could not open" error>
          <a className="button" href={this.props.fallback}>
            Open existing CRM
          </a>
        </Notice>
      </main>
    ) : (
      this.props.children
    );
  }
}

const mount = document.getElementById("workspace");
if (mount) {
  const links = { ...mount.dataset } as Links;
  createRoot(mount).render(
    <WorkspaceBoundary fallback={links.crm}>
      <Workspace links={links} />
    </WorkspaceBoundary>,
  );
}

import { Component, useEffect, useRef, useState, type ReactNode } from "react";
import { createRoot } from "react-dom/client";
import { Notice } from "./components";
import { Crm } from "./crm";
import { OverviewPanel } from "./overview";
import { useWorkspace } from "./workspace-request";
import {
  GeographicTargeting,
  type GeographicLinks,
} from "./geographic-targeting";

type Links = {
  overview: string;
  timeoutMs?: string;
  crm: string;
  leads?: string;
  geography?: string;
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
  const { state, identity, switchWorkspace, retry, handleCrmDenial } =
    useWorkspace(links.overview, links.crm, links.timeoutMs);
  const drawer = useRef<HTMLDialogElement>(null);
  const [deniedBusiness, setDeniedBusiness] = useState<string | null>(null);
  const csrf = document.querySelector<HTMLMetaElement>(
    'meta[name="csrf-token"]',
  )?.content;

  useEffect(() => {
    const desktop = matchMedia("(min-width: 62.001rem)");
    const closeDrawer = () => {
      if (desktop.matches && drawer.current?.open) drawer.current.close();
    };
    desktop.addEventListener("change", closeDrawer);
    return () => desktop.removeEventListener("change", closeDrawer);
  }, []);

  const selected = state.kind === "ready" ? state.data.selected : null;
  const current = identity?.workspaces.find((item) => item.key === selected);
  const query = new URLSearchParams(location.search);
  const requestedPage = query.get("page");
  const page =
    links.leads &&
    (requestedPage === "leads" ||
      requestedPage === "pipeline" ||
      requestedPage === "lead")
      ? requestedPage
      : null;
  const workspacePath = (target?: string) =>
    `${location.pathname}?${new URLSearchParams({
      ...(selected ? { business: selected } : {}),
      ...(target ? { page: target } : {}),
    })}`;
  const destinations = [
    ["Pipeline", "Lead management", "leads"],
    ...(links.leads ? ([["Board", "Sales pipeline", "leads"]] as const) : []),
    ["Discovery", "Live discovery", "discovery"],
    ["Approvals", "Approvals", "approvals"],
    ["Followups", "Follow-ups", "clock"],
  ] as const;
  const navigation = (
    <nav aria-label="Main navigation" className="navigation">
      <p>Workspace</p>
      <a href={workspacePath()} aria-current={page ? undefined : "page"}>
        <Icon name="overview" /> Overview
      </a>
      {destinations.map(([section, label, icon]) =>
        selected ? (
          <a
            key={section}
            href={
              links.leads && (section === "Pipeline" || section === "Board")
                ? workspacePath(section === "Board" ? "pipeline" : "leads")
                : `${links.crm}?${new URLSearchParams({ business: selected, section })}`
            }
            aria-current={
              (page === "pipeline" && section === "Board") ||
              ((page === "leads" || page === "lead") && section === "Pipeline")
                ? "page"
                : undefined
            }
          >
            <Icon name={icon} /> {label}
          </a>
        ) : (
          <span key={section} className="nav-unavailable" aria-disabled="true">
            <Icon name={icon} /> {label}
          </span>
        ),
      )}
      {selected && current?.can_manage_geography && links.geography && (
        <a
          href={links.geography.replace(
            "__business__",
            encodeURIComponent(selected),
          )}
        >
          <Icon name="discovery" /> Geographic targeting
        </a>
      )}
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
          <div className="mobile-brand">{brand}</div>
          <div className="workspace-select">
            <label htmlFor="active-workspace">Workspace</label>
            <select
              id="active-workspace"
              value={selected ?? ""}
              disabled={!identity?.workspaces.length}
              onChange={(event) =>
                switchWorkspace(event.target.value, page === "lead")
              }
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
              <h1>
                {page === "lead"
                  ? "Lead profile"
                  : page === "pipeline"
                    ? "Sales pipeline"
                    : page === "leads"
                      ? "Lead management"
                      : "Lead overview"}
              </h1>
              {!page && (
                <p>Review lead activity and open your existing CRM tools.</p>
              )}
            </div>
            <a
              className="button primary"
              href={
                selected
                  ? `${links.crm}?${new URLSearchParams({ business: selected })}`
                  : links.crm
              }
            >
              {selected ? "Open workspace CRM" : "Open general CRM"}{" "}
              <span aria-hidden="true">↗</span>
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
          {["error", "network", "timeout", "invalid"].includes(state.kind) && (
            <Notice
              title={
                state.kind === "timeout"
                  ? "Overview request timed out"
                  : state.kind === "network"
                    ? "Network connection failed"
                    : state.kind === "invalid"
                      ? "Workspace response could not be verified"
                      : "Could not load overview"
              }
              error
            >
              <p>Retry the request or open the general CRM.</p>
              <button className="button" onClick={retry}>
                Retry
              </button>
            </Notice>
          )}
          {state.kind === "ready" && !data && (
            <Notice title="No workspace assigned">
              <p>Ask your administrator to grant business access.</p>
            </Notice>
          )}
          {data && selected && page && selected === deniedBusiness ? (
            <Notice title="CRM access was denied" error>
              <a className="button" href={workspacePath("leads")}>
                Open authorized lead list
              </a>
            </Notice>
          ) : data && selected && page && links.leads ? (
            <Crm
              key={`${selected}:${page}:${query.get("id")}`}
              business={selected}
              endpoint={links.leads.replace(
                "__business__",
                encodeURIComponent(selected),
              )}
              timeoutMs={links.timeoutMs}
              csrf={csrf}
              crm={links.crm}
              page={page}
              id={query.get("id")}
              signIn={links.signIn}
              onDenial={(reason) => {
                if (reason === "http_403") setDeniedBusiness(selected);
                handleCrmDenial(reason);
              }}
            />
          ) : (
            data && <OverviewPanel key={selected} data={data} />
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

const geographicMount = document.getElementById("geographic-targeting");
if (geographicMount) {
  const links = { ...geographicMount.dataset } as GeographicLinks;
  createRoot(geographicMount).render(<GeographicTargeting links={links} />);
}

import {
  Component,
  useCallback,
  useEffect,
  useRef,
  useState,
  type MouseEvent,
  type ReactNode,
} from "react";
import { createRoot } from "react-dom/client";
import { Card, Notice } from "./components";
import { ConversionSuitePanel } from "./conversion_suite";
import { Crm } from "./crm";
import { CustomerSuccessPanel } from "./customer_success";
import { EcosystemSuitePanel } from "./ecosystem_suite";
import { GrowthStudioPanel } from "./growth_studio";
import { MissionControlPanel } from "./mission_control";
import { OpportunityRadarPanel } from "./opportunity_radar";
import { OverviewPanel } from "./overview";
import { RevenueAutopilotPanel } from "./revenue_autopilot";
import { SalesPipelinePanel } from "./sales_pipeline";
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

type SectionKey =
  | "overview"
  | "leads"
  | "lead"
  | "geography"
  | "mission-control"
  | "radar"
  | "pipeline"
  | "conversion"
  | "growth"
  | "autopilot"
  | "success"
  | "ecosystem"
  | "settings";

const VALID_SECTIONS: ReadonlySet<SectionKey> = new Set<SectionKey>([
  "overview",
  "leads",
  "lead",
  "geography",
  "mission-control",
  "radar",
  "pipeline",
  "conversion",
  "growth",
  "autopilot",
  "success",
  "ecosystem",
  "settings",
]);

const iconPaths = {
  overview: "M3 3h7v7H3z M14 3h7v7h-7z M3 14h7v7H3z M14 14h7v7h-7z",
  leads: "M4 5h16v14H4z M8 9h8 M8 14h8",
  discovery:
    "M12 2v4 M12 18v4 M2 12h4 M18 12h4 M16 12a4 4 0 1 1-8 0 4 4 0 0 1 8 0",
  approvals: "M5 12l4 4L19 6 M4 4h16v16H4z",
  agents: "M4 16l4-8 4 8 4-8 4 8",
  folder: "M3 6h7l2 2h9v11H3z",
  clock: "M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0 M12 7v5l3 2",
  radar: "M12 2a10 10 0 1 0 10 10 M12 6a6 6 0 1 0 6 6 M12 12l6-6",
  pipeline: "M4 6h16 M7 12h10 M10 18h4",
  conversion:
    "M9 5H7a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V7a2 2 0 0 0-2-2h-2 M9 5a2 2 0 0 1 2-2h2a2 2 0 0 1 2 2",
  growth: "M3 17l6-6 4 4 8-8 M15 7h6v6",
  autopilot: "M12 2l3 7h7l-5.5 4.2L18.5 21 12 16.5 5.5 21l2-7.8L2 9h7z",
  success:
    "M12 21s-7-4.5-7-10a4 4 0 0 1 7-2.6A4 4 0 0 1 19 11c0 5.5-7 10-7 10z",
  ecosystem:
    "M12 3v6 M12 15v6 M3 12h6 M15 12h6 M12 12m-3 0a3 3 0 1 0 6 0a3 3 0 1 0 -6 0",
  settings:
    "M12 8a4 4 0 1 0 0 8a4 4 0 0 0 0-8z M4 12h2 M18 12h2 M12 4v2 M12 18v2",
};

type IconName = keyof typeof iconPaths;

function Icon({ name }: { name: IconName }) {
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

type NavItem = {
  key: SectionKey;
  label: string;
  icon: IconName;
  description: string;
  subtitle?: string;
};

type NavGroup = {
  heading: string;
  items: NavItem[];
};

const NAV_GROUPS: NavGroup[] = [
  {
    heading: "Core",
    items: [
      {
        key: "overview",
        label: "Overview",
        icon: "overview",
        description:
          "Executive workspace summary, recent leads, and quick launch.",
      },
      {
        key: "leads",
        label: "Lead management",
        icon: "leads",
        description: "Filter, inspect, and manage workspace leads in-app.",
      },
      {
        key: "geography",
        label: "Geographic targeting",
        icon: "discovery",
        description:
          "Configure primary markets, exclusions, and radius coverage.",
      },
    ],
  },
  {
    heading: "AI & Discovery",
    items: [
      {
        key: "mission-control",
        label: "Mission Control",
        icon: "approvals",
        subtitle: "Business Brain & AI Approvals",
        description:
          "Govern Business Brain knowledge and review AI task approvals.",
      },
      {
        key: "radar",
        label: "Opportunity Radar",
        icon: "radar",
        description:
          "Deterministic 95-point opportunity scoring and qualification.",
      },
    ],
  },
  {
    heading: "Revenue & Growth",
    items: [
      {
        key: "pipeline",
        label: "Sales pipeline",
        icon: "pipeline",
        description:
          "Manage active deals, draft outreach notes, and lead stages.",
      },
      {
        key: "conversion",
        label: "Conversion Suite",
        icon: "conversion",
        description: "Offerings catalogue, appointments, and draft proposals.",
      },
      {
        key: "growth",
        label: "Growth Studio",
        icon: "growth",
        description: "Inbound campaigns, funnels, and AI content calendar.",
      },
      {
        key: "autopilot",
        label: "Revenue Autopilot",
        icon: "autopilot",
        description:
          "Paid acquisition guardrails and revenue intelligence KPIs.",
      },
    ],
  },
  {
    heading: "Retention & Scale",
    items: [
      {
        key: "success",
        label: "Customer Success",
        icon: "success",
        description:
          "Renewals, expansion signals, and consent-gated voice logs.",
      },
      {
        key: "ecosystem",
        label: "Ecosystem",
        icon: "ecosystem",
        description:
          "White-label, agency clients, marketplace, API keys, webhooks.",
      },
      {
        key: "settings",
        label: "Billing & Settings",
        icon: "settings",
        description:
          "Customer account, plan entitlements, prepaid credits, and workspaces.",
      },
    ],
  },
];

const QUICK_LAUNCH_ITEMS: NavItem[] = NAV_GROUPS.flatMap((g) => g.items).filter(
  (item) => item.key !== "overview",
);

const SECTION_META: Record<SectionKey, { title: string; subtitle: string }> = {
  overview: {
    title: "RevenueOS Overview",
    subtitle: "Executive lead activity, entitlements, and module quick launch.",
  },
  leads: {
    title: "Lead management",
    subtitle:
      "Search, filter, and review workspace leads without leaving RevenueOS.",
  },
  lead: {
    title: "Lead profile",
    subtitle:
      "In-app lead evidence, geographic verification, and stage controls.",
  },
  geography: {
    title: "Geographic targeting",
    subtitle:
      "Configure workspace markets, exclusions, and remote service rules.",
  },
  "mission-control": {
    title: "Mission Control",
    subtitle: "Business Brain governance and AI workforce task approvals.",
  },
  radar: {
    title: "Opportunity Radar",
    subtitle:
      "95-point deterministic opportunity scoring and qualification queue.",
  },
  pipeline: {
    title: "Sales pipeline",
    subtitle:
      "Manage RevenueOS deals, draft engagement notes, and lead stages.",
  },
  conversion: {
    title: "Conversion Suite",
    subtitle:
      "Product/service offerings, scheduled appointments, and draft proposals.",
  },
  growth: {
    title: "Growth Studio",
    subtitle:
      "Inbound marketing campaigns, lead-capture funnels, and AI content calendar.",
  },
  autopilot: {
    title: "Revenue Autopilot",
    subtitle:
      "Budget-guarded paid acquisition and executive revenue attribution.",
  },
  success: {
    title: "Customer Success",
    subtitle:
      "Post-sale renewals, expansion signals, and authorized voice AI call logs.",
  },
  ecosystem: {
    title: "Ecosystem",
    subtitle:
      "White-label branding, agency clients, template marketplace, API keys, and webhooks.",
  },
  settings: {
    title: "Billing & Settings",
    subtitle:
      "Customer account context, active plan, prepaid credits, and security.",
  },
};

type ThemeMode = "system" | "dark" | "light";

type CustomerAccountSummary = {
  id: number;
  slug: string;
  name: string;
  status: string;
  role: string;
  workspace_count: number;
};

type BillingSubscriptionSummary = {
  plan_code: string;
  plan_name: string;
  version_number: number;
  status: string;
  entitled: boolean;
  billing_cycle: string;
  business_limit: number | null;
  workspaces_used: number;
  remaining_workspaces: number | null;
  feature_keys: string[];
};

type BillingBudgetSummary = {
  id: number;
  name: string;
  currency: string;
  limit_minor: number;
  reserved_minor: number;
  spent_minor: number;
  available_minor: number;
  financial_autonomy_level: string;
  status: string;
};

type BillingSummary = {
  account: { slug: string; name: string; status: string };
  subscription: BillingSubscriptionSummary | null;
  credits: { currency: string; balance_minor: number };
  budgets: BillingBudgetSummary[];
};

function formatCurrencyMinor(amountMinor: number, currency: string): string {
  const major = amountMinor / 100;
  try {
    return `${currency} ${new Intl.NumberFormat("en-US", {
      minimumFractionDigits: 2,
      maximumFractionDigits: 2,
    }).format(major)}`;
  } catch {
    return `${currency} ${major.toFixed(2)}`;
  }
}

const THEME_STORAGE_KEY = "dfs_revenueos_theme";

function readStoredTheme(): ThemeMode {
  try {
    const raw = localStorage.getItem(THEME_STORAGE_KEY);
    if (raw === "light" || raw === "dark" || raw === "system") return raw;
  } catch {
    // Ignore storage access errors in restricted environments
  }
  return "system";
}

function isCustomerAccountSummary(
  value: unknown,
): value is CustomerAccountSummary {
  if (!value || typeof value !== "object") return false;
  const candidate = value as Record<string, unknown>;
  return (
    typeof candidate.id === "number" &&
    typeof candidate.slug === "string" &&
    typeof candidate.name === "string" &&
    typeof candidate.role === "string"
  );
}

function readRouteState(search: string): {
  section: SectionKey;
  leadId: string | null;
} {
  const params = new URLSearchParams(search);
  const raw = params.get("page");
  const section: SectionKey =
    raw && VALID_SECTIONS.has(raw as SectionKey)
      ? (raw as SectionKey)
      : "overview";
  return { section, leadId: params.get("id") };
}

function Workspace({ links }: { links: Links }) {
  const { state, identity, switchWorkspace, retry, handleCrmDenial } =
    useWorkspace(links.overview, links.crm, links.timeoutMs);
  const drawer = useRef<HTMLDialogElement>(null);
  const [deniedBusiness, setDeniedBusiness] = useState<string | null>(null);
  const [theme, setTheme] = useState<ThemeMode>(readStoredTheme);
  const [customerAccount, setCustomerAccount] =
    useState<CustomerAccountSummary | null>(null);
  const [accountLoaded, setAccountLoaded] = useState(false);
  const [billingSummary, setBillingSummary] = useState<BillingSummary | null>(
    null,
  );
  const [routeState, setRouteState] = useState(() =>
    readRouteState(location.search),
  );
  const [pipelineTab, setPipelineTab] = useState<"deals" | "stages">("deals");

  const csrf = document.querySelector<HTMLMetaElement>(
    'meta[name="csrf-token"]',
  )?.content;

  useEffect(() => {
    const syncFromUrl = () => setRouteState(readRouteState(location.search));
    window.addEventListener("popstate", syncFromUrl);
    return () => window.removeEventListener("popstate", syncFromUrl);
  }, []);

  useEffect(() => {
    document.documentElement.dataset.theme = theme;
    try {
      localStorage.setItem(THEME_STORAGE_KEY, theme);
    } catch {
      // Ignore storage persistence errors
    }
  }, [theme]);

  useEffect(() => {
    const controller = new AbortController();
    fetch("/api/v1/revenue_os/accounts", {
      credentials: "same-origin",
      headers: { Accept: "application/json" },
      signal: controller.signal,
    })
      .then((res) => (res.ok ? res.json() : null))
      .then((payload: unknown) => {
        if (
          payload &&
          typeof payload === "object" &&
          Array.isArray((payload as { accounts?: unknown }).accounts)
        ) {
          const first = (payload as { accounts: unknown[] }).accounts.find(
            isCustomerAccountSummary,
          );
          if (first) setCustomerAccount(first);
        }
      })
      .catch(() => {
        // Fail silently when accounts API is unavailable or unauthenticated
      })
      .finally(() => {
        if (!controller.signal.aborted) setAccountLoaded(true);
      });
    return () => controller.abort();
  }, []);

  useEffect(() => {
    if (!customerAccount) {
      setBillingSummary(null);
      return;
    }
    const controller = new AbortController();
    fetch(
      `/api/v1/revenue_os/accounts/${encodeURIComponent(customerAccount.slug)}/billing_summary`,
      {
        credentials: "same-origin",
        headers: { Accept: "application/json" },
        signal: controller.signal,
      },
    )
      .then((res) => (res.ok ? res.json() : null))
      .then((payload: unknown) => {
        if (
          payload &&
          typeof payload === "object" &&
          "credits" in payload &&
          "budgets" in payload
        ) {
          setBillingSummary(payload as BillingSummary);
        }
      })
      .catch(() => {
        // Fail silently when billing summary is unavailable
      });
    return () => controller.abort();
  }, [customerAccount]);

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
  const activeSection = routeState.section;
  const leadId = routeState.leadId;

  const workspacePath = useCallback(
    (target?: SectionKey, extra?: Record<string, string>) => {
      const params = new URLSearchParams();
      if (selected) params.set("business", selected);
      if (target && target !== "overview") params.set("page", target);
      if (extra) {
        for (const [k, v] of Object.entries(extra)) {
          if (v) params.set(k, v);
        }
      }
      const qs = params.toString();
      return qs ? `${location.pathname}?${qs}` : location.pathname;
    },
    [selected],
  );

  const navigateTo = useCallback(
    (target: SectionKey, extra?: Record<string, string>) => {
      const nextUrl = workspacePath(target, extra);
      window.history.pushState({ section: target }, "", nextUrl);
      setRouteState({ section: target, leadId: extra?.id ?? null });
      if (drawer.current?.open) drawer.current.close();
      document.getElementById("workspace-main")?.focus();
    },
    [workspacePath],
  );

  const handleInAppClick = (
    event: MouseEvent<HTMLAnchorElement>,
    target: SectionKey,
    extra?: Record<string, string>,
  ) => {
    if (
      event.metaKey ||
      event.ctrlKey ||
      event.shiftKey ||
      event.altKey ||
      event.button !== 0
    ) {
      return;
    }
    event.preventDefault();
    navigateTo(target, extra);
  };

  const isCurrentNav = (key: SectionKey) =>
    activeSection === key || (key === "leads" && activeSection === "lead");

  const navigation = (
    <nav aria-label="Main navigation" className="navigation">
      {NAV_GROUPS.map((group) => (
        <div key={group.heading} className="nav-group">
          <p className="nav-group-heading">{group.heading}</p>
          {group.items.map((item) => (
            <a
              key={item.key}
              href={workspacePath(item.key)}
              aria-current={isCurrentNav(item.key) ? "page" : undefined}
              onClick={(event) => handleInAppClick(event, item.key)}
            >
              <Icon name={item.icon} />
              <span>{item.label}</span>
            </a>
          ))}
        </div>
      ))}
      <details className="legacy-tools">
        <summary>Advanced / Legacy Tools</summary>
        <div className="legacy-tools-links">
          <a href={links.agents}>
            <Icon name="agents" /> Agents
          </a>
          <a href={links.scenarios}>
            <Icon name="folder" /> Scenarios
          </a>
          <a href={links.events}>
            <Icon name="clock" /> Events
          </a>
          <a
            href={
              selected
                ? `${links.crm}?${new URLSearchParams({ business: selected })}`
                : links.crm
            }
          >
            <Icon name="leads" /> Legacy Command Centre ↗
          </a>
        </div>
      </details>
    </nav>
  );

  const brand = (
    <div className="brand">
      <img src="/dfs-brand/icon-192.png" width="38" height="38" alt="" />
      <span>
        DFS RevenueOS<small>DFS DevForge</small>
      </span>
    </div>
  );

  const data = state.kind === "ready" ? state.data.overview : null;
  const headerMeta = SECTION_META[activeSection];

  const renderRevenueModule = (
    renderPanel: (slug: string, wsKey: string) => ReactNode,
  ) => {
    if (!selected) {
      return (
        <Notice title="No workspace selected">
          <p>
            Select a business workspace from the header switcher or ask an
            administrator to assign workspace access.
          </p>
        </Notice>
      );
    }
    if (!customerAccount) {
      if (!accountLoaded) {
        return (
          <Notice title="Loading RevenueOS account">
            <p>Connecting to your customer account context…</p>
          </Notice>
        );
      }
      return (
        <Notice title="Customer account context unavailable">
          <p>
            Your user profile is not yet linked to a RevenueOS customer account.
            Open Billing &amp; Settings or contact your workspace administrator.
          </p>
          <button
            type="button"
            className="button"
            onClick={() => navigateTo("settings")}
          >
            Open Billing &amp; Settings
          </button>
        </Notice>
      );
    }
    return renderPanel(customerAccount.slug, selected);
  };

  const renderGeography = () => {
    if (!selected) {
      return (
        <Notice title="Select a workspace">
          <p>Choose an active workspace to configure geographic targeting.</p>
        </Notice>
      );
    }
    if (!current?.can_manage_geography) {
      return (
        <Notice title="Geographic policy requires manager permissions">
          <p>
            Only workspace owners and admins can edit geographic targeting rules
            for {current?.name ?? selected}.
          </p>
          <button
            type="button"
            className="button"
            onClick={() => navigateTo("overview")}
          >
            Return to Overview
          </button>
        </Notice>
      );
    }
    const encoded = encodeURIComponent(selected);
    const geoLinks: GeographicLinks = {
      company: selected,
      companyName: current?.name ?? selected,
      policy: `/workspace/${encoded}/geography/policy`,
      places: `/workspace/${encoded}/geography/places`,
      nearby: `/workspace/${encoded}/geography/nearby`,
      back: workspacePath("overview"),
    };
    return (
      <div className="embedded-geography">
        <GeographicTargeting key={selected} links={geoLinks} />
      </div>
    );
  };

  const renderSettings = () => (
    <div className="settings-grid">
      <Card>
        <div className="panel-head">
          <div>
            <h2>Customer Account</h2>
            <p>Active multi-tenant RevenueOS organization context</p>
          </div>
          {customerAccount && (
            <span className="badge account-role-badge">
              {customerAccount.role}
            </span>
          )}
        </div>
        {customerAccount ? (
          <dl className="settings-dl">
            <div>
              <dt>Account name</dt>
              <dd>{customerAccount.name}</dd>
            </div>
            <div>
              <dt>Account slug</dt>
              <dd className="tabular-nums">{customerAccount.slug}</dd>
            </div>
            <div>
              <dt>Status</dt>
              <dd>{customerAccount.status}</dd>
            </div>
            <div>
              <dt>Assigned workspaces</dt>
              <dd className="tabular-nums">
                {customerAccount.workspace_count}
              </dd>
            </div>
          </dl>
        ) : (
          <p className="empty">
            {accountLoaded
              ? "No RevenueOS customer account is linked yet."
              : "Loading customer account…"}
          </p>
        )}
      </Card>

      <Card>
        <div className="panel-head">
          <div>
            <h2>Plan, Credits &amp; Financial Autonomy</h2>
            <p>Live entitlements and minor-unit prepaid credit summary</p>
          </div>
        </div>
        {billingSummary ? (
          <dl className="settings-dl">
            <div>
              <dt>Current plan</dt>
              <dd>
                {billingSummary.subscription
                  ? `${billingSummary.subscription.plan_name} (${billingSummary.subscription.status})`
                  : "No active subscription"}
              </dd>
            </div>
            <div>
              <dt>Workspaces used</dt>
              <dd className="tabular-nums">
                {billingSummary.subscription
                  ? `${billingSummary.subscription.workspaces_used} / ${billingSummary.subscription.business_limit ?? "Unlimited"}`
                  : "—"}
              </dd>
            </div>
            <div>
              <dt>Prepaid service credits</dt>
              <dd className="tabular-nums">
                {formatCurrencyMinor(
                  billingSummary.credits.balance_minor,
                  billingSummary.credits.currency,
                )}
              </dd>
            </div>
            <div>
              <dt>Default financial autonomy</dt>
              <dd className="tabular-nums">
                {billingSummary.budgets[0]?.financial_autonomy_level ?? "F2"}
              </dd>
            </div>
          </dl>
        ) : (
          <p className="empty">
            Billing summary is unavailable for this account.
          </p>
        )}
      </Card>

      <Card>
        <div className="panel-head">
          <div>
            <h2>Assigned Workspaces</h2>
            <p>Switch active business context from any view</p>
          </div>
        </div>
        {identity?.workspaces.length ? (
          <ul className="settings-ws-list">
            {identity.workspaces.map((ws) => (
              <li key={ws.key} className="settings-ws-row">
                <div>
                  <strong>{ws.name}</strong>
                  <span className="settings-ws-key tabular-nums">{ws.key}</span>
                </div>
                {ws.key === selected ? (
                  <span className="badge billing-status-ok">Active</span>
                ) : (
                  <button
                    type="button"
                    className="button"
                    onClick={() => switchWorkspace(ws.key)}
                  >
                    Switch
                  </button>
                )}
              </li>
            ))}
          </ul>
        ) : (
          <p className="empty">No business workspaces assigned.</p>
        )}
      </Card>

      <Card>
        <div className="panel-head">
          <div>
            <h2>Profile &amp; Password Security</h2>
            <p>Manage Devise credentials and email confirmation</p>
          </div>
        </div>
        <p className="crm-muted">
          Signed in as <strong>{identity?.username ?? "current user"}</strong>.
        </p>
        <div className="settings-actions">
          <a className="button" href={links.account}>
            Password &amp; email settings
          </a>
        </div>
      </Card>
    </div>
  );

  const renderCrmSection = (crmPage: "leads" | "pipeline" | "lead") => {
    if (!data || !selected || !links.leads) {
      return (
        <Notice title="Workspace CRM unavailable">
          <p>Select a workspace to open in-app lead management.</p>
        </Notice>
      );
    }
    if (selected === deniedBusiness) {
      return (
        <Notice title="CRM access was denied" error>
          <a
            className="button"
            href={workspacePath("leads")}
            onClick={(event) => handleInAppClick(event, "leads")}
          >
            Open authorized lead list
          </a>
        </Notice>
      );
    }
    return (
      <Crm
        key={`${selected}:${crmPage}:${leadId}`}
        business={selected}
        endpoint={links.leads.replace(
          "__business__",
          encodeURIComponent(selected),
        )}
        timeoutMs={links.timeoutMs}
        csrf={csrf}
        crm={links.crm}
        page={crmPage}
        id={leadId}
        signIn={links.signIn}
        onDenial={(reason) => {
          if (reason === "http_403") setDeniedBusiness(selected);
          handleCrmDenial(reason);
        }}
      />
    );
  };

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
                switchWorkspace(event.target.value, activeSection === "lead")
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
          {customerAccount && (
            <div className="account-context" aria-label="Customer account">
              <span className="account-context-name">
                {customerAccount.name}
              </span>
              <span className="badge account-role-badge">
                {customerAccount.role}
              </span>
            </div>
          )}
          <div className="theme-switcher">
            <label htmlFor="theme-select">Theme</label>
            <select
              id="theme-select"
              value={theme}
              onChange={(event) => setTheme(event.target.value as ThemeMode)}
            >
              <option value="system">System</option>
              <option value="dark">Dark</option>
              <option value="light">Light</option>
            </select>
          </div>
          {identity && (
            <details className="account">
              <summary>{identity.username}</summary>
              <div>
                <a
                  href={workspacePath("settings")}
                  onClick={(event) => handleInAppClick(event, "settings")}
                >
                  Account &amp; Billing
                </a>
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
              <h1>{headerMeta.title}</h1>
              <p>{headerMeta.subtitle}</p>
            </div>
            {activeSection === "overview" ? (
              <button
                type="button"
                className="button primary"
                onClick={() => navigateTo("radar")}
              >
                Opportunity Radar
              </button>
            ) : (
              <button
                type="button"
                className="button"
                onClick={() => navigateTo("overview")}
              >
                Back to Overview
              </button>
            )}
          </div>
          {billingSummary && activeSection === "overview" && (
            <section
              className="panel billing-strip"
              aria-label="Plan and credits summary"
            >
              <div className="billing-item">
                <span className="billing-label">Plan</span>
                <span className="billing-value">
                  {billingSummary.subscription
                    ? billingSummary.subscription.plan_name
                    : "No active plan"}
                  {billingSummary.subscription && (
                    <span
                      className={`badge ${
                        billingSummary.subscription.entitled
                          ? "billing-status-ok"
                          : "billing-status-warn"
                      }`}
                    >
                      {billingSummary.subscription.status}
                    </span>
                  )}
                </span>
              </div>
              {billingSummary.subscription && (
                <div className="billing-item">
                  <span className="billing-label">Workspaces</span>
                  <span className="billing-value tabular-nums">
                    {billingSummary.subscription.workspaces_used} /{" "}
                    {billingSummary.subscription.business_limit ?? "Unlimited"}
                  </span>
                </div>
              )}
              <div className="billing-item">
                <span className="billing-label">Prepaid credits</span>
                <span className="billing-value tabular-nums">
                  {formatCurrencyMinor(
                    billingSummary.credits.balance_minor,
                    billingSummary.credits.currency,
                  )}
                </span>
              </div>
              {billingSummary.budgets.length > 0 && (
                <div className="billing-item">
                  <span className="billing-label">Financial autonomy</span>
                  <span className="billing-value">
                    <span className="badge account-role-badge tabular-nums">
                      {billingSummary.budgets[0].financial_autonomy_level}
                    </span>
                  </span>
                </div>
              )}
            </section>
          )}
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
              <p>Retry loading your RevenueOS workspace.</p>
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
          {state.kind === "ready" && data && (
            <>
              {activeSection === "overview" && (
                <>
                  <OverviewPanel
                    key={selected}
                    data={data}
                    leadHref={
                      links.leads
                        ? (id) => workspacePath("lead", { id })
                        : undefined
                    }
                    onOpenLead={
                      links.leads
                        ? (id) => navigateTo("lead", { id })
                        : undefined
                    }
                  />
                  <section
                    className="quick-launch"
                    aria-label="RevenueOS modules quick launch"
                  >
                    <div className="panel-head">
                      <div>
                        <h2>RevenueOS Modules</h2>
                        <p>Jump directly into any operational suite</p>
                      </div>
                    </div>
                    <div className="quick-launch-grid">
                      {QUICK_LAUNCH_ITEMS.map((item) => (
                        <a
                          key={item.key}
                          className="panel quick-launch-card"
                          href={workspacePath(item.key)}
                          onClick={(event) => handleInAppClick(event, item.key)}
                        >
                          <div className="quick-launch-head">
                            <Icon name={item.icon} />
                            <strong>{item.label}</strong>
                          </div>
                          <p>{item.description}</p>
                        </a>
                      ))}
                    </div>
                  </section>
                </>
              )}
              {activeSection === "leads" && renderCrmSection("leads")}
              {activeSection === "lead" && renderCrmSection("lead")}
              {activeSection === "geography" && renderGeography()}
              {activeSection === "mission-control" &&
                renderRevenueModule((slug, wsKey) => (
                  <MissionControlPanel
                    accountSlug={slug}
                    workspaceKey={wsKey}
                    csrfToken={csrf}
                  />
                ))}
              {activeSection === "radar" &&
                renderRevenueModule((slug, wsKey) => (
                  <OpportunityRadarPanel
                    accountSlug={slug}
                    workspaceKey={wsKey}
                    csrfToken={csrf}
                  />
                ))}
              {activeSection === "pipeline" && (
                <div className="pipeline-section">
                  <div
                    className="suite-tabs"
                    role="tablist"
                    aria-label="Sales pipeline views"
                  >
                    <button
                      type="button"
                      role="tab"
                      className="button suite-tab"
                      aria-selected={pipelineTab === "deals"}
                      onClick={() => setPipelineTab("deals")}
                    >
                      Deals
                    </button>
                    <button
                      type="button"
                      role="tab"
                      className="button suite-tab"
                      aria-selected={pipelineTab === "stages"}
                      onClick={() => setPipelineTab("stages")}
                    >
                      Lead Stages
                    </button>
                  </div>
                  {pipelineTab === "deals"
                    ? renderRevenueModule((slug, wsKey) => (
                        <SalesPipelinePanel
                          accountSlug={slug}
                          workspaceKey={wsKey}
                          csrfToken={csrf}
                        />
                      ))
                    : renderCrmSection("pipeline")}
                </div>
              )}
              {activeSection === "conversion" &&
                renderRevenueModule((slug, wsKey) => (
                  <ConversionSuitePanel
                    accountSlug={slug}
                    workspaceKey={wsKey}
                    csrfToken={csrf}
                  />
                ))}
              {activeSection === "growth" &&
                renderRevenueModule((slug, wsKey) => (
                  <GrowthStudioPanel
                    accountSlug={slug}
                    workspaceKey={wsKey}
                    csrfToken={csrf}
                  />
                ))}
              {activeSection === "autopilot" &&
                renderRevenueModule((slug, wsKey) => (
                  <RevenueAutopilotPanel
                    accountSlug={slug}
                    workspaceKey={wsKey}
                    csrfToken={csrf}
                  />
                ))}
              {activeSection === "success" &&
                renderRevenueModule((slug, wsKey) => (
                  <CustomerSuccessPanel
                    accountSlug={slug}
                    workspaceKey={wsKey}
                    csrfToken={csrf}
                  />
                ))}
              {activeSection === "ecosystem" &&
                renderRevenueModule((slug, wsKey) => (
                  <EcosystemSuitePanel
                    accountSlug={slug}
                    workspaceKey={wsKey}
                    csrfToken={csrf}
                  />
                ))}
              {activeSection === "settings" && renderSettings()}
            </>
          )}
        </main>
      </div>
    </div>
  );
}

class WorkspaceBoundary extends Component<
  { children: ReactNode },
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
          <p>Reload DFS RevenueOS or return to the workspace root.</p>
          <div className="settings-actions">
            <button
              type="button"
              className="button primary"
              onClick={() => window.location.reload()}
            >
              Reload workspace
            </button>
            <a className="button" href="/workspace">
              Return to workspace
            </a>
          </div>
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
    <WorkspaceBoundary>
      <Workspace links={links} />
    </WorkspaceBoundary>,
  );
}

const geographicMount = document.getElementById("geographic-targeting");
if (geographicMount) {
  const links = { ...geographicMount.dataset } as GeographicLinks;
  createRoot(geographicMount).render(<GeographicTargeting links={links} />);
}

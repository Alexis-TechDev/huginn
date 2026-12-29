import { useCallback, useEffect, useState, type FormEvent } from "react";
import { Card, Notice, Table } from "./components";

function SummaryTile({
  label,
  value,
  detail,
}: {
  label: string;
  value: string | number;
  detail: string;
}) {
  return (
    <article className="panel metric">
      <p>{label}</p>
      <strong className="tabular-nums">{value}</strong>
      <span>{detail}</span>
    </article>
  );
}

export type SettingsAccountSummary = {
  id: number;
  slug: string;
  name: string;
  status: string;
  role: string;
  workspace_count: number;
};

export type SettingsBillingSummary = {
  account: { slug: string; name: string; status: string };
  subscription: {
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
  } | null;
  credits: { currency: string; balance_minor: number };
  budgets: {
    id: number;
    name: string;
    currency: string;
    limit_minor: number;
    reserved_minor: number;
    spent_minor: number;
    available_minor: number;
    financial_autonomy_level: string;
    status: string;
  }[];
};

type WorkspaceItem = {
  id?: number;
  key: string;
  name: string;
  category?: string;
  role?: string;
};

type InvitationItem = {
  id: number;
  email: string;
  account_role: string;
  workspace_role: string | null;
  status: string;
  expires_at: string | null;
  accepted_at: string | null;
};

type InvoiceItem = {
  id: number;
  invoice_number: string;
  currency: string;
  subtotal_minor: number;
  tax_minor: number;
  total_minor: number;
  status: string;
  issued_at: string | null;
  due_at: string | null;
  paid_at: string | null;
  voided_at: string | null;
};

type ProfitabilitySnapshot = {
  period_key: string;
  currency: string;
  revenue_minor: number;
  cost_minor: number;
  gross_profit_minor: number;
  margin_bps: number;
  policy_status: string;
  updated_at: string | null;
};

type ReconciliationRun = {
  id: number;
  status: string;
  invoices_paid_count: number;
  invoices_paid_minor: number;
  ledger_payment_credits_minor: number;
  discrepancy_minor: number;
  created_at: string | null;
};

type SupportSessionItem = {
  id: number;
  target_user_id: number;
  support_admin_user_id: number;
  access_mode: string;
  reason: string;
  status: string;
  expires_at: string | null;
  activated_at: string | null;
  revoked_at: string | null;
};

type SettingsTab = "account" | "team" | "billing" | "profitability" | "support";

function formatMinor(amountMinor: number, currency: string): string {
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

function formatDate(iso: string | null | undefined): string {
  if (!iso) return "—";
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? iso : d.toLocaleString();
}

function statusTone(status: string): string {
  if (["active", "paid", "healthy", "matched", "accepted"].includes(status)) {
    return "billing-status-ok";
  }
  if (["pending", "draft", "issued", "warning"].includes(status)) {
    return "billing-status-warn";
  }
  return "status-danger";
}

function jsonHeaders(csrfToken?: string): Record<string, string> {
  const headers: Record<string, string> = {
    Accept: "application/json",
    "Content-Type": "application/json",
  };
  if (csrfToken) headers["X-CSRF-Token"] = csrfToken;
  return headers;
}

async function readErrorMessage(
  res: Response,
  fallback: string,
): Promise<string> {
  try {
    const body = (await res.json()) as { message?: string; error?: string };
    return body.message || body.error || fallback;
  } catch {
    return fallback;
  }
}

export function SettingsBillingPanel({
  accounts,
  activeAccount,
  accountLoaded,
  onSelectAccount,
  activeWorkspaceKey,
  onSwitchWorkspace,
  billingSummary,
  accountSettingsUrl,
  username,
  csrfToken,
}: {
  accounts: SettingsAccountSummary[];
  activeAccount: SettingsAccountSummary | null;
  accountLoaded: boolean;
  onSelectAccount: (slug: string) => void;
  activeWorkspaceKey: string | null;
  onSwitchWorkspace: (key: string) => void;
  billingSummary: SettingsBillingSummary | null;
  accountSettingsUrl: string;
  username?: string;
  csrfToken?: string;
}) {
  const [tab, setTab] = useState<SettingsTab>("account");
  const [feedback, setFeedback] = useState<{
    kind: "ok" | "error";
    text: string;
  } | null>(null);

  // Tab 1: Workspaces
  const [workspaces, setWorkspaces] = useState<WorkspaceItem[]>([]);
  const [wsName, setWsName] = useState("");
  const [wsKey, setWsKey] = useState("");
  const [wsCategory, setWsCategory] = useState("general");
  const [wsBusy, setWsBusy] = useState(false);

  // Tab 2: Team & Invitations (transient session list + transient raw_token)
  const [issuedInvites, setIssuedInvites] = useState<InvitationItem[]>([]);
  const [transientToken, setTransientToken] = useState<string | null>(null);
  const [invEmail, setInvEmail] = useState("");
  const [invAcctRole, setInvAcctRole] = useState("member");
  const [invWsKey, setInvWsKey] = useState("");
  const [invWsRole, setInvWsRole] = useState("member");
  const [acceptToken, setAcceptToken] = useState("");
  const [invBusy, setInvBusy] = useState(false);

  // Tab 3: Invoices
  const [invoices, setInvoices] = useState<InvoiceItem[]>([]);
  const [invNumber, setInvNumber] = useState("");
  const [invDesc, setInvDesc] = useState("RevenueOS Subscription");
  const [invAmountMajor, setInvAmountMajor] = useState("50000");
  const [invTaxMajor, setInvTaxMajor] = useState("0");
  const [billingBusy, setBillingBusy] = useState(false);

  // Tab 4: Profitability
  const [profitability, setProfitability] =
    useState<ProfitabilitySnapshot | null>(null);
  const [lastReconcile, setLastReconcile] = useState<ReconciliationRun | null>(
    null,
  );
  const [profError, setProfError] = useState<string | null>(null);
  const [profBusy, setProfBusy] = useState(false);

  // Tab 5: Support Access
  const [supportSessions, setSupportSessions] = useState<SupportSessionItem[]>(
    [],
  );
  const [supportError, setSupportError] = useState<string | null>(null);
  const [supportBusy, setSupportBusy] = useState(false);

  const accountSlug = activeAccount?.slug ?? null;
  const base = accountSlug
    ? `/api/v1/revenue_os/accounts/${encodeURIComponent(accountSlug)}`
    : null;

  // Clear one-time invitation token whenever switching tabs or unmounting
  useEffect(() => {
    setTransientToken(null);
    setFeedback(null);
  }, [tab, accountSlug]);

  useEffect(() => {
    return () => setTransientToken(null);
  }, []);

  const loadWorkspaces = useCallback(
    async (signal?: AbortSignal) => {
      if (!base) return;
      try {
        const res = await fetch(`${base}/workspaces`, {
          credentials: "same-origin",
          headers: { Accept: "application/json" },
          signal,
        });
        if (!res.ok) return;
        const body = (await res.json()) as { workspaces?: WorkspaceItem[] };
        if (Array.isArray(body.workspaces)) setWorkspaces(body.workspaces);
      } catch {
        // Ignore abort/network errors cleanly
      }
    },
    [base],
  );

  const loadInvoices = useCallback(
    async (signal?: AbortSignal) => {
      if (!base) return;
      try {
        const res = await fetch(`${base}/invoices`, {
          credentials: "same-origin",
          headers: { Accept: "application/json" },
          signal,
        });
        if (!res.ok) return;
        const body = (await res.json()) as { invoices?: InvoiceItem[] };
        if (Array.isArray(body.invoices)) setInvoices(body.invoices);
      } catch {
        // Ignore abort/network errors cleanly
      }
    },
    [base],
  );

  const loadProfitability = useCallback(
    async (signal?: AbortSignal) => {
      if (!base) return;
      setProfError(null);
      try {
        const res = await fetch(`${base}/profitability`, {
          credentials: "same-origin",
          headers: { Accept: "application/json" },
          signal,
        });
        if (!res.ok) {
          setProfError(
            await readErrorMessage(
              res,
              "Unable to load profitability summary.",
            ),
          );
          return;
        }
        const body = (await res.json()) as {
          profitability?: ProfitabilitySnapshot;
        };
        if (body.profitability) setProfitability(body.profitability);
      } catch {
        // Ignore abort
      }
    },
    [base],
  );

  const loadSupportSessions = useCallback(
    async (signal?: AbortSignal) => {
      if (!base) return;
      setSupportError(null);
      try {
        const res = await fetch(`${base}/support_access_sessions`, {
          credentials: "same-origin",
          headers: { Accept: "application/json" },
          signal,
        });
        if (!res.ok) {
          setSupportError(
            await readErrorMessage(
              res,
              "Owner or admin role is required to view support access sessions.",
            ),
          );
          setSupportSessions([]);
          return;
        }
        const body = (await res.json()) as {
          support_access_sessions?: SupportSessionItem[];
        };
        if (Array.isArray(body.support_access_sessions)) {
          setSupportSessions(body.support_access_sessions);
        }
      } catch {
        // Ignore abort
      }
    },
    [base],
  );

  useEffect(() => {
    const controller = new AbortController();
    if (tab === "account" || tab === "team") {
      void loadWorkspaces(controller.signal);
    }
    if (tab === "billing") void loadInvoices(controller.signal);
    if (tab === "profitability") void loadProfitability(controller.signal);
    if (tab === "support") void loadSupportSessions(controller.signal);
    return () => controller.abort();
  }, [
    tab,
    loadWorkspaces,
    loadInvoices,
    loadProfitability,
    loadSupportSessions,
  ]);

  const handleCreateWorkspace = async (event: FormEvent) => {
    event.preventDefault();
    if (!base) return;
    setWsBusy(true);
    setFeedback(null);
    try {
      const res = await fetch(`${base}/workspaces`, {
        method: "POST",
        credentials: "same-origin",
        headers: jsonHeaders(csrfToken),
        body: JSON.stringify({
          name: wsName.trim(),
          key: wsKey.trim().toLowerCase(),
          category: wsCategory.trim() || "general",
        }),
      });
      if (!res.ok) {
        setFeedback({
          kind: "error",
          text: await readErrorMessage(res, "Could not create workspace."),
        });
        return;
      }
      setWsName("");
      setWsKey("");
      setFeedback({
        kind: "ok",
        text: "Workspace created. Refreshing workspace list.",
      });
      await loadWorkspaces();
    } finally {
      setWsBusy(false);
    }
  };

  const handleCreateInvitation = async (event: FormEvent) => {
    event.preventDefault();
    if (!base) return;
    setInvBusy(true);
    setFeedback(null);
    setTransientToken(null);
    try {
      const payload: Record<string, string> = {
        email: invEmail.trim(),
        account_role: invAcctRole,
      };
      if (invWsKey) {
        payload.business_key = invWsKey;
        payload.workspace_role = invWsRole;
      }
      const res = await fetch(`${base}/invitations`, {
        method: "POST",
        credentials: "same-origin",
        headers: jsonHeaders(csrfToken),
        body: JSON.stringify(payload),
      });
      if (!res.ok) {
        setFeedback({
          kind: "error",
          text: await readErrorMessage(res, "Could not create invitation."),
        });
        return;
      }
      const body = (await res.json()) as {
        invitation?: InvitationItem;
        raw_token?: string;
      };
      if (body.invitation) {
        setIssuedInvites((prev) => [body.invitation!, ...prev]);
      }
      if (body.raw_token) setTransientToken(body.raw_token);
      setInvEmail("");
      setFeedback({
        kind: "ok",
        text: "Invitation issued. Copy the one-time token below before dismissing.",
      });
    } finally {
      setInvBusy(false);
    }
  };

  const handleRevokeInvitation = async (id: number) => {
    if (!base) return;
    setInvBusy(true);
    setFeedback(null);
    try {
      const res = await fetch(`${base}/invitations/${id}`, {
        method: "DELETE",
        credentials: "same-origin",
        headers: jsonHeaders(csrfToken),
      });
      if (!res.ok) {
        setFeedback({
          kind: "error",
          text: await readErrorMessage(res, "Could not revoke invitation."),
        });
        return;
      }
      const body = (await res.json()) as { invitation?: InvitationItem };
      if (body.invitation) {
        setIssuedInvites((prev) =>
          prev.map((item) => (item.id === id ? body.invitation! : item)),
        );
      }
      setFeedback({ kind: "ok", text: "Invitation revoked." });
    } finally {
      setInvBusy(false);
    }
  };

  const handleAcceptInvitation = async (event: FormEvent) => {
    event.preventDefault();
    setInvBusy(true);
    setFeedback(null);
    try {
      const res = await fetch("/api/v1/revenue_os/invitations/accept", {
        method: "POST",
        credentials: "same-origin",
        headers: jsonHeaders(csrfToken),
        body: JSON.stringify({ raw_token: acceptToken.trim() }),
      });
      if (!res.ok) {
        setFeedback({
          kind: "error",
          text: await readErrorMessage(res, "Could not accept invitation."),
        });
        return;
      }
      setAcceptToken("");
      setFeedback({
        kind: "ok",
        text: "Invitation accepted. Reload the page to switch into your new account.",
      });
    } finally {
      setInvBusy(false);
    }
  };

  const handleCreateInvoice = async (event: FormEvent) => {
    event.preventDefault();
    if (!base) return;
    setBillingBusy(true);
    setFeedback(null);
    try {
      const unitMinor = Math.round(Number(invAmountMajor) * 100);
      const taxMinor = Math.round(Number(invTaxMajor || "0") * 100);
      const res = await fetch(`${base}/invoices`, {
        method: "POST",
        credentials: "same-origin",
        headers: jsonHeaders(csrfToken),
        body: JSON.stringify({
          invoice_number:
            invNumber.trim() || `INV-${Date.now().toString().slice(-6)}`,
          currency: "NGN",
          tax_minor: Number.isFinite(taxMinor) ? taxMinor : 0,
          line_items: [
            {
              description: invDesc.trim() || "RevenueOS Service",
              quantity: 1,
              unit_price_minor: Number.isFinite(unitMinor) ? unitMinor : 0,
            },
          ],
        }),
      });
      if (!res.ok) {
        setFeedback({
          kind: "error",
          text: await readErrorMessage(res, "Could not create draft invoice."),
        });
        return;
      }
      setInvNumber("");
      setFeedback({ kind: "ok", text: "Draft invoice created." });
      await loadInvoices();
    } finally {
      setBillingBusy(false);
    }
  };

  const handleInvoiceAction = async (
    id: number,
    action: "issue" | "void" | "checkout",
  ) => {
    if (!base) return;
    setBillingBusy(true);
    setFeedback(null);
    try {
      const body =
        action === "checkout"
          ? JSON.stringify({
              provider: "mock_hosted",
              idempotency_key: `ui-chk-${id}-${Date.now()}`,
            })
          : undefined;
      const res = await fetch(`${base}/invoices/${id}/${action}`, {
        method: "POST",
        credentials: "same-origin",
        headers: jsonHeaders(csrfToken),
        body,
      });
      if (!res.ok) {
        setFeedback({
          kind: "error",
          text: await readErrorMessage(
            res,
            action === "checkout"
              ? "Hosted payment provider is not activated in this environment."
              : `Could not ${action} invoice.`,
          ),
        });
        return;
      }
      setFeedback({
        kind: "ok",
        text: `Invoice ${action} succeeded.`,
      });
      await loadInvoices();
    } finally {
      setBillingBusy(false);
    }
  };

  const handleReconcile = async () => {
    if (!base) return;
    setProfBusy(true);
    setFeedback(null);
    try {
      const res = await fetch(`${base}/profitability/reconcile`, {
        method: "POST",
        credentials: "same-origin",
        headers: jsonHeaders(csrfToken),
      });
      if (!res.ok) {
        setFeedback({
          kind: "error",
          text: await readErrorMessage(res, "Reconciliation failed."),
        });
        return;
      }
      const body = (await res.json()) as {
        reconciliation_run?: ReconciliationRun;
      };
      if (body.reconciliation_run) setLastReconcile(body.reconciliation_run);
      setFeedback({
        kind: "ok",
        text: "Ledger reconciliation completed.",
      });
      await loadProfitability();
    } finally {
      setProfBusy(false);
    }
  };

  const handleSupportAction = async (
    id: number,
    action: "approve" | "revoke",
  ) => {
    if (!base) return;
    setSupportBusy(true);
    setFeedback(null);
    try {
      const res = await fetch(
        `${base}/support_access_sessions/${id}/${action}`,
        {
          method: "POST",
          credentials: "same-origin",
          headers: jsonHeaders(csrfToken),
        },
      );
      if (!res.ok) {
        setFeedback({
          kind: "error",
          text: await readErrorMessage(
            res,
            `Could not ${action} support session.`,
          ),
        });
        return;
      }
      setFeedback({ kind: "ok", text: `Support session ${action}d.` });
      await loadSupportSessions();
    } finally {
      setSupportBusy(false);
    }
  };

  if (!activeAccount) {
    return (
      <Notice
        title={
          accountLoaded
            ? "No customer account linked"
            : "Loading customer account"
        }
      >
        <p>
          {accountLoaded
            ? "Your profile is not linked to a RevenueOS customer account yet."
            : "Connecting to your RevenueOS account settings…"}
        </p>
        <div className="settings-actions">
          <a className="button" href={accountSettingsUrl}>
            Password &amp; Profile Settings
          </a>
        </div>
      </Notice>
    );
  }

  const tabs: { key: SettingsTab; label: string }[] = [
    { key: "account", label: "Account & Workspaces" },
    { key: "team", label: "Team & Invitations" },
    { key: "billing", label: "Billing & Invoices" },
    { key: "profitability", label: "Margin & Profitability" },
    { key: "support", label: "Support Access" },
  ];

  return (
    <div className="sb-root">
      <div
        className="suite-tabs"
        role="tablist"
        aria-label="Billing and settings sections"
      >
        {tabs.map((item) => (
          <button
            key={item.key}
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={tab === item.key}
            onClick={() => setTab(item.key)}
          >
            {item.label}
          </button>
        ))}
      </div>

      {feedback && (
        <Notice
          title={feedback.kind === "error" ? "Action blocked" : "Updated"}
          error={feedback.kind === "error"}
        >
          <p>{feedback.text}</p>
        </Notice>
      )}

      {tab === "account" && (
        <div className="settings-grid">
          <Card>
            <div className="panel-head">
              <div>
                <h2>Customer Account</h2>
                <p>Organization identity and access role</p>
              </div>
              <span className="badge account-role-badge">
                {activeAccount.role}
              </span>
            </div>
            {accounts.length > 1 && (
              <div className="sb-field">
                <label htmlFor="sb-account-switcher">Active account</label>
                <select
                  id="sb-account-switcher"
                  value={activeAccount.slug}
                  onChange={(e) => onSelectAccount(e.target.value)}
                >
                  {accounts.map((acct) => (
                    <option key={acct.slug} value={acct.slug}>
                      {acct.name} ({acct.role})
                    </option>
                  ))}
                </select>
              </div>
            )}
            <dl className="settings-dl">
              <div>
                <dt>Account name</dt>
                <dd>{activeAccount.name}</dd>
              </div>
              <div>
                <dt>Slug</dt>
                <dd className="tabular-nums">{activeAccount.slug}</dd>
              </div>
              <div>
                <dt>Status</dt>
                <dd>{activeAccount.status}</dd>
              </div>
              <div>
                <dt>Signed in as</dt>
                <dd>{username ?? "current user"}</dd>
              </div>
            </dl>
            <div className="settings-actions">
              <a className="button" href={accountSettingsUrl}>
                Password &amp; Profile Settings
              </a>
            </div>
          </Card>

          <Card>
            <div className="panel-head">
              <div>
                <h2>Create Workspace</h2>
                <p>Provision a new business workspace under this account</p>
              </div>
            </div>
            <form className="sb-form" onSubmit={handleCreateWorkspace}>
              <div className="sb-field">
                <label htmlFor="sb-ws-name">Workspace name</label>
                <input
                  id="sb-ws-name"
                  type="text"
                  required
                  placeholder="Acme Realty Lagos"
                  value={wsName}
                  onChange={(e) => setWsName(e.target.value)}
                />
              </div>
              <div className="sb-field">
                <label htmlFor="sb-ws-key">Workspace key (slug)</label>
                <input
                  id="sb-ws-key"
                  type="text"
                  required
                  placeholder="acme-realty"
                  value={wsKey}
                  onChange={(e) => setWsKey(e.target.value)}
                />
              </div>
              <div className="sb-field">
                <label htmlFor="sb-ws-cat">Category</label>
                <input
                  id="sb-ws-cat"
                  type="text"
                  value={wsCategory}
                  onChange={(e) => setWsCategory(e.target.value)}
                />
              </div>
              <button
                type="submit"
                className="button primary"
                disabled={wsBusy}
              >
                {wsBusy ? "Creating…" : "Create Workspace"}
              </button>
            </form>
          </Card>

          <Card>
            <div className="panel-head">
              <div>
                <h2>Account Workspaces</h2>
                <p>All workspaces accessible in {activeAccount.name}</p>
              </div>
            </div>
            {workspaces.length ? (
              <ul className="settings-ws-list">
                {workspaces.map((ws) => (
                  <li key={ws.key} className="settings-ws-row">
                    <div>
                      <strong>{ws.name}</strong>
                      <span className="settings-ws-key tabular-nums">
                        {ws.key} · {ws.role ?? "member"}
                      </span>
                    </div>
                    {ws.key === activeWorkspaceKey ? (
                      <span className="badge billing-status-ok">Active</span>
                    ) : (
                      <button
                        type="button"
                        className="button"
                        onClick={() => onSwitchWorkspace(ws.key)}
                      >
                        Switch
                      </button>
                    )}
                  </li>
                ))}
              </ul>
            ) : (
              <p className="empty">No workspaces found for this account.</p>
            )}
          </Card>
        </div>
      )}

      {tab === "team" && (
        <div className="settings-grid">
          <Card>
            <div className="panel-head">
              <div>
                <h2>Invite Team Member</h2>
                <p>Issue a hashed, expiring invitation token (draft-only)</p>
              </div>
            </div>
            {transientToken && (
              <div className="notice sb-token-notice" role="status">
                <strong>One-time invitation token (shown once):</strong>
                <code className="sb-token-code tabular-nums">
                  {transientToken}
                </code>
                <button
                  type="button"
                  className="button"
                  onClick={() => setTransientToken(null)}
                >
                  Dismiss
                </button>
              </div>
            )}
            <form className="sb-form" onSubmit={handleCreateInvitation}>
              <div className="sb-field">
                <label htmlFor="sb-inv-email">Member email</label>
                <input
                  id="sb-inv-email"
                  type="email"
                  required
                  placeholder="teammate@company.com"
                  value={invEmail}
                  onChange={(e) => setInvEmail(e.target.value)}
                />
              </div>
              <div className="sb-field">
                <label htmlFor="sb-inv-role">Account role</label>
                <select
                  id="sb-inv-role"
                  value={invAcctRole}
                  onChange={(e) => setInvAcctRole(e.target.value)}
                >
                  <option value="member">member</option>
                  <option value="admin">admin</option>
                  <option value="owner">owner</option>
                </select>
              </div>
              <div className="sb-field">
                <label htmlFor="sb-inv-ws">Optional workspace</label>
                <select
                  id="sb-inv-ws"
                  value={invWsKey}
                  onChange={(e) => setInvWsKey(e.target.value)}
                >
                  <option value="">Account-level only</option>
                  {workspaces.map((ws) => (
                    <option key={ws.key} value={ws.key}>
                      {ws.name} ({ws.key})
                    </option>
                  ))}
                </select>
              </div>
              {invWsKey && (
                <div className="sb-field">
                  <label htmlFor="sb-inv-ws-role">Workspace role</label>
                  <select
                    id="sb-inv-ws-role"
                    value={invWsRole}
                    onChange={(e) => setInvWsRole(e.target.value)}
                  >
                    <option value="member">member</option>
                    <option value="admin">admin</option>
                    <option value="owner">owner</option>
                  </select>
                </div>
              )}
              <button
                type="submit"
                className="button primary"
                disabled={invBusy}
              >
                {invBusy ? "Issuing…" : "Invite Team Member"}
              </button>
            </form>
          </Card>

          <Card>
            <div className="panel-head">
              <div>
                <h2>Accept Invitation</h2>
                <p>
                  Redeem a one-time invitation token for your signed-in user
                </p>
              </div>
            </div>
            <form className="sb-form" onSubmit={handleAcceptInvitation}>
              <div className="sb-field">
                <label htmlFor="sb-accept-token">Invitation token</label>
                <input
                  id="sb-accept-token"
                  type="text"
                  required
                  placeholder="Paste one-time token"
                  value={acceptToken}
                  onChange={(e) => setAcceptToken(e.target.value)}
                />
              </div>
              <button type="submit" className="button" disabled={invBusy}>
                Accept Invitation
              </button>
            </form>
          </Card>

          <Card>
            <div className="panel-head">
              <div>
                <h2>Session-Issued Invitations</h2>
                <p>Invitations created during this session</p>
              </div>
            </div>
            {issuedInvites.length ? (
              <Table
                headings={[
                  "Email",
                  "Account Role",
                  "Workspace Role",
                  "Status",
                  "Expires",
                  "Action",
                ]}
              >
                {issuedInvites.map((inv) => (
                  <tr key={inv.id}>
                    <td>{inv.email}</td>
                    <td>{inv.account_role}</td>
                    <td>{inv.workspace_role ?? "—"}</td>
                    <td>
                      <span className={`badge ${statusTone(inv.status)}`}>
                        {inv.status}
                      </span>
                    </td>
                    <td className="tabular-nums">
                      {formatDate(inv.expires_at)}
                    </td>
                    <td>
                      {inv.status === "pending" ? (
                        <button
                          type="button"
                          className="button"
                          disabled={invBusy}
                          onClick={() => handleRevokeInvitation(inv.id)}
                        >
                          Revoke
                        </button>
                      ) : (
                        "—"
                      )}
                    </td>
                  </tr>
                ))}
              </Table>
            ) : (
              <p className="empty">
                No invitations issued in this browser session yet.
              </p>
            )}
          </Card>
        </div>
      )}

      {tab === "billing" && (
        <div className="sb-stack">
          {billingSummary && (
            <div className="metrics grid grid-cols-2 gap-4 xl:grid-cols-4">
              <SummaryTile
                label="Plan"
                value={billingSummary.subscription?.plan_name ?? "None"}
                detail={billingSummary.subscription?.status ?? "No active plan"}
              />
              <SummaryTile
                label="Prepaid Credits"
                value={formatMinor(
                  billingSummary.credits.balance_minor,
                  billingSummary.credits.currency,
                )}
                detail="Nontransferable service credits"
              />
              <SummaryTile
                label="Financial Autonomy"
                value={
                  billingSummary.budgets[0]?.financial_autonomy_level ?? "F2"
                }
                detail="Server-enforced spending guard"
              />
              <SummaryTile
                label="Active Budgets"
                value={billingSummary.budgets.length}
                detail="Allocated spending envelopes"
              />
            </div>
          )}

          <div className="settings-grid">
            <Card>
              <div className="panel-head">
                <div>
                  <h2>Create Draft Invoice</h2>
                  <p>Minor-unit NGN server-authoritative draft invoice</p>
                </div>
              </div>
              <form className="sb-form" onSubmit={handleCreateInvoice}>
                <div className="sb-field">
                  <label htmlFor="sb-inv-num">Invoice number</label>
                  <input
                    id="sb-inv-num"
                    type="text"
                    placeholder="INV-2026-001 (auto if blank)"
                    value={invNumber}
                    onChange={(e) => setInvNumber(e.target.value)}
                  />
                </div>
                <div className="sb-field">
                  <label htmlFor="sb-inv-desc">Line item description</label>
                  <input
                    id="sb-inv-desc"
                    type="text"
                    required
                    value={invDesc}
                    onChange={(e) => setInvDesc(e.target.value)}
                  />
                </div>
                <div className="sb-field">
                  <label htmlFor="sb-inv-amt">Amount (NGN)</label>
                  <input
                    id="sb-inv-amt"
                    type="number"
                    min="1"
                    step="0.01"
                    required
                    value={invAmountMajor}
                    onChange={(e) => setInvAmountMajor(e.target.value)}
                  />
                </div>
                <div className="sb-field">
                  <label htmlFor="sb-inv-tax">Tax (NGN)</label>
                  <input
                    id="sb-inv-tax"
                    type="number"
                    min="0"
                    step="0.01"
                    value={invTaxMajor}
                    onChange={(e) => setInvTaxMajor(e.target.value)}
                  />
                </div>
                <button
                  type="submit"
                  className="button primary"
                  disabled={billingBusy}
                >
                  {billingBusy ? "Saving…" : "Create Draft Invoice"}
                </button>
              </form>
            </Card>

            <Card>
              <div className="panel-head">
                <div>
                  <h2>Invoices</h2>
                  <p>Hosted checkout remains gated until R0-H activation</p>
                </div>
              </div>
              {invoices.length ? (
                <Table
                  headings={[
                    "Invoice #",
                    "Status",
                    "Total",
                    "Paid At",
                    "Actions",
                  ]}
                >
                  {invoices.map((inv) => (
                    <tr key={inv.id}>
                      <td className="tabular-nums">{inv.invoice_number}</td>
                      <td>
                        <span className={`badge ${statusTone(inv.status)}`}>
                          {inv.status}
                        </span>
                      </td>
                      <td className="tabular-nums">
                        {formatMinor(inv.total_minor, inv.currency)}
                      </td>
                      <td className="tabular-nums">
                        {formatDate(inv.paid_at)}
                      </td>
                      <td className="sb-action-cell">
                        {inv.status === "draft" && (
                          <button
                            type="button"
                            className="button"
                            disabled={billingBusy}
                            onClick={() => handleInvoiceAction(inv.id, "issue")}
                          >
                            Issue
                          </button>
                        )}
                        {(inv.status === "draft" ||
                          inv.status === "issued") && (
                          <button
                            type="button"
                            className="button"
                            disabled={billingBusy}
                            onClick={() => handleInvoiceAction(inv.id, "void")}
                          >
                            Void
                          </button>
                        )}
                        {inv.status === "issued" && (
                          <button
                            type="button"
                            className="button primary"
                            disabled={billingBusy}
                            onClick={() =>
                              handleInvoiceAction(inv.id, "checkout")
                            }
                          >
                            Start Checkout
                          </button>
                        )}
                      </td>
                    </tr>
                  ))}
                </Table>
              ) : (
                <p className="empty">No invoices recorded for this account.</p>
              )}
            </Card>
          </div>
        </div>
      )}

      {tab === "profitability" && (
        <div className="sb-stack">
          {profError && (
            <Notice title="Profitability unavailable" error>
              <p>{profError}</p>
            </Notice>
          )}
          {profitability && (
            <div className="metrics grid grid-cols-2 gap-4 xl:grid-cols-4">
              <SummaryTile
                label="Revenue"
                value={formatMinor(
                  profitability.revenue_minor,
                  profitability.currency,
                )}
                detail={`Period ${profitability.period_key}`}
              />
              <SummaryTile
                label="Direct Cost"
                value={formatMinor(
                  profitability.cost_minor,
                  profitability.currency,
                )}
                detail="Ledger cost entries"
              />
              <SummaryTile
                label="Gross Profit"
                value={formatMinor(
                  profitability.gross_profit_minor,
                  profitability.currency,
                )}
                detail={`Margin ${(profitability.margin_bps / 100).toFixed(2)}%`}
              />
              <SummaryTile
                label="Margin Guard"
                value={profitability.policy_status}
                detail="ProfitabilityGuard policy"
              />
            </div>
          )}
          <Card>
            <div className="panel-head">
              <div>
                <h2>Ledger Reconciliation</h2>
                <p>
                  Verify paid invoices match immutable ledger payment credits
                </p>
              </div>
              <button
                type="button"
                className="button primary"
                disabled={profBusy}
                onClick={handleReconcile}
              >
                {profBusy ? "Reconciling…" : "Run Reconciliation"}
              </button>
            </div>
            {lastReconcile ? (
              <dl className="settings-dl">
                <div>
                  <dt>Status</dt>
                  <dd>
                    <span
                      className={`badge ${statusTone(lastReconcile.status)}`}
                    >
                      {lastReconcile.status}
                    </span>
                  </dd>
                </div>
                <div>
                  <dt>Paid invoices counted</dt>
                  <dd className="tabular-nums">
                    {lastReconcile.invoices_paid_count}
                  </dd>
                </div>
                <div>
                  <dt>Discrepancy (minor)</dt>
                  <dd className="tabular-nums">
                    {lastReconcile.discrepancy_minor}
                  </dd>
                </div>
              </dl>
            ) : (
              <p className="empty">
                Run reconciliation to verify invoice-to-ledger integrity.
              </p>
            )}
          </Card>
        </div>
      )}

      {tab === "support" && (
        <Card>
          <div className="panel-head">
            <div>
              <h2>Customer Support-Access Sessions</h2>
              <p>
                Approve or revoke time-boxed platform support access for{" "}
                {activeAccount.name}
              </p>
            </div>
          </div>
          {supportError && (
            <Notice title="Restricted view" error>
              <p>{supportError}</p>
            </Notice>
          )}
          {supportSessions.length ? (
            <Table
              headings={["Mode", "Reason", "Status", "Expires", "Actions"]}
            >
              {supportSessions.map((sess) => (
                <tr key={sess.id}>
                  <td>{sess.access_mode.replaceAll("_", " ")}</td>
                  <td>{sess.reason}</td>
                  <td>
                    <span className={`badge ${statusTone(sess.status)}`}>
                      {sess.status}
                    </span>
                  </td>
                  <td className="tabular-nums">
                    {formatDate(sess.expires_at)}
                  </td>
                  <td className="sb-action-cell">
                    {sess.status === "pending" && (
                      <button
                        type="button"
                        className="button primary"
                        disabled={supportBusy}
                        onClick={() => handleSupportAction(sess.id, "approve")}
                      >
                        Approve
                      </button>
                    )}
                    {(sess.status === "pending" ||
                      sess.status === "active") && (
                      <button
                        type="button"
                        className="button"
                        disabled={supportBusy}
                        onClick={() => handleSupportAction(sess.id, "revoke")}
                      >
                        Revoke
                      </button>
                    )}
                  </td>
                </tr>
              ))}
            </Table>
          ) : (
            !supportError && (
              <p className="empty">
                No support-access sessions have been requested for this account.
              </p>
            )
          )}
        </Card>
      )}
    </div>
  );
}

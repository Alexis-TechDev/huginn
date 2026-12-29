import { useCallback, useEffect, useState, type FormEvent } from "react";

type IntelligenceMetrics = {
  pipeline: {
    opportunities_total: number;
    opportunities_qualified: number;
    opportunities_converted: number;
    deals_total: number;
    deals_open: number;
    deals_won: number;
    deals_lost: number;
    open_pipeline_minor: number;
    won_revenue_minor: number;
    win_rate_pct: number;
  };
  acquisition: {
    ad_campaigns_total: number;
    ad_campaigns_active: number;
    total_ad_spend_minor: number;
    cac_minor: number | null;
    roas_ratio: number | null;
  };
  attribution_by_channel: Record<string, number>;
  briefing: {
    currency: string;
    highlights: string[];
    generated_at: string;
  };
};

type AdAccountItem = {
  id: number;
  platform: string;
  external_account_id: string;
  account_name: string;
  currency: string;
  status: string;
};

type AdCampaignItem = {
  id: number;
  ad_account_id: number;
  budget_allocation_id: number;
  budget_reservation_id: number | null;
  name: string;
  objective: string;
  currency: string;
  total_budget_minor: number;
  daily_cap_minor: number;
  spent_minor: number;
  status: string;
};

type BudgetAllocationItem = {
  id: number;
  name: string;
  currency: string;
  cap_minor: number;
  reserved_minor: number;
  spent_minor: number;
  financial_autonomy_level: string;
};

type AutopilotTab = "intelligence" | "paid";

export type RevenueAutopilotProps = {
  accountSlug: string;
  workspaceKey: string;
  csrfToken?: string;
};

function formatMoneyMinor(amountMinor: number, currency: string): string {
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

function adAccountStatusClass(status: string): string {
  if (status === "connected") return "badge billing-status-ok";
  if (status === "paused") return "badge billing-status-warn";
  return "badge status-danger";
}

function adCampaignStatusClass(status: string): string {
  if (status === "active" || status === "completed") {
    return "badge billing-status-ok";
  }
  if (status === "paused") return "badge billing-status-warn";
  return "badge status-info";
}

export function RevenueAutopilotPanel({
  accountSlug,
  workspaceKey,
  csrfToken,
}: RevenueAutopilotProps) {
  const [metrics, setMetrics] = useState<IntelligenceMetrics | null>(null);
  const [adAccounts, setAdAccounts] = useState<AdAccountItem[] | null>(null);
  const [adCampaigns, setAdCampaigns] = useState<AdCampaignItem[] | null>(null);
  const [budgets, setBudgets] = useState<BudgetAllocationItem[]>([]);
  const [activeTab, setActiveTab] = useState<AutopilotTab>("intelligence");
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [actionError, setActionError] = useState<string | null>(null);
  const [statusNotice, setStatusNotice] = useState<string | null>(null);

  // Connect ad account form
  const [showAccountForm, setShowAccountForm] = useState(false);
  const [accPlatform, setAccPlatform] = useState("meta");
  const [accName, setAccName] = useState("");
  const [accExternalId, setAccExternalId] = useState("");

  // Create ad campaign form
  const [showCampaignForm, setShowCampaignForm] = useState(false);
  const [campAccountId, setCampAccountId] = useState("");
  const [campBudgetId, setCampBudgetId] = useState("");
  const [campName, setCampName] = useState("");
  const [campObjective, setCampObjective] = useState("leads");
  const [campTotalBudgetNgn, setCampTotalBudgetNgn] = useState("250000");
  const [campDailyCapNgn, setCampDailyCapNgn] = useState("25000");

  const accountBase = `/api/v1/revenue_os/accounts/${encodeURIComponent(
    accountSlug,
  )}`;
  const basePath = `${accountBase}/workspaces/${encodeURIComponent(
    workspaceKey,
  )}`;

  const loadAutopilot = useCallback(
    async (signal?: AbortSignal) => {
      try {
        const opts: RequestInit = {
          credentials: "same-origin",
          headers: { Accept: "application/json" },
          signal,
        };
        const [intelRes, accRes, campRes, billingRes] = await Promise.all([
          fetch(`${basePath}/revenue_intelligence`, opts),
          fetch(`${basePath}/ad_accounts`, opts),
          fetch(`${basePath}/ad_campaigns`, opts),
          fetch(`${accountBase}/billing_summary`, opts),
        ]);

        if (!intelRes.ok || !accRes.ok || !campRes.ok) {
          setMetrics(null);
          setAdAccounts(null);
          setAdCampaigns(null);
          return;
        }

        const intelJson = (await intelRes.json()) as {
          metrics?: IntelligenceMetrics;
        };
        const accJson = (await accRes.json()) as {
          ad_accounts?: AdAccountItem[];
        };
        const campJson = (await campRes.json()) as {
          ad_campaigns?: AdCampaignItem[];
        };

        if (
          !intelJson?.metrics?.pipeline ||
          !intelJson?.metrics?.acquisition ||
          !intelJson?.metrics?.briefing ||
          !Array.isArray(accJson?.ad_accounts) ||
          !Array.isArray(campJson?.ad_campaigns)
        ) {
          setMetrics(null);
          setAdAccounts(null);
          setAdCampaigns(null);
          return;
        }

        setMetrics(intelJson.metrics);
        setAdAccounts(accJson.ad_accounts);
        setAdCampaigns(campJson.ad_campaigns);
        if (billingRes.ok) {
          try {
            const billingJson = (await billingRes.json()) as {
              budgets?: BudgetAllocationItem[];
            };
            if (Array.isArray(billingJson?.budgets)) {
              setBudgets(billingJson.budgets);
            }
          } catch {
            // Optional budget dropdown; ignore parse issues
          }
        }
      } catch {
        setMetrics(null);
        setAdAccounts(null);
        setAdCampaigns(null);
      }
    },
    [accountBase, basePath],
  );

  useEffect(() => {
    const controller = new AbortController();
    setActionError(null);
    void loadAutopilot(controller.signal);
    return () => controller.abort();
  }, [loadAutopilot]);

  async function createResource(
    key: string,
    path: string,
    body: Record<string, unknown>,
  ): Promise<boolean> {
    setBusyKey(key);
    setActionError(null);
    setStatusNotice(null);
    try {
      const headers: Record<string, string> = {
        Accept: "application/json",
        "Content-Type": "application/json",
      };
      if (csrfToken) headers["X-CSRF-Token"] = csrfToken;

      const res = await fetch(`${basePath}${path}`, {
        method: "POST",
        credentials: "same-origin",
        headers,
        body: JSON.stringify(body),
      });

      if (!res.ok) {
        let message = `Unable to save paid acquisition item (HTTP ${res.status}).`;
        try {
          const errJson = (await res.json()) as { message?: string };
          if (errJson?.message) message = errJson.message;
        } catch {
          // Keep default error message
        }
        setActionError(message);
        return false;
      }

      await loadAutopilot();
      return true;
    } catch {
      setActionError("Network error while saving paid acquisition item.");
      return false;
    } finally {
      setBusyKey(null);
    }
  }

  async function handleConnectAdAccount(event: FormEvent) {
    event.preventDefault();
    const ok = await createResource("ad_account:create", "/ad_accounts", {
      platform: accPlatform,
      account_name: accName.trim(),
      external_account_id: accExternalId.trim(),
      currency: "NGN",
      status: "connected",
    });
    if (ok) {
      setAccName("");
      setAccExternalId("");
      setShowAccountForm(false);
      setStatusNotice("Customer ad account connected (offline metadata only).");
    }
  }

  async function handleCreateAdCampaign(event: FormEvent) {
    event.preventDefault();
    const selectedAccountId = Number.parseInt(
      campAccountId || String(adAccounts?.[0]?.id ?? ""),
      10,
    );
    const selectedBudgetId = Number.parseInt(
      campBudgetId || String(budgets[0]?.id ?? ""),
      10,
    );
    const totalMinor = Math.max(
      0,
      Math.round((Number.parseFloat(campTotalBudgetNgn) || 0) * 100),
    );
    const dailyMinor = Math.max(
      0,
      Math.round((Number.parseFloat(campDailyCapNgn) || 0) * 100),
    );
    const ok = await createResource("ad_campaign:create", "/ad_campaigns", {
      ad_account_id: selectedAccountId,
      budget_allocation_id: selectedBudgetId,
      name: campName.trim(),
      objective: campObjective,
      currency: "NGN",
      total_budget_minor: totalMinor,
      daily_cap_minor: dailyMinor,
    });
    if (ok) {
      setCampName("");
      setCampTotalBudgetNgn("250000");
      setCampDailyCapNgn("25000");
      setShowCampaignForm(false);
      setStatusNotice("SpendingGuard ad campaign drafted.");
    }
  }

  async function reconcileCampaign(campaignId: number, commitSpend: boolean) {
    const key = `reconcile:${campaignId}:${commitSpend ? "commit" : "release"}`;
    setBusyKey(key);
    setActionError(null);
    try {
      const headers: Record<string, string> = {
        Accept: "application/json",
        "Content-Type": "application/json",
      };
      if (csrfToken) headers["X-CSRF-Token"] = csrfToken;

      const res = await fetch(
        `${basePath}/ad_campaigns/${campaignId}/reconcile`,
        {
          method: "POST",
          credentials: "same-origin",
          headers,
          body: JSON.stringify({
            commit_spend: commitSpend,
            idempotency_key: `ui-reconcile-${campaignId}-${
              commitSpend ? "commit" : "release"
            }-${Date.now()}`,
          }),
        },
      );

      if (!res.ok) {
        let message = `Unable to reconcile ad campaign (HTTP ${res.status}).`;
        try {
          const errJson = (await res.json()) as { message?: string };
          if (errJson?.message) message = errJson.message;
        } catch {
          // Keep default error message
        }
        setActionError(message);
        return;
      }

      await loadAutopilot();
    } catch {
      setActionError("Network error while reconciling ad campaign.");
    } finally {
      setBusyKey(null);
    }
  }

  if (!metrics || !adAccounts || !adCampaigns) return null;

  const currency = metrics.briefing.currency || "NGN";
  const attributionEntries = Object.entries(
    metrics.attribution_by_channel || {},
  );

  return (
    <section className="panel radar-panel" aria-label="Revenue Autopilot">
      <div className="radar-head">
        <h2>Revenue Autopilot</h2>
        <div
          className="suite-tabs"
          role="tablist"
          aria-label="Revenue autopilot sections"
        >
          <button
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={activeTab === "intelligence"}
            onClick={() => setActiveTab("intelligence")}
          >
            Revenue Intelligence
          </button>
          <button
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={activeTab === "paid"}
            onClick={() => setActiveTab("paid")}
          >
            Paid Acquisition{" "}
            <span className="tabular-nums">({adCampaigns.length})</span>
          </button>
        </div>
      </div>

      {actionError && (
        <p className="mc-error" role="alert">
          {actionError}
        </p>
      )}
      {statusNotice && (
        <p className="mc-meta" role="status">
          {statusNotice}
        </p>
      )}

      {activeTab === "intelligence" && (
        <div className="ri-section">
          <div className="ri-kpi-grid">
            <div className="ri-kpi-card">
              <span className="ri-kpi-label">Won Revenue</span>
              <strong className="ri-kpi-value tabular-nums">
                {formatMoneyMinor(metrics.pipeline.won_revenue_minor, currency)}
              </strong>
            </div>
            <div className="ri-kpi-card">
              <span className="ri-kpi-label">Open Pipeline</span>
              <strong className="ri-kpi-value tabular-nums">
                {formatMoneyMinor(
                  metrics.pipeline.open_pipeline_minor,
                  currency,
                )}
              </strong>
            </div>
            <div className="ri-kpi-card">
              <span className="ri-kpi-label">Win Rate</span>
              <strong className="ri-kpi-value tabular-nums">
                {metrics.pipeline.win_rate_pct}%
              </strong>
            </div>
            <div className="ri-kpi-card">
              <span className="ri-kpi-label">Ad Spend</span>
              <strong className="ri-kpi-value tabular-nums">
                {formatMoneyMinor(
                  metrics.acquisition.total_ad_spend_minor,
                  currency,
                )}
              </strong>
            </div>
            <div className="ri-kpi-card">
              <span className="ri-kpi-label">CAC</span>
              <strong className="ri-kpi-value tabular-nums">
                {metrics.acquisition.cac_minor !== null
                  ? formatMoneyMinor(metrics.acquisition.cac_minor, currency)
                  : "—"}
              </strong>
            </div>
            <div className="ri-kpi-card">
              <span className="ri-kpi-label">ROAS</span>
              <strong className="ri-kpi-value tabular-nums">
                {metrics.acquisition.roas_ratio !== null
                  ? `${metrics.acquisition.roas_ratio}x`
                  : "—"}
              </strong>
            </div>
          </div>

          <div className="mc-card">
            <h3 className="ri-subheading">Channel Attribution</h3>
            {attributionEntries.length > 0 ? (
              <div className="ri-attribution-row">
                {attributionEntries.map(([channel, count]) => (
                  <span
                    key={channel}
                    className="badge account-role-badge tabular-nums"
                  >
                    {channel.replace("_", " ")}: {count}
                  </span>
                ))}
              </div>
            ) : (
              <p className="mc-empty">No opportunity channel signals yet.</p>
            )}
          </div>

          <div className="mc-card">
            <h3 className="ri-subheading">Executive Briefing</h3>
            {metrics.briefing.highlights.length > 0 ? (
              <ul className="ri-briefing-list">
                {metrics.briefing.highlights.map((line, idx) => (
                  <li key={idx}>{line}</li>
                ))}
              </ul>
            ) : (
              <p className="mc-empty">No briefing highlights available yet.</p>
            )}
          </div>
        </div>
      )}

      {activeTab === "paid" && (
        <div className="ri-section">
          <div className="mc-card">
            <div className="mc-task-top">
              <h3 className="ri-subheading">Connected Ad Accounts</h3>
              <button
                type="button"
                className="button primary"
                onClick={() => setShowAccountForm((prev) => !prev)}
              >
                {showAccountForm ? "Cancel" : "+ Connect Ad Account"}
              </button>
            </div>
            {showAccountForm && (
              <form className="inline-form" onSubmit={handleConnectAdAccount}>
                <div className="inline-form-grid">
                  <label className="deal-stage-control">
                    <span>Platform</span>
                    <select
                      value={accPlatform}
                      onChange={(e) => setAccPlatform(e.target.value)}
                    >
                      <option value="meta">Meta</option>
                      <option value="google">Google</option>
                      <option value="tiktok">TikTok</option>
                      <option value="linkedin">LinkedIn</option>
                    </select>
                  </label>
                  <label className="deal-stage-control">
                    <span>Account Name</span>
                    <input
                      type="text"
                      required
                      value={accName}
                      onChange={(e) => setAccName(e.target.value)}
                      placeholder="DFS Nigeria Meta Ads"
                    />
                  </label>
                  <label className="deal-stage-control">
                    <span>External Account ID</span>
                    <input
                      type="text"
                      required
                      value={accExternalId}
                      onChange={(e) => setAccExternalId(e.target.value)}
                      placeholder="act_100200300"
                    />
                  </label>
                </div>
                <div className="inline-form-actions">
                  <button
                    type="submit"
                    className="button primary"
                    disabled={busyKey === "ad_account:create"}
                  >
                    {busyKey === "ad_account:create"
                      ? "Connecting..."
                      : "Connect Account"}
                  </button>
                </div>
              </form>
            )}
            {adAccounts.length > 0 ? (
              <ul className="mc-list">
                {adAccounts.slice(0, 12).map((acc) => (
                  <li key={acc.id} className="mc-task">
                    <div className="mc-task-top">
                      <div>
                        <span className="mc-row-title">{acc.account_name}</span>
                        <span className="mc-meta">
                          {acc.platform} ·{" "}
                          <span className="tabular-nums">
                            {acc.external_account_id}
                          </span>
                        </span>
                      </div>
                      <span className={adAccountStatusClass(acc.status)}>
                        {acc.status}
                      </span>
                    </div>
                  </li>
                ))}
              </ul>
            ) : (
              <p className="mc-empty">No customer ad accounts connected yet.</p>
            )}
          </div>

          <div className="mc-card">
            <div className="mc-task-top">
              <h3 className="ri-subheading">Ad Campaigns (SpendingGuard)</h3>
              <button
                type="button"
                className="button primary"
                onClick={() => setShowCampaignForm((prev) => !prev)}
              >
                {showCampaignForm ? "Cancel" : "+ New Ad Campaign"}
              </button>
            </div>
            {showCampaignForm &&
              (adAccounts.length === 0 || budgets.length === 0 ? (
                <p className="mc-meta">
                  Connect at least one ad account and ensure an account budget
                  allocation exists before drafting a SpendingGuard ad campaign.
                </p>
              ) : (
                <form className="inline-form" onSubmit={handleCreateAdCampaign}>
                  <div className="inline-form-grid">
                    <label className="deal-stage-control">
                      <span>Ad Account</span>
                      <select
                        value={campAccountId || String(adAccounts[0]?.id ?? "")}
                        onChange={(e) => setCampAccountId(e.target.value)}
                      >
                        {adAccounts.map((acc) => (
                          <option key={acc.id} value={acc.id}>
                            {acc.account_name} ({acc.platform})
                          </option>
                        ))}
                      </select>
                    </label>
                    <label className="deal-stage-control">
                      <span>Budget Allocation</span>
                      <select
                        value={campBudgetId || String(budgets[0]?.id ?? "")}
                        onChange={(e) => setCampBudgetId(e.target.value)}
                      >
                        {budgets.map((budget) => (
                          <option key={budget.id} value={budget.id}>
                            {budget.name} ({budget.financial_autonomy_level} ·{" "}
                            {formatMoneyMinor(
                              budget.cap_minor,
                              budget.currency,
                            )}
                            )
                          </option>
                        ))}
                      </select>
                    </label>
                    <label className="deal-stage-control">
                      <span>Campaign Name</span>
                      <input
                        type="text"
                        required
                        value={campName}
                        onChange={(e) => setCampName(e.target.value)}
                        placeholder="Lagos Lead Gen Burst"
                      />
                    </label>
                    <label className="deal-stage-control">
                      <span>Objective</span>
                      <select
                        value={campObjective}
                        onChange={(e) => setCampObjective(e.target.value)}
                      >
                        <option value="leads">Leads</option>
                        <option value="traffic">Traffic</option>
                        <option value="conversions">Conversions</option>
                        <option value="awareness">Awareness</option>
                      </select>
                    </label>
                    <label className="deal-stage-control">
                      <span>Total Budget (NGN)</span>
                      <input
                        type="number"
                        min="1"
                        step="1000"
                        required
                        value={campTotalBudgetNgn}
                        onChange={(e) => setCampTotalBudgetNgn(e.target.value)}
                      />
                    </label>
                    <label className="deal-stage-control">
                      <span>Daily Cap (NGN)</span>
                      <input
                        type="number"
                        min="1"
                        step="1000"
                        required
                        value={campDailyCapNgn}
                        onChange={(e) => setCampDailyCapNgn(e.target.value)}
                      />
                    </label>
                  </div>
                  <div className="inline-form-actions">
                    <button
                      type="submit"
                      className="button primary"
                      disabled={busyKey === "ad_campaign:create"}
                    >
                      {busyKey === "ad_campaign:create"
                        ? "Drafting..."
                        : "Draft Ad Campaign"}
                    </button>
                  </div>
                </form>
              ))}
            {adCampaigns.length > 0 ? (
              <ul className="mc-list">
                {adCampaigns.slice(0, 12).map((camp) => {
                  const isBusy = busyKey?.startsWith(`reconcile:${camp.id}:`);
                  const canReconcile =
                    camp.status === "active" || camp.status === "paused";
                  return (
                    <li key={camp.id} className="mc-task">
                      <div className="mc-task-top">
                        <div>
                          <span className="mc-row-title">{camp.name}</span>
                          <span className="mc-meta">
                            {camp.objective} · Budget{" "}
                            <span className="tabular-nums">
                              {formatMoneyMinor(
                                camp.total_budget_minor,
                                camp.currency,
                              )}
                            </span>{" "}
                            · Daily cap{" "}
                            <span className="tabular-nums">
                              {formatMoneyMinor(
                                camp.daily_cap_minor,
                                camp.currency,
                              )}
                            </span>{" "}
                            · Spent{" "}
                            <span className="tabular-nums">
                              {formatMoneyMinor(
                                camp.spent_minor,
                                camp.currency,
                              )}
                            </span>
                          </span>
                        </div>
                        <span className={adCampaignStatusClass(camp.status)}>
                          {camp.status}
                        </span>
                      </div>
                      {canReconcile && (
                        <div className="mc-actions">
                          <button
                            type="button"
                            className="button primary"
                            disabled={Boolean(isBusy)}
                            onClick={() =>
                              void reconcileCampaign(camp.id, true)
                            }
                          >
                            Commit Spend
                          </button>
                          <button
                            type="button"
                            className="button"
                            disabled={Boolean(isBusy)}
                            onClick={() =>
                              void reconcileCampaign(camp.id, false)
                            }
                          >
                            Release Budget
                          </button>
                        </div>
                      )}
                    </li>
                  );
                })}
              </ul>
            ) : (
              <p className="mc-empty">No paid ad campaigns drafted yet.</p>
            )}
          </div>
        </div>
      )}
    </section>
  );
}

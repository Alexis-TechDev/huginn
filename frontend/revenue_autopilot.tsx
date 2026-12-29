import { useCallback, useEffect, useState } from "react";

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
  const [activeTab, setActiveTab] = useState<AutopilotTab>("intelligence");
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [actionError, setActionError] = useState<string | null>(null);

  const basePath = `/api/v1/revenue_os/accounts/${encodeURIComponent(
    accountSlug,
  )}/workspaces/${encodeURIComponent(workspaceKey)}`;

  const loadAutopilot = useCallback(
    async (signal?: AbortSignal) => {
      try {
        const opts: RequestInit = {
          credentials: "same-origin",
          headers: { Accept: "application/json" },
          signal,
        };
        const [intelRes, accRes, campRes] = await Promise.all([
          fetch(`${basePath}/revenue_intelligence`, opts),
          fetch(`${basePath}/ad_accounts`, opts),
          fetch(`${basePath}/ad_campaigns`, opts),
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
      } catch {
        setMetrics(null);
        setAdAccounts(null);
        setAdCampaigns(null);
      }
    },
    [basePath],
  );

  useEffect(() => {
    const controller = new AbortController();
    setActionError(null);
    void loadAutopilot(controller.signal);
    return () => controller.abort();
  }, [loadAutopilot]);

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
            <h3 className="ri-subheading">Connected Ad Accounts</h3>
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
            <h3 className="ri-subheading">Ad Campaigns (SpendingGuard)</h3>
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

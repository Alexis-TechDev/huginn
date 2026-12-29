import { useCallback, useEffect, useState } from "react";

type CampaignItem = {
  id: number;
  name: string;
  channel: string;
  objective: string;
  status: string;
  currency: string;
  budget_minor: number;
};

type FunnelItem = {
  id: number;
  campaign_id: number | null;
  slug: string;
  name: string;
  funnel_type: string;
  headline: string;
  cta_text: string;
  status: string;
  published_at: string | null;
};

type ContentAssetItem = {
  id: number;
  campaign_id: number | null;
  content_type: string;
  channel: string;
  title: string;
  status: string;
  scheduled_for: string | null;
};

type GrowthTab = "campaigns" | "funnels" | "content";

export type GrowthStudioProps = {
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

function formatDateTime(iso: string | null): string {
  if (!iso) return "Unscheduled";
  const parsed = new Date(iso);
  if (Number.isNaN(parsed.getTime())) return iso;
  return parsed.toLocaleString("en-US", {
    month: "short",
    day: "numeric",
    hour: "2-digit",
    minute: "2-digit",
  });
}

function defaultScheduleInputValue(): string {
  const d = new Date(Date.now() + 24 * 60 * 60 * 1000);
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(
    d.getHours(),
  )}:${pad(d.getMinutes())}`;
}

function campaignStatusClass(status: string): string {
  if (status === "active" || status === "completed") {
    return "badge billing-status-ok";
  }
  if (status === "paused") return "badge billing-status-warn";
  return "badge status-info";
}

function funnelStatusClass(status: string): string {
  if (status === "published") return "badge billing-status-ok";
  if (status === "draft") return "badge status-info";
  return "badge status-danger";
}

function contentStatusClass(status: string): string {
  if (status === "approved" || status === "scheduled") {
    return "badge billing-status-ok";
  }
  if (status === "draft") return "badge status-info";
  return "badge status-danger";
}

export function GrowthStudioPanel({
  accountSlug,
  workspaceKey,
  csrfToken,
}: GrowthStudioProps) {
  const [campaigns, setCampaigns] = useState<CampaignItem[] | null>(null);
  const [funnels, setFunnels] = useState<FunnelItem[] | null>(null);
  const [assets, setAssets] = useState<ContentAssetItem[] | null>(null);
  const [activeTab, setActiveTab] = useState<GrowthTab>("campaigns");
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [scheduleInputs, setScheduleInputs] = useState<Record<number, string>>(
    {},
  );
  const [actionError, setActionError] = useState<string | null>(null);

  const basePath = `/api/v1/revenue_os/accounts/${encodeURIComponent(
    accountSlug,
  )}/workspaces/${encodeURIComponent(workspaceKey)}`;

  const loadGrowth = useCallback(
    async (signal?: AbortSignal) => {
      try {
        const opts: RequestInit = {
          credentials: "same-origin",
          headers: { Accept: "application/json" },
          signal,
        };
        const [campRes, funRes, assetRes] = await Promise.all([
          fetch(`${basePath}/campaigns`, opts),
          fetch(`${basePath}/funnels`, opts),
          fetch(`${basePath}/content_assets`, opts),
        ]);

        if (!campRes.ok || !funRes.ok || !assetRes.ok) {
          setCampaigns(null);
          setFunnels(null);
          setAssets(null);
          return;
        }

        const campJson = (await campRes.json()) as {
          campaigns?: CampaignItem[];
        };
        const funJson = (await funRes.json()) as { funnels?: FunnelItem[] };
        const assetJson = (await assetRes.json()) as {
          content_assets?: ContentAssetItem[];
        };

        if (
          !Array.isArray(campJson?.campaigns) ||
          !Array.isArray(funJson?.funnels) ||
          !Array.isArray(assetJson?.content_assets)
        ) {
          setCampaigns(null);
          setFunnels(null);
          setAssets(null);
          return;
        }

        setCampaigns(campJson.campaigns);
        setFunnels(funJson.funnels);
        setAssets(assetJson.content_assets);
      } catch {
        setCampaigns(null);
        setFunnels(null);
        setAssets(null);
      }
    },
    [basePath],
  );

  useEffect(() => {
    const controller = new AbortController();
    setActionError(null);
    void loadGrowth(controller.signal);
    return () => controller.abort();
  }, [loadGrowth]);

  async function postAction(
    key: string,
    path: string,
    body?: Record<string, unknown>,
  ) {
    setBusyKey(key);
    setActionError(null);
    try {
      const headers: Record<string, string> = {
        Accept: "application/json",
      };
      if (body) headers["Content-Type"] = "application/json";
      if (csrfToken) headers["X-CSRF-Token"] = csrfToken;

      const res = await fetch(`${basePath}${path}`, {
        method: "POST",
        credentials: "same-origin",
        headers,
        body: body ? JSON.stringify(body) : undefined,
      });

      if (!res.ok) {
        let message = `Unable to complete action (HTTP ${res.status}).`;
        try {
          const errJson = (await res.json()) as { message?: string };
          if (errJson?.message) message = errJson.message;
        } catch {
          // Keep default error message
        }
        setActionError(message);
        return;
      }

      await loadGrowth();
    } catch {
      setActionError("Network error while updating growth item.");
    } finally {
      setBusyKey(null);
    }
  }

  if (!campaigns || !funnels || !assets) return null;

  return (
    <section
      className="panel radar-panel"
      aria-label="Growth and Content Studio"
    >
      <div className="radar-head">
        <h2>Growth &amp; Content Studio</h2>
        <div
          className="suite-tabs"
          role="tablist"
          aria-label="Growth and content studio sections"
        >
          <button
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={activeTab === "campaigns"}
            onClick={() => setActiveTab("campaigns")}
          >
            Campaigns <span className="tabular-nums">({campaigns.length})</span>
          </button>
          <button
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={activeTab === "funnels"}
            onClick={() => setActiveTab("funnels")}
          >
            Funnels <span className="tabular-nums">({funnels.length})</span>
          </button>
          <button
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={activeTab === "content"}
            onClick={() => setActiveTab("content")}
          >
            Content Studio{" "}
            <span className="tabular-nums">({assets.length})</span>
          </button>
        </div>
      </div>

      {actionError && (
        <p className="mc-error" role="alert">
          {actionError}
        </p>
      )}

      {activeTab === "campaigns" &&
        (campaigns.length > 0 ? (
          <ul className="mc-list">
            {campaigns.slice(0, 12).map((camp) => (
              <li key={camp.id} className="mc-task">
                <div className="mc-task-top">
                  <div>
                    <span className="mc-row-title">{camp.name}</span>
                    <span className="mc-meta">
                      {camp.channel.replace("_", " ")} ·{" "}
                      {camp.objective.replace("_", " ")}
                    </span>
                  </div>
                  <div className="radar-badges">
                    <span className="badge account-role-badge tabular-nums">
                      {formatMoneyMinor(camp.budget_minor, camp.currency)}
                    </span>
                    <span className={campaignStatusClass(camp.status)}>
                      {camp.status}
                    </span>
                  </div>
                </div>
              </li>
            ))}
          </ul>
        ) : (
          <p className="mc-empty">No marketing campaigns configured yet.</p>
        ))}

      {activeTab === "funnels" &&
        (funnels.length > 0 ? (
          <ul className="mc-list">
            {funnels.slice(0, 12).map((funnel) => {
              const isBusy = busyKey === `funnel:${funnel.id}`;
              return (
                <li key={funnel.id} className="mc-task">
                  <div className="mc-task-top">
                    <div>
                      <span className="mc-row-title">{funnel.name}</span>
                      <span className="mc-meta">
                        <span className="tabular-nums">/{funnel.slug}</span> ·{" "}
                        {funnel.funnel_type.replace("_", " ")}
                      </span>
                    </div>
                    <span className={funnelStatusClass(funnel.status)}>
                      {funnel.status}
                    </span>
                  </div>
                  <p className="mc-task-summary">{funnel.headline}</p>
                  {funnel.status === "draft" && (
                    <div className="mc-actions">
                      <button
                        type="button"
                        className="button primary"
                        disabled={isBusy}
                        onClick={() =>
                          void postAction(
                            `funnel:${funnel.id}`,
                            `/funnels/${funnel.id}/publish`,
                          )
                        }
                      >
                        Publish
                      </button>
                    </div>
                  )}
                </li>
              );
            })}
          </ul>
        ) : (
          <p className="mc-empty">No inbound funnels created yet.</p>
        ))}

      {activeTab === "content" &&
        (assets.length > 0 ? (
          <ul className="mc-list">
            {assets.slice(0, 12).map((asset) => {
              const isBusy = busyKey === `asset:${asset.id}`;
              const schedVal =
                scheduleInputs[asset.id] ?? defaultScheduleInputValue();
              return (
                <li key={asset.id} className="mc-task">
                  <div className="mc-task-top">
                    <div>
                      <span className="mc-row-title">{asset.title}</span>
                      <span className="mc-meta">
                        {asset.content_type.replace("_", " ")} · {asset.channel}
                        {asset.scheduled_for
                          ? ` · Scheduled: ${formatDateTime(asset.scheduled_for)}`
                          : ""}
                      </span>
                    </div>
                    <span className={contentStatusClass(asset.status)}>
                      {asset.status}
                    </span>
                  </div>
                  {asset.status === "draft" && (
                    <div className="mc-actions">
                      <button
                        type="button"
                        className="button primary"
                        disabled={isBusy}
                        onClick={() =>
                          void postAction(
                            `asset:${asset.id}`,
                            `/content_assets/${asset.id}/approve`,
                          )
                        }
                      >
                        Approve
                      </button>
                    </div>
                  )}
                  {asset.status === "approved" && (
                    <div className="growth-schedule-row">
                      <label className="deal-stage-control">
                        <span>Schedule for</span>
                        <input
                          type="datetime-local"
                          aria-label={`Schedule time for ${asset.title}`}
                          value={schedVal}
                          disabled={isBusy}
                          onChange={(event) =>
                            setScheduleInputs((prev) => ({
                              ...prev,
                              [asset.id]: event.target.value,
                            }))
                          }
                        />
                      </label>
                      <button
                        type="button"
                        className="button primary"
                        disabled={isBusy}
                        onClick={() => {
                          const parsed = new Date(schedVal);
                          const iso = Number.isNaN(parsed.getTime())
                            ? new Date(
                                Date.now() + 24 * 60 * 60 * 1000,
                              ).toISOString()
                            : parsed.toISOString();
                          void postAction(
                            `asset:${asset.id}`,
                            `/content_assets/${asset.id}/schedule`,
                            { scheduled_for: iso },
                          );
                        }}
                      >
                        Schedule
                      </button>
                    </div>
                  )}
                </li>
              );
            })}
          </ul>
        ) : (
          <p className="mc-empty">No content assets drafted yet.</p>
        ))}
    </section>
  );
}

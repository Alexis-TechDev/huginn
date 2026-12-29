import { useCallback, useEffect, useState, type FormEvent } from "react";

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
  const [statusNotice, setStatusNotice] = useState<string | null>(null);

  // Create campaign form
  const [showCampaignForm, setShowCampaignForm] = useState(false);
  const [campName, setCampName] = useState("");
  const [campChannel, setCampChannel] = useState("organic_search");
  const [campObjective, setCampObjective] = useState("lead_generation");
  const [campBudgetNgn, setCampBudgetNgn] = useState("150000");

  // Create funnel form
  const [showFunnelForm, setShowFunnelForm] = useState(false);
  const [funnelName, setFunnelName] = useState("");
  const [funnelSlug, setFunnelSlug] = useState("");
  const [funnelType, setFunnelType] = useState("landing_page");
  const [funnelHeadline, setFunnelHeadline] = useState("");
  const [funnelCta, setFunnelCta] = useState("Book Consultation");
  const [funnelCampaignId, setFunnelCampaignId] = useState("");

  // Log inbound submission form (per published funnel)
  const [submittingFunnelId, setSubmittingFunnelId] = useState<number | null>(
    null,
  );
  const [subProspectName, setSubProspectName] = useState("");
  const [subProspectCompany, setSubProspectCompany] = useState("");
  const [subProspectEmail, setSubProspectEmail] = useState("");
  const [subLocation, setSubLocation] = useState("");
  const [subMessage, setSubMessage] = useState("");

  // Create content asset form
  const [showContentForm, setShowContentForm] = useState(false);
  const [assetTopic, setAssetTopic] = useState("");
  const [assetType, setAssetType] = useState("social_post");
  const [assetChannel, setAssetChannel] = useState("linkedin");
  const [assetCampaignId, setAssetCampaignId] = useState("");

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
  ): Promise<boolean> {
    setBusyKey(key);
    setActionError(null);
    setStatusNotice(null);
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
        return false;
      }

      await loadGrowth();
      return true;
    } catch {
      setActionError("Network error while updating growth item.");
      return false;
    } finally {
      setBusyKey(null);
    }
  }

  async function handleCreateCampaign(event: FormEvent) {
    event.preventDefault();
    const parsedBudget = Number.parseFloat(campBudgetNgn);
    const budgetMinor = Number.isFinite(parsedBudget)
      ? Math.max(0, Math.round(parsedBudget * 100))
      : 0;
    const ok = await postAction("campaign:create", "/campaigns", {
      name: campName.trim(),
      channel: campChannel,
      objective: campObjective,
      currency: "NGN",
      budget_minor: budgetMinor,
    });
    if (ok) {
      setCampName("");
      setCampBudgetNgn("150000");
      setShowCampaignForm(false);
      setStatusNotice("Marketing campaign created.");
    }
  }

  async function handleCreateFunnel(event: FormEvent) {
    event.preventDefault();
    const payload: Record<string, unknown> = {
      name: funnelName.trim(),
      slug: funnelSlug.trim().toLowerCase(),
      funnel_type: funnelType,
      headline: funnelHeadline.trim(),
      cta_text: funnelCta.trim(),
    };
    if (funnelCampaignId) {
      payload.campaign_id = Number.parseInt(funnelCampaignId, 10);
    }
    const ok = await postAction("funnel:create", "/funnels", payload);
    if (ok) {
      setFunnelName("");
      setFunnelSlug("");
      setFunnelHeadline("");
      setFunnelCta("Book Consultation");
      setFunnelCampaignId("");
      setShowFunnelForm(false);
      setStatusNotice("Inbound funnel drafted.");
    }
  }

  async function handleCreateSubmission(event: FormEvent, funnelId: number) {
    event.preventDefault();
    const payload: Record<string, unknown> = {
      prospect_name: subProspectName.trim(),
      message: subMessage.trim(),
    };
    if (subProspectCompany.trim()) {
      payload.prospect_company = subProspectCompany.trim();
    }
    if (subProspectEmail.trim()) {
      payload.prospect_email = subProspectEmail.trim();
    }
    if (subLocation.trim()) {
      payload.location_text = subLocation.trim();
    }
    const ok = await postAction(
      `funnel:${funnelId}:submit`,
      `/funnels/${funnelId}/submissions`,
      payload,
    );
    if (ok) {
      setSubProspectName("");
      setSubProspectCompany("");
      setSubProspectEmail("");
      setSubLocation("");
      setSubMessage("");
      setSubmittingFunnelId(null);
      setStatusNotice(
        "Inbound submission captured and scored into Opportunity Radar.",
      );
    }
  }

  async function handleCreateContentAsset(event: FormEvent) {
    event.preventDefault();
    const payload: Record<string, unknown> = {
      topic: assetTopic.trim(),
      content_type: assetType,
      channel: assetChannel,
    };
    if (assetCampaignId) {
      payload.campaign_id = Number.parseInt(assetCampaignId, 10);
    }
    const ok = await postAction("asset:create", "/content_assets", payload);
    if (ok) {
      setAssetTopic("");
      setAssetCampaignId("");
      setShowContentForm(false);
      setStatusNotice("Draft content asset generated from Business Brain.");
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
      {statusNotice && (
        <p className="mc-meta" role="status">
          {statusNotice}
        </p>
      )}

      {activeTab === "campaigns" && (
        <div className="ri-section">
          <div className="mc-actions">
            <button
              type="button"
              className="button primary"
              onClick={() => setShowCampaignForm((prev) => !prev)}
            >
              {showCampaignForm ? "Cancel" : "+ New Campaign"}
            </button>
          </div>
          {showCampaignForm && (
            <form className="inline-form" onSubmit={handleCreateCampaign}>
              <div className="inline-form-grid">
                <label className="deal-stage-control">
                  <span>Campaign Name</span>
                  <input
                    type="text"
                    required
                    value={campName}
                    onChange={(e) => setCampName(e.target.value)}
                    placeholder="Q2 Abuja B2B Inbound"
                  />
                </label>
                <label className="deal-stage-control">
                  <span>Channel</span>
                  <select
                    value={campChannel}
                    onChange={(e) => setCampChannel(e.target.value)}
                  >
                    <option value="organic_search">Organic Search</option>
                    <option value="social">Social</option>
                    <option value="email">Email</option>
                    <option value="referral">Referral</option>
                    <option value="partner">Partner</option>
                    <option value="paid_ads">Paid Ads</option>
                    <option value="event">Event</option>
                  </select>
                </label>
                <label className="deal-stage-control">
                  <span>Objective</span>
                  <select
                    value={campObjective}
                    onChange={(e) => setCampObjective(e.target.value)}
                  >
                    <option value="lead_generation">Lead Generation</option>
                    <option value="awareness">Awareness</option>
                    <option value="consultation_bookings">
                      Consultation Bookings
                    </option>
                    <option value="product_launch">Product Launch</option>
                    <option value="retention">Retention</option>
                  </select>
                </label>
                <label className="deal-stage-control">
                  <span>Budget (NGN)</span>
                  <input
                    type="number"
                    min="0"
                    step="1000"
                    required
                    value={campBudgetNgn}
                    onChange={(e) => setCampBudgetNgn(e.target.value)}
                  />
                </label>
              </div>
              <div className="inline-form-actions">
                <button
                  type="submit"
                  className="button primary"
                  disabled={busyKey === "campaign:create"}
                >
                  {busyKey === "campaign:create"
                    ? "Creating..."
                    : "Create Campaign"}
                </button>
              </div>
            </form>
          )}
          {campaigns.length > 0 ? (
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
          )}
        </div>
      )}

      {activeTab === "funnels" && (
        <div className="ri-section">
          <div className="mc-actions">
            <button
              type="button"
              className="button primary"
              onClick={() => setShowFunnelForm((prev) => !prev)}
            >
              {showFunnelForm ? "Cancel" : "+ New Funnel"}
            </button>
          </div>
          {showFunnelForm && (
            <form className="inline-form" onSubmit={handleCreateFunnel}>
              <div className="inline-form-grid">
                <label className="deal-stage-control">
                  <span>Funnel Name</span>
                  <input
                    type="text"
                    required
                    value={funnelName}
                    onChange={(e) => setFunnelName(e.target.value)}
                    placeholder="Executive Consultation Funnel"
                  />
                </label>
                <label className="deal-stage-control">
                  <span>URL Slug</span>
                  <input
                    type="text"
                    required
                    value={funnelSlug}
                    onChange={(e) => setFunnelSlug(e.target.value)}
                    placeholder="executive-consultation"
                  />
                </label>
                <label className="deal-stage-control">
                  <span>Funnel Type</span>
                  <select
                    value={funnelType}
                    onChange={(e) => setFunnelType(e.target.value)}
                  >
                    <option value="landing_page">Landing Page</option>
                    <option value="lead_magnet">Lead Magnet</option>
                    <option value="webinar">Webinar</option>
                    <option value="consultation_booking">
                      Consultation Booking
                    </option>
                  </select>
                </label>
                <label className="deal-stage-control">
                  <span>CTA Text</span>
                  <input
                    type="text"
                    required
                    value={funnelCta}
                    onChange={(e) => setFunnelCta(e.target.value)}
                    placeholder="Book Consultation"
                  />
                </label>
                <label className="deal-stage-control">
                  <span>Headline</span>
                  <input
                    type="text"
                    required
                    value={funnelHeadline}
                    onChange={(e) => setFunnelHeadline(e.target.value)}
                    placeholder="Scale verified B2B pipeline in 30 days"
                  />
                </label>
                <label className="deal-stage-control">
                  <span>Campaign (Optional)</span>
                  <select
                    value={funnelCampaignId}
                    onChange={(e) => setFunnelCampaignId(e.target.value)}
                  >
                    <option value="">None</option>
                    {campaigns.map((camp) => (
                      <option key={camp.id} value={camp.id}>
                        {camp.name}
                      </option>
                    ))}
                  </select>
                </label>
              </div>
              <div className="inline-form-actions">
                <button
                  type="submit"
                  className="button primary"
                  disabled={busyKey === "funnel:create"}
                >
                  {busyKey === "funnel:create" ? "Saving..." : "Draft Funnel"}
                </button>
              </div>
            </form>
          )}
          {funnels.length > 0 ? (
            <ul className="mc-list">
              {funnels.slice(0, 12).map((funnel) => {
                const isBusy = busyKey === `funnel:${funnel.id}`;
                const isSubmitting = submittingFunnelId === funnel.id;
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
                    {funnel.status === "published" && (
                      <div className="mc-actions">
                        <button
                          type="button"
                          className="button"
                          onClick={() =>
                            setSubmittingFunnelId((prev) =>
                              prev === funnel.id ? null : funnel.id,
                            )
                          }
                        >
                          {isSubmitting ? "Cancel" : "+ Log Submission"}
                        </button>
                      </div>
                    )}
                    {funnel.status === "published" && isSubmitting && (
                      <form
                        className="inline-form"
                        onSubmit={(e) =>
                          void handleCreateSubmission(e, funnel.id)
                        }
                      >
                        <div className="inline-form-grid">
                          <label className="deal-stage-control">
                            <span>Prospect Name</span>
                            <input
                              type="text"
                              required
                              value={subProspectName}
                              onChange={(e) =>
                                setSubProspectName(e.target.value)
                              }
                              placeholder="Chidi Okonkwo"
                            />
                          </label>
                          <label className="deal-stage-control">
                            <span>Company (Optional)</span>
                            <input
                              type="text"
                              value={subProspectCompany}
                              onChange={(e) =>
                                setSubProspectCompany(e.target.value)
                              }
                              placeholder="Apex Logistics Ltd"
                            />
                          </label>
                          <label className="deal-stage-control">
                            <span>Email (Optional)</span>
                            <input
                              type="email"
                              value={subProspectEmail}
                              onChange={(e) =>
                                setSubProspectEmail(e.target.value)
                              }
                              placeholder="prospect@example.com"
                            />
                          </label>
                          <label className="deal-stage-control">
                            <span>Location (Optional)</span>
                            <input
                              type="text"
                              value={subLocation}
                              onChange={(e) => setSubLocation(e.target.value)}
                              placeholder="Lagos, Nigeria"
                            />
                          </label>
                        </div>
                        <label className="deal-stage-control">
                          <span>Inbound Message</span>
                          <textarea
                            rows={2}
                            required
                            value={subMessage}
                            onChange={(e) => setSubMessage(e.target.value)}
                            placeholder="Looking for a full enterprise rollout this quarter."
                          />
                        </label>
                        <div className="inline-form-actions">
                          <button
                            type="submit"
                            className="button primary"
                            disabled={busyKey === `funnel:${funnel.id}:submit`}
                          >
                            {busyKey === `funnel:${funnel.id}:submit`
                              ? "Capturing..."
                              : "Capture Lead"}
                          </button>
                        </div>
                      </form>
                    )}
                  </li>
                );
              })}
            </ul>
          ) : (
            <p className="mc-empty">No inbound funnels created yet.</p>
          )}
        </div>
      )}

      {activeTab === "content" && (
        <div className="ri-section">
          <div className="mc-actions">
            <button
              type="button"
              className="button primary"
              onClick={() => setShowContentForm((prev) => !prev)}
            >
              {showContentForm ? "Cancel" : "+ New Content Asset"}
            </button>
          </div>
          {showContentForm && (
            <form className="inline-form" onSubmit={handleCreateContentAsset}>
              <div className="inline-form-grid">
                <label className="deal-stage-control">
                  <span>Topic / Brief</span>
                  <input
                    type="text"
                    required
                    value={assetTopic}
                    onChange={(e) => setAssetTopic(e.target.value)}
                    placeholder="Why enterprise buyers choose verified pipeline automation"
                  />
                </label>
                <label className="deal-stage-control">
                  <span>Content Type</span>
                  <select
                    value={assetType}
                    onChange={(e) => setAssetType(e.target.value)}
                  >
                    <option value="social_post">Social Post</option>
                    <option value="blog_article">Blog Article</option>
                    <option value="email_copy">Email Copy</option>
                    <option value="ad_copy">Ad Copy</option>
                    <option value="landing_copy">Landing Copy</option>
                    <option value="video_script">Video Script</option>
                  </select>
                </label>
                <label className="deal-stage-control">
                  <span>Channel</span>
                  <select
                    value={assetChannel}
                    onChange={(e) => setAssetChannel(e.target.value)}
                  >
                    <option value="linkedin">LinkedIn</option>
                    <option value="instagram">Instagram</option>
                    <option value="x">X</option>
                    <option value="blog">Blog</option>
                    <option value="email">Email</option>
                    <option value="youtube">YouTube</option>
                    <option value="landing_page">Landing Page</option>
                  </select>
                </label>
                <label className="deal-stage-control">
                  <span>Campaign (Optional)</span>
                  <select
                    value={assetCampaignId}
                    onChange={(e) => setAssetCampaignId(e.target.value)}
                  >
                    <option value="">None</option>
                    {campaigns.map((camp) => (
                      <option key={camp.id} value={camp.id}>
                        {camp.name}
                      </option>
                    ))}
                  </select>
                </label>
              </div>
              <div className="inline-form-actions">
                <button
                  type="submit"
                  className="button primary"
                  disabled={busyKey === "asset:create"}
                >
                  {busyKey === "asset:create"
                    ? "Drafting..."
                    : "Generate Draft"}
                </button>
              </div>
            </form>
          )}
          {assets.length > 0 ? (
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
                          {asset.content_type.replace("_", " ")} ·{" "}
                          {asset.channel}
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
          )}
        </div>
      )}
    </section>
  );
}

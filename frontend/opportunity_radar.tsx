import { useCallback, useEffect, useState, type FormEvent } from "react";

type ScoreBreakdown = {
  commercial_intent?: number;
  icp_alignment?: number;
  geographic_fit?: number;
  urgency?: number;
  completeness?: number;
  max_score?: number;
};

type OpportunityItem = {
  id: number;
  source_channel: string;
  title: string;
  prospect_name: string | null;
  prospect_company: string | null;
  location_text: string | null;
  score_total: number;
  score_breakdown: ScoreBreakdown;
  status: string;
};

type OpportunitiesResponse = {
  opportunities: OpportunityItem[];
};

export type OpportunityRadarProps = {
  accountSlug: string;
  workspaceKey: string;
  csrfToken?: string;
};

const SOURCE_CHANNELS = [
  "manual",
  "inbound_form",
  "referral",
  "social_signal",
  "directory",
  "partner",
] as const;

function statusBadgeClass(status: string): string {
  if (status === "qualified" || status === "converted") {
    return "badge billing-status-ok";
  }
  if (status === "new") return "badge status-info";
  return "badge status-danger";
}

export function OpportunityRadarPanel({
  accountSlug,
  workspaceKey,
  csrfToken,
}: OpportunityRadarProps) {
  const [opportunities, setOpportunities] = useState<OpportunityItem[] | null>(
    null,
  );
  const [statusFilter, setStatusFilter] = useState<string>("");
  const [busyId, setBusyId] = useState<number | null>(null);
  const [creating, setCreating] = useState(false);
  const [showCreateForm, setShowCreateForm] = useState(false);
  const [title, setTitle] = useState("");
  const [sourceChannel, setSourceChannel] = useState<string>("manual");
  const [prospectName, setProspectName] = useState("");
  const [prospectCompany, setProspectCompany] = useState("");
  const [locationText, setLocationText] = useState("");
  const [signalText, setSignalText] = useState("");
  const [actionError, setActionError] = useState<string | null>(null);

  const basePath = `/api/v1/revenue_os/accounts/${encodeURIComponent(
    accountSlug,
  )}/workspaces/${encodeURIComponent(workspaceKey)}/opportunities`;

  const loadOpportunities = useCallback(
    async (signal?: AbortSignal) => {
      try {
        const url = statusFilter
          ? `${basePath}?${new URLSearchParams({ status: statusFilter })}`
          : basePath;
        const res = await fetch(url, {
          credentials: "same-origin",
          headers: { Accept: "application/json" },
          signal,
        });
        if (!res.ok) {
          setOpportunities(null);
          return;
        }
        const json = (await res.json()) as OpportunitiesResponse;
        if (!json || !Array.isArray(json.opportunities)) {
          setOpportunities(null);
          return;
        }
        setOpportunities(json.opportunities);
      } catch {
        setOpportunities(null);
      }
    },
    [basePath, statusFilter],
  );

  useEffect(() => {
    const controller = new AbortController();
    setActionError(null);
    void loadOpportunities(controller.signal);
    return () => controller.abort();
  }, [loadOpportunities]);

  async function handleCreateOpportunity(event: FormEvent) {
    event.preventDefault();
    setCreating(true);
    setActionError(null);
    try {
      const headers: Record<string, string> = {
        Accept: "application/json",
        "Content-Type": "application/json",
      };
      if (csrfToken) headers["X-CSRF-Token"] = csrfToken;

      const res = await fetch(basePath, {
        method: "POST",
        credentials: "same-origin",
        headers,
        body: JSON.stringify({
          title: title.trim(),
          source_channel: sourceChannel,
          prospect_name: prospectName.trim() || undefined,
          prospect_company: prospectCompany.trim() || undefined,
          location_text: locationText.trim() || undefined,
          signal_text: signalText.trim(),
        }),
      });

      if (!res.ok) {
        let message = `Unable to log opportunity (HTTP ${res.status}).`;
        try {
          const errJson = (await res.json()) as { message?: string };
          if (errJson?.message) message = errJson.message;
        } catch {
          // Keep default error message
        }
        setActionError(message);
        return;
      }

      setTitle("");
      setProspectName("");
      setProspectCompany("");
      setLocationText("");
      setSignalText("");
      setShowCreateForm(false);
      await loadOpportunities();
    } catch {
      setActionError("Network error while logging opportunity.");
    } finally {
      setCreating(false);
    }
  }

  async function handleReview(id: number, action: "qualify" | "disqualify") {
    setBusyId(id);
    setActionError(null);
    try {
      const headers: Record<string, string> = {
        Accept: "application/json",
      };
      if (csrfToken) headers["X-CSRF-Token"] = csrfToken;

      const res = await fetch(`${basePath}/${id}/${action}`, {
        method: "POST",
        credentials: "same-origin",
        headers,
      });

      if (!res.ok) {
        let message = `Unable to ${action} opportunity (HTTP ${res.status}).`;
        try {
          const errJson = (await res.json()) as { message?: string };
          if (errJson?.message) message = errJson.message;
        } catch {
          // Keep default error message
        }
        setActionError(message);
        return;
      }

      await loadOpportunities();
    } catch {
      setActionError("Network error while updating opportunity status.");
    } finally {
      setBusyId(null);
    }
  }

  if (!opportunities) return null;

  return (
    <section
      className="panel radar-panel"
      aria-label="Opportunity Radar and 95-point lead scoring"
    >
      <div className="radar-head">
        <div className="radar-title-group">
          <h2>Opportunity Radar</h2>
          <span className="badge account-role-badge tabular-nums">
            {opportunities.length} total
          </span>
        </div>
        <div className="radar-filter">
          <label htmlFor="radar-status-filter">Status</label>
          <select
            id="radar-status-filter"
            value={statusFilter}
            onChange={(event) => setStatusFilter(event.target.value)}
          >
            <option value="">All</option>
            <option value="new">New</option>
            <option value="qualified">Qualified</option>
            <option value="disqualified">Disqualified</option>
          </select>
          <button
            type="button"
            className="button primary"
            onClick={() => setShowCreateForm((v) => !v)}
          >
            {showCreateForm ? "Cancel" : "+ Log Opportunity"}
          </button>
        </div>
      </div>

      {actionError && (
        <p className="mc-error" role="alert">
          {actionError}
        </p>
      )}

      {showCreateForm && (
        <form className="inline-form" onSubmit={handleCreateOpportunity}>
          <div className="inline-form-grid">
            <div className="sb-field">
              <label htmlFor="opp-title">Opportunity title</label>
              <input
                id="opp-title"
                type="text"
                required
                placeholder="Urgent Lekki commercial inquiry"
                value={title}
                onChange={(e) => setTitle(e.target.value)}
              />
            </div>
            <div className="sb-field">
              <label htmlFor="opp-channel">Source channel</label>
              <select
                id="opp-channel"
                value={sourceChannel}
                onChange={(e) => setSourceChannel(e.target.value)}
              >
                {SOURCE_CHANNELS.map((ch) => (
                  <option key={ch} value={ch}>
                    {ch.replace("_", " ")}
                  </option>
                ))}
              </select>
            </div>
            <div className="sb-field">
              <label htmlFor="opp-name">Prospect name</label>
              <input
                id="opp-name"
                type="text"
                value={prospectName}
                onChange={(e) => setProspectName(e.target.value)}
              />
            </div>
            <div className="sb-field">
              <label htmlFor="opp-company">Prospect company</label>
              <input
                id="opp-company"
                type="text"
                value={prospectCompany}
                onChange={(e) => setProspectCompany(e.target.value)}
              />
            </div>
            <div className="sb-field">
              <label htmlFor="opp-location">Location</label>
              <input
                id="opp-location"
                type="text"
                placeholder="Lagos, Nigeria"
                value={locationText}
                onChange={(e) => setLocationText(e.target.value)}
              />
            </div>
          </div>
          <div className="sb-field">
            <label htmlFor="opp-signal">Commercial signal / buyer intent</label>
            <textarea
              id="opp-signal"
              rows={3}
              required
              placeholder="Paste buyer inquiry, budget, urgency, and requirements for 95-pt scoring..."
              value={signalText}
              onChange={(e) => setSignalText(e.target.value)}
            />
          </div>
          <div className="inline-form-actions">
            <button
              type="submit"
              className="button primary"
              disabled={creating}
            >
              {creating ? "Scoring & Saving…" : "Score & Log Opportunity"}
            </button>
          </div>
        </form>
      )}

      {opportunities.length > 0 ? (
        <ul className="mc-list">
          {opportunities.slice(0, 12).map((opp) => {
            const b = opp.score_breakdown ?? {};
            const prospectLabel = [opp.prospect_name, opp.prospect_company]
              .filter(Boolean)
              .join(" · ");
            return (
              <li key={opp.id} className="mc-task">
                <div className="mc-task-top">
                  <div>
                    <span className="mc-row-title">{opp.title}</span>
                    <span className="mc-meta">
                      {prospectLabel || "Unnamed prospect"} ·{" "}
                      {opp.source_channel.replace("_", " ")}
                      {opp.location_text ? ` · ${opp.location_text}` : ""}
                    </span>
                  </div>
                  <div className="radar-badges">
                    <span className="badge account-role-badge tabular-nums">
                      {opp.score_total} / 95
                    </span>
                    <span className={statusBadgeClass(opp.status)}>
                      {opp.status}
                    </span>
                  </div>
                </div>
                <div className="radar-breakdown tabular-nums">
                  <span>Intent {b.commercial_intent ?? 0}</span>
                  <span>ICP {b.icp_alignment ?? 0}</span>
                  <span>Geo {b.geographic_fit ?? 0}</span>
                  <span>Urgency {b.urgency ?? 0}</span>
                  <span>Info {b.completeness ?? 0}</span>
                </div>
                {opp.status === "new" && (
                  <div className="mc-actions">
                    <button
                      type="button"
                      className="button primary"
                      disabled={busyId === opp.id}
                      onClick={() => void handleReview(opp.id, "qualify")}
                    >
                      Qualify
                    </button>
                    <button
                      type="button"
                      className="button"
                      disabled={busyId === opp.id}
                      onClick={() => void handleReview(opp.id, "disqualify")}
                    >
                      Disqualify
                    </button>
                  </div>
                )}
              </li>
            );
          })}
        </ul>
      ) : (
        <p className="mc-empty">No opportunities match the current filter.</p>
      )}
    </section>
  );
}

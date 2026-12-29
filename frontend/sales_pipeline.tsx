import { useCallback, useEffect, useState, type FormEvent } from "react";

type EngagementNoteItem = {
  id: number;
  deal_id: number;
  note_type: string;
  body: string;
  created_at: string | null;
};

type DealItem = {
  id: number;
  opportunity_id: number | null;
  title: string;
  prospect_name: string | null;
  prospect_company: string | null;
  stage: string;
  currency: string;
  value_minor: number;
  closed_at: string | null;
  notes: EngagementNoteItem[];
};

type QualifiedOpportunity = {
  id: number;
  title: string;
  score_total: number;
  prospect_company: string | null;
};

type DealsResponse = {
  deals: DealItem[];
};

export type SalesPipelineProps = {
  accountSlug: string;
  workspaceKey: string;
  csrfToken?: string;
};

const STAGES = ["discovery", "proposal", "negotiation", "won", "lost"] as const;
const NOTE_TYPES = [
  ["note", "Internal note"],
  ["call_log", "Call log"],
  ["draft_email", "Draft email"],
  ["draft_whatsapp", "Draft WhatsApp"],
  ["meeting_summary", "Meeting summary"],
] as const;

function stageBadgeClass(stage: string): string {
  if (stage === "won") return "badge billing-status-ok";
  if (stage === "negotiation") return "badge billing-status-warn";
  if (stage === "lost") return "badge status-danger";
  return "badge status-info";
}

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

export function SalesPipelinePanel({
  accountSlug,
  workspaceKey,
  csrfToken,
}: SalesPipelineProps) {
  const [deals, setDeals] = useState<DealItem[] | null>(null);
  const [stageFilter, setStageFilter] = useState<string>("");
  const [busyDealId, setBusyDealId] = useState<number | null>(null);
  const [openNoteDealId, setOpenNoteDealId] = useState<number | null>(null);
  const [noteType, setNoteType] = useState<string>("note");
  const [noteBody, setNoteBody] = useState<string>("");
  const [actionError, setActionError] = useState<string | null>(null);

  // Convert Qualified Opportunity -> Deal form
  const [showConvertForm, setShowConvertForm] = useState(false);
  const [qualifiedOpps, setQualifiedOpps] = useState<QualifiedOpportunity[]>(
    [],
  );
  const [loadingOpps, setLoadingOpps] = useState(false);
  const [selectedOppId, setSelectedOppId] = useState<string>("");
  const [dealValueNgn, setDealValueNgn] = useState<string>("250000");
  const [converting, setConverting] = useState(false);

  const wsBase = `/api/v1/revenue_os/accounts/${encodeURIComponent(
    accountSlug,
  )}/workspaces/${encodeURIComponent(workspaceKey)}`;
  const basePath = `${wsBase}/deals`;

  const loadDeals = useCallback(
    async (signal?: AbortSignal) => {
      try {
        const url = stageFilter
          ? `${basePath}?${new URLSearchParams({ stage: stageFilter })}`
          : basePath;
        const res = await fetch(url, {
          credentials: "same-origin",
          headers: { Accept: "application/json" },
          signal,
        });
        if (!res.ok) {
          setDeals(null);
          return;
        }
        const json = (await res.json()) as DealsResponse;
        if (!json || !Array.isArray(json.deals)) {
          setDeals(null);
          return;
        }
        setDeals(json.deals);
      } catch {
        setDeals(null);
      }
    },
    [basePath, stageFilter],
  );

  useEffect(() => {
    const controller = new AbortController();
    setActionError(null);
    void loadDeals(controller.signal);
    return () => controller.abort();
  }, [loadDeals]);

  useEffect(() => {
    if (!showConvertForm) return;
    const controller = new AbortController();
    setLoadingOpps(true);
    fetch(`${wsBase}/opportunities?status=qualified`, {
      credentials: "same-origin",
      headers: { Accept: "application/json" },
      signal: controller.signal,
    })
      .then((res) => (res.ok ? res.json() : null))
      .then((json: { opportunities?: QualifiedOpportunity[] } | null) => {
        const list = Array.isArray(json?.opportunities)
          ? json.opportunities
          : [];
        setQualifiedOpps(list);
        setSelectedOppId(list.length > 0 ? String(list[0].id) : "");
      })
      .catch(() => {
        setQualifiedOpps([]);
      })
      .finally(() => {
        if (!controller.signal.aborted) setLoadingOpps(false);
      });
    return () => controller.abort();
  }, [showConvertForm, wsBase]);

  async function handleConvertOpportunity(event: FormEvent) {
    event.preventDefault();
    if (!selectedOppId) return;
    setConverting(true);
    setActionError(null);
    try {
      const headers: Record<string, string> = {
        "Content-Type": "application/json",
        Accept: "application/json",
      };
      if (csrfToken) headers["X-CSRF-Token"] = csrfToken;

      const valueMinor = Math.round(Number(dealValueNgn) * 100);
      const res = await fetch(`${basePath}/convert_opportunity`, {
        method: "POST",
        credentials: "same-origin",
        headers,
        body: JSON.stringify({
          opportunity_id: Number(selectedOppId),
          value_minor: Number.isFinite(valueMinor) ? valueMinor : 0,
          currency: "NGN",
        }),
      });

      if (!res.ok) {
        let message = `Unable to convert opportunity (HTTP ${res.status}).`;
        try {
          const errJson = (await res.json()) as { message?: string };
          if (errJson?.message) message = errJson.message;
        } catch {
          // Keep default error message
        }
        setActionError(message);
        return;
      }

      setShowConvertForm(false);
      await loadDeals();
    } catch {
      setActionError("Network error while converting opportunity to deal.");
    } finally {
      setConverting(false);
    }
  }

  async function handleStageChange(dealId: number, nextStage: string) {
    setBusyDealId(dealId);
    setActionError(null);
    try {
      const headers: Record<string, string> = {
        "Content-Type": "application/json",
        Accept: "application/json",
      };
      if (csrfToken) headers["X-CSRF-Token"] = csrfToken;

      const res = await fetch(`${basePath}/${dealId}/stage`, {
        method: "PATCH",
        credentials: "same-origin",
        headers,
        body: JSON.stringify({ stage: nextStage }),
      });

      if (!res.ok) {
        let message = `Unable to update stage (HTTP ${res.status}).`;
        try {
          const errJson = (await res.json()) as { message?: string };
          if (errJson?.message) message = errJson.message;
        } catch {
          // Keep default error message
        }
        setActionError(message);
        return;
      }

      await loadDeals();
    } catch {
      setActionError("Network error while updating deal stage.");
    } finally {
      setBusyDealId(null);
    }
  }

  async function handleAddNote(event: FormEvent, dealId: number) {
    event.preventDefault();
    const trimmed = noteBody.trim();
    if (!trimmed) return;

    setBusyDealId(dealId);
    setActionError(null);
    try {
      const headers: Record<string, string> = {
        "Content-Type": "application/json",
        Accept: "application/json",
      };
      if (csrfToken) headers["X-CSRF-Token"] = csrfToken;

      const res = await fetch(`${basePath}/${dealId}/notes`, {
        method: "POST",
        credentials: "same-origin",
        headers,
        body: JSON.stringify({ note_type: noteType, body: trimmed }),
      });

      if (!res.ok) {
        let message = `Unable to add draft note (HTTP ${res.status}).`;
        try {
          const errJson = (await res.json()) as { message?: string };
          if (errJson?.message) message = errJson.message;
        } catch {
          // Keep default error message
        }
        setActionError(message);
        return;
      }

      setNoteBody("");
      setOpenNoteDealId(null);
      await loadDeals();
    } catch {
      setActionError("Network error while saving engagement note.");
    } finally {
      setBusyDealId(null);
    }
  }

  if (!deals) return null;

  return (
    <section
      className="panel radar-panel"
      aria-label="Sales Pipeline and Draft Engagement"
    >
      <div className="radar-head">
        <div className="radar-title-group">
          <h2>Sales Pipeline</h2>
          <span className="badge account-role-badge tabular-nums">
            {deals.length} deals
          </span>
        </div>
        <div className="radar-filter">
          <label htmlFor="pipeline-stage-filter">Stage</label>
          <select
            id="pipeline-stage-filter"
            value={stageFilter}
            onChange={(event) => setStageFilter(event.target.value)}
          >
            <option value="">All</option>
            <option value="discovery">Discovery</option>
            <option value="proposal">Proposal</option>
            <option value="negotiation">Negotiation</option>
            <option value="won">Won</option>
            <option value="lost">Lost</option>
          </select>
          <button
            type="button"
            className="button primary"
            onClick={() => setShowConvertForm((v) => !v)}
          >
            {showConvertForm ? "Cancel" : "+ Convert Opportunity"}
          </button>
        </div>
      </div>

      {actionError && (
        <p className="mc-error" role="alert">
          {actionError}
        </p>
      )}

      {showConvertForm && (
        <form className="inline-form" onSubmit={handleConvertOpportunity}>
          {loadingOpps ? (
            <p className="mc-empty">Loading qualified opportunities…</p>
          ) : qualifiedOpps.length === 0 ? (
            <p className="mc-empty">
              No qualified opportunities yet. Qualify an opportunity in
              Opportunity Radar first.
            </p>
          ) : (
            <>
              <div className="inline-form-grid">
                <div className="sb-field">
                  <label htmlFor="deal-opp-select">Qualified opportunity</label>
                  <select
                    id="deal-opp-select"
                    value={selectedOppId}
                    onChange={(e) => setSelectedOppId(e.target.value)}
                  >
                    {qualifiedOpps.map((o) => (
                      <option key={o.id} value={o.id}>
                        {o.title} ({o.score_total}/95)
                      </option>
                    ))}
                  </select>
                </div>
                <div className="sb-field">
                  <label htmlFor="deal-value-ngn">Deal value (NGN)</label>
                  <input
                    id="deal-value-ngn"
                    type="number"
                    min="0"
                    step="0.01"
                    required
                    value={dealValueNgn}
                    onChange={(e) => setDealValueNgn(e.target.value)}
                  />
                </div>
              </div>
              <div className="inline-form-actions">
                <button
                  type="submit"
                  className="button primary"
                  disabled={converting}
                >
                  {converting ? "Converting…" : "Convert to Deal"}
                </button>
              </div>
            </>
          )}
        </form>
      )}

      {deals.length > 0 ? (
        <ul className="mc-list">
          {deals.slice(0, 12).map((deal) => {
            const prospectLabel = [deal.prospect_name, deal.prospect_company]
              .filter(Boolean)
              .join(" · ");
            const isOpen = deal.stage !== "won" && deal.stage !== "lost";
            const isNoteOpen = openNoteDealId === deal.id;
            return (
              <li key={deal.id} className="mc-task">
                <div className="mc-task-top">
                  <div>
                    <span className="mc-row-title">{deal.title}</span>
                    <span className="mc-meta">
                      {prospectLabel || "Direct deal"}
                    </span>
                  </div>
                  <div className="radar-badges">
                    <span className="badge account-role-badge tabular-nums">
                      {formatMoneyMinor(deal.value_minor, deal.currency)}
                    </span>
                    <span className={stageBadgeClass(deal.stage)}>
                      {deal.stage}
                    </span>
                  </div>
                </div>

                {deal.notes.length > 0 && (
                  <ul className="deal-notes">
                    {deal.notes.slice(-3).map((note) => (
                      <li key={note.id} className="deal-note-item">
                        <span className="badge">
                          {note.note_type.replace("_", " ")}
                        </span>
                        <span>{note.body}</span>
                      </li>
                    ))}
                  </ul>
                )}

                <div className="deal-controls">
                  {isOpen && (
                    <label className="deal-stage-control">
                      <span>Move stage</span>
                      <select
                        aria-label={`Stage for ${deal.title}`}
                        value={deal.stage}
                        disabled={busyDealId === deal.id}
                        onChange={(event) =>
                          void handleStageChange(deal.id, event.target.value)
                        }
                      >
                        {STAGES.map((stage) => (
                          <option key={stage} value={stage}>
                            {stage}
                          </option>
                        ))}
                      </select>
                    </label>
                  )}
                  <button
                    type="button"
                    className="button"
                    disabled={busyDealId === deal.id}
                    onClick={() => {
                      setOpenNoteDealId(isNoteOpen ? null : deal.id);
                      setNoteBody("");
                    }}
                  >
                    {isNoteOpen ? "Cancel note" : "Add draft note"}
                  </button>
                </div>

                {isNoteOpen && (
                  <form
                    className="deal-note-form"
                    onSubmit={(event) => void handleAddNote(event, deal.id)}
                  >
                    <label>
                      <span>Type</span>
                      <select
                        value={noteType}
                        onChange={(event) => setNoteType(event.target.value)}
                      >
                        {NOTE_TYPES.map(([value, label]) => (
                          <option key={value} value={value}>
                            {label}
                          </option>
                        ))}
                      </select>
                    </label>
                    <label className="deal-note-body">
                      <span>Note or draft message</span>
                      <input
                        type="text"
                        required
                        value={noteBody}
                        placeholder="Record internal note or draft outreach..."
                        onChange={(event) => setNoteBody(event.target.value)}
                      />
                    </label>
                    <button
                      type="submit"
                      className="button primary"
                      disabled={busyDealId === deal.id}
                    >
                      Save draft
                    </button>
                  </form>
                )}
              </li>
            );
          })}
        </ul>
      ) : (
        <p className="mc-empty">No deals match the current stage filter.</p>
      )}
    </section>
  );
}

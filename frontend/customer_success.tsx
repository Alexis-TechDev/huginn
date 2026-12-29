import { useCallback, useEffect, useState, type FormEvent } from "react";

type RenewalItem = {
  id: number;
  deal_id: number;
  owner_user_id: number;
  currency: string;
  contract_value_minor: number;
  health_score: number;
  renewal_date: string;
  status: string;
  decided_at: string | null;
};

type ExpansionSignalItem = {
  id: number;
  renewal_id: number | null;
  opportunity_id: number | null;
  signal_type: string;
  title: string;
  prospect_name: string | null;
  prospect_company: string | null;
  location_text: string | null;
  signal_text: string;
  estimated_value_minor: number;
  status: string;
};

type VoiceCallLogItem = {
  id: number;
  deal_id: number | null;
  renewal_id: number | null;
  direction: string;
  consent_recorded: boolean;
  autonomy_level_snapshot: string;
  duration_seconds: number;
  disposition: string;
  transcript_summary: string;
  created_at: string;
};

type WonDealItem = {
  id: number;
  title: string;
  currency: string;
  value_minor: number;
  stage: string;
};

type SuccessTab = "renewals" | "signals" | "voice";

export type CustomerSuccessProps = {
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
  if (!iso) return "—";
  const parsed = new Date(iso);
  if (Number.isNaN(parsed.getTime())) return iso;
  return parsed.toLocaleString("en-US", {
    month: "short",
    day: "numeric",
    hour: "2-digit",
    minute: "2-digit",
  });
}

function renewalStatusClass(status: string): string {
  if (status === "renewed") return "badge billing-status-ok";
  if (status === "at_risk") return "badge billing-status-warn";
  if (status === "churned") return "badge status-danger";
  return "badge status-info";
}

function signalStatusClass(status: string): string {
  if (status === "converted") return "badge billing-status-ok";
  if (status === "dismissed") return "badge status-danger";
  return "badge status-info";
}

function defaultRenewalDate(): string {
  const d = new Date(Date.now() + 365 * 24 * 60 * 60 * 1000);
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
}

export function CustomerSuccessPanel({
  accountSlug,
  workspaceKey,
  csrfToken,
}: CustomerSuccessProps) {
  const [renewals, setRenewals] = useState<RenewalItem[] | null>(null);
  const [signals, setSignals] = useState<ExpansionSignalItem[] | null>(null);
  const [voiceLogs, setVoiceLogs] = useState<VoiceCallLogItem[] | null>(null);
  const [wonDeals, setWonDeals] = useState<WonDealItem[]>([]);
  const [activeTab, setActiveTab] = useState<SuccessTab>("renewals");
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [actionError, setActionError] = useState<string | null>(null);
  const [statusNotice, setStatusNotice] = useState<string | null>(null);

  // Create renewal form
  const [showRenewalForm, setShowRenewalForm] = useState(false);
  const [renDealId, setRenDealId] = useState("");
  const [renDate, setRenDate] = useState(defaultRenewalDate);
  const [renValueNgn, setRenValueNgn] = useState("500000");
  const [renHealth, setRenHealth] = useState("75");

  // Create expansion signal form
  const [showSignalForm, setShowSignalForm] = useState(false);
  const [sigType, setSigType] = useState("upsell");
  const [sigTitle, setSigTitle] = useState("");
  const [sigValueNgn, setSigValueNgn] = useState("250000");
  const [sigRenewalId, setSigRenewalId] = useState("");
  const [sigProspectName, setSigProspectName] = useState("");
  const [sigProspectCompany, setSigProspectCompany] = useState("");
  const [sigLocation, setSigLocation] = useState("");
  const [sigText, setSigText] = useState("");

  // Record voice call log form
  const [showVoiceForm, setShowVoiceForm] = useState(false);
  const [voiceDirection, setVoiceDirection] = useState("inbound");
  const [voiceDisposition, setVoiceDisposition] = useState("completed");
  const [voiceDuration, setVoiceDuration] = useState("180");
  const [voiceConsent, setVoiceConsent] = useState(true);
  const [voiceRenewalId, setVoiceRenewalId] = useState("");
  const [voiceSummary, setVoiceSummary] = useState("");

  const basePath = `/api/v1/revenue_os/accounts/${encodeURIComponent(
    accountSlug,
  )}/workspaces/${encodeURIComponent(workspaceKey)}`;

  const loadSuccess = useCallback(
    async (signal?: AbortSignal) => {
      try {
        const opts: RequestInit = {
          credentials: "same-origin",
          headers: { Accept: "application/json" },
          signal,
        };
        const [renRes, sigRes, voiceRes, wonRes] = await Promise.all([
          fetch(`${basePath}/renewals`, opts),
          fetch(`${basePath}/expansion_signals`, opts),
          fetch(`${basePath}/voice_call_logs`, opts),
          fetch(`${basePath}/deals?stage=won`, opts),
        ]);

        if (!renRes.ok || !sigRes.ok || !voiceRes.ok) {
          setRenewals(null);
          setSignals(null);
          setVoiceLogs(null);
          return;
        }

        const renJson = (await renRes.json()) as { renewals?: RenewalItem[] };
        const sigJson = (await sigRes.json()) as {
          expansion_signals?: ExpansionSignalItem[];
        };
        const voiceJson = (await voiceRes.json()) as {
          voice_call_logs?: VoiceCallLogItem[];
        };

        if (
          !Array.isArray(renJson?.renewals) ||
          !Array.isArray(sigJson?.expansion_signals) ||
          !Array.isArray(voiceJson?.voice_call_logs)
        ) {
          setRenewals(null);
          setSignals(null);
          setVoiceLogs(null);
          return;
        }

        setRenewals(renJson.renewals);
        setSignals(sigJson.expansion_signals);
        setVoiceLogs(voiceJson.voice_call_logs);
        if (wonRes.ok) {
          try {
            const wonJson = (await wonRes.json()) as { deals?: WonDealItem[] };
            if (Array.isArray(wonJson?.deals)) {
              setWonDeals(wonJson.deals);
            }
          } catch {
            // Optional won-deal selector; ignore parse errors
          }
        }
      } catch {
        setRenewals(null);
        setSignals(null);
        setVoiceLogs(null);
      }
    },
    [basePath],
  );

  useEffect(() => {
    const controller = new AbortController();
    setActionError(null);
    void loadSuccess(controller.signal);
    return () => controller.abort();
  }, [loadSuccess]);

  async function mutateAction(
    key: string,
    method: "POST" | "PATCH",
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
        method,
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

      await loadSuccess();
      return true;
    } catch {
      setActionError("Network error while updating customer success record.");
      return false;
    } finally {
      setBusyKey(null);
    }
  }

  async function handleCreateRenewal(event: FormEvent) {
    event.preventDefault();
    const selectedDealId = Number.parseInt(
      renDealId || String(wonDeals[0]?.id ?? ""),
      10,
    );
    const valueMinor = Math.max(
      0,
      Math.round((Number.parseFloat(renValueNgn) || 0) * 100),
    );
    const health = Math.min(
      100,
      Math.max(0, Number.parseInt(renHealth, 10) || 75),
    );
    const ok = await mutateAction("renewal:create", "POST", "/renewals", {
      deal_id: selectedDealId,
      renewal_date: renDate,
      currency: "NGN",
      contract_value_minor: valueMinor,
      health_score: health,
    });
    if (ok) {
      setShowRenewalForm(false);
      setStatusNotice("Customer renewal tracked.");
    }
  }

  async function handleCreateSignal(event: FormEvent) {
    event.preventDefault();
    const estimatedMinor = Math.max(
      0,
      Math.round((Number.parseFloat(sigValueNgn) || 0) * 100),
    );
    const payload: Record<string, unknown> = {
      signal_type: sigType,
      title: sigTitle.trim(),
      signal_text: sigText.trim(),
      estimated_value_minor: estimatedMinor,
    };
    if (sigRenewalId) payload.renewal_id = Number.parseInt(sigRenewalId, 10);
    if (sigProspectName.trim()) payload.prospect_name = sigProspectName.trim();
    if (sigProspectCompany.trim()) {
      payload.prospect_company = sigProspectCompany.trim();
    }
    if (sigLocation.trim()) payload.location_text = sigLocation.trim();

    const ok = await mutateAction(
      "signal:create",
      "POST",
      "/expansion_signals",
      payload,
    );
    if (ok) {
      setSigTitle("");
      setSigText("");
      setSigProspectName("");
      setSigProspectCompany("");
      setSigLocation("");
      setSigRenewalId("");
      setShowSignalForm(false);
      setStatusNotice("Expansion signal logged.");
    }
  }

  async function handleRecordVoiceCall(event: FormEvent) {
    event.preventDefault();
    if (voiceDirection === "outbound_authorized" && !voiceConsent) {
      setActionError(
        "Explicit participant consent must be recorded for outbound authorized voice calls.",
      );
      return;
    }
    const payload: Record<string, unknown> = {
      direction: voiceDirection,
      disposition: voiceDisposition,
      duration_seconds: Math.max(0, Number.parseInt(voiceDuration, 10) || 0),
      consent_recorded: voiceConsent,
      transcript_summary: voiceSummary.trim(),
    };
    if (voiceRenewalId) {
      payload.renewal_id = Number.parseInt(voiceRenewalId, 10);
    }
    const ok = await mutateAction(
      "voice:create",
      "POST",
      "/voice_call_logs",
      payload,
    );
    if (ok) {
      setVoiceSummary("");
      setVoiceRenewalId("");
      setShowVoiceForm(false);
      setStatusNotice("Append-only voice call log recorded.");
    }
  }

  if (!renewals || !signals || !voiceLogs) return null;

  return (
    <section
      className="panel radar-panel"
      aria-label="Customer Success and Voice AI"
    >
      <div className="radar-head">
        <h2>Customer Success &amp; Voice AI</h2>
        <div
          className="suite-tabs"
          role="tablist"
          aria-label="Customer success sections"
        >
          <button
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={activeTab === "renewals"}
            onClick={() => setActiveTab("renewals")}
          >
            Renewals <span className="tabular-nums">({renewals.length})</span>
          </button>
          <button
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={activeTab === "signals"}
            onClick={() => setActiveTab("signals")}
          >
            Expansion Signals{" "}
            <span className="tabular-nums">({signals.length})</span>
          </button>
          <button
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={activeTab === "voice"}
            onClick={() => setActiveTab("voice")}
          >
            Voice Call Logs{" "}
            <span className="tabular-nums">({voiceLogs.length})</span>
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

      {activeTab === "renewals" && (
        <div className="ri-section">
          <div className="mc-actions">
            <button
              type="button"
              className="button primary"
              onClick={() => setShowRenewalForm((prev) => !prev)}
            >
              {showRenewalForm ? "Cancel" : "+ New Renewal"}
            </button>
          </div>
          {showRenewalForm &&
            (wonDeals.length === 0 ? (
              <p className="mc-meta">
                Close a deal as Won in Sales Pipeline first before tracking a
                customer renewal.
              </p>
            ) : (
              <form className="inline-form" onSubmit={handleCreateRenewal}>
                <div className="inline-form-grid">
                  <label className="deal-stage-control">
                    <span>Won Deal</span>
                    <select
                      value={renDealId || String(wonDeals[0]?.id ?? "")}
                      onChange={(e) => setRenDealId(e.target.value)}
                    >
                      {wonDeals.map((deal) => (
                        <option key={deal.id} value={deal.id}>
                          {deal.title} (
                          {formatMoneyMinor(deal.value_minor, deal.currency)})
                        </option>
                      ))}
                    </select>
                  </label>
                  <label className="deal-stage-control">
                    <span>Renewal Date</span>
                    <input
                      type="date"
                      required
                      value={renDate}
                      onChange={(e) => setRenDate(e.target.value)}
                    />
                  </label>
                  <label className="deal-stage-control">
                    <span>Contract Value (NGN)</span>
                    <input
                      type="number"
                      min="0"
                      step="1000"
                      required
                      value={renValueNgn}
                      onChange={(e) => setRenValueNgn(e.target.value)}
                    />
                  </label>
                  <label className="deal-stage-control">
                    <span>Health Score (0–100)</span>
                    <input
                      type="number"
                      min="0"
                      max="100"
                      required
                      value={renHealth}
                      onChange={(e) => setRenHealth(e.target.value)}
                    />
                  </label>
                </div>
                <div className="inline-form-actions">
                  <button
                    type="submit"
                    className="button primary"
                    disabled={busyKey === "renewal:create"}
                  >
                    {busyKey === "renewal:create"
                      ? "Saving..."
                      : "Track Renewal"}
                  </button>
                </div>
              </form>
            ))}
          {renewals.length > 0 ? (
            <ul className="mc-list">
              {renewals.slice(0, 12).map((ren) => {
                const isBusy = busyKey?.startsWith(`renewal:${ren.id}:`);
                const isOpen =
                  ren.status === "active" || ren.status === "at_risk";
                return (
                  <li key={ren.id} className="mc-task">
                    <div className="mc-task-top">
                      <div>
                        <span className="mc-row-title tabular-nums">
                          {formatMoneyMinor(
                            ren.contract_value_minor,
                            ren.currency,
                          )}
                        </span>
                        <span className="mc-meta">
                          Health{" "}
                          <span className="tabular-nums">
                            {ren.health_score}/100
                          </span>{" "}
                          · Renewal{" "}
                          <span className="tabular-nums">
                            {ren.renewal_date}
                          </span>
                        </span>
                      </div>
                      <span className={renewalStatusClass(ren.status)}>
                        {ren.status.replace("_", " ")}
                      </span>
                    </div>
                    {isOpen && (
                      <div className="mc-actions">
                        <button
                          type="button"
                          className="button primary"
                          disabled={Boolean(isBusy)}
                          onClick={() =>
                            void mutateAction(
                              `renewal:${ren.id}:renewed`,
                              "PATCH",
                              `/renewals/${ren.id}/status`,
                              { status: "renewed" },
                            )
                          }
                        >
                          Mark Renewed
                        </button>
                        {ren.status !== "at_risk" && (
                          <button
                            type="button"
                            className="button"
                            disabled={Boolean(isBusy)}
                            onClick={() =>
                              void mutateAction(
                                `renewal:${ren.id}:at_risk`,
                                "PATCH",
                                `/renewals/${ren.id}/status`,
                                { status: "at_risk" },
                              )
                            }
                          >
                            Flag At Risk
                          </button>
                        )}
                        <button
                          type="button"
                          className="button"
                          disabled={Boolean(isBusy)}
                          onClick={() =>
                            void mutateAction(
                              `renewal:${ren.id}:churned`,
                              "PATCH",
                              `/renewals/${ren.id}/status`,
                              { status: "churned" },
                            )
                          }
                        >
                          Mark Churned
                        </button>
                      </div>
                    )}
                  </li>
                );
              })}
            </ul>
          ) : (
            <p className="mc-empty">No customer renewals tracked yet.</p>
          )}
        </div>
      )}

      {activeTab === "signals" && (
        <div className="ri-section">
          <div className="mc-actions">
            <button
              type="button"
              className="button primary"
              onClick={() => setShowSignalForm((prev) => !prev)}
            >
              {showSignalForm ? "Cancel" : "+ Log Expansion Signal"}
            </button>
          </div>
          {showSignalForm && (
            <form className="inline-form" onSubmit={handleCreateSignal}>
              <div className="inline-form-grid">
                <label className="deal-stage-control">
                  <span>Signal Type</span>
                  <select
                    value={sigType}
                    onChange={(e) => setSigType(e.target.value)}
                  >
                    <option value="upsell">Upsell</option>
                    <option value="referral">Referral</option>
                    <option value="cross_sell">Cross-Sell</option>
                  </select>
                </label>
                <label className="deal-stage-control">
                  <span>Title</span>
                  <input
                    type="text"
                    required
                    value={sigTitle}
                    onChange={(e) => setSigTitle(e.target.value)}
                    placeholder="Second Branch Rollout"
                  />
                </label>
                <label className="deal-stage-control">
                  <span>Estimated Value (NGN)</span>
                  <input
                    type="number"
                    min="0"
                    step="1000"
                    required
                    value={sigValueNgn}
                    onChange={(e) => setSigValueNgn(e.target.value)}
                  />
                </label>
                <label className="deal-stage-control">
                  <span>Linked Renewal (Optional)</span>
                  <select
                    value={sigRenewalId}
                    onChange={(e) => setSigRenewalId(e.target.value)}
                  >
                    <option value="">None</option>
                    {renewals.map((ren) => (
                      <option key={ren.id} value={ren.id}>
                        Renewal #{ren.id} ({ren.renewal_date})
                      </option>
                    ))}
                  </select>
                </label>
                <label className="deal-stage-control">
                  <span>Prospect Name (Optional)</span>
                  <input
                    type="text"
                    value={sigProspectName}
                    onChange={(e) => setSigProspectName(e.target.value)}
                    placeholder="Ngozi Eze"
                  />
                </label>
                <label className="deal-stage-control">
                  <span>Company (Optional)</span>
                  <input
                    type="text"
                    value={sigProspectCompany}
                    onChange={(e) => setSigProspectCompany(e.target.value)}
                    placeholder="Zenith Solar Group"
                  />
                </label>
                <label className="deal-stage-control">
                  <span>Location (Optional)</span>
                  <input
                    type="text"
                    value={sigLocation}
                    onChange={(e) => setSigLocation(e.target.value)}
                    placeholder="Abuja, Nigeria"
                  />
                </label>
              </div>
              <label className="deal-stage-control">
                <span>Signal Notes</span>
                <textarea
                  rows={2}
                  required
                  value={sigText}
                  onChange={(e) => setSigText(e.target.value)}
                  placeholder="Client requested expansion pricing for 3 regional offices."
                />
              </label>
              <div className="inline-form-actions">
                <button
                  type="submit"
                  className="button primary"
                  disabled={busyKey === "signal:create"}
                >
                  {busyKey === "signal:create" ? "Logging..." : "Log Signal"}
                </button>
              </div>
            </form>
          )}
          {signals.length > 0 ? (
            <ul className="mc-list">
              {signals.slice(0, 12).map((sig) => {
                const isBusy = busyKey?.startsWith(`signal:${sig.id}:`);
                const prospectParts = [
                  sig.prospect_name,
                  sig.prospect_company,
                  sig.location_text,
                ].filter(Boolean);
                return (
                  <li key={sig.id} className="mc-task">
                    <div className="mc-task-top">
                      <div>
                        <span className="mc-row-title">{sig.title}</span>
                        <span className="mc-meta">
                          {sig.signal_type.replace("_", " ")}
                          {prospectParts.length > 0
                            ? ` · ${prospectParts.join(" · ")}`
                            : ""}
                        </span>
                      </div>
                      <div className="radar-badges">
                        <span className="badge account-role-badge tabular-nums">
                          {formatMoneyMinor(sig.estimated_value_minor, "NGN")}
                        </span>
                        <span className={signalStatusClass(sig.status)}>
                          {sig.status}
                        </span>
                      </div>
                    </div>
                    {sig.status === "open" && (
                      <div className="mc-actions">
                        <button
                          type="button"
                          className="button primary"
                          disabled={Boolean(isBusy)}
                          onClick={() =>
                            void mutateAction(
                              `signal:${sig.id}:convert`,
                              "POST",
                              `/expansion_signals/${sig.id}/convert`,
                            )
                          }
                        >
                          Convert to Opportunity
                        </button>
                        <button
                          type="button"
                          className="button"
                          disabled={Boolean(isBusy)}
                          onClick={() =>
                            void mutateAction(
                              `signal:${sig.id}:dismiss`,
                              "POST",
                              `/expansion_signals/${sig.id}/dismiss`,
                            )
                          }
                        >
                          Dismiss
                        </button>
                      </div>
                    )}
                  </li>
                );
              })}
            </ul>
          ) : (
            <p className="mc-empty">No expansion signals logged yet.</p>
          )}
        </div>
      )}

      {activeTab === "voice" && (
        <div className="ri-section">
          <div className="mc-actions">
            <button
              type="button"
              className="button primary"
              onClick={() => setShowVoiceForm((prev) => !prev)}
            >
              {showVoiceForm ? "Cancel" : "+ Record Voice Call"}
            </button>
          </div>
          {showVoiceForm && (
            <form className="inline-form" onSubmit={handleRecordVoiceCall}>
              <div className="inline-form-grid">
                <label className="deal-stage-control">
                  <span>Direction</span>
                  <select
                    value={voiceDirection}
                    onChange={(e) => setVoiceDirection(e.target.value)}
                  >
                    <option value="inbound">Inbound</option>
                    <option value="outbound_authorized">
                      Outbound Authorized
                    </option>
                  </select>
                </label>
                <label className="deal-stage-control">
                  <span>Disposition</span>
                  <select
                    value={voiceDisposition}
                    onChange={(e) => setVoiceDisposition(e.target.value)}
                  >
                    <option value="completed">Completed</option>
                    <option value="follow_up_needed">Follow-Up Needed</option>
                    <option value="escalated_human">Escalated to Human</option>
                    <option value="declined">Declined</option>
                    <option value="no_answer">No Answer</option>
                  </select>
                </label>
                <label className="deal-stage-control">
                  <span>Duration (Seconds)</span>
                  <input
                    type="number"
                    min="0"
                    required
                    value={voiceDuration}
                    onChange={(e) => setVoiceDuration(e.target.value)}
                  />
                </label>
                <label className="deal-stage-control">
                  <span>Linked Renewal (Optional)</span>
                  <select
                    value={voiceRenewalId}
                    onChange={(e) => setVoiceRenewalId(e.target.value)}
                  >
                    <option value="">None</option>
                    {renewals.map((ren) => (
                      <option key={ren.id} value={ren.id}>
                        Renewal #{ren.id} ({ren.renewal_date})
                      </option>
                    ))}
                  </select>
                </label>
              </div>
              <label className="eco-checkbox">
                <input
                  type="checkbox"
                  checked={voiceConsent}
                  onChange={(e) => setVoiceConsent(e.target.checked)}
                />
                <span>
                  Explicit participant consent recorded (required for outbound
                  authorized calls)
                </span>
              </label>
              <label className="deal-stage-control">
                <span>Transcript Summary</span>
                <textarea
                  rows={2}
                  required
                  value={voiceSummary}
                  onChange={(e) => setVoiceSummary(e.target.value)}
                  placeholder="Reviewed renewal timeline and confirmed next week's executive check-in."
                />
              </label>
              <div className="inline-form-actions">
                <button
                  type="submit"
                  className="button primary"
                  disabled={busyKey === "voice:create"}
                >
                  {busyKey === "voice:create"
                    ? "Recording..."
                    : "Record Call Log"}
                </button>
              </div>
            </form>
          )}
          {voiceLogs.length > 0 ? (
            <ul className="mc-list">
              {voiceLogs.slice(0, 12).map((log) => (
                <li key={log.id} className="mc-task">
                  <div className="mc-task-top">
                    <div>
                      <span className="mc-row-title">
                        {log.direction.replace("_", " ")} ·{" "}
                        {log.disposition.replace("_", " ")}
                      </span>
                      <span className="mc-meta">
                        Autonomy{" "}
                        <span className="tabular-nums">
                          {log.autonomy_level_snapshot}
                        </span>{" "}
                        ·{" "}
                        <span className="tabular-nums">
                          {log.duration_seconds}s
                        </span>{" "}
                        · {formatDateTime(log.created_at)}
                      </span>
                    </div>
                    <span
                      className={
                        log.consent_recorded
                          ? "badge billing-status-ok"
                          : "badge account-role-badge"
                      }
                    >
                      {log.consent_recorded
                        ? "Consented"
                        : "Inbound / Unrecorded"}
                    </span>
                  </div>
                  <p className="mc-task-summary">{log.transcript_summary}</p>
                </li>
              ))}
            </ul>
          ) : (
            <p className="mc-empty">No voice AI call logs recorded yet.</p>
          )}
        </div>
      )}
    </section>
  );
}

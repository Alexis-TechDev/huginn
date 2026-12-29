import { useCallback, useEffect, useState } from "react";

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

export function CustomerSuccessPanel({
  accountSlug,
  workspaceKey,
  csrfToken,
}: CustomerSuccessProps) {
  const [renewals, setRenewals] = useState<RenewalItem[] | null>(null);
  const [signals, setSignals] = useState<ExpansionSignalItem[] | null>(null);
  const [voiceLogs, setVoiceLogs] = useState<VoiceCallLogItem[] | null>(null);
  const [activeTab, setActiveTab] = useState<SuccessTab>("renewals");
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [actionError, setActionError] = useState<string | null>(null);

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
        const [renRes, sigRes, voiceRes] = await Promise.all([
          fetch(`${basePath}/renewals`, opts),
          fetch(`${basePath}/expansion_signals`, opts),
          fetch(`${basePath}/voice_call_logs`, opts),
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
        return;
      }

      await loadSuccess();
    } catch {
      setActionError("Network error while updating customer success record.");
    } finally {
      setBusyKey(null);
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

      {activeTab === "renewals" &&
        (renewals.length > 0 ? (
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
                        <span className="tabular-nums">{ren.renewal_date}</span>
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
        ))}

      {activeTab === "signals" &&
        (signals.length > 0 ? (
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
        ))}

      {activeTab === "voice" &&
        (voiceLogs.length > 0 ? (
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
        ))}
    </section>
  );
}

import { useCallback, useEffect, useState } from "react";

type OfferingItem = {
  id: number;
  sku_code: string;
  name: string;
  category: string;
  currency: string;
  unit_price_minor: number;
  active: boolean;
};

type AppointmentItem = {
  id: number;
  deal_id: number | null;
  title: string;
  appointment_type: string;
  scheduled_at: string | null;
  duration_minutes: number;
  location_or_link: string | null;
  status: string;
};

type ProposalItem = {
  id: number;
  deal_id: number;
  title: string;
  currency: string;
  total_minor: number;
  status: string;
  valid_until: string | null;
};

type SuiteTab = "offerings" | "appointments" | "proposals";

export type ConversionSuiteProps = {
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

function appointmentStatusClass(status: string): string {
  if (status === "completed") return "badge billing-status-ok";
  if (status === "scheduled") return "badge status-info";
  return "badge status-danger";
}

function proposalStatusClass(status: string): string {
  if (status === "accepted") return "badge billing-status-ok";
  if (status === "ready") return "badge billing-status-warn";
  if (status === "draft") return "badge status-info";
  return "badge status-danger";
}

export function ConversionSuitePanel({
  accountSlug,
  workspaceKey,
  csrfToken,
}: ConversionSuiteProps) {
  const [offerings, setOfferings] = useState<OfferingItem[] | null>(null);
  const [appointments, setAppointments] = useState<AppointmentItem[] | null>(
    null,
  );
  const [proposals, setProposals] = useState<ProposalItem[] | null>(null);
  const [activeTab, setActiveTab] = useState<SuiteTab>("offerings");
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [actionError, setActionError] = useState<string | null>(null);

  const basePath = `/api/v1/revenue_os/accounts/${encodeURIComponent(
    accountSlug,
  )}/workspaces/${encodeURIComponent(workspaceKey)}`;

  const loadSuite = useCallback(
    async (signal?: AbortSignal) => {
      try {
        const opts: RequestInit = {
          credentials: "same-origin",
          headers: { Accept: "application/json" },
          signal,
        };
        const [offRes, apptRes, propRes] = await Promise.all([
          fetch(`${basePath}/offerings`, opts),
          fetch(`${basePath}/appointments`, opts),
          fetch(`${basePath}/proposals`, opts),
        ]);

        if (!offRes.ok || !apptRes.ok || !propRes.ok) {
          setOfferings(null);
          setAppointments(null);
          setProposals(null);
          return;
        }

        const offJson = (await offRes.json()) as { offerings?: OfferingItem[] };
        const apptJson = (await apptRes.json()) as {
          appointments?: AppointmentItem[];
        };
        const propJson = (await propRes.json()) as {
          proposals?: ProposalItem[];
        };

        if (
          !Array.isArray(offJson?.offerings) ||
          !Array.isArray(apptJson?.appointments) ||
          !Array.isArray(propJson?.proposals)
        ) {
          setOfferings(null);
          setAppointments(null);
          setProposals(null);
          return;
        }

        setOfferings(offJson.offerings);
        setAppointments(apptJson.appointments);
        setProposals(propJson.proposals);
      } catch {
        setOfferings(null);
        setAppointments(null);
        setProposals(null);
      }
    },
    [basePath],
  );

  useEffect(() => {
    const controller = new AbortController();
    setActionError(null);
    void loadSuite(controller.signal);
    return () => controller.abort();
  }, [loadSuite]);

  async function handleStatusPatch(
    resource: "appointments" | "proposals",
    id: number,
    status: string,
  ) {
    const key = `${resource}:${id}`;
    setBusyKey(key);
    setActionError(null);
    try {
      const headers: Record<string, string> = {
        "Content-Type": "application/json",
        Accept: "application/json",
      };
      if (csrfToken) headers["X-CSRF-Token"] = csrfToken;

      const res = await fetch(`${basePath}/${resource}/${id}/status`, {
        method: "PATCH",
        credentials: "same-origin",
        headers,
        body: JSON.stringify({ status }),
      });

      if (!res.ok) {
        let message = `Unable to update status (HTTP ${res.status}).`;
        try {
          const errJson = (await res.json()) as { message?: string };
          if (errJson?.message) message = errJson.message;
        } catch {
          // Keep default error message
        }
        setActionError(message);
        return;
      }

      await loadSuite();
    } catch {
      setActionError("Network error while updating conversion item.");
    } finally {
      setBusyKey(null);
    }
  }

  if (!offerings || !appointments || !proposals) return null;

  return (
    <section
      className="panel radar-panel"
      aria-label="Offerings, Appointments, and Proposals"
    >
      <div className="radar-head">
        <h2>Conversion Suite</h2>
        <div
          className="suite-tabs"
          role="tablist"
          aria-label="Conversion suite sections"
        >
          <button
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={activeTab === "offerings"}
            onClick={() => setActiveTab("offerings")}
          >
            Offerings <span className="tabular-nums">({offerings.length})</span>
          </button>
          <button
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={activeTab === "appointments"}
            onClick={() => setActiveTab("appointments")}
          >
            Appointments{" "}
            <span className="tabular-nums">({appointments.length})</span>
          </button>
          <button
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={activeTab === "proposals"}
            onClick={() => setActiveTab("proposals")}
          >
            Proposals <span className="tabular-nums">({proposals.length})</span>
          </button>
        </div>
      </div>

      {actionError && (
        <p className="mc-error" role="alert">
          {actionError}
        </p>
      )}

      {activeTab === "offerings" &&
        (offerings.length > 0 ? (
          <ul className="mc-list">
            {offerings.slice(0, 12).map((item) => (
              <li key={item.id} className="mc-task">
                <div className="mc-task-top">
                  <div>
                    <span className="mc-row-title">{item.name}</span>
                    <span className="mc-meta tabular-nums">
                      {item.sku_code} · {item.category}
                    </span>
                  </div>
                  <div className="radar-badges">
                    <span className="badge account-role-badge tabular-nums">
                      {formatMoneyMinor(item.unit_price_minor, item.currency)}
                    </span>
                    <span
                      className={
                        item.active
                          ? "badge billing-status-ok"
                          : "badge status-danger"
                      }
                    >
                      {item.active ? "active" : "inactive"}
                    </span>
                  </div>
                </div>
              </li>
            ))}
          </ul>
        ) : (
          <p className="mc-empty">No offerings in this workspace catalogue.</p>
        ))}

      {activeTab === "appointments" &&
        (appointments.length > 0 ? (
          <ul className="mc-list">
            {appointments.slice(0, 12).map((appt) => {
              const isBusy = busyKey === `appointments:${appt.id}`;
              return (
                <li key={appt.id} className="mc-task">
                  <div className="mc-task-top">
                    <div>
                      <span className="mc-row-title">{appt.title}</span>
                      <span className="mc-meta">
                        {appt.appointment_type.replace("_", " ")} ·{" "}
                        <span className="tabular-nums">
                          {formatDateTime(appt.scheduled_at)} (
                          {appt.duration_minutes}m)
                        </span>
                        {appt.location_or_link
                          ? ` · ${appt.location_or_link}`
                          : ""}
                      </span>
                    </div>
                    <span className={appointmentStatusClass(appt.status)}>
                      {appt.status.replace("_", " ")}
                    </span>
                  </div>
                  {appt.status === "scheduled" && (
                    <div className="mc-actions">
                      <button
                        type="button"
                        className="button primary"
                        disabled={isBusy}
                        onClick={() =>
                          void handleStatusPatch(
                            "appointments",
                            appt.id,
                            "completed",
                          )
                        }
                      >
                        Complete
                      </button>
                      <button
                        type="button"
                        className="button"
                        disabled={isBusy}
                        onClick={() =>
                          void handleStatusPatch(
                            "appointments",
                            appt.id,
                            "cancelled",
                          )
                        }
                      >
                        Cancel
                      </button>
                    </div>
                  )}
                </li>
              );
            })}
          </ul>
        ) : (
          <p className="mc-empty">
            No appointments scheduled for this workspace.
          </p>
        ))}

      {activeTab === "proposals" &&
        (proposals.length > 0 ? (
          <ul className="mc-list">
            {proposals.slice(0, 12).map((prop) => {
              const isBusy = busyKey === `proposals:${prop.id}`;
              const isOpen = prop.status === "draft" || prop.status === "ready";
              return (
                <li key={prop.id} className="mc-task">
                  <div className="mc-task-top">
                    <div>
                      <span className="mc-row-title">{prop.title}</span>
                      <span className="mc-meta">
                        Valid until:{" "}
                        <span className="tabular-nums">
                          {prop.valid_until
                            ? formatDateTime(prop.valid_until)
                            : "Open"}
                        </span>
                      </span>
                    </div>
                    <div className="radar-badges">
                      <span className="badge account-role-badge tabular-nums">
                        {formatMoneyMinor(prop.total_minor, prop.currency)}
                      </span>
                      <span className={proposalStatusClass(prop.status)}>
                        {prop.status}
                      </span>
                    </div>
                  </div>
                  {isOpen && (
                    <div className="mc-actions">
                      <button
                        type="button"
                        className="button primary"
                        disabled={isBusy}
                        onClick={() =>
                          void handleStatusPatch(
                            "proposals",
                            prop.id,
                            "accepted",
                          )
                        }
                      >
                        Accept
                      </button>
                      <button
                        type="button"
                        className="button"
                        disabled={isBusy}
                        onClick={() =>
                          void handleStatusPatch(
                            "proposals",
                            prop.id,
                            "declined",
                          )
                        }
                      >
                        Decline
                      </button>
                    </div>
                  )}
                </li>
              );
            })}
          </ul>
        ) : (
          <p className="mc-empty">No proposals drafted for this workspace.</p>
        ))}
    </section>
  );
}

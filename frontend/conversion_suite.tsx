import { useCallback, useEffect, useState, type FormEvent } from "react";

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

type DealOption = {
  id: number;
  title: string;
  stage: string;
};

type SuiteTab = "offerings" | "appointments" | "proposals";

export type ConversionSuiteProps = {
  accountSlug: string;
  workspaceKey: string;
  csrfToken?: string;
};

const OFFERING_CATEGORIES = [
  "service",
  "product",
  "property",
  "retainer",
  "package",
] as const;

const APPOINTMENT_TYPES = [
  "inspection",
  "consultation",
  "demo",
  "follow_up",
] as const;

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
  const [deals, setDeals] = useState<DealOption[]>([]);
  const [activeTab, setActiveTab] = useState<SuiteTab>("offerings");
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [actionError, setActionError] = useState<string | null>(null);

  // Create form toggles
  const [showForm, setShowForm] = useState(false);

  // Offering form fields
  const [offSku, setOffSku] = useState("");
  const [offName, setOffName] = useState("");
  const [offCategory, setOffCategory] = useState<string>("service");
  const [offPriceNgn, setOffPriceNgn] = useState("100000");

  // Appointment form fields
  const [apptTitle, setApptTitle] = useState("");
  const [apptType, setApptType] = useState<string>("consultation");
  const [apptScheduledAt, setApptScheduledAt] = useState("");
  const [apptDuration, setApptDuration] = useState("30");
  const [apptLocation, setApptLocation] = useState("");
  const [apptDealId, setApptDealId] = useState("");

  // Proposal form fields
  const [propDealId, setPropDealId] = useState("");
  const [propTitle, setPropTitle] = useState("");
  const [propTotalNgn, setPropTotalNgn] = useState("250000");
  const [propValidUntil, setPropValidUntil] = useState("");
  const [propTerms, setPropTerms] = useState("");

  const basePath = `/api/v1/revenue_os/accounts/${encodeURIComponent(
    accountSlug,
  )}/workspaces/${encodeURIComponent(workspaceKey)}`;

  const jsonHeaders = useCallback(() => {
    const h: Record<string, string> = {
      "Content-Type": "application/json",
      Accept: "application/json",
    };
    if (csrfToken) h["X-CSRF-Token"] = csrfToken;
    return h;
  }, [csrfToken]);

  const loadSuite = useCallback(
    async (signal?: AbortSignal) => {
      try {
        const opts: RequestInit = {
          credentials: "same-origin",
          headers: { Accept: "application/json" },
          signal,
        };
        const [offRes, apptRes, propRes, dealsRes] = await Promise.all([
          fetch(`${basePath}/offerings`, opts),
          fetch(`${basePath}/appointments`, opts),
          fetch(`${basePath}/proposals`, opts),
          fetch(`${basePath}/deals`, opts),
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
        const dealsJson = dealsRes.ok
          ? ((await dealsRes.json()) as { deals?: DealOption[] })
          : { deals: [] };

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
        const dealList = Array.isArray(dealsJson?.deals) ? dealsJson.deals : [];
        setDeals(dealList);
        if (dealList.length > 0 && !propDealId) {
          setPropDealId(String(dealList[0].id));
        }
      } catch {
        setOfferings(null);
        setAppointments(null);
        setProposals(null);
      }
    },
    [basePath, propDealId],
  );

  useEffect(() => {
    const controller = new AbortController();
    setActionError(null);
    void loadSuite(controller.signal);
    return () => controller.abort();
  }, [loadSuite]);

  async function submitCreate(
    endpoint: string,
    payload: Record<string, unknown>,
    key: string,
    onSuccess: () => void,
  ) {
    setBusyKey(key);
    setActionError(null);
    try {
      const res = await fetch(`${basePath}/${endpoint}`, {
        method: "POST",
        credentials: "same-origin",
        headers: jsonHeaders(),
        body: JSON.stringify(payload),
      });
      if (!res.ok) {
        let message = `Unable to save ${endpoint} (HTTP ${res.status}).`;
        try {
          const errJson = (await res.json()) as { message?: string };
          if (errJson?.message) message = errJson.message;
        } catch {
          // Keep default error message
        }
        setActionError(message);
        return;
      }
      onSuccess();
      setShowForm(false);
      await loadSuite();
    } catch {
      setActionError(`Network error while saving ${endpoint}.`);
    } finally {
      setBusyKey(null);
    }
  }

  async function handleCreateOffering(event: FormEvent) {
    event.preventDefault();
    const unitMinor = Math.round(Number(offPriceNgn) * 100);
    await submitCreate(
      "offerings",
      {
        sku_code: offSku.trim(),
        name: offName.trim(),
        category: offCategory,
        currency: "NGN",
        unit_price_minor: Number.isFinite(unitMinor) ? unitMinor : 0,
        active: true,
      },
      "offering:new",
      () => {
        setOffSku("");
        setOffName("");
      },
    );
  }

  async function handleCreateAppointment(event: FormEvent) {
    event.preventDefault();
    const iso = apptScheduledAt ? new Date(apptScheduledAt).toISOString() : "";
    await submitCreate(
      "appointments",
      {
        title: apptTitle.trim(),
        appointment_type: apptType,
        scheduled_at: iso,
        duration_minutes: Number(apptDuration) || 30,
        location_or_link: apptLocation.trim() || undefined,
        deal_id: apptDealId ? Number(apptDealId) : undefined,
      },
      "appointment:new",
      () => {
        setApptTitle("");
        setApptLocation("");
      },
    );
  }

  async function handleCreateProposal(event: FormEvent) {
    event.preventDefault();
    if (!propDealId) return;
    const totalMinor = Math.round(Number(propTotalNgn) * 100);
    await submitCreate(
      "proposals",
      {
        deal_id: Number(propDealId),
        title: propTitle.trim(),
        currency: "NGN",
        total_minor: Number.isFinite(totalMinor) ? totalMinor : 0,
        valid_until: propValidUntil || undefined,
        terms_summary: propTerms.trim() || undefined,
        line_items: [
          {
            description: propTitle.trim(),
            quantity: 1,
            unit_price_minor: Number.isFinite(totalMinor) ? totalMinor : 0,
          },
        ],
      },
      "proposal:new",
      () => {
        setPropTitle("");
        setPropTerms("");
      },
    );
  }

  async function handleStatusPatch(
    resource: "appointments" | "proposals",
    id: number,
    status: string,
  ) {
    const key = `${resource}:${id}`;
    setBusyKey(key);
    setActionError(null);
    try {
      const res = await fetch(`${basePath}/${resource}/${id}/status`, {
        method: "PATCH",
        credentials: "same-origin",
        headers: jsonHeaders(),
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

  const newButtonLabel =
    activeTab === "offerings"
      ? "+ Add Offering"
      : activeTab === "appointments"
        ? "+ Book Appointment"
        : "+ Draft Proposal";

  return (
    <section
      className="panel radar-panel"
      aria-label="Offerings, Appointments, and Proposals"
    >
      <div className="radar-head">
        <h2>Conversion Suite</h2>
        <div className="radar-filter">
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
              onClick={() => {
                setActiveTab("offerings");
                setShowForm(false);
              }}
            >
              Offerings{" "}
              <span className="tabular-nums">({offerings.length})</span>
            </button>
            <button
              type="button"
              role="tab"
              className="button suite-tab"
              aria-selected={activeTab === "appointments"}
              onClick={() => {
                setActiveTab("appointments");
                setShowForm(false);
              }}
            >
              Appointments{" "}
              <span className="tabular-nums">({appointments.length})</span>
            </button>
            <button
              type="button"
              role="tab"
              className="button suite-tab"
              aria-selected={activeTab === "proposals"}
              onClick={() => {
                setActiveTab("proposals");
                setShowForm(false);
              }}
            >
              Proposals{" "}
              <span className="tabular-nums">({proposals.length})</span>
            </button>
          </div>
          <button
            type="button"
            className="button primary"
            onClick={() => setShowForm((v) => !v)}
          >
            {showForm ? "Cancel" : newButtonLabel}
          </button>
        </div>
      </div>

      {actionError && (
        <p className="mc-error" role="alert">
          {actionError}
        </p>
      )}

      {showForm && activeTab === "offerings" && (
        <form className="inline-form" onSubmit={handleCreateOffering}>
          <div className="inline-form-grid">
            <div className="sb-field">
              <label htmlFor="off-sku">SKU code</label>
              <input
                id="off-sku"
                type="text"
                required
                placeholder="SVC-001"
                value={offSku}
                onChange={(e) => setOffSku(e.target.value)}
              />
            </div>
            <div className="sb-field">
              <label htmlFor="off-name">Offering name</label>
              <input
                id="off-name"
                type="text"
                required
                placeholder="Executive Growth Retainer"
                value={offName}
                onChange={(e) => setOffName(e.target.value)}
              />
            </div>
            <div className="sb-field">
              <label htmlFor="off-cat">Category</label>
              <select
                id="off-cat"
                value={offCategory}
                onChange={(e) => setOffCategory(e.target.value)}
              >
                {OFFERING_CATEGORIES.map((c) => (
                  <option key={c} value={c}>
                    {c}
                  </option>
                ))}
              </select>
            </div>
            <div className="sb-field">
              <label htmlFor="off-price">Unit price (NGN)</label>
              <input
                id="off-price"
                type="number"
                min="0"
                step="0.01"
                required
                value={offPriceNgn}
                onChange={(e) => setOffPriceNgn(e.target.value)}
              />
            </div>
          </div>
          <div className="inline-form-actions">
            <button
              type="submit"
              className="button primary"
              disabled={busyKey === "offering:new"}
            >
              {busyKey === "offering:new" ? "Saving…" : "Save Offering"}
            </button>
          </div>
        </form>
      )}

      {showForm && activeTab === "appointments" && (
        <form className="inline-form" onSubmit={handleCreateAppointment}>
          <div className="inline-form-grid">
            <div className="sb-field">
              <label htmlFor="appt-title">Appointment title</label>
              <input
                id="appt-title"
                type="text"
                required
                placeholder="Discovery walkthrough"
                value={apptTitle}
                onChange={(e) => setApptTitle(e.target.value)}
              />
            </div>
            <div className="sb-field">
              <label htmlFor="appt-type">Type</label>
              <select
                id="appt-type"
                value={apptType}
                onChange={(e) => setApptType(e.target.value)}
              >
                {APPOINTMENT_TYPES.map((t) => (
                  <option key={t} value={t}>
                    {t.replace("_", " ")}
                  </option>
                ))}
              </select>
            </div>
            <div className="sb-field">
              <label htmlFor="appt-time">Scheduled date &amp; time</label>
              <input
                id="appt-time"
                type="datetime-local"
                required
                value={apptScheduledAt}
                onChange={(e) => setApptScheduledAt(e.target.value)}
              />
            </div>
            <div className="sb-field">
              <label htmlFor="appt-dur">Duration (minutes)</label>
              <input
                id="appt-dur"
                type="number"
                min="5"
                max="480"
                required
                value={apptDuration}
                onChange={(e) => setApptDuration(e.target.value)}
              />
            </div>
            <div className="sb-field">
              <label htmlFor="appt-loc">Location or meeting link</label>
              <input
                id="appt-loc"
                type="text"
                value={apptLocation}
                onChange={(e) => setApptLocation(e.target.value)}
              />
            </div>
            <div className="sb-field">
              <label htmlFor="appt-deal">Linked deal (optional)</label>
              <select
                id="appt-deal"
                value={apptDealId}
                onChange={(e) => setApptDealId(e.target.value)}
              >
                <option value="">None</option>
                {deals.map((d) => (
                  <option key={d.id} value={d.id}>
                    {d.title} ({d.stage})
                  </option>
                ))}
              </select>
            </div>
          </div>
          <div className="inline-form-actions">
            <button
              type="submit"
              className="button primary"
              disabled={busyKey === "appointment:new"}
            >
              {busyKey === "appointment:new" ? "Booking…" : "Book Appointment"}
            </button>
          </div>
        </form>
      )}

      {showForm && activeTab === "proposals" && (
        <form className="inline-form" onSubmit={handleCreateProposal}>
          {deals.length === 0 ? (
            <p className="mc-empty">
              Create or convert a deal in Sales Pipeline first to draft a
              proposal.
            </p>
          ) : (
            <>
              <div className="inline-form-grid">
                <div className="sb-field">
                  <label htmlFor="prop-deal">Linked deal</label>
                  <select
                    id="prop-deal"
                    required
                    value={propDealId}
                    onChange={(e) => setPropDealId(e.target.value)}
                  >
                    {deals.map((d) => (
                      <option key={d.id} value={d.id}>
                        {d.title} ({d.stage})
                      </option>
                    ))}
                  </select>
                </div>
                <div className="sb-field">
                  <label htmlFor="prop-title">Proposal title</label>
                  <input
                    id="prop-title"
                    type="text"
                    required
                    placeholder="Q1 Commercial Services Proposal"
                    value={propTitle}
                    onChange={(e) => setPropTitle(e.target.value)}
                  />
                </div>
                <div className="sb-field">
                  <label htmlFor="prop-total">Total value (NGN)</label>
                  <input
                    id="prop-total"
                    type="number"
                    min="0"
                    step="0.01"
                    required
                    value={propTotalNgn}
                    onChange={(e) => setPropTotalNgn(e.target.value)}
                  />
                </div>
                <div className="sb-field">
                  <label htmlFor="prop-valid">Valid until</label>
                  <input
                    id="prop-valid"
                    type="date"
                    value={propValidUntil}
                    onChange={(e) => setPropValidUntil(e.target.value)}
                  />
                </div>
              </div>
              <div className="sb-field">
                <label htmlFor="prop-terms">Terms summary</label>
                <textarea
                  id="prop-terms"
                  rows={2}
                  value={propTerms}
                  onChange={(e) => setPropTerms(e.target.value)}
                />
              </div>
              <div className="inline-form-actions">
                <button
                  type="submit"
                  className="button primary"
                  disabled={busyKey === "proposal:new"}
                >
                  {busyKey === "proposal:new" ? "Drafting…" : "Draft Proposal"}
                </button>
              </div>
            </>
          )}
        </form>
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

import { useEffect, useRef, useState, type FormEvent } from "react";
import { Card, Notice, Table } from "./components";
import {
  crmAccessFailure,
  crmError,
  crmRequest,
  parseCrm,
  type Board,
  type Detail,
  type Lead,
  type List,
  type Stage,
} from "./crm-request";

type Destination = "leads" | "pipeline" | "lead";
type Operation = "stage" | "note" | "followup";
type Props = {
  business: string;
  endpoint: string;
  crm: string;
  csrf?: string;
  timeoutMs?: string;
  page: Destination;
  id: string | null;
  signIn: string;
  onDenial: (reason: "expired" | "http_403") => void;
};
const display = (value: string) => value.replaceAll("_", " ");
const title = (lead: Lead) => lead.title || "Untitled lead";
function date(value: string | null) {
  if (!value) return "Unscheduled";
  const time = new Date(value);
  return Number.isNaN(time.getTime())
    ? "Date unavailable"
    : time.toLocaleString();
}
function localInput(value: string | null) {
  if (!value) return "";
  const time = new Date(value);
  if (!Number.isFinite(time.getTime())) return "";
  return new Date(time.getTime() - time.getTimezoneOffset() * 60_000)
    .toISOString()
    .slice(0, 16);
}

function followupInstant(value: string) {
  if (!/^(?!0000)\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(value)) return;
  const time = new Date(value);
  if (
    !Number.isFinite(time.getTime()) ||
    localInput(time.toISOString()) !== value
  )
    return;
  // A clock change can map the same wall time to two different instants.
  for (const shift of [-86_400_000, 86_400_000]) {
    const offset = new Date(time.getTime() + shift).getTimezoneOffset();
    const difference = (offset - time.getTimezoneOffset()) * 60_000;
    if (
      difference &&
      localInput(new Date(time.getTime() + difference).toISOString()) === value
    )
      return;
  }
  if (time.getUTCFullYear() < 1 || time.getUTCFullYear() > 9999) return;
  return time.toISOString().replace(".000Z", "Z");
}

function StageForm({
  lead,
  stages,
  disabled,
  save,
}: {
  lead: Lead;
  stages: Stage[];
  disabled: boolean;
  save: (status: string) => void;
}) {
  return (
    <form
      className="stage-form"
      onSubmit={(event) => {
        event.preventDefault();
        const target = new FormData(event.currentTarget).get("stage");
        if (typeof target === "string" && target && target !== lead.status)
          save(target);
      }}
    >
      <label>
        Move stage for {title(lead)}
        <select name="stage" defaultValue="" required disabled={disabled}>
          <option value="" disabled>
            Choose stage
          </option>
          {stages
            .filter((option) => option.status !== lead.status)
            .map((option) => (
              <option key={option.key} value={option.status}>
                {option.label}
              </option>
            ))}
        </select>
      </label>
      <button className="button" disabled={disabled}>
        Move
      </button>
    </form>
  );
}

function Filters({
  options,
  values,
  apply,
}: {
  values: URLSearchParams;
  options: Pick<List, "stages" | "priorities">;
  apply: (values: URLSearchParams) => void;
}) {
  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const values = new URLSearchParams();
    for (const [key, value] of new FormData(event.currentTarget))
      if (typeof value === "string" && value.trim())
        values.set(key, value.trim());
    apply(values);
  }
  return (
    <form className="crm-filters" onSubmit={submit}>
      <label>
        Search leads
        <input
          type="search"
          name="q"
          defaultValue={values.get("q") || ""}
          maxLength={60}
          placeholder="Title, source or evidence"
        />
      </label>
      <label>
        Priority
        <select name="priority" defaultValue={values.get("priority") || ""}>
          <option value="">All priorities</option>
          {options.priorities.map((item) => (
            <option key={item}>{item}</option>
          ))}
        </select>
      </label>
      <label>
        Stage
        <select name="stage" defaultValue={values.get("stage") || ""}>
          <option value="">All stages</option>
          {options.stages.map((item) => (
            <option key={item.key} value={item.key}>
              {item.label}
            </option>
          ))}
        </select>
      </label>
      <label>
        Sort
        <select name="sort" defaultValue={values.get("sort") || "recent"}>
          <option value="recent">Newest</option>
          <option value="geography">Geographic relevance</option>
          <option value="oldest">Oldest</option>
          <option value="score">Highest score</option>
          <option value="updated">Recently updated</option>
        </select>
      </label>
      <button className="button primary">Apply filters</button>
      <button
        type="reset"
        className="button"
        onClick={() => apply(new URLSearchParams())}
      >
        Clear
      </button>
    </form>
  );
}

function LeadProfile({
  lead,
  disabled,
  save,
}: {
  lead: Detail;
  disabled: boolean;
  save: (
    lead: Lead,
    operation: Operation,
    value: string | null,
  ) => Promise<boolean>;
}) {
  const [dateError, setDateError] = useState(false);
  const [stageReset, setStageReset] = useState(0);
  const [followup, setFollowup] = useState<{
    value: string;
    baseline: string | null;
  } | null>(null);
  const [note, setNote] = useState("");
  const noteBytes = new TextEncoder().encode(note).length;
  async function saveFollowup(value: string | null) {
    if (await save(lead, "followup", value)) setFollowup(null);
  }
  return (
    <div className="crm-profile">
      <Card className="crm-section">
        <h2>Geographic assessment</h2>
        <p>
          {lead.geography ? display(lead.geography.status) : "Unknown"} ·{" "}
          {lead.geography?.reason ?? "No geographic assessment is recorded."}
        </p>
        {lead.geography?.market && (
          <p>
            {lead.geography.market} ·{" "}
            {display(lead.geography.dimension ?? "location")} · Policy revision{" "}
            {lead.geography.policy_revision}
          </p>
        )}
        {lead.geography?.evidence?.map((fact, index) => (
          <p key={index}>
            {display(fact.dimension)} ·{" "}
            {fact.context ?? fact.place?.label ?? fact.excerpt} ·{" "}
            {display(fact.verification)} · {display(fact.provenance)}
          </p>
        ))}
        {(
          lead.geography?.reviewer_interpretations ??
          (lead.geography?.reviewer_correction
            ? [lead.geography.reviewer_correction]
            : [])
        ).map((correction) => (
          <p key={correction.dimension}>
            Reviewer interpretation � {display(correction.dimension)} �{" "}
            {correction.place.label} � {correction.reason} � Policy revision{" "}
            {correction.policy_revision}
          </p>
        ))}
        <p className="crm-muted">
          Geographic admission evidence is verified server-side against the
          active workspace policy.
        </p>
      </Card>
      <Card className="crm-section">
        <h2>{title(lead)}</h2>
        <p>
          {lead.source} · {date(lead.received_at)}
        </p>
        {lead.source_url && (
          <a
            className="crm-link"
            href={lead.source_url}
            target="_blank"
            rel="noopener noreferrer"
          >
            Open original source ↗
          </a>
        )}
        <p>
          <span className="badge">{lead.priority}</span> · Score {lead.score} ·
          Stage {display(lead.status)}
        </p>
        <dl className="crm-meta">
          <div>
            <dt>Owner</dt>
            <dd>{lead.owner}</dd>
          </div>
          <div>
            <dt>Responsible reviewer</dt>
            <dd>{lead.reviewer}</dd>
          </div>
          {lead.intent && (
            <div>
              <dt>Intent</dt>
              <dd>{lead.intent}</dd>
            </div>
          )}
          {lead.recorded_location && (
            <div>
              <dt>Recorded location</dt>
              <dd>{lead.recorded_location}</dd>
            </div>
          )}
          {Object.entries(lead.qualification)
            .filter(
              ([name, value]) =>
                name !== "location" || value !== lead.recorded_location,
            )
            .map(([name, value]) => (
              <div key={name}>
                <dt>
                  {name === "location" ? "Inferred location" : display(name)}
                </dt>
                <dd>{value}</dd>
              </div>
            ))}
        </dl>
        <h3>Original evidence</h3>
        <p className="crm-evidence">{lead.evidence}</p>
        <details className="legacy-tools-inline">
          <summary>Legacy record reference</summary>
          <a className="crm-link" href={lead.legacy_path}>
            Open legacy CRM record ↗
          </a>
        </details>
      </Card>
      <Card className="crm-section">
        <h2>Stage and follow-up</h2>
        <StageForm
          key={stageReset}
          lead={lead}
          stages={lead.stages}
          disabled={disabled}
          save={async (value) => {
            if (await save(lead, "stage", value))
              setStageReset((current) => current + 1);
          }}
        />
        <p>
          Follow-up: {date(lead.followup_at)}{" "}
          {lead.followup_at &&
            new Date(lead.followup_at).getTime() < Date.now() && (
              <span className="badge overdue">Overdue</span>
            )}
        </p>
        <form
          className="crm-edit"
          onSubmit={(event) => {
            event.preventDefault();
            const value = String(
              new FormData(event.currentTarget).get("date") || "",
            );
            const instant = followupInstant(value);
            if (!instant) {
              setDateError(true);
              return;
            }
            setDateError(false);
            void saveFollowup(instant);
          }}
        >
          <label>
            Follow-up date and time
            <input
              type="datetime-local"
              name="date"
              required
              value={followup?.value ?? localInput(lead.followup_at)}
              onChange={(event) =>
                setFollowup({
                  value: event.target.value,
                  baseline: followup ? followup.baseline : lead.followup_at,
                })
              }
              disabled={disabled}
            />
          </label>
          <small>
            Time zone: {Intl.DateTimeFormat().resolvedOptions().timeZone}
          </small>
          {dateError && (
            <p role="alert">
              Choose a valid, unambiguous time in your time zone.
            </p>
          )}
          {followup && followup.baseline !== lead.followup_at && (
            <p role="status">
              The saved follow-up changed. Review the current time before saving
              your draft.
            </p>
          )}
          <div className="crm-actions">
            <button className="button" disabled={disabled}>
              Save follow-up
            </button>
            {lead.followup_at && (
              <button
                type="button"
                className="button"
                disabled={disabled}
                onClick={() => void saveFollowup(null)}
              >
                Clear
              </button>
            )}
          </div>
        </form>
      </Card>
      <Card className="crm-section activity">
        <h2>Activity and internal notes</h2>
        <form
          className="crm-edit"
          onSubmit={async (event) => {
            event.preventDefault();
            if (
              note.trim() &&
              noteBytes <= 4000 &&
              (await save(lead, "note", note))
            )
              setNote("");
          }}
        >
          <label>
            Human note
            <textarea
              name="note"
              rows={3}
              value={note}
              onChange={(event) => setNote(event.target.value)}
              aria-describedby="crm-note-bytes"
              aria-invalid={noteBytes > 4000}
              required
              disabled={disabled}
            />
          </label>
          <small id="crm-note-bytes">
            {noteBytes.toLocaleString()} of 4,000 bytes
          </small>
          <button
            className="button primary"
            disabled={disabled || noteBytes > 4000}
          >
            Add internal note
          </button>
        </form>
        {lead.activity.length ? (
          <ol className="crm-timeline">
            {lead.activity.map((entry, index) => (
              <li key={index}>
                <strong>
                  {entry.kind === "note"
                    ? "Human note"
                    : entry.kind === "stage"
                      ? "Stage change"
                      : entry.kind === "approval"
                        ? "Draft approval"
                        : "Follow-up change"}
                </strong>
                <p>{entry.text}</p>
                <small>
                  {entry.by} · {date(entry.at)}
                </small>
              </li>
            ))}
          </ol>
        ) : (
          <p>No notes or changes recorded.</p>
        )}
      </Card>
    </div>
  );
}

export function Crm({
  business,
  endpoint,
  crm,
  csrf,
  timeoutMs,
  page,
  id,
  signIn,
  onDenial,
}: Props) {
  const [filters, setFilters] = useState(() => {
    const values = new URLSearchParams(location.search);
    return new URLSearchParams(
      Array.from(values).filter(([key]) =>
        ["q", "priority", "stage", "sort"].includes(key),
      ),
    );
  });
  const [number, setNumber] = useState(() => {
    const value = Number(new URLSearchParams(location.search).get("lead_page"));
    return Number.isInteger(value) && value >= 1 && value <= 10000 ? value : 1;
  });
  const [refresh, setRefresh] = useState(0);
  const [options, setOptions] = useState<Pick<
    List,
    "stages" | "priorities"
  > | null>(null);
  const [result, setResult] = useState<{
    request: string;
    data?: List | Board | Detail;
    error?: string;
  } | null>(null);
  const [feedback, setFeedback] = useState<{
    text: string;
    error: boolean;
  } | null>(null);
  const [pending, setPending] = useState(false);
  const [conflict, setConflict] = useState(false);
  const [denied, setDenied] = useState<string | null>(null);
  const accessLost = useRef(false);
  const reading = useRef<AbortController | null>(null);
  const writing = useRef<AbortController | null>(null);
  const [dragged, setDragged] = useState<Lead | null>(null);
  const args = new URLSearchParams(filters);
  if (page === "pipeline") args.set("view", "board");
  if (page === "leads") args.set("page", String(number));
  const url =
    page === "lead" ? `${endpoint}/${id}.json` : `${endpoint}.json?${args}`;
  const request = `${url}#${refresh}`;

  function handleAccessFailure(error: unknown) {
    const failure = crmAccessFailure(error);
    if (!failure) return false;
    accessLost.current = true;
    reading.current?.abort();
    writing.current?.abort();
    setResult(null);
    setOptions(null);
    setDragged(null);
    setFeedback(null);
    setPending(false);
    setDenied(crmError(error));
    if (failure !== "http_404") onDenial(failure);
    return true;
  }

  useEffect(() => {
    if (accessLost.current) return;
    const controller = new AbortController();
    reading.current = controller;
    if (page === "lead" && !/^\d+$/.test(id || "")) {
      setResult({ request, error: "This lead is unavailable." });
      return;
    }
    void crmRequest(url, timeoutMs, controller.signal)
      .then((payload) => {
        if (controller.signal.aborted || accessLost.current) return;
        const data = parseCrm(payload, business, page, crm, id);
        if ("priorities" in data)
          setOptions({ stages: data.stages, priorities: data.priorities });
        setResult({ request, data });
        if (conflict)
          setFeedback({
            text: "Current CRM data loaded. Review the saved values before resubmitting any draft.",
            error: false,
          });
        setConflict(false);
      })
      .catch((error) => {
        if (!controller.signal.aborted && !handleAccessFailure(error)) {
          setResult((previous) => ({
            request,
            data: page === "lead" ? previous?.data : undefined,
            error: crmError(error),
          }));
        }
      });
    return () => controller.abort();
  }, [url, request, business, page, crm, id, timeoutMs]);
  useEffect(() => () => writing.current?.abort(), []);
  function applyListState(values: URLSearchParams, pageNumber: number) {
    const query = new URLSearchParams({
      business,
      page,
      ...Object.fromEntries(values),
    });
    if (pageNumber > 1) query.set("lead_page", String(pageNumber));
    history.replaceState(history.state, "", `${location.pathname}?${query}`);
    setNumber(pageNumber);
    setFilters(values);
  }
  function href(target: Destination, lead?: Lead, stage?: string) {
    const keepList = !stage && page !== "pipeline" && target !== "pipeline";
    const params = new URLSearchParams({
      business,
      page: target,
      ...(lead ? { id: lead.id } : {}),
      ...(stage ? { stage } : {}),
    });
    if (keepList) {
      filters.forEach((value, key) => params.set(key, value));
      if (number > 1) params.set("lead_page", String(number));
    }
    return `${location.pathname}?${params}`;
  }
  function reload() {
    setRefresh((value) => value + 1);
  }
  async function save(lead: Lead, operation: Operation, value: string | null) {
    if (!csrf || writing.current || conflict || accessLost.current)
      return false;
    const controller = new AbortController();
    writing.current = controller;
    setPending(true);
    setFeedback(null);
    try {
      const payload = await crmRequest(
        `${endpoint}/${lead.id}.json`,
        timeoutMs,
        controller.signal,
        {
          method: "PATCH",
          headers: { "Content-Type": "application/json", "X-CSRF-Token": csrf },
          body: JSON.stringify({
            operation,
            edit_value: value,
            version: lead.version,
          }),
        },
      );
      if (controller.signal.aborted || accessLost.current) return false;
      const detail = parseCrm(payload, business, "lead", crm, lead.id);
      if (page === "lead") setResult({ request, data: detail });
      else reload();
      setFeedback({
        text:
          operation === "stage"
            ? "Stage updated."
            : operation === "note"
              ? "Internal note added."
              : "Follow-up updated.",
        error: false,
      });
      return true;
    } catch (error) {
      if (!controller.signal.aborted && !handleAccessFailure(error)) {
        if (error instanceof Error && error.message === "http_409") {
          reading.current?.abort();
          setDragged(null);
          setConflict(true);
        }
        setFeedback({ text: crmError(error), error: true });
      }
      return false;
    } finally {
      writing.current = null;
      if (!controller.signal.aborted) setPending(false);
    }
  }

  const active = result?.request === request ? result : null;
  const data = active?.error ? undefined : active?.data;
  const profile =
    result?.data && "evidence" in result.data ? result.data : null;
  const disabled = pending || conflict || !csrf;
  if (denied)
    return (
      <Notice title={denied} error>
        <a className="button" href={href("leads")}>
          Open lead list
        </a>
      </Notice>
    );
  return (
    <div className="crm-layout">
      <div className="crm-actions">
        <a
          className="button"
          href={href("leads")}
          aria-current={page === "leads" ? "page" : undefined}
        >
          Lead list
        </a>
        <a
          className="button"
          href={href("pipeline")}
          aria-current={page === "pipeline" ? "page" : undefined}
        >
          Pipeline board
        </a>
      </div>
      {page !== "lead" && options && (
        <Card>
          <Filters
            key={filters.toString()}
            options={options}
            values={filters}
            apply={(values) => applyListState(values, 1)}
          />
        </Card>
      )}
      {feedback && (
        <Notice title={feedback.text} error={feedback.error}>
          {feedback.error && (
            <button
              className="button"
              onClick={() => {
                setFeedback(null);
                reload();
              }}
            >
              Reload CRM data
            </button>
          )}
        </Notice>
      )}
      {pending && <p role="status">Saving change…</p>}
      {!active && (
        <Notice title="Loading CRM">
          <p>Retrieving workspace leads…</p>
        </Notice>
      )}
      {active?.error && (
        <Notice title={active.error} error>
          <div className="crm-actions">
            <button className="button" onClick={reload}>
              Retry
            </button>
            <a className="button" href={signIn}>
              Sign in
            </a>
          </div>
        </Notice>
      )}
      {profile && (
        <div hidden={!data || conflict}>
          <LeadProfile
            lead={profile}
            disabled={disabled || !data}
            save={save}
          />
        </div>
      )}
      {data && "columns" in data && (
        <>
          <p role="status">
            {data.total} {data.total === 1 ? "lead" : "leads"} in the pipeline
          </p>
          <div
            className="crm-board"
            tabIndex={0}
            role="region"
            aria-label="Pipeline columns"
          >
            {data.columns.map((column) => (
              <section
                className={`panel crm-lane${dragged && !disabled ? " drop-ready" : ""}`}
                aria-label={`${column.label} stage`}
                key={column.key}
                onDragOver={(event) => {
                  if (dragged && !disabled) {
                    event.preventDefault();
                    event.dataTransfer.dropEffect = "move";
                  }
                }}
                onDrop={(event) => {
                  if (!dragged || disabled) return;
                  event.preventDefault();
                  const target = data.stages.find(
                    (stage) => stage.key === column.key,
                  );
                  setDragged(null);
                  if (
                    target &&
                    !column.leads.some((row) => row.id === dragged.id)
                  ) {
                    void save(dragged, "stage", target.status);
                  }
                }}
              >
                <h2>
                  {column.label} <span className="badge">{column.total}</span>
                </h2>
                {column.leads.length === 0 && <p>No leads in this stage.</p>}
                {column.leads.map((lead) => (
                  <article className="crm-ticket" key={lead.id}>
                    <a
                      className="crm-link"
                      href={href("lead", lead)}
                      draggable={!disabled}
                      onDragStart={(event) => {
                        if (disabled) {
                          event.preventDefault();
                          return;
                        }
                        event.dataTransfer.effectAllowed = "move";
                        event.dataTransfer.setData("text/plain", title(lead));
                        setDragged(lead);
                      }}
                      onDragEnd={() => setDragged(null)}
                    >
                      {title(lead)}
                    </a>
                    <p>
                      {lead.priority} · Score {lead.score}
                    </p>
                    <StageForm
                      key={lead.version}
                      lead={lead}
                      stages={data.stages}
                      disabled={disabled}
                      save={(value) => save(lead, "stage", value)}
                    />
                  </article>
                ))}
                {column.total > column.leads.length && (
                  <a
                    className="crm-link"
                    href={href("leads", undefined, column.key)}
                  >
                    Open stage in lead list
                  </a>
                )}
              </section>
            ))}
          </div>
        </>
      )}
      {data && "per_page" in data && (
        <Card>
          <div className="panel-head">
            <h2>Lead results</h2>
            <p role="status">
              {data.total} {data.total === 1 ? "lead" : "leads"}
            </p>
          </div>
          {data.leads.length ? (
            <>
              <Table
                label="Lead results table"
                headings={[
                  "Lead",
                  "Source",
                  "Priority",
                  "Score",
                  "Stage",
                  "Received",
                ]}
              >
                {data.leads.map((lead) => (
                  <tr key={lead.id}>
                    <td>
                      <a href={href("lead", lead)}>{title(lead)}</a>
                    </td>
                    <td>{lead.source}</td>
                    <td>
                      <span className="badge">{lead.priority}</span>
                    </td>
                    <td>{lead.score}</td>
                    <td>{display(lead.status)}</td>
                    <td>{date(lead.received_at)}</td>
                  </tr>
                ))}
              </Table>
              <ul className="mobile-leads">
                {data.leads.map((lead) => (
                  <li key={lead.id}>
                    <a href={href("lead", lead)}>{title(lead)}</a>
                    <p>
                      {lead.source} · {lead.priority} · Score {lead.score} ·{" "}
                      {display(lead.status)}
                    </p>
                    <p>Received {date(lead.received_at)}</p>
                  </li>
                ))}
              </ul>
            </>
          ) : (
            <p className="empty" role="status">
              No leads match these filters.
            </p>
          )}
          {data.total > data.per_page && (
            <div className="crm-pagination">
              <button
                className="button"
                disabled={number <= 1}
                onClick={() => applyListState(filters, number - 1)}
              >
                Previous
              </button>
              <span>
                Page {number} of {Math.ceil(data.total / data.per_page)}
              </span>
              <button
                className="button"
                disabled={
                  number * data.per_page >= data.total || number >= 10000
                }
                onClick={() => applyListState(filters, number + 1)}
              >
                Next
              </button>
            </div>
          )}
        </Card>
      )}
    </div>
  );
}

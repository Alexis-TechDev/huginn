import { useEffect, useRef, useState, type FormEvent } from "react";
import { Card, Notice, Table } from "./components";
import {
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
  save: (lead: Lead, operation: Operation, value: string | null) => void;
}) {
  const [dateError, setDateError] = useState(false);
  return (
    <div className="crm-profile">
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
          {Object.entries(lead.qualification).map(([name, value]) => (
            <div key={name}>
              <dt>{display(name)}</dt>
              <dd>{value}</dd>
            </div>
          ))}
        </dl>
        <h3>Original evidence</h3>
        <p className="crm-evidence">{lead.evidence}</p>
        <a className="crm-link" href={lead.legacy_path}>
          Open existing CRM lead actions
        </a>
      </Card>
      <Card className="crm-section">
        <h2>Stage and follow-up</h2>
        <StageForm
          lead={lead}
          stages={lead.stages}
          disabled={disabled}
          save={(value) => save(lead, "stage", value)}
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
            const parsed = new Date(value);
            if (
              !Number.isFinite(parsed.getTime()) ||
              localInput(parsed.toISOString()) !== value
            ) {
              setDateError(true);
              return;
            }
            setDateError(false);
            save(lead, "followup", parsed.toISOString().replace(".000Z", "Z"));
          }}
        >
          <label>
            Follow-up date and time
            <input
              type="datetime-local"
              name="date"
              required
              defaultValue={localInput(lead.followup_at)}
              disabled={disabled}
            />
          </label>
          <small>
            Time zone: {Intl.DateTimeFormat().resolvedOptions().timeZone}
          </small>
          {dateError && (
            <p role="alert">Choose a valid time in your time zone.</p>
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
                onClick={() => save(lead, "followup", null)}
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
          onSubmit={(event) => {
            event.preventDefault();
            const text = new FormData(event.currentTarget).get("note");
            if (typeof text === "string" && text.trim())
              save(lead, "note", text);
          }}
        >
          <label>
            Human note
            <textarea
              name="note"
              rows={3}
              maxLength={4000}
              required
              disabled={disabled}
            />
          </label>
          <button className="button primary" disabled={disabled}>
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
}: Props) {
  const [filters, setFilters] = useState(() => {
    const stage = new URLSearchParams(location.search).get("stage");
    return new URLSearchParams(stage ? { stage } : {});
  });
  const [number, setNumber] = useState(1);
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
  const writing = useRef<AbortController | null>(null);
  const [dragged, setDragged] = useState<Lead | null>(null);
  const args = new URLSearchParams(filters);
  if (page === "pipeline") args.set("view", "board");
  if (page === "leads") args.set("page", String(number));
  const url =
    page === "lead" ? `${endpoint}/${id}.json` : `${endpoint}.json?${args}`;
  const request = `${url}#${refresh}`;
  useEffect(() => {
    const controller = new AbortController();
    if (page === "lead" && !/^\d+$/.test(id || "")) {
      setResult({ request, error: "This lead is unavailable." });
      return;
    }
    void crmRequest(url, timeoutMs, controller.signal)
      .then((payload) => {
        if (controller.signal.aborted) return;
        const data = parseCrm(payload, business, page, crm, id);
        if ("priorities" in data)
          setOptions({ stages: data.stages, priorities: data.priorities });
        setResult({ request, data });
      })
      .catch((error) => {
        if (!controller.signal.aborted)
          setResult({ request, error: crmError(error) });
      });
    return () => controller.abort();
  }, [url, request, business, page, crm, id, timeoutMs]);
  useEffect(() => () => writing.current?.abort(), []);
  function href(target: Destination, lead?: Lead, stage?: string) {
    return `${location.pathname}?${new URLSearchParams({ business, page: target, ...(lead ? { id: lead.id } : {}), ...(stage ? { stage } : {}) })}`;
  }
  function reload() {
    setRefresh((value) => value + 1);
  }
  async function save(lead: Lead, operation: Operation, value: string | null) {
    if (!csrf || writing.current) return;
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
      if (controller.signal.aborted) return;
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
    } catch (error) {
      if (!controller.signal.aborted)
        setFeedback({ text: crmError(error), error: true });
    } finally {
      writing.current = null;
      if (!controller.signal.aborted) setPending(false);
    }
  }

  const active = result?.request === request ? result : null;
  const data = active?.data;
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
            apply={(values) => {
              setNumber(1);
              setFilters(values);
            }}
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
      {data && "evidence" in data && (
        <LeadProfile
          key={data.version}
          lead={data}
          disabled={pending || !csrf}
          save={save}
        />
      )}
      {data && "columns" in data && (
        <div
          className="crm-board"
          tabIndex={0}
          role="region"
          aria-label="Pipeline columns"
        >
          {data.columns.map((column) => (
            <section
              className={`panel crm-lane${dragged && !pending ? " drop-ready" : ""}`}
              aria-label={`${column.label} stage`}
              key={column.key}
              onDragOver={(event) => {
                if (dragged && !pending && csrf) {
                  event.preventDefault();
                  event.dataTransfer.dropEffect = "move";
                }
              }}
              onDrop={(event) => {
                if (!dragged || pending || !csrf) return;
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
                    draggable={!pending && !!csrf}
                    onDragStart={(event) => {
                      if (pending || !csrf) {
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
                    disabled={pending || !csrf}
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
                onClick={() => setNumber((value) => value - 1)}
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
                onClick={() => setNumber((value) => value + 1)}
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

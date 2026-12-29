import { useState } from "react";
import { Card, Filter, Metric, Table } from "./components";
import type { Overview } from "./workspace-request";

function extractLeadId(path: string): string | null {
  const match = path.match(/\/lead_intelligence\/(\d+)/);
  return match ? match[1] : null;
}

export function OverviewPanel({
  data,
  leadHref,
  onOpenLead,
}: {
  data: Overview;
  leadHref?: (id: string) => string;
  onOpenLead?: (id: string) => void;
}) {
  const [filter, setFilter] = useState("");
  const rows = data.recent.filter((lead) =>
    [lead.title, lead.source, lead.status, lead.priority]
      .join(" ")
      .toLowerCase()
      .includes(filter.trim().toLowerCase()),
  );
  const renderLeadLink = (lead: Overview["recent"][number]) => {
    const id = extractLeadId(lead.path);
    const href = id && leadHref ? leadHref(id) : lead.path;
    return (
      <a
        href={href}
        onClick={(event) => {
          if (
            id &&
            onOpenLead &&
            !event.metaKey &&
            !event.ctrlKey &&
            !event.shiftKey &&
            !event.altKey &&
            event.button === 0
          ) {
            event.preventDefault();
            onOpenLead(id);
          }
        }}
      >
        {lead.title || "Untitled lead"}
      </a>
    );
  };
  return (
    <>
      <div className="metrics grid grid-cols-2 gap-4 sm:grid-cols-2 xl:grid-cols-4">
        <Metric
          label="Total leads"
          value={data.total}
          detail="Visible in this workspace"
        />
        <Metric
          label="Hot leads"
          value={data.hot}
          detail="High-priority records"
        />
        <Metric
          label="Warm leads"
          value={data.warm}
          detail="Warm-priority records"
        />
        <Metric
          label="Follow-ups"
          value={data.followups}
          detail="Leads with a scheduled date"
        />
      </div>
      <Card>
        <div className="panel-head">
          <div>
            <h2>Recent leads</h2>
            <p>Newest records in this workspace</p>
          </div>
          {!!data.recent.length && (
            <Filter value={filter} onChange={setFilter} />
          )}
        </div>
        {!!rows.length && (
          <ul className="mobile-leads">
            {rows.map((lead) => (
              <li key={lead.path}>
                {renderLeadLink(lead)}
                <p>
                  Priority: {lead.priority} · Score: {lead.score} · Stage:{" "}
                  {lead.status.replaceAll("_", " ")}
                </p>
              </li>
            ))}
          </ul>
        )}
        {rows.length ? (
          <Table headings={["Lead", "Source", "Priority", "Score", "Stage"]}>
            {rows.map((lead) => (
              <tr key={lead.path}>
                <td>{renderLeadLink(lead)}</td>
                <td>{lead.source}</td>
                <td>
                  <span className="badge">{lead.priority}</span>
                </td>
                <td className="tabular-nums">{lead.score}</td>
                <td>{lead.status.replaceAll("_", " ")}</td>
              </tr>
            ))}
          </Table>
        ) : (
          <p className="empty" role="status">
            {data.recent.length
              ? "No recent leads match your filter."
              : "No leads yet in this workspace."}
          </p>
        )}
      </Card>
    </>
  );
}

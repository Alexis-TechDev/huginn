import { useCallback, useEffect, useState } from "react";

type BrainProfile = {
  id: number;
  industry: string | null;
  summary: string | null;
  ai_autonomy_level: string;
};

type BrainEntry = {
  id: number;
  category: string;
  title: string;
  status: string;
};

type BrainResponse = {
  profile: BrainProfile | null;
  entries: BrainEntry[];
  approved_context: {
    profile: { ai_autonomy_level: string };
    approved_entries: Array<{ id: number; category: string; title: string }>;
  };
};

type AiTaskRun = {
  id: number;
  worker_role_key: string;
  task_type: string;
  status: string;
  autonomy_level_snapshot: string;
  draft_output?: { summary?: string };
};

type AiTasksResponse = {
  ai_tasks: AiTaskRun[];
};

export type MissionControlProps = {
  accountSlug: string;
  workspaceKey: string;
  csrfToken?: string;
};

function taskStatusClass(status: string): string {
  if (status === "approved") return "badge billing-status-ok";
  if (status === "awaiting_approval") return "badge billing-status-warn";
  return "badge status-danger";
}

export function MissionControlPanel({
  accountSlug,
  workspaceKey,
  csrfToken,
}: MissionControlProps) {
  const [brain, setBrain] = useState<BrainResponse | null>(null);
  const [tasks, setTasks] = useState<AiTaskRun[] | null>(null);
  const [busyTaskId, setBusyTaskId] = useState<number | null>(null);
  const [reviewError, setReviewError] = useState<string | null>(null);

  const basePath = `/api/v1/revenue_os/accounts/${encodeURIComponent(
    accountSlug,
  )}/workspaces/${encodeURIComponent(workspaceKey)}`;

  const loadData = useCallback(
    async (signal?: AbortSignal) => {
      try {
        const [brainRes, tasksRes] = await Promise.all([
          fetch(`${basePath}/brain`, {
            credentials: "same-origin",
            headers: { Accept: "application/json" },
            signal,
          }),
          fetch(`${basePath}/ai_tasks`, {
            credentials: "same-origin",
            headers: { Accept: "application/json" },
            signal,
          }),
        ]);

        if (!brainRes.ok || !tasksRes.ok) {
          setBrain(null);
          setTasks(null);
          return;
        }

        const brainJson = (await brainRes.json()) as BrainResponse;
        const tasksJson = (await tasksRes.json()) as AiTasksResponse;
        if (
          !brainJson ||
          !Array.isArray(brainJson.entries) ||
          !tasksJson ||
          !Array.isArray(tasksJson.ai_tasks)
        ) {
          setBrain(null);
          setTasks(null);
          return;
        }

        setBrain(brainJson);
        setTasks(tasksJson.ai_tasks);
      } catch {
        setBrain(null);
        setTasks(null);
      }
    },
    [basePath],
  );

  useEffect(() => {
    const controller = new AbortController();
    setReviewError(null);
    void loadData(controller.signal);
    return () => controller.abort();
  }, [loadData]);

  async function handleReview(taskId: number, decision: "approve" | "reject") {
    setBusyTaskId(taskId);
    setReviewError(null);
    try {
      const headers: Record<string, string> = {
        Accept: "application/json",
      };
      if (csrfToken) headers["X-CSRF-Token"] = csrfToken;

      const res = await fetch(`${basePath}/ai_tasks/${taskId}/${decision}`, {
        method: "POST",
        credentials: "same-origin",
        headers,
      });

      if (!res.ok) {
        let message = `Unable to ${decision} task (HTTP ${res.status}).`;
        try {
          const errJson = (await res.json()) as { message?: string };
          if (errJson?.message) message = errJson.message;
        } catch {
          // Keep default error message
        }
        setReviewError(message);
        return;
      }

      await loadData();
    } catch {
      setReviewError("Network error while submitting task review.");
    } finally {
      setBusyTaskId(null);
    }
  }

  if (!brain || !tasks) return null;

  const autonomyLevel =
    brain.profile?.ai_autonomy_level ??
    brain.approved_context?.profile?.ai_autonomy_level ??
    "A1";
  const approvedEntries = brain.approved_context?.approved_entries ?? [];
  const draftCount = brain.entries.filter((e) => e.status === "draft").length;
  const awaitingCount = tasks.filter(
    (t) => t.status === "awaiting_approval",
  ).length;

  return (
    <section
      className="mission-control"
      aria-label="Business Brain and AI Mission Control"
    >
      <div className="panel mc-card">
        <div className="mc-head">
          <h2>Business Brain</h2>
          <span className="badge account-role-badge tabular-nums">
            {autonomyLevel}
          </span>
        </div>
        <p className="mc-summary">
          {brain.profile?.summary ??
            (brain.profile?.industry
              ? `Industry: ${brain.profile.industry}`
              : "No Business Brain profile configured yet.")}
        </p>
        <div className="mc-counts">
          <span>
            Approved:{" "}
            <strong className="tabular-nums">{approvedEntries.length}</strong>
          </span>
          <span>
            Drafts: <strong className="tabular-nums">{draftCount}</strong>
          </span>
        </div>
        {approvedEntries.length > 0 ? (
          <ul className="mc-list">
            {approvedEntries.slice(0, 6).map((entry) => (
              <li key={entry.id} className="mc-row">
                <span className="mc-row-title">{entry.title}</span>
                <span className="badge">
                  {entry.category.replace("_", " ")}
                </span>
              </li>
            ))}
          </ul>
        ) : (
          <p className="mc-empty">No approved knowledge entries yet.</p>
        )}
      </div>

      <div className="panel mc-card">
        <div className="mc-head">
          <h2>AI Mission Control</h2>
          <span className="badge billing-status-warn tabular-nums">
            {awaitingCount} awaiting
          </span>
        </div>
        {reviewError && (
          <p className="mc-error" role="alert">
            {reviewError}
          </p>
        )}
        {tasks.length > 0 ? (
          <ul className="mc-list">
            {tasks.slice(0, 8).map((task) => (
              <li key={task.id} className="mc-task">
                <div className="mc-task-top">
                  <div>
                    <span className="mc-row-title">{task.task_type}</span>
                    <span className="mc-meta">
                      {task.worker_role_key} ·{" "}
                      <span className="tabular-nums">
                        {task.autonomy_level_snapshot}
                      </span>
                    </span>
                  </div>
                  <span className={taskStatusClass(task.status)}>
                    {task.status.replace("_", " ")}
                  </span>
                </div>
                {task.draft_output?.summary && (
                  <p className="mc-task-summary">{task.draft_output.summary}</p>
                )}
                {task.status === "awaiting_approval" && (
                  <div className="mc-actions">
                    <button
                      type="button"
                      className="button primary"
                      disabled={busyTaskId === task.id}
                      onClick={() => void handleReview(task.id, "approve")}
                    >
                      Approve
                    </button>
                    <button
                      type="button"
                      className="button"
                      disabled={busyTaskId === task.id}
                      onClick={() => void handleReview(task.id, "reject")}
                    >
                      Reject
                    </button>
                  </div>
                )}
              </li>
            ))}
          </ul>
        ) : (
          <p className="mc-empty">
            No AI task runs recorded for this workspace.
          </p>
        )}
      </div>
    </section>
  );
}

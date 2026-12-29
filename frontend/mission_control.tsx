import { useCallback, useEffect, useState, type FormEvent } from "react";

type BrainProfile = {
  id: number;
  industry: string | null;
  summary: string | null;
  target_market?: string | null;
  value_proposition?: string | null;
  brand_voice?: string | null;
  prohibited_claims?: string[];
  ai_autonomy_level: string;
};

type BrainEntry = {
  id: number;
  category: string;
  title: string;
  content?: string;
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

const AUTONOMY_LEVELS = ["A0", "A1", "A2", "A3", "A4", "A5"] as const;
const ENTRY_CATEGORIES = [
  "offer",
  "pricing_rule",
  "faq",
  "policy",
  "icp",
  "objection",
  "competitor",
  "brand_guideline",
  "case_study",
] as const;

function taskStatusClass(status: string): string {
  if (status === "approved") return "badge billing-status-ok";
  if (status === "awaiting_approval") return "badge billing-status-warn";
  return "badge status-danger";
}

async function readErr(res: Response, fallback: string): Promise<string> {
  try {
    const body = (await res.json()) as { message?: string; error?: string };
    return body.message || body.error || fallback;
  } catch {
    return fallback;
  }
}

export function MissionControlPanel({
  accountSlug,
  workspaceKey,
  csrfToken,
}: MissionControlProps) {
  const [brain, setBrain] = useState<BrainResponse | null>(null);
  const [tasks, setTasks] = useState<AiTaskRun[] | null>(null);
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [actionError, setActionError] = useState<string | null>(null);

  // Edit Brain Profile form
  const [showProfileForm, setShowProfileForm] = useState(false);
  const [industry, setIndustry] = useState("");
  const [summary, setSummary] = useState("");
  const [targetMarket, setTargetMarket] = useState("");
  const [valueProp, setValueProp] = useState("");
  const [brandVoice, setBrandVoice] = useState("");
  const [prohibitedClaimsText, setProhibitedClaimsText] = useState("");
  const [autonomy, setAutonomy] = useState("A1");

  // Add Knowledge Entry form
  const [showEntryForm, setShowEntryForm] = useState(false);
  const [entryCategory, setEntryCategory] = useState<string>("offer");
  const [entryTitle, setEntryTitle] = useState("");
  const [entryContent, setEntryContent] = useState("");

  // Create AI Task form
  const [showTaskForm, setShowTaskForm] = useState(false);
  const [workerRoleKey, setWorkerRoleKey] = useState("sales_researcher");
  const [taskType, setTaskType] = useState("draft_outreach");
  const [taskPrompt, setTaskPrompt] = useState("");

  const basePath = `/api/v1/revenue_os/accounts/${encodeURIComponent(
    accountSlug,
  )}/workspaces/${encodeURIComponent(workspaceKey)}`;

  const jsonHeaders = useCallback(() => {
    const h: Record<string, string> = {
      Accept: "application/json",
      "Content-Type": "application/json",
    };
    if (csrfToken) h["X-CSRF-Token"] = csrfToken;
    return h;
  }, [csrfToken]);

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
    setActionError(null);
    void loadData(controller.signal);
    return () => controller.abort();
  }, [loadData]);

  function openProfileEditor() {
    if (showProfileForm) {
      setShowProfileForm(false);
      return;
    }
    const p = brain?.profile;
    setIndustry(p?.industry ?? "");
    setSummary(p?.summary ?? "");
    setTargetMarket(p?.target_market ?? "");
    setValueProp(p?.value_proposition ?? "");
    setBrandVoice(p?.brand_voice ?? "");
    setProhibitedClaimsText((p?.prohibited_claims ?? []).join("\n"));
    setAutonomy(
      p?.ai_autonomy_level ??
        brain?.approved_context?.profile?.ai_autonomy_level ??
        "A1",
    );
    setActionError(null);
    setShowProfileForm(true);
  }

  async function handleSaveProfile(event: FormEvent) {
    event.preventDefault();
    setBusyKey("profile");
    setActionError(null);
    try {
      const claims = prohibitedClaimsText
        .split(/\r?\n/)
        .map((line) => line.trim())
        .filter(Boolean);
      const res = await fetch(`${basePath}/brain`, {
        method: "PATCH",
        credentials: "same-origin",
        headers: jsonHeaders(),
        body: JSON.stringify({
          industry: industry.trim(),
          summary: summary.trim(),
          target_market: targetMarket.trim(),
          value_proposition: valueProp.trim(),
          brand_voice: brandVoice.trim(),
          ai_autonomy_level: autonomy,
          prohibited_claims: claims,
        }),
      });
      if (!res.ok) {
        setActionError(
          await readErr(res, `Unable to update Brain profile (${res.status}).`),
        );
        return;
      }
      setShowProfileForm(false);
      await loadData();
    } catch {
      setActionError("Network error while updating Business Brain profile.");
    } finally {
      setBusyKey(null);
    }
  }

  async function handleCreateEntry(event: FormEvent) {
    event.preventDefault();
    setBusyKey("entry:new");
    setActionError(null);
    try {
      const res = await fetch(`${basePath}/brain/entries`, {
        method: "POST",
        credentials: "same-origin",
        headers: jsonHeaders(),
        body: JSON.stringify({
          category: entryCategory,
          title: entryTitle.trim(),
          content: entryContent.trim(),
        }),
      });
      if (!res.ok) {
        setActionError(
          await readErr(res, `Unable to create entry (${res.status}).`),
        );
        return;
      }
      setEntryTitle("");
      setEntryContent("");
      setShowEntryForm(false);
      await loadData();
    } catch {
      setActionError("Network error while creating knowledge entry.");
    } finally {
      setBusyKey(null);
    }
  }

  async function handleApproveEntry(entryId: number) {
    setBusyKey(`entry:${entryId}`);
    setActionError(null);
    try {
      const res = await fetch(`${basePath}/brain/entries/${entryId}/approve`, {
        method: "POST",
        credentials: "same-origin",
        headers: jsonHeaders(),
      });
      if (!res.ok) {
        setActionError(
          await readErr(res, `Unable to approve entry (${res.status}).`),
        );
        return;
      }
      await loadData();
    } catch {
      setActionError("Network error while approving knowledge entry.");
    } finally {
      setBusyKey(null);
    }
  }

  async function handleCreateTask(event: FormEvent) {
    event.preventDefault();
    setBusyKey("task:new");
    setActionError(null);
    try {
      const res = await fetch(`${basePath}/ai_tasks`, {
        method: "POST",
        credentials: "same-origin",
        headers: jsonHeaders(),
        body: JSON.stringify({
          worker_role_key: workerRoleKey.trim(),
          task_type: taskType.trim(),
          input_payload: taskPrompt.trim() ? { prompt: taskPrompt.trim() } : {},
        }),
      });
      if (!res.ok) {
        setActionError(
          await readErr(res, `Unable to create AI task (${res.status}).`),
        );
        return;
      }
      setTaskPrompt("");
      setShowTaskForm(false);
      await loadData();
    } catch {
      setActionError("Network error while dispatching AI task.");
    } finally {
      setBusyKey(null);
    }
  }

  async function handleReview(taskId: number, decision: "approve" | "reject") {
    setBusyKey(`task:${taskId}`);
    setActionError(null);
    try {
      const res = await fetch(`${basePath}/ai_tasks/${taskId}/${decision}`, {
        method: "POST",
        credentials: "same-origin",
        headers: jsonHeaders(),
      });
      if (!res.ok) {
        setActionError(
          await readErr(res, `Unable to ${decision} task (${res.status}).`),
        );
        return;
      }
      await loadData();
    } catch {
      setActionError("Network error while submitting task review.");
    } finally {
      setBusyKey(null);
    }
  }

  if (!brain || !tasks) return null;

  const autonomyLevel =
    brain.profile?.ai_autonomy_level ??
    brain.approved_context?.profile?.ai_autonomy_level ??
    "A1";
  const approvedEntries = brain.approved_context?.approved_entries ?? [];
  const draftEntries = brain.entries.filter((e) => e.status === "draft");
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
          <div className="radar-badges">
            <span className="badge account-role-badge tabular-nums">
              {autonomyLevel}
            </span>
            <button
              type="button"
              className="button"
              onClick={openProfileEditor}
            >
              {showProfileForm ? "Close" : "Edit Brain"}
            </button>
            <button
              type="button"
              className="button primary"
              onClick={() => setShowEntryForm((v) => !v)}
            >
              {showEntryForm ? "Cancel" : "+ New Entry"}
            </button>
          </div>
        </div>

        {actionError && (
          <p className="mc-error" role="alert">
            {actionError}
          </p>
        )}

        {showProfileForm && (
          <form className="inline-form" onSubmit={handleSaveProfile}>
            <div className="inline-form-grid">
              <div className="sb-field">
                <label htmlFor="mc-industry">Industry</label>
                <input
                  id="mc-industry"
                  type="text"
                  value={industry}
                  onChange={(e) => setIndustry(e.target.value)}
                />
              </div>
              <div className="sb-field">
                <label htmlFor="mc-autonomy">AI autonomy (A0–A5)</label>
                <select
                  id="mc-autonomy"
                  value={autonomy}
                  onChange={(e) => setAutonomy(e.target.value)}
                >
                  {AUTONOMY_LEVELS.map((lvl) => (
                    <option key={lvl} value={lvl}>
                      {lvl}
                    </option>
                  ))}
                </select>
              </div>
              <div className="sb-field">
                <label htmlFor="mc-market">Target market / ICP</label>
                <input
                  id="mc-market"
                  type="text"
                  value={targetMarket}
                  onChange={(e) => setTargetMarket(e.target.value)}
                />
              </div>
              <div className="sb-field">
                <label htmlFor="mc-voice">Brand voice</label>
                <input
                  id="mc-voice"
                  type="text"
                  value={brandVoice}
                  onChange={(e) => setBrandVoice(e.target.value)}
                />
              </div>
            </div>
            <div className="sb-field">
              <label htmlFor="mc-summary">Company summary</label>
              <textarea
                id="mc-summary"
                rows={2}
                value={summary}
                onChange={(e) => setSummary(e.target.value)}
              />
            </div>
            <div className="sb-field">
              <label htmlFor="mc-vp">Value proposition</label>
              <textarea
                id="mc-vp"
                rows={2}
                value={valueProp}
                onChange={(e) => setValueProp(e.target.value)}
              />
            </div>
            <div className="sb-field">
              <label htmlFor="mc-claims">
                Prohibited claims (one per line)
              </label>
              <textarea
                id="mc-claims"
                rows={2}
                value={prohibitedClaimsText}
                onChange={(e) => setProhibitedClaimsText(e.target.value)}
              />
            </div>
            <div className="inline-form-actions">
              <button
                type="submit"
                className="button primary"
                disabled={busyKey === "profile"}
              >
                {busyKey === "profile" ? "Saving…" : "Save Brain Profile"}
              </button>
            </div>
          </form>
        )}

        {showEntryForm && (
          <form className="inline-form" onSubmit={handleCreateEntry}>
            <div className="inline-form-grid">
              <div className="sb-field">
                <label htmlFor="mc-entry-cat">Category</label>
                <select
                  id="mc-entry-cat"
                  value={entryCategory}
                  onChange={(e) => setEntryCategory(e.target.value)}
                >
                  {ENTRY_CATEGORIES.map((cat) => (
                    <option key={cat} value={cat}>
                      {cat.replace("_", " ")}
                    </option>
                  ))}
                </select>
              </div>
              <div className="sb-field">
                <label htmlFor="mc-entry-title">Entry title</label>
                <input
                  id="mc-entry-title"
                  type="text"
                  required
                  value={entryTitle}
                  onChange={(e) => setEntryTitle(e.target.value)}
                />
              </div>
            </div>
            <div className="sb-field">
              <label htmlFor="mc-entry-content">Knowledge content</label>
              <textarea
                id="mc-entry-content"
                rows={3}
                required
                value={entryContent}
                onChange={(e) => setEntryContent(e.target.value)}
              />
            </div>
            <div className="inline-form-actions">
              <button
                type="submit"
                className="button primary"
                disabled={busyKey === "entry:new"}
              >
                {busyKey === "entry:new" ? "Saving…" : "Save Draft Entry"}
              </button>
            </div>
          </form>
        )}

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
            Drafts:{" "}
            <strong className="tabular-nums">{draftEntries.length}</strong>
          </span>
        </div>

        {draftEntries.length > 0 && (
          <ul className="mc-list">
            {draftEntries.slice(0, 6).map((entry) => (
              <li key={entry.id} className="mc-row">
                <div>
                  <span className="mc-row-title">{entry.title}</span>
                  <span className="badge billing-status-warn">draft</span>
                </div>
                <button
                  type="button"
                  className="button primary"
                  disabled={busyKey === `entry:${entry.id}`}
                  onClick={() => void handleApproveEntry(entry.id)}
                >
                  Approve
                </button>
              </li>
            ))}
          </ul>
        )}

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
          draftEntries.length === 0 && (
            <p className="mc-empty">No approved knowledge entries yet.</p>
          )
        )}
      </div>

      <div className="panel mc-card">
        <div className="mc-head">
          <h2>AI Mission Control</h2>
          <div className="radar-badges">
            <span className="badge billing-status-warn tabular-nums">
              {awaitingCount} awaiting
            </span>
            <button
              type="button"
              className="button primary"
              onClick={() => setShowTaskForm((v) => !v)}
            >
              {showTaskForm ? "Cancel" : "+ New AI Task"}
            </button>
          </div>
        </div>

        {showTaskForm && (
          <form className="inline-form" onSubmit={handleCreateTask}>
            <div className="inline-form-grid">
              <div className="sb-field">
                <label htmlFor="mc-role-key">Worker role key</label>
                <input
                  id="mc-role-key"
                  type="text"
                  required
                  value={workerRoleKey}
                  onChange={(e) => setWorkerRoleKey(e.target.value)}
                />
              </div>
              <div className="sb-field">
                <label htmlFor="mc-task-type">Task type</label>
                <input
                  id="mc-task-type"
                  type="text"
                  required
                  value={taskType}
                  onChange={(e) => setTaskType(e.target.value)}
                />
              </div>
            </div>
            <div className="sb-field">
              <label htmlFor="mc-task-prompt">
                Task instructions / context
              </label>
              <textarea
                id="mc-task-prompt"
                rows={2}
                placeholder="Draft outreach angle or research objective..."
                value={taskPrompt}
                onChange={(e) => setTaskPrompt(e.target.value)}
              />
            </div>
            <div className="inline-form-actions">
              <button
                type="submit"
                className="button primary"
                disabled={busyKey === "task:new"}
              >
                {busyKey === "task:new" ? "Running draft…" : "Run Draft Task"}
              </button>
            </div>
          </form>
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
                      disabled={busyKey === `task:${task.id}`}
                      onClick={() => void handleReview(task.id, "approve")}
                    >
                      Approve
                    </button>
                    <button
                      type="button"
                      className="button"
                      disabled={busyKey === `task:${task.id}`}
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

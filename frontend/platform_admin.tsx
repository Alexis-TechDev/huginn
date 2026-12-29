import { useCallback, useEffect, useState, type FormEvent } from "react";
import { createRoot } from "react-dom/client";

type PlatformRoleItem = {
  id: number;
  user_id: number;
  role: string;
  status: string;
  granted_by_user_id: number | null;
  revoked_by_user_id: number | null;
  revoked_at: string | null;
  created_at: string | null;
};

type SupportSessionItem = {
  id: number;
  customer_account_id: number;
  target_user_id: number;
  support_admin_user_id: number;
  approved_by_user_id: number | null;
  access_mode: string;
  reason: string;
  status: string;
  expires_at: string | null;
  activated_at: string | null;
  revoked_by_user_id: number | null;
  revoked_at: string | null;
  created_at: string | null;
};

type TransientEnrollment = {
  totp_secret: string;
  otpauth_uri: string;
  recovery_codes: string[];
};

type PlatformAdminProps = {
  initialRoles: string[];
  initialMfaEnrolled: boolean;
  initialMfaVerified: boolean;
  initialCsrfToken: string;
};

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

function statusBadgeClass(status: string): string {
  if (status === "active") return "badge billing-status-ok";
  if (status === "pending_approval") return "badge billing-status-warn";
  return "badge status-danger";
}

function PlatformAdminConsole({
  initialRoles,
  initialMfaEnrolled,
  initialMfaVerified,
  initialCsrfToken,
}: PlatformAdminProps) {
  const [csrfToken, setCsrfToken] = useState(initialCsrfToken);
  const [mfaEnrolled, setMfaEnrolled] = useState(initialMfaEnrolled);
  const [mfaVerified, setMfaVerified] = useState(initialMfaVerified);
  const [stepUpExpiresAt, setStepUpExpiresAt] = useState<string | null>(null);

  // Strictly transient in-memory enrollment payload (never persisted/logged)
  const [enrollment, setEnrollment] = useState<TransientEnrollment | null>(
    null,
  );

  // MFA verification form
  const [verifyMode, setVerifyMode] = useState<"totp" | "recovery">("totp");
  const [totpCode, setTotpCode] = useState("");
  const [recoveryCode, setRecoveryCode] = useState("");

  // Privileged data (loaded only after MFA step-up)
  const [roles, setRoles] = useState<PlatformRoleItem[] | null>(null);
  const [rolesForbidden, setRolesForbidden] = useState(false);
  const [sessions, setSessions] = useState<SupportSessionItem[] | null>(null);
  const [sessionsForbidden, setSessionsForbidden] = useState(false);

  // Grant Role form
  const [showRoleForm, setShowRoleForm] = useState(false);
  const [grantUserId, setGrantUserId] = useState("");
  const [grantRole, setGrantRole] = useState("support_admin");

  // Support Session form
  const [showSessionForm, setShowSessionForm] = useState(false);
  const [sessAccountSlug, setSessAccountSlug] = useState("");
  const [sessTargetUserId, setSessTargetUserId] = useState("");
  const [sessAccessMode, setSessAccessMode] = useState("customer_consented");
  const [sessTtlMinutes, setSessTtlMinutes] = useState("30");
  const [sessReason, setSessReason] = useState("");

  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  const [statusNotice, setStatusNotice] = useState<string | null>(null);

  const canManageRoles = initialRoles.includes("super_admin");
  const canViewRoles =
    canManageRoles || initialRoles.includes("security_admin");
  const canCreateSessions =
    canManageRoles || initialRoles.includes("support_admin");
  const canViewSessions =
    canCreateSessions || initialRoles.includes("security_admin");

  useEffect(() => {
    return () => {
      setEnrollment(null);
    };
  }, []);

  const loadPrivilegedData = useCallback(async () => {
    const opts: RequestInit = {
      credentials: "same-origin",
      headers: { Accept: "application/json" },
    };

    const tasks: Promise<void>[] = [];

    if (canViewRoles) {
      tasks.push(
        (async () => {
          const res = await fetch("/platform_admin/roles", opts);
          if (res.status === 403) {
            const body = (await res.json().catch(() => ({}))) as {
              error?: string;
            };
            if (body.error === "mfa_step_up_required") {
              setMfaVerified(false);
            } else {
              setRolesForbidden(true);
            }
            return;
          }
          if (res.ok) {
            const data = (await res.json()) as { roles?: PlatformRoleItem[] };
            setRoles(Array.isArray(data.roles) ? data.roles : []);
            setRolesForbidden(false);
          }
        })(),
      );
    }

    if (canViewSessions) {
      tasks.push(
        (async () => {
          const res = await fetch("/platform_admin/support_sessions", opts);
          if (res.status === 403) {
            const body = (await res.json().catch(() => ({}))) as {
              error?: string;
            };
            if (body.error === "mfa_step_up_required") {
              setMfaVerified(false);
            } else {
              setSessionsForbidden(true);
            }
            return;
          }
          if (res.ok) {
            const data = (await res.json()) as {
              support_sessions?: SupportSessionItem[];
            };
            setSessions(
              Array.isArray(data.support_sessions) ? data.support_sessions : [],
            );
            setSessionsForbidden(false);
          }
        })(),
      );
    }

    await Promise.all(tasks);
  }, [canViewRoles, canViewSessions]);

  useEffect(() => {
    if (mfaVerified) {
      void loadPrivilegedData();
    }
  }, [mfaVerified, loadPrivilegedData]);

  async function postJson<T>(
    key: string,
    url: string,
    body?: Record<string, unknown>,
  ): Promise<T | null> {
    setBusyKey(key);
    setErrorMessage(null);
    setStatusNotice(null);
    try {
      const headers: Record<string, string> = {
        Accept: "application/json",
      };
      if (body) headers["Content-Type"] = "application/json";
      if (csrfToken) headers["X-CSRF-Token"] = csrfToken;

      const res = await fetch(url, {
        method: "POST",
        credentials: "same-origin",
        headers,
        body: body ? JSON.stringify(body) : undefined,
      });

      if (!res.ok) {
        let message = `Request failed (HTTP ${res.status}).`;
        try {
          const errJson = (await res.json()) as {
            error?: string;
            message?: string;
          };
          if (errJson?.error === "mfa_step_up_required") {
            setMfaVerified(false);
          }
          if (errJson?.message) message = errJson.message;
        } catch {
          // Keep default error message
        }
        setErrorMessage(message);
        return null;
      }

      return (await res.json()) as T;
    } catch {
      setErrorMessage("Network error communicating with Platform Admin API.");
      return null;
    } finally {
      setBusyKey(null);
    }
  }

  async function handleEnrollMfa() {
    setEnrollment(null);
    const data = await postJson<{
      mfa?: {
        enabled?: boolean;
        totp_secret?: string;
        otpauth_uri?: string;
        recovery_codes?: string[];
      };
    }>("mfa:enroll", "/platform_admin/mfa/enroll");
    if (
      data?.mfa?.totp_secret &&
      data.mfa.otpauth_uri &&
      Array.isArray(data.mfa.recovery_codes)
    ) {
      setMfaEnrolled(true);
      setEnrollment({
        totp_secret: data.mfa.totp_secret,
        otpauth_uri: data.mfa.otpauth_uri,
        recovery_codes: data.mfa.recovery_codes,
      });
      setStatusNotice(
        "TOTP MFA enrolled. Save the secret and recovery codes now, then verify below to unlock this session.",
      );
    }
  }

  async function handleVerifyMfa(event: FormEvent) {
    event.preventDefault();
    const payload =
      verifyMode === "totp"
        ? { code: totpCode.trim() }
        : { recovery_code: recoveryCode.trim() };

    const data = await postJson<{
      mfa?: {
        verified?: boolean;
        expires_at?: string;
        csrf_token?: string;
      };
    }>("mfa:verify", "/platform_admin/mfa/verify", payload);

    if (data?.mfa?.verified) {
      if (data.mfa.csrf_token) {
        setCsrfToken(data.mfa.csrf_token);
        const meta = document.querySelector('meta[name="csrf-token"]');
        if (meta) meta.setAttribute("content", data.mfa.csrf_token);
      }
      setMfaEnrolled(true);
      setMfaVerified(true);
      setStepUpExpiresAt(data.mfa.expires_at ?? null);
      setTotpCode("");
      setRecoveryCode("");
      setStatusNotice(
        "Privileged 15-minute MFA step-up session verified and active.",
      );
      await loadPrivilegedData();
    }
  }

  async function handleGrantRole(event: FormEvent) {
    event.preventDefault();
    const parsedUserId = Number.parseInt(grantUserId.trim(), 10);
    if (!Number.isInteger(parsedUserId) || parsedUserId <= 0) {
      setErrorMessage("Enter a valid numeric User ID.");
      return;
    }
    const data = await postJson<{ role?: PlatformRoleItem }>(
      "role:grant",
      "/platform_admin/roles",
      {
        user_id: parsedUserId,
        role: grantRole,
      },
    );
    if (data?.role) {
      setGrantUserId("");
      setShowRoleForm(false);
      setStatusNotice(
        `Granted ${data.role.role} to User #${data.role.user_id}.`,
      );
      await loadPrivilegedData();
    }
  }

  async function handleRevokeRole(roleId: number) {
    const data = await postJson<{ role?: PlatformRoleItem }>(
      `role:revoke:${roleId}`,
      `/platform_admin/roles/${roleId}/revoke`,
    );
    if (data?.role) {
      setStatusNotice(`Revoked role #${roleId}.`);
      await loadPrivilegedData();
    }
  }

  async function handleCreateSession(event: FormEvent) {
    event.preventDefault();
    const trimmedReason = sessReason.trim();
    if (trimmedReason.length < 20) {
      setErrorMessage(
        "Justification reason must be at least 20 characters for audit compliance.",
      );
      return;
    }
    const ttl = Number.parseInt(sessTtlMinutes, 10);
    if (!Number.isInteger(ttl) || ttl < 1 || ttl > 60) {
      setErrorMessage("Session TTL must be between 1 and 60 minutes.");
      return;
    }
    const targetId = Number.parseInt(sessTargetUserId.trim(), 10);
    if (!Number.isInteger(targetId) || targetId <= 0) {
      setErrorMessage("Enter a valid numeric Target User ID.");
      return;
    }

    const data = await postJson<{ support_session?: SupportSessionItem }>(
      "session:create",
      "/platform_admin/support_sessions",
      {
        account_slug: sessAccountSlug.trim(),
        target_user_id: targetId,
        access_mode: sessAccessMode,
        ttl_minutes: ttl,
        reason: trimmedReason,
      },
    );
    if (data?.support_session) {
      setSessAccountSlug("");
      setSessTargetUserId("");
      setSessReason("");
      setSessTtlMinutes("30");
      setShowSessionForm(false);
      setStatusNotice(
        `Support access session #${data.support_session.id} created (${data.support_session.status}).`,
      );
      await loadPrivilegedData();
    }
  }

  async function handleRevokeSession(sessionId: number) {
    const data = await postJson<{ support_session?: SupportSessionItem }>(
      `session:revoke:${sessionId}`,
      `/platform_admin/support_sessions/${sessionId}/revoke`,
    );
    if (data?.support_session) {
      setStatusNotice(`Support access session #${sessionId} revoked.`);
      await loadPrivilegedData();
    }
  }

  return (
    <div className="pa-shell">
      <section className="panel pa-panel" aria-label="Operator Identity">
        <div className="pa-status-strip">
          <div>
            <span className="pa-label">Active Platform Roles</span>
            <div className="pa-role-pills">
              {initialRoles.map((role) => (
                <span key={role} className="badge pa-role-badge">
                  {role}
                </span>
              ))}
            </div>
          </div>
          <div className="pa-status-badges">
            <span
              className={
                mfaEnrolled
                  ? "badge billing-status-ok"
                  : "badge billing-status-warn"
              }
            >
              MFA: {mfaEnrolled ? "Enrolled" : "Not Enrolled"}
            </span>
            <span
              className={
                mfaVerified ? "badge billing-status-ok" : "badge status-danger"
              }
            >
              Step-Up: {mfaVerified ? "Verified (15m)" : "Locked"}
            </span>
          </div>
        </div>
        {stepUpExpiresAt && mfaVerified && (
          <p className="mc-meta">
            Privileged session expires at{" "}
            <span className="tabular-nums">
              {formatDateTime(stepUpExpiresAt)}
            </span>
            . Zero customer workspace navigation is mounted on this surface.
          </p>
        )}
      </section>

      {errorMessage && (
        <p className="mc-error" role="alert">
          {errorMessage}
        </p>
      )}
      {statusNotice && (
        <p className="pa-notice" role="status">
          {statusNotice}
        </p>
      )}

      {/* Section 1: MFA Enrollment & Step-Up Gate */}
      <section
        className="panel pa-panel"
        aria-label="MFA Enrollment and Step-Up Gate"
      >
        <div className="radar-head">
          <h2>1. TOTP MFA Enrollment &amp; Step-Up Verification</h2>
          <button
            type="button"
            className="button"
            disabled={busyKey === "mfa:enroll"}
            onClick={() => void handleEnrollMfa()}
          >
            {busyKey === "mfa:enroll"
              ? "Enrolling..."
              : mfaEnrolled
                ? "Rotate / Re-Enroll TOTP MFA"
                : "Enroll TOTP MFA"}
          </button>
        </div>

        {enrollment && (
          <div className="pa-secret-panel" role="status">
            <div className="mc-task-top">
              <strong>
                One-Time TOTP Enrollment Material — Copy Now (Never Shown Again)
              </strong>
              <button
                type="button"
                className="button"
                onClick={() => setEnrollment(null)}
              >
                Clear / Dismiss
              </button>
            </div>
            <p className="mc-meta">
              Held strictly in transient memory; never stored in browser storage
              or logs.
            </p>
            <div className="pa-secret-block">
              <span className="pa-label">Base32 TOTP Secret</span>
              <code className="eco-secret-code">{enrollment.totp_secret}</code>
            </div>
            <div className="pa-secret-block">
              <span className="pa-label">Authenticator Provisioning URI</span>
              <code className="eco-secret-code">{enrollment.otpauth_uri}</code>
            </div>
            <div className="pa-secret-block">
              <span className="pa-label">
                8 One-Time Recovery Codes (Store Offline)
              </span>
              <ul className="pa-recovery-grid">
                {enrollment.recovery_codes.map((code) => (
                  <li key={code}>
                    <code className="tabular-nums">{code}</code>
                  </li>
                ))}
              </ul>
            </div>
          </div>
        )}

        <form className="inline-form" onSubmit={handleVerifyMfa}>
          <div className="pa-mode-tabs" role="tablist" aria-label="MFA method">
            <button
              type="button"
              role="tab"
              className="button suite-tab"
              aria-selected={verifyMode === "totp"}
              onClick={() => setVerifyMode("totp")}
            >
              6-Digit TOTP Code
            </button>
            <button
              type="button"
              role="tab"
              className="button suite-tab"
              aria-selected={verifyMode === "recovery"}
              onClick={() => setVerifyMode("recovery")}
            >
              One-Time Recovery Code
            </button>
          </div>
          <div className="inline-form-grid">
            {verifyMode === "totp" ? (
              <label className="deal-stage-control">
                <span>6-Digit Authenticator Code</span>
                <input
                  type="text"
                  inputMode="numeric"
                  autoComplete="one-time-code"
                  required
                  value={totpCode}
                  onChange={(e) => setTotpCode(e.target.value)}
                  placeholder="123456"
                />
              </label>
            ) : (
              <label className="deal-stage-control">
                <span>Recovery Code</span>
                <input
                  type="text"
                  autoComplete="off"
                  required
                  value={recoveryCode}
                  onChange={(e) => setRecoveryCode(e.target.value)}
                  placeholder="ABCD-1234"
                />
              </label>
            )}
          </div>
          <div className="inline-form-actions">
            <button
              type="submit"
              className="button primary"
              disabled={busyKey === "mfa:verify"}
            >
              {busyKey === "mfa:verify"
                ? "Verifying..."
                : "Verify & Unlock Privileged Session"}
            </button>
          </div>
        </form>
      </section>

      {/* Section 2: Platform Admin Roles */}
      <section className="panel pa-panel" aria-label="Platform Admin Roles">
        <div className="radar-head">
          <h2>
            2. Platform Admin Roles{" "}
            {roles && <span className="tabular-nums">({roles.length})</span>}
          </h2>
          {mfaVerified && canManageRoles && (
            <button
              type="button"
              className="button primary"
              onClick={() => setShowRoleForm((prev) => !prev)}
            >
              {showRoleForm ? "Cancel" : "+ Grant Role"}
            </button>
          )}
        </div>

        {!mfaVerified ? (
          <p className="mc-empty">
            Complete TOTP MFA step-up verification above to view or manage
            Platform Admin roles.
          </p>
        ) : !canViewRoles || rolesForbidden ? (
          <p className="mc-empty">
            Your active platform role does not have permission to view Platform
            Admin roles.
          </p>
        ) : (
          <div className="ri-section">
            {showRoleForm && canManageRoles && (
              <form className="inline-form" onSubmit={handleGrantRole}>
                <div className="inline-form-grid">
                  <label className="deal-stage-control">
                    <span>Target User ID</span>
                    <input
                      type="number"
                      min="1"
                      required
                      value={grantUserId}
                      onChange={(e) => setGrantUserId(e.target.value)}
                      placeholder="115"
                    />
                  </label>
                  <label className="deal-stage-control">
                    <span>Platform Role</span>
                    <select
                      value={grantRole}
                      onChange={(e) => setGrantRole(e.target.value)}
                    >
                      <option value="support_admin">support_admin</option>
                      <option value="finance_admin">finance_admin</option>
                      <option value="security_admin">security_admin</option>
                      <option value="super_admin">super_admin</option>
                    </select>
                  </label>
                </div>
                <div className="inline-form-actions">
                  <button
                    type="submit"
                    className="button primary"
                    disabled={busyKey === "role:grant"}
                  >
                    {busyKey === "role:grant" ? "Granting..." : "Grant Role"}
                  </button>
                </div>
              </form>
            )}

            {roles && roles.length > 0 ? (
              <ul className="mc-list">
                {roles.map((r) => (
                  <li key={r.id} className="mc-task">
                    <div className="mc-task-top">
                      <div>
                        <span className="mc-row-title">
                          User{" "}
                          <span className="tabular-nums">#{r.user_id}</span> ·{" "}
                          {r.role}
                        </span>
                        <span className="mc-meta">
                          Role ID <span className="tabular-nums">#{r.id}</span>{" "}
                          · Created {formatDateTime(r.created_at)}
                          {r.revoked_at
                            ? ` · Revoked ${formatDateTime(r.revoked_at)}`
                            : ""}
                        </span>
                      </div>
                      <span className={statusBadgeClass(r.status)}>
                        {r.status}
                      </span>
                    </div>
                    {r.status === "active" && canManageRoles && (
                      <div className="mc-actions">
                        <button
                          type="button"
                          className="button"
                          disabled={busyKey === `role:revoke:${r.id}`}
                          onClick={() => void handleRevokeRole(r.id)}
                        >
                          Revoke
                        </button>
                      </div>
                    )}
                  </li>
                ))}
              </ul>
            ) : (
              <p className="mc-empty">No platform admin roles returned.</p>
            )}
          </div>
        )}
      </section>

      {/* Section 3: Audited Support Access Sessions */}
      <section
        className="panel pa-panel"
        aria-label="Audited Support Access Sessions"
      >
        <div className="radar-head">
          <h2>
            3. Audited Support Access Sessions{" "}
            {sessions && (
              <span className="tabular-nums">({sessions.length})</span>
            )}
          </h2>
          {mfaVerified && canCreateSessions && (
            <button
              type="button"
              className="button primary"
              onClick={() => setShowSessionForm((prev) => !prev)}
            >
              {showSessionForm ? "Cancel" : "+ Request Support Session"}
            </button>
          )}
        </div>

        {!mfaVerified ? (
          <p className="mc-empty">
            Complete TOTP MFA step-up verification above to view or request
            audited support access sessions.
          </p>
        ) : !canViewSessions || sessionsForbidden ? (
          <p className="mc-empty">
            Your active platform role does not have permission to view support
            access sessions.
          </p>
        ) : (
          <div className="ri-section">
            {showSessionForm && canCreateSessions && (
              <form className="inline-form" onSubmit={handleCreateSession}>
                <div className="inline-form-grid">
                  <label className="deal-stage-control">
                    <span>Customer Account Slug</span>
                    <input
                      type="text"
                      required
                      value={sessAccountSlug}
                      onChange={(e) => setSessAccountSlug(e.target.value)}
                      placeholder="dfs-primary"
                    />
                  </label>
                  <label className="deal-stage-control">
                    <span>Target User ID</span>
                    <input
                      type="number"
                      min="1"
                      required
                      value={sessTargetUserId}
                      onChange={(e) => setSessTargetUserId(e.target.value)}
                      placeholder="115"
                    />
                  </label>
                  <label className="deal-stage-control">
                    <span>Access Mode</span>
                    <select
                      value={sessAccessMode}
                      onChange={(e) => setSessAccessMode(e.target.value)}
                    >
                      <option value="customer_consented">
                        customer_consented (Owner Approval Required)
                      </option>
                      <option value="emergency_break_glass">
                        emergency_break_glass (Immediate · Audited)
                      </option>
                    </select>
                  </label>
                  <label className="deal-stage-control">
                    <span>TTL (1–60 Minutes)</span>
                    <input
                      type="number"
                      min="1"
                      max="60"
                      required
                      value={sessTtlMinutes}
                      onChange={(e) => setSessTtlMinutes(e.target.value)}
                    />
                  </label>
                </div>
                <label className="deal-stage-control">
                  <span>Audit Justification (min 20 characters)</span>
                  <textarea
                    rows={2}
                    required
                    minLength={20}
                    value={sessReason}
                    onChange={(e) => setSessReason(e.target.value)}
                    placeholder="Investigating tenant billing reconciliation discrepancy per support ticket #4821."
                  />
                </label>
                <div className="inline-form-actions">
                  <button
                    type="submit"
                    className="button primary"
                    disabled={busyKey === "session:create"}
                  >
                    {busyKey === "session:create"
                      ? "Submitting..."
                      : "Create Support Session"}
                  </button>
                </div>
              </form>
            )}

            {sessions && sessions.length > 0 ? (
              <ul className="mc-list">
                {sessions.map((s) => {
                  const canRevoke =
                    s.status === "pending_approval" || s.status === "active";
                  return (
                    <li key={s.id} className="mc-task">
                      <div className="mc-task-top">
                        <div>
                          <span className="mc-row-title">
                            Session{" "}
                            <span className="tabular-nums">#{s.id}</span> ·{" "}
                            {s.access_mode.replace(/_/g, " ")}
                          </span>
                          <span className="mc-meta">
                            Account{" "}
                            <span className="tabular-nums">
                              #{s.customer_account_id}
                            </span>{" "}
                            · Target User{" "}
                            <span className="tabular-nums">
                              #{s.target_user_id}
                            </span>{" "}
                            · Expires {formatDateTime(s.expires_at)}
                          </span>
                        </div>
                        <span className={statusBadgeClass(s.status)}>
                          {s.status.replace(/_/g, " ")}
                        </span>
                      </div>
                      <p className="mc-task-summary">{s.reason}</p>
                      {canRevoke && (
                        <div className="mc-actions">
                          <button
                            type="button"
                            className="button"
                            disabled={busyKey === `session:revoke:${s.id}`}
                            onClick={() => void handleRevokeSession(s.id)}
                          >
                            Revoke
                          </button>
                        </div>
                      )}
                    </li>
                  );
                })}
              </ul>
            ) : (
              <p className="mc-empty">No support access sessions recorded.</p>
            )}
          </div>
        )}
      </section>
    </div>
  );
}

function mountPlatformAdmin() {
  const rootEl = document.getElementById("platform-admin-root");
  if (!rootEl) return;

  const rolesAttr = rootEl.getAttribute("data-role") || "";
  const initialRoles = rolesAttr
    .split(",")
    .map((r) => r.trim())
    .filter(Boolean);
  const initialMfaEnrolled =
    rootEl.getAttribute("data-mfa-enrolled") === "true";
  const initialMfaVerified =
    rootEl.getAttribute("data-mfa-verified") === "true";
  const csrfMeta = document.querySelector('meta[name="csrf-token"]');
  const initialCsrfToken = csrfMeta?.getAttribute("content") || "";

  createRoot(rootEl).render(
    <PlatformAdminConsole
      initialRoles={initialRoles}
      initialMfaEnrolled={initialMfaEnrolled}
      initialMfaVerified={initialMfaVerified}
      initialCsrfToken={initialCsrfToken}
    />,
  );
}

mountPlatformAdmin();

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

type PlanVersionItem = {
  id: number;
  subscription_plan_id: number;
  version_number: number;
  currency: string;
  monthly_price_minor: number;
  annual_price_minor: number | null;
  business_limit: number | null;
  human_limit: number | null;
  ai_credits_monthly: number | null;
  discovery_monthly: number | null;
  storage_mb: number | null;
  feature_keys: string[];
  published: boolean;
  created_at: string | null;
};

type PlanItem = {
  id: number;
  code: string;
  name: string;
  active: boolean;
  created_at: string | null;
  versions: PlanVersionItem[];
};

type FeatureItem = {
  id: number;
  key: string;
  name: string;
  category: string;
  active: boolean;
};

type AccountItem = {
  id: number;
  slug: string;
  name: string;
  status: string;
  owner_user_id: number;
  owner_email: string | null;
  workspace_count: number;
  created_at: string | null;
};

type SystemUserItem = {
  id: number;
  username: string;
  email: string;
  confirmed_at: string | null;
  created_at: string | null;
  platform_roles: string[];
};

type TransientEnrollment = {
  totp_secret: string;
  otpauth_uri: string;
  recovery_codes: string[];
};

type AdminTab = "plans" | "accounts" | "users" | "roles_mfa" | "support";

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

function formatMoneyMinor(
  amountMinor: number | null,
  currency: string,
): string {
  if (amountMinor === null) return "—";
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

function statusBadgeClass(status: string): string {
  if (status === "active" || status === "published") {
    return "badge billing-status-ok";
  }
  if (
    status === "pending_approval" ||
    status === "suspended" ||
    status === "trial"
  ) {
    return "badge billing-status-warn";
  }
  return "badge status-danger";
}

function PlatformAdminConsole({
  initialRoles,
  initialMfaEnrolled,
  initialMfaVerified,
  initialCsrfToken,
}: PlatformAdminProps) {
  const [activeTab, setActiveTab] = useState<AdminTab>(
    initialMfaVerified ? "plans" : "roles_mfa",
  );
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
  const [plans, setPlans] = useState<PlanItem[] | null>(null);
  const [features, setFeatures] = useState<FeatureItem[]>([]);
  const [plansForbidden, setPlansForbidden] = useState(false);

  const [accounts, setAccounts] = useState<AccountItem[] | null>(null);
  const [accountsForbidden, setAccountsForbidden] = useState(false);

  const [users, setUsers] = useState<SystemUserItem[] | null>(null);
  const [usersForbidden, setUsersForbidden] = useState(false);

  const [roles, setRoles] = useState<PlatformRoleItem[] | null>(null);
  const [rolesForbidden, setRolesForbidden] = useState(false);

  const [sessions, setSessions] = useState<SupportSessionItem[] | null>(null);
  const [sessionsForbidden, setSessionsForbidden] = useState(false);

  // Plans & Pricing forms
  const [showPlanForm, setShowPlanForm] = useState(false);
  const [planCode, setPlanCode] = useState("");
  const [planName, setPlanName] = useState("");

  const [versioningPlanId, setVersioningPlanId] = useState<number | null>(null);
  const [verMonthlyNgn, setVerMonthlyNgn] = useState("75000");
  const [verAnnualNgn, setVerAnnualNgn] = useState("765000");
  const [verBusinessLimit, setVerBusinessLimit] = useState("3");
  const [verHumanLimit, setVerHumanLimit] = useState("10");
  const [verAiCredits, setVerAiCredits] = useState("5000");
  const [verDiscovery, setVerDiscovery] = useState("2000");
  const [verStorageMb, setVerStorageMb] = useState("5120");
  const [verFeatureKeys, setVerFeatureKeys] = useState<string[]>([]);

  // Create System User form
  const [showUserForm, setShowUserForm] = useState(false);
  const [newUsername, setNewUsername] = useState("");
  const [newUserEmail, setNewUserEmail] = useState("");
  const [newUserPassword, setNewUserPassword] = useState("");
  const [newUserConfirm, setNewUserConfirm] = useState(true);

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

  const isSuper = initialRoles.includes("super_admin");
  const isFinance = initialRoles.includes("finance_admin");
  const isSupport = initialRoles.includes("support_admin");
  const isSecurity = initialRoles.includes("security_admin");

  const canManagePlans = isSuper || isFinance;
  const canViewPlans = canManagePlans || isSecurity;
  const canManageAccounts = isSuper || isSupport || isFinance;
  const canViewAccounts = canManageAccounts || isSecurity;
  const canCreateUsers = isSuper;
  const canViewUsers = isSuper || isSecurity || isSupport;
  const canManageRoles = isSuper;
  const canViewRoles = isSuper || isSecurity;
  const canCreateSessions = isSuper || isSupport;
  const canViewSessions = canCreateSessions || isSecurity;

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

    if (canViewPlans) {
      tasks.push(
        (async () => {
          const res = await fetch("/platform_admin/plans", opts);
          if (res.status === 403) {
            const body = (await res.json().catch(() => ({}))) as {
              error?: string;
            };
            if (body.error === "mfa_step_up_required") {
              setMfaVerified(false);
            } else {
              setPlansForbidden(true);
            }
            return;
          }
          if (res.ok) {
            const data = (await res.json()) as {
              plans?: PlanItem[];
              features?: FeatureItem[];
            };
            setPlans(Array.isArray(data.plans) ? data.plans : []);
            setFeatures(Array.isArray(data.features) ? data.features : []);
            setPlansForbidden(false);
          }
        })(),
      );
    }

    if (canViewAccounts) {
      tasks.push(
        (async () => {
          const res = await fetch("/platform_admin/accounts", opts);
          if (res.status === 403) {
            const body = (await res.json().catch(() => ({}))) as {
              error?: string;
            };
            if (body.error === "mfa_step_up_required") {
              setMfaVerified(false);
            } else {
              setAccountsForbidden(true);
            }
            return;
          }
          if (res.ok) {
            const data = (await res.json()) as { accounts?: AccountItem[] };
            setAccounts(Array.isArray(data.accounts) ? data.accounts : []);
            setAccountsForbidden(false);
          }
        })(),
      );
    }

    if (canViewUsers) {
      tasks.push(
        (async () => {
          const res = await fetch("/platform_admin/users", opts);
          if (res.status === 403) {
            const body = (await res.json().catch(() => ({}))) as {
              error?: string;
            };
            if (body.error === "mfa_step_up_required") {
              setMfaVerified(false);
            } else {
              setUsersForbidden(true);
            }
            return;
          }
          if (res.ok) {
            const data = (await res.json()) as { users?: SystemUserItem[] };
            setUsers(Array.isArray(data.users) ? data.users : []);
            setUsersForbidden(false);
          }
        })(),
      );
    }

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
  }, [
    canViewPlans,
    canViewAccounts,
    canViewUsers,
    canViewRoles,
    canViewSessions,
  ]);

  useEffect(() => {
    if (mfaVerified) {
      void loadPrivilegedData();
    }
  }, [mfaVerified, loadPrivilegedData]);

  async function mutateJson<T>(
    key: string,
    method: "POST" | "PATCH",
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
        method,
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
    const data = await mutateJson<{
      mfa?: {
        enabled?: boolean;
        totp_secret?: string;
        otpauth_uri?: string;
        recovery_codes?: string[];
      };
    }>("mfa:enroll", "POST", "/platform_admin/mfa/enroll");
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

    const data = await mutateJson<{
      mfa?: {
        verified?: boolean;
        expires_at?: string;
        csrf_token?: string;
      };
    }>("mfa:verify", "POST", "/platform_admin/mfa/verify", payload);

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

  async function handleCreatePlan(event: FormEvent) {
    event.preventDefault();
    const data = await mutateJson<{ plan?: PlanItem }>(
      "plan:create",
      "POST",
      "/platform_admin/plans",
      {
        code: planCode.trim().toLowerCase(),
        name: planName.trim(),
        active: true,
      },
    );
    if (data?.plan) {
      setPlanCode("");
      setPlanName("");
      setShowPlanForm(false);
      setStatusNotice(`Subscription plan "${data.plan.name}" created.`);
      await loadPrivilegedData();
    }
  }

  function toggleVersionFeature(key: string) {
    setVerFeatureKeys((prev) =>
      prev.includes(key) ? prev.filter((k) => k !== key) : [...prev, key],
    );
  }

  async function handleCreatePlanVersion(event: FormEvent, planId: number) {
    event.preventDefault();
    const monthlyMinor = Math.max(
      0,
      Math.round((Number.parseFloat(verMonthlyNgn) || 0) * 100),
    );
    const annualParsed = Number.parseFloat(verAnnualNgn);
    const annualMinor =
      verAnnualNgn.trim() && Number.isFinite(annualParsed)
        ? Math.max(0, Math.round(annualParsed * 100))
        : null;

    const payload: Record<string, unknown> = {
      currency: "NGN",
      monthly_price_minor: monthlyMinor,
      annual_price_minor: annualMinor,
      business_limit: verBusinessLimit
        ? Number.parseInt(verBusinessLimit, 10)
        : null,
      human_limit: verHumanLimit ? Number.parseInt(verHumanLimit, 10) : null,
      ai_credits_monthly: verAiCredits
        ? Number.parseInt(verAiCredits, 10)
        : null,
      discovery_monthly: verDiscovery
        ? Number.parseInt(verDiscovery, 10)
        : null,
      storage_mb: verStorageMb ? Number.parseInt(verStorageMb, 10) : null,
      feature_keys: verFeatureKeys,
      published: true,
    };

    const data = await mutateJson<{ plan_version?: PlanVersionItem }>(
      `plan:version:${planId}`,
      "POST",
      `/platform_admin/plans/${planId}/versions`,
      payload,
    );
    if (data?.plan_version) {
      setVersioningPlanId(null);
      setVerFeatureKeys([]);
      setStatusNotice(
        `Published immutable plan version v${data.plan_version.version_number}.`,
      );
      await loadPrivilegedData();
    }
  }

  async function handleUpdateAccountStatus(accountId: number, status: string) {
    const data = await mutateJson<{ account?: AccountItem }>(
      `account:${accountId}:${status}`,
      "PATCH",
      `/platform_admin/accounts/${accountId}`,
      { status },
    );
    if (data?.account) {
      setStatusNotice(
        `Account "${data.account.name}" updated to ${data.account.status}.`,
      );
      await loadPrivilegedData();
    }
  }

  async function handleCreateUser(event: FormEvent) {
    event.preventDefault();
    const data = await mutateJson<{ user?: SystemUserItem }>(
      "user:create",
      "POST",
      "/platform_admin/users",
      {
        username: newUsername.trim(),
        email: newUserEmail.trim(),
        password: newUserPassword,
        confirm_immediately: newUserConfirm,
      },
    );
    if (data?.user) {
      setNewUsername("");
      setNewUserEmail("");
      setNewUserPassword("");
      setNewUserConfirm(true);
      setShowUserForm(false);
      setStatusNotice(
        `Created system user #${data.user.id} (${data.user.username}).`,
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
    const data = await mutateJson<{ role?: PlatformRoleItem }>(
      "role:grant",
      "POST",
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
    const data = await mutateJson<{ role?: PlatformRoleItem }>(
      `role:revoke:${roleId}`,
      "POST",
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

    const data = await mutateJson<{ support_session?: SupportSessionItem }>(
      "session:create",
      "POST",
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
    const data = await mutateJson<{ support_session?: SupportSessionItem }>(
      `session:revoke:${sessionId}`,
      "POST",
      `/platform_admin/support_sessions/${sessionId}/revoke`,
    );
    if (data?.support_session) {
      setStatusNotice(`Support access session #${sessionId} revoked.`);
      await loadPrivilegedData();
    }
  }

  function renderMfaLockNotice(sectionLabel: string) {
    return (
      <div className="mc-card">
        <p className="mc-empty">
          Complete 15-minute TOTP MFA step-up verification in{" "}
          <strong>Roles &amp; MFA</strong> to manage {sectionLabel}.
        </p>
        <div className="mc-actions">
          <button
            type="button"
            className="button primary"
            onClick={() => setActiveTab("roles_mfa")}
          >
            Go to Roles &amp; MFA
          </button>
        </div>
      </div>
    );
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

        <nav
          className="suite-tabs pa-nav-tabs"
          role="tablist"
          aria-label="Platform Administration sections"
        >
          <button
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={activeTab === "plans"}
            onClick={() => setActiveTab("plans")}
          >
            Plans &amp; Pricing{" "}
            {plans && <span className="tabular-nums">({plans.length})</span>}
          </button>
          <button
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={activeTab === "accounts"}
            onClick={() => setActiveTab("accounts")}
          >
            Customer Accounts{" "}
            {accounts && (
              <span className="tabular-nums">({accounts.length})</span>
            )}
          </button>
          <button
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={activeTab === "users"}
            onClick={() => setActiveTab("users")}
          >
            System Users{" "}
            {users && <span className="tabular-nums">({users.length})</span>}
          </button>
          <button
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={activeTab === "roles_mfa"}
            onClick={() => setActiveTab("roles_mfa")}
          >
            Roles &amp; MFA
          </button>
          <button
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={activeTab === "support"}
            onClick={() => setActiveTab("support")}
          >
            Support Sessions{" "}
            {sessions && (
              <span className="tabular-nums">({sessions.length})</span>
            )}
          </button>
        </nav>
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

      {/* Tab 1: Plans & Pricing */}
      {activeTab === "plans" && (
        <section className="panel pa-panel" aria-label="Plans and Pricing">
          <div className="radar-head">
            <h2>Plans &amp; Pricing</h2>
            {mfaVerified && canManagePlans && (
              <button
                type="button"
                className="button primary"
                onClick={() => setShowPlanForm((prev) => !prev)}
              >
                {showPlanForm ? "Cancel" : "+ New Plan"}
              </button>
            )}
          </div>

          {!mfaVerified ? (
            renderMfaLockNotice("Plans & Pricing")
          ) : !canViewPlans || plansForbidden ? (
            <p className="mc-empty">
              Your active platform role does not have permission to view
              subscription plans.
            </p>
          ) : (
            <div className="ri-section">
              {showPlanForm && canManagePlans && (
                <form className="inline-form" onSubmit={handleCreatePlan}>
                  <div className="inline-form-grid">
                    <label className="deal-stage-control">
                      <span>Plan Code (Slug)</span>
                      <input
                        type="text"
                        required
                        value={planCode}
                        onChange={(e) => setPlanCode(e.target.value)}
                        placeholder="growth-ng"
                      />
                    </label>
                    <label className="deal-stage-control">
                      <span>Plan Name</span>
                      <input
                        type="text"
                        required
                        value={planName}
                        onChange={(e) => setPlanName(e.target.value)}
                        placeholder="Growth Plan"
                      />
                    </label>
                  </div>
                  <div className="inline-form-actions">
                    <button
                      type="submit"
                      className="button primary"
                      disabled={busyKey === "plan:create"}
                    >
                      {busyKey === "plan:create"
                        ? "Creating..."
                        : "Create Plan"}
                    </button>
                  </div>
                </form>
              )}

              {plans && plans.length > 0 ? (
                <ul className="mc-list">
                  {plans.map((plan) => {
                    const isAddingVersion = versioningPlanId === plan.id;
                    return (
                      <li key={plan.id} className="mc-task">
                        <div className="mc-task-top">
                          <div>
                            <span className="mc-row-title">{plan.name}</span>
                            <span className="mc-meta">
                              Code:{" "}
                              <span className="tabular-nums">{plan.code}</span>{" "}
                              · {plan.versions.length} version(s)
                            </span>
                          </div>
                          <span
                            className={statusBadgeClass(
                              plan.active ? "active" : "revoked",
                            )}
                          >
                            {plan.active ? "active" : "inactive"}
                          </span>
                        </div>
                        {canManagePlans && (
                          <div className="mc-actions">
                            <button
                              type="button"
                              className="button"
                              onClick={() => {
                                setVersioningPlanId((prev) =>
                                  prev === plan.id ? null : plan.id,
                                );
                                setVerFeatureKeys([]);
                              }}
                            >
                              {isAddingVersion
                                ? "Cancel"
                                : "+ New Price Version"}
                            </button>
                          </div>
                        )}
                        {isAddingVersion && canManagePlans && (
                          <form
                            className="inline-form"
                            onSubmit={(e) =>
                              void handleCreatePlanVersion(e, plan.id)
                            }
                          >
                            <div className="inline-form-grid">
                              <label className="deal-stage-control">
                                <span>Monthly Price (NGN)</span>
                                <input
                                  type="number"
                                  min="0"
                                  step="1000"
                                  required
                                  value={verMonthlyNgn}
                                  onChange={(e) =>
                                    setVerMonthlyNgn(e.target.value)
                                  }
                                />
                              </label>
                              <label className="deal-stage-control">
                                <span>Annual Price (NGN)</span>
                                <input
                                  type="number"
                                  min="0"
                                  step="1000"
                                  value={verAnnualNgn}
                                  onChange={(e) =>
                                    setVerAnnualNgn(e.target.value)
                                  }
                                />
                              </label>
                              <label className="deal-stage-control">
                                <span>Workspaces Limit</span>
                                <input
                                  type="number"
                                  min="1"
                                  value={verBusinessLimit}
                                  onChange={(e) =>
                                    setVerBusinessLimit(e.target.value)
                                  }
                                />
                              </label>
                              <label className="deal-stage-control">
                                <span>Human Users Limit</span>
                                <input
                                  type="number"
                                  min="1"
                                  value={verHumanLimit}
                                  onChange={(e) =>
                                    setVerHumanLimit(e.target.value)
                                  }
                                />
                              </label>
                              <label className="deal-stage-control">
                                <span>Monthly AI Credits</span>
                                <input
                                  type="number"
                                  min="0"
                                  value={verAiCredits}
                                  onChange={(e) =>
                                    setVerAiCredits(e.target.value)
                                  }
                                />
                              </label>
                              <label className="deal-stage-control">
                                <span>Monthly Discovery Cap</span>
                                <input
                                  type="number"
                                  min="0"
                                  value={verDiscovery}
                                  onChange={(e) =>
                                    setVerDiscovery(e.target.value)
                                  }
                                />
                              </label>
                              <label className="deal-stage-control">
                                <span>Storage (MB)</span>
                                <input
                                  type="number"
                                  min="1"
                                  value={verStorageMb}
                                  onChange={(e) =>
                                    setVerStorageMb(e.target.value)
                                  }
                                />
                              </label>
                            </div>
                            {features.length > 0 && (
                              <div className="pa-feature-picker">
                                <span className="pa-label">
                                  Registered Features
                                </span>
                                <div className="pa-feature-grid">
                                  {features
                                    .filter((f) => f.active)
                                    .map((feat) => (
                                      <label
                                        key={feat.key}
                                        className="eco-checkbox"
                                      >
                                        <input
                                          type="checkbox"
                                          checked={verFeatureKeys.includes(
                                            feat.key,
                                          )}
                                          onChange={() =>
                                            toggleVersionFeature(feat.key)
                                          }
                                        />
                                        <span>
                                          {feat.name} ({feat.key})
                                        </span>
                                      </label>
                                    ))}
                                </div>
                              </div>
                            )}
                            <div className="inline-form-actions">
                              <button
                                type="submit"
                                className="button primary"
                                disabled={busyKey === `plan:version:${plan.id}`}
                              >
                                {busyKey === `plan:version:${plan.id}`
                                  ? "Publishing..."
                                  : "Publish Price Version"}
                              </button>
                            </div>
                          </form>
                        )}
                        {plan.versions.length > 0 && (
                          <ul className="pa-version-list">
                            {plan.versions.map((ver) => (
                              <li key={ver.id} className="pa-version-row">
                                <span className="tabular-nums">
                                  <strong>v{ver.version_number}</strong> ·{" "}
                                  {formatMoneyMinor(
                                    ver.monthly_price_minor,
                                    ver.currency,
                                  )}
                                  /mo ·{" "}
                                  {formatMoneyMinor(
                                    ver.annual_price_minor,
                                    ver.currency,
                                  )}
                                  /yr
                                </span>
                                <span className="mc-meta tabular-nums">
                                  Workspaces: {ver.business_limit ?? "∞"} ·
                                  Users: {ver.human_limit ?? "∞"} · AI Credits:{" "}
                                  {ver.ai_credits_monthly ?? "∞"} · Features:{" "}
                                  {ver.feature_keys.length}
                                </span>
                              </li>
                            ))}
                          </ul>
                        )}
                      </li>
                    );
                  })}
                </ul>
              ) : (
                <p className="mc-empty">No subscription plans defined yet.</p>
              )}

              <div className="mc-card">
                <h3 className="ri-subheading">
                  Registered Feature Catalog{" "}
                  <span className="tabular-nums">({features.length})</span>
                </h3>
                {features.length > 0 ? (
                  <div className="pa-role-pills">
                    {features.map((f) => (
                      <span key={f.key} className="badge account-role-badge">
                        {f.category}: {f.key}
                      </span>
                    ))}
                  </div>
                ) : (
                  <p className="mc-empty">No registered features found.</p>
                )}
              </div>
            </div>
          )}
        </section>
      )}

      {/* Tab 2: Customer Accounts */}
      {activeTab === "accounts" && (
        <section className="panel pa-panel" aria-label="Customer Accounts">
          <div className="radar-head">
            <h2>
              Customer Accounts{" "}
              {accounts && (
                <span className="tabular-nums">({accounts.length})</span>
              )}
            </h2>
          </div>

          {!mfaVerified ? (
            renderMfaLockNotice("Customer Accounts")
          ) : !canViewAccounts || accountsForbidden ? (
            <p className="mc-empty">
              Your active platform role does not have permission to view
              customer accounts.
            </p>
          ) : accounts && accounts.length > 0 ? (
            <ul className="mc-list">
              {accounts.map((acc) => (
                <li key={acc.id} className="mc-task">
                  <div className="mc-task-top">
                    <div>
                      <span className="mc-row-title">{acc.name}</span>
                      <span className="mc-meta">
                        <span className="tabular-nums">{acc.slug}</span> · Owner{" "}
                        {acc.owner_email || `User #${acc.owner_user_id}`} ·{" "}
                        <span className="tabular-nums">
                          {acc.workspace_count}
                        </span>{" "}
                        workspace(s)
                      </span>
                    </div>
                    <span className={statusBadgeClass(acc.status)}>
                      {acc.status}
                    </span>
                  </div>
                  {canManageAccounts && (
                    <div className="mc-actions">
                      {acc.status !== "active" && (
                        <button
                          type="button"
                          className="button primary"
                          disabled={busyKey === `account:${acc.id}:active`}
                          onClick={() =>
                            void handleUpdateAccountStatus(acc.id, "active")
                          }
                        >
                          Activate
                        </button>
                      )}
                      {acc.status !== "suspended" && (
                        <button
                          type="button"
                          className="button"
                          disabled={busyKey === `account:${acc.id}:suspended`}
                          onClick={() =>
                            void handleUpdateAccountStatus(acc.id, "suspended")
                          }
                        >
                          Suspend
                        </button>
                      )}
                      {acc.status !== "closed" && (
                        <button
                          type="button"
                          className="button"
                          disabled={busyKey === `account:${acc.id}:closed`}
                          onClick={() =>
                            void handleUpdateAccountStatus(acc.id, "closed")
                          }
                        >
                          Close
                        </button>
                      )}
                    </div>
                  )}
                </li>
              ))}
            </ul>
          ) : (
            <p className="mc-empty">
              0 customer accounts exist on this system.
            </p>
          )}
        </section>
      )}

      {/* Tab 3: System Users */}
      {activeTab === "users" && (
        <section className="panel pa-panel" aria-label="System Users">
          <div className="radar-head">
            <h2>
              System Users{" "}
              {users && <span className="tabular-nums">({users.length})</span>}
            </h2>
            {mfaVerified && canCreateUsers && (
              <button
                type="button"
                className="button primary"
                onClick={() => setShowUserForm((prev) => !prev)}
              >
                {showUserForm ? "Cancel" : "+ Create User"}
              </button>
            )}
          </div>

          {!mfaVerified ? (
            renderMfaLockNotice("System Users")
          ) : !canViewUsers || usersForbidden ? (
            <p className="mc-empty">
              Your active platform role does not have permission to view system
              users.
            </p>
          ) : (
            <div className="ri-section">
              {showUserForm && canCreateUsers && (
                <form className="inline-form" onSubmit={handleCreateUser}>
                  <div className="inline-form-grid">
                    <label className="deal-stage-control">
                      <span>Username</span>
                      <input
                        type="text"
                        required
                        value={newUsername}
                        onChange={(e) => setNewUsername(e.target.value)}
                        placeholder="operator_name"
                      />
                    </label>
                    <label className="deal-stage-control">
                      <span>Email</span>
                      <input
                        type="email"
                        required
                        value={newUserEmail}
                        onChange={(e) => setNewUserEmail(e.target.value)}
                        placeholder="user@example.com"
                      />
                    </label>
                    <label className="deal-stage-control">
                      <span>Temporary Password</span>
                      <input
                        type="password"
                        required
                        minLength={8}
                        value={newUserPassword}
                        onChange={(e) => setNewUserPassword(e.target.value)}
                        placeholder="Minimum 8 characters"
                      />
                    </label>
                  </div>
                  <label className="eco-checkbox">
                    <input
                      type="checkbox"
                      checked={newUserConfirm}
                      onChange={(e) => setNewUserConfirm(e.target.checked)}
                    />
                    <span>
                      Confirm email immediately (bypasses INVITATION_CODE)
                    </span>
                  </label>
                  <div className="inline-form-actions">
                    <button
                      type="submit"
                      className="button primary"
                      disabled={busyKey === "user:create"}
                    >
                      {busyKey === "user:create"
                        ? "Creating..."
                        : "Create User"}
                    </button>
                  </div>
                </form>
              )}

              {users && users.length > 0 ? (
                <ul className="mc-list">
                  {users.map((u) => (
                    <li key={u.id} className="mc-task">
                      <div className="mc-task-top">
                        <div>
                          <span className="mc-row-title">
                            <span className="tabular-nums">#{u.id}</span> ·{" "}
                            {u.username}
                          </span>
                          <span className="mc-meta">
                            {u.email} · Created {formatDateTime(u.created_at)}
                            {u.platform_roles.length > 0
                              ? ` · Roles: ${u.platform_roles.join(", ")}`
                              : ""}
                          </span>
                        </div>
                        <span
                          className={
                            u.confirmed_at
                              ? "badge billing-status-ok"
                              : "badge billing-status-warn"
                          }
                        >
                          {u.confirmed_at ? "Confirmed" : "Unconfirmed"}
                        </span>
                      </div>
                    </li>
                  ))}
                </ul>
              ) : (
                <p className="mc-empty">No system users found.</p>
              )}
            </div>
          )}
        </section>
      )}

      {/* Tab 4: Roles & MFA */}
      {activeTab === "roles_mfa" && (
        <div className="pa-shell">
          <section
            className="panel pa-panel"
            aria-label="MFA Enrollment and Step-Up Gate"
          >
            <div className="radar-head">
              <h2>TOTP MFA Enrollment &amp; Step-Up Verification</h2>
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
                    One-Time TOTP Enrollment Material — Copy Now (Never Shown
                    Again)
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
                  Held strictly in transient memory; never stored in browser
                  storage or logs.
                </p>
                <div className="pa-secret-block">
                  <span className="pa-label">Base32 TOTP Secret</span>
                  <code className="eco-secret-code">
                    {enrollment.totp_secret}
                  </code>
                </div>
                <div className="pa-secret-block">
                  <span className="pa-label">
                    Authenticator Provisioning URI
                  </span>
                  <code className="eco-secret-code">
                    {enrollment.otpauth_uri}
                  </code>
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
              <div
                className="pa-mode-tabs"
                role="tablist"
                aria-label="MFA method"
              >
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

          <section className="panel pa-panel" aria-label="Platform Admin Roles">
            <div className="radar-head">
              <h2>
                Platform Admin Roles{" "}
                {roles && (
                  <span className="tabular-nums">({roles.length})</span>
                )}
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
                Your active platform role does not have permission to view
                Platform Admin roles.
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
                          placeholder="1"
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
                        {busyKey === "role:grant"
                          ? "Granting..."
                          : "Grant Role"}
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
                              <span className="tabular-nums">#{r.user_id}</span>{" "}
                              · {r.role}
                            </span>
                            <span className="mc-meta">
                              Role ID{" "}
                              <span className="tabular-nums">#{r.id}</span> ·
                              Created {formatDateTime(r.created_at)}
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
        </div>
      )}

      {/* Tab 5: Support Sessions */}
      {activeTab === "support" && (
        <section
          className="panel pa-panel"
          aria-label="Audited Support Access Sessions"
        >
          <div className="radar-head">
            <h2>
              Audited Support Access Sessions{" "}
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
            renderMfaLockNotice("Support Access Sessions")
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
                        placeholder="customer-account-slug"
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
                        placeholder="2"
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
      )}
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

import { useCallback, useEffect, useState, type FormEvent } from "react";

type AgencyClientItem = {
  id: number;
  agency_business_id: number;
  client_customer_account_id: number;
  client_business_id: number;
  client_workspace_key: string | null;
  client_workspace_name: string | null;
  access_scope: string;
  status: string;
};

type WhiteLabelProfileItem = {
  id: number;
  brand_name: string;
  custom_domain: string | null;
  primary_color_hex: string;
  accent_color_hex: string;
  logo_url: string | null;
  support_email: string | null;
  powered_by_visible: boolean;
};

type MarketplaceTemplateItem = {
  id: number;
  business_id: number;
  slug: string;
  title: string;
  category: string;
  visibility: string;
  status: string;
  description: string | null;
  install_count: number;
};

type ApiKeyItem = {
  id: number;
  name: string;
  key_prefix: string;
  scopes: string[];
  status: string;
  expires_at: string | null;
  last_used_at: string | null;
};

type WebhookEndpointItem = {
  id: number;
  url: string;
  signing_secret_prefix: string;
  events: string[];
  status: string;
};

type EcosystemTab =
  "agency" | "whitelabel" | "marketplace" | "keys" | "webhooks";

export type EcosystemSuiteProps = {
  accountSlug: string;
  workspaceKey: string;
  csrfToken?: string;
};

const ALLOWED_API_SCOPES = [
  "opportunities:read",
  "opportunities:write",
  "deals:read",
  "metrics:read",
  "content:read",
] as const;

const HEX_COLOR_RE = /^#[0-9A-Fa-f]{6}$/;

function isSafeHttpsUrl(value: string | null | undefined): boolean {
  if (!value) return false;
  try {
    const u = new URL(value);
    return u.protocol === "https:" && Boolean(u.hostname);
  } catch {
    return false;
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

function activeRevokedClass(status: string): string {
  return status === "active"
    ? "badge billing-status-ok"
    : "badge status-danger";
}

function templateStatusClass(status: string): string {
  if (status === "published") return "badge billing-status-ok";
  if (status === "draft") return "badge status-info";
  return "badge status-danger";
}

function webhookStatusClass(status: string): string {
  if (status === "active") return "badge billing-status-ok";
  if (status === "paused") return "badge billing-status-warn";
  return "badge status-danger";
}

export function EcosystemSuitePanel({
  accountSlug,
  workspaceKey,
  csrfToken,
}: EcosystemSuiteProps) {
  const [agencyClients, setAgencyClients] = useState<AgencyClientItem[] | null>(
    null,
  );
  const [whiteLabel, setWhiteLabel] = useState<WhiteLabelProfileItem | null>(
    null,
  );
  const [templates, setTemplates] = useState<MarketplaceTemplateItem[] | null>(
    null,
  );
  const [apiKeys, setApiKeys] = useState<ApiKeyItem[] | null>(null);
  const [webhooks, setWebhooks] = useState<WebhookEndpointItem[] | null>(null);
  const [activeTab, setActiveTab] = useState<EcosystemTab>("agency");
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [actionError, setActionError] = useState<string | null>(null);
  const [statusNotice, setStatusNotice] = useState<string | null>(null);

  // Agency client link form
  const [showAgencyForm, setShowAgencyForm] = useState(false);
  const [clientWorkspaceKey, setClientWorkspaceKey] = useState("");
  const [clientAccessScope, setClientAccessScope] = useState("read_only");

  // Marketplace template form
  const [showTemplateForm, setShowTemplateForm] = useState(false);
  const [tplTitle, setTplTitle] = useState("");
  const [tplSlug, setTplSlug] = useState("");
  const [tplCategory, setTplCategory] = useState("brain_playbook");
  const [tplVisibility, setTplVisibility] = useState("account");
  const [tplDescription, setTplDescription] = useState("");

  // White-label form state
  const [brandName, setBrandName] = useState("");
  const [customDomain, setCustomDomain] = useState("");
  const [primaryHex, setPrimaryHex] = useState("#C9A227");
  const [accentHex, setAccentHex] = useState("#111111");
  const [logoUrl, setLogoUrl] = useState("");
  const [supportEmail, setSupportEmail] = useState("");
  const [poweredByVisible, setPoweredByVisible] = useState(true);

  // Issue API key form & transient one-time secret (never persisted/logged)
  const [newKeyName, setNewKeyName] = useState("");
  const [newKeyScopes, setNewKeyScopes] = useState<string[]>(["metrics:read"]);
  const [issuedKey, setIssuedKey] = useState<string | null>(null);

  // Register webhook form & transient one-time secret (never persisted/logged)
  const [newWebhookUrl, setNewWebhookUrl] = useState("");
  const [newWebhookEvents, setNewWebhookEvents] = useState("deal.won");
  const [issuedSecret, setIssuedSecret] = useState<string | null>(null);

  const accountBase = `/api/v1/revenue_os/accounts/${encodeURIComponent(
    accountSlug,
  )}`;
  const workspaceBase = `${accountBase}/workspaces/${encodeURIComponent(
    workspaceKey,
  )}`;

  const syncWhiteLabelForm = useCallback(
    (profile: WhiteLabelProfileItem | null) => {
      if (!profile) {
        setBrandName("");
        setCustomDomain("");
        setPrimaryHex("#C9A227");
        setAccentHex("#111111");
        setLogoUrl("");
        setSupportEmail("");
        setPoweredByVisible(true);
        return;
      }
      setBrandName(profile.brand_name || "");
      setCustomDomain(profile.custom_domain || "");
      setPrimaryHex(profile.primary_color_hex || "#C9A227");
      setAccentHex(profile.accent_color_hex || "#111111");
      setLogoUrl(profile.logo_url || "");
      setSupportEmail(profile.support_email || "");
      setPoweredByVisible(profile.powered_by_visible);
    },
    [],
  );

  const loadEcosystem = useCallback(
    async (signal?: AbortSignal) => {
      try {
        const opts: RequestInit = {
          credentials: "same-origin",
          headers: { Accept: "application/json" },
          signal,
        };
        const [wlRes, agRes, tplRes, keyRes, whRes] = await Promise.all([
          fetch(`${accountBase}/white_label_profile`, opts),
          fetch(`${workspaceBase}/agency_clients`, opts),
          fetch(`${workspaceBase}/marketplace_templates`, opts),
          fetch(`${workspaceBase}/api_keys`, opts),
          fetch(`${workspaceBase}/webhook_endpoints`, opts),
        ]);

        if (!agRes.ok || !tplRes.ok || !keyRes.ok || !whRes.ok) {
          setAgencyClients(null);
          setTemplates(null);
          setApiKeys(null);
          setWebhooks(null);
          return;
        }

        const agJson = (await agRes.json()) as {
          agency_clients?: AgencyClientItem[];
        };
        const tplJson = (await tplRes.json()) as {
          marketplace_templates?: MarketplaceTemplateItem[];
        };
        const keyJson = (await keyRes.json()) as { api_keys?: ApiKeyItem[] };
        const whJson = (await whRes.json()) as {
          webhook_endpoints?: WebhookEndpointItem[];
        };

        if (
          !Array.isArray(agJson?.agency_clients) ||
          !Array.isArray(tplJson?.marketplace_templates) ||
          !Array.isArray(keyJson?.api_keys) ||
          !Array.isArray(whJson?.webhook_endpoints)
        ) {
          setAgencyClients(null);
          setTemplates(null);
          setApiKeys(null);
          setWebhooks(null);
          return;
        }

        let wlProfile: WhiteLabelProfileItem | null = null;
        if (wlRes.ok) {
          const wlJson = (await wlRes.json()) as {
            white_label_profile?: WhiteLabelProfileItem | null;
          };
          wlProfile = wlJson?.white_label_profile ?? null;
        } else if (wlRes.status !== 404) {
          setAgencyClients(null);
          return;
        }

        setWhiteLabel(wlProfile);
        syncWhiteLabelForm(wlProfile);
        setAgencyClients(agJson.agency_clients);
        setTemplates(tplJson.marketplace_templates);
        setApiKeys(keyJson.api_keys);
        setWebhooks(whJson.webhook_endpoints);
      } catch {
        setAgencyClients(null);
        setTemplates(null);
        setApiKeys(null);
        setWebhooks(null);
      }
    },
    [accountBase, workspaceBase, syncWhiteLabelForm],
  );

  useEffect(() => {
    const controller = new AbortController();
    setActionError(null);
    setStatusNotice(null);
    setIssuedKey(null);
    setIssuedSecret(null);
    void loadEcosystem(controller.signal);
    return () => {
      controller.abort();
      setIssuedKey(null);
      setIssuedSecret(null);
    };
  }, [loadEcosystem]);

  function switchTab(next: EcosystemTab) {
    setActiveTab(next);
    setActionError(null);
    setStatusNotice(null);
    setIssuedKey(null);
    setIssuedSecret(null);
  }

  async function requestJson<T>(
    key: string,
    method: "POST" | "PATCH",
    url: string,
    body?: Record<string, unknown>,
  ): Promise<T | null> {
    setBusyKey(key);
    setActionError(null);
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
        let message = `Unable to complete action (HTTP ${res.status}).`;
        try {
          const errJson = (await res.json()) as { message?: string };
          if (errJson?.message) message = errJson.message;
        } catch {
          // Keep default error message
        }
        setActionError(message);
        return null;
      }

      const data = (await res.json()) as T;
      await loadEcosystem();
      return data;
    } catch {
      setActionError("Network error while updating ecosystem resource.");
      return null;
    } finally {
      setBusyKey(null);
    }
  }

  async function handleLinkAgencyClient(event: FormEvent) {
    event.preventDefault();
    const res = await requestJson<{ agency_client?: AgencyClientItem }>(
      "agency:create",
      "POST",
      `${workspaceBase}/agency_clients`,
      {
        client_workspace_key: clientWorkspaceKey.trim(),
        access_scope: clientAccessScope,
      },
    );
    if (res?.agency_client) {
      setClientWorkspaceKey("");
      setClientAccessScope("read_only");
      setShowAgencyForm(false);
      setStatusNotice("Agency client workspace linked.");
    }
  }

  async function handleCreateTemplate(event: FormEvent) {
    event.preventDefault();
    const payload: Record<string, unknown> = {
      title: tplTitle.trim(),
      slug: tplSlug.trim().toLowerCase(),
      category: tplCategory,
      visibility: tplVisibility,
      payload: {},
    };
    if (tplDescription.trim()) payload.description = tplDescription.trim();
    const res = await requestJson<{
      marketplace_template?: MarketplaceTemplateItem;
    }>(
      "marketplace:create",
      "POST",
      `${workspaceBase}/marketplace_templates`,
      payload,
    );
    if (res?.marketplace_template) {
      setTplTitle("");
      setTplSlug("");
      setTplDescription("");
      setShowTemplateForm(false);
      setStatusNotice("Marketplace template drafted.");
    }
  }

  async function handleSaveWhiteLabel(event: FormEvent) {
    event.preventDefault();
    const res = await requestJson<{
      white_label_profile?: WhiteLabelProfileItem;
    }>("whitelabel:save", "PATCH", `${accountBase}/white_label_profile`, {
      brand_name: brandName,
      custom_domain: customDomain.trim() || null,
      primary_color_hex: primaryHex.trim(),
      accent_color_hex: accentHex.trim(),
      logo_url: logoUrl.trim() || null,
      support_email: supportEmail.trim() || null,
      powered_by_visible: poweredByVisible,
    });
    if (res?.white_label_profile) {
      setStatusNotice("White-label branding saved.");
    }
  }

  async function handleIssueKey(event: FormEvent) {
    event.preventDefault();
    setIssuedKey(null);
    const res = await requestJson<{ plaintext_key?: string }>(
      "keys:issue",
      "POST",
      `${workspaceBase}/api_keys`,
      {
        name: newKeyName.trim(),
        scopes: newKeyScopes,
      },
    );
    if (res?.plaintext_key) {
      setIssuedKey(res.plaintext_key);
      setNewKeyName("");
    }
  }

  async function handleRegisterWebhook(event: FormEvent) {
    event.preventDefault();
    setIssuedSecret(null);
    const parsedEvents = newWebhookEvents
      .split(",")
      .map((s) => s.trim())
      .filter(Boolean);
    const res = await requestJson<{ signing_secret?: string }>(
      "webhooks:register",
      "POST",
      `${workspaceBase}/webhook_endpoints`,
      {
        url: newWebhookUrl.trim(),
        events: parsedEvents,
      },
    );
    if (res?.signing_secret) {
      setIssuedSecret(res.signing_secret);
      setNewWebhookUrl("");
    }
  }

  function toggleScope(scope: string) {
    setNewKeyScopes((prev) =>
      prev.includes(scope) ? prev.filter((s) => s !== scope) : [...prev, scope],
    );
  }

  if (!agencyClients || !templates || !apiKeys || !webhooks) return null;

  return (
    <section className="panel radar-panel" aria-label="Ecosystem Suite">
      <div className="radar-head">
        <h2>Ecosystem Suite</h2>
        <div
          className="suite-tabs"
          role="tablist"
          aria-label="Ecosystem suite sections"
        >
          <button
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={activeTab === "agency"}
            onClick={() => switchTab("agency")}
          >
            Agency Clients{" "}
            <span className="tabular-nums">({agencyClients.length})</span>
          </button>
          <button
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={activeTab === "whitelabel"}
            onClick={() => switchTab("whitelabel")}
          >
            White-Label
          </button>
          <button
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={activeTab === "marketplace"}
            onClick={() => switchTab("marketplace")}
          >
            Marketplace{" "}
            <span className="tabular-nums">({templates.length})</span>
          </button>
          <button
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={activeTab === "keys"}
            onClick={() => switchTab("keys")}
          >
            API Keys <span className="tabular-nums">({apiKeys.length})</span>
          </button>
          <button
            type="button"
            role="tab"
            className="button suite-tab"
            aria-selected={activeTab === "webhooks"}
            onClick={() => switchTab("webhooks")}
          >
            Webhooks <span className="tabular-nums">({webhooks.length})</span>
          </button>
        </div>
      </div>

      {actionError && (
        <p className="mc-error" role="alert">
          {actionError}
        </p>
      )}
      {statusNotice && (
        <p className="mc-meta" role="status">
          {statusNotice}
        </p>
      )}

      {activeTab === "agency" && (
        <div className="ri-section">
          <div className="mc-actions">
            <button
              type="button"
              className="button primary"
              onClick={() => setShowAgencyForm((prev) => !prev)}
            >
              {showAgencyForm ? "Cancel" : "+ Link Agency Client"}
            </button>
          </div>
          {showAgencyForm && (
            <form className="inline-form" onSubmit={handleLinkAgencyClient}>
              <div className="inline-form-grid">
                <label className="deal-stage-control">
                  <span>Client Workspace Key</span>
                  <input
                    type="text"
                    required
                    value={clientWorkspaceKey}
                    onChange={(e) => setClientWorkspaceKey(e.target.value)}
                    placeholder="client-workspace-key"
                  />
                </label>
                <label className="deal-stage-control">
                  <span>Access Scope</span>
                  <select
                    value={clientAccessScope}
                    onChange={(e) => setClientAccessScope(e.target.value)}
                  >
                    <option value="read_only">Read Only</option>
                    <option value="managed">Managed</option>
                  </select>
                </label>
              </div>
              <div className="inline-form-actions">
                <button
                  type="submit"
                  className="button primary"
                  disabled={busyKey === "agency:create"}
                >
                  {busyKey === "agency:create" ? "Linking..." : "Link Client"}
                </button>
              </div>
            </form>
          )}
          {agencyClients.length > 0 ? (
            <ul className="mc-list">
              {agencyClients.slice(0, 12).map((link) => {
                const isBusy = busyKey === `agency:${link.id}`;
                const label =
                  link.client_workspace_name ||
                  link.client_workspace_key ||
                  `Workspace #${link.client_business_id}`;
                return (
                  <li key={link.id} className="mc-task">
                    <div className="mc-task-top">
                      <div>
                        <span className="mc-row-title">{label}</span>
                        <span className="mc-meta">
                          Scope: {link.access_scope.replace("_", " ")} · Client
                          ID{" "}
                          <span className="tabular-nums">
                            #{link.client_business_id}
                          </span>
                        </span>
                      </div>
                      <span className={activeRevokedClass(link.status)}>
                        {link.status}
                      </span>
                    </div>
                    {link.status === "active" && (
                      <div className="mc-actions">
                        <button
                          type="button"
                          className="button"
                          disabled={isBusy}
                          onClick={() =>
                            void requestJson(
                              `agency:${link.id}`,
                              "POST",
                              `${workspaceBase}/agency_clients/${link.id}/revoke`,
                            )
                          }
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
            <p className="mc-empty">No linked agency client workspaces yet.</p>
          )}
        </div>
      )}

      {activeTab === "whitelabel" && (
        <form className="mc-card eco-form" onSubmit={handleSaveWhiteLabel}>
          <div className="eco-form-grid">
            <label className="deal-stage-control">
              <span>Brand Name</span>
              <input
                type="text"
                required
                value={brandName}
                onChange={(e) => setBrandName(e.target.value)}
                placeholder="Executive Brand Name"
              />
            </label>
            <label className="deal-stage-control">
              <span>Custom Domain</span>
              <input
                type="text"
                value={customDomain}
                onChange={(e) => setCustomDomain(e.target.value)}
                placeholder="os.example.com"
              />
            </label>
            <label className="deal-stage-control">
              <span>
                Primary Hex{" "}
                {HEX_COLOR_RE.test(primaryHex) && (
                  <span
                    className="eco-swatch"
                    style={{ backgroundColor: primaryHex }}
                    aria-hidden="true"
                  />
                )}
              </span>
              <input
                type="text"
                required
                value={primaryHex}
                onChange={(e) => setPrimaryHex(e.target.value)}
                placeholder="#C9A227"
              />
            </label>
            <label className="deal-stage-control">
              <span>
                Accent Hex{" "}
                {HEX_COLOR_RE.test(accentHex) && (
                  <span
                    className="eco-swatch"
                    style={{ backgroundColor: accentHex }}
                    aria-hidden="true"
                  />
                )}
              </span>
              <input
                type="text"
                required
                value={accentHex}
                onChange={(e) => setAccentHex(e.target.value)}
                placeholder="#111111"
              />
            </label>
            <label className="deal-stage-control">
              <span>HTTPS Logo URL</span>
              <input
                type="url"
                value={logoUrl}
                onChange={(e) => setLogoUrl(e.target.value)}
                placeholder="https://cdn.example.com/logo.svg"
              />
            </label>
            <label className="deal-stage-control">
              <span>Support Email</span>
              <input
                type="email"
                value={supportEmail}
                onChange={(e) => setSupportEmail(e.target.value)}
                placeholder="support@example.com"
              />
            </label>
          </div>

          {whiteLabel && isSafeHttpsUrl(whiteLabel.logo_url) && (
            <p className="mc-meta">
              Active Logo:{" "}
              <a
                className="crm-link"
                href={whiteLabel.logo_url ?? undefined}
                target="_blank"
                rel="noopener noreferrer"
              >
                {whiteLabel.logo_url}
              </a>
            </p>
          )}

          <label className="eco-checkbox">
            <input
              type="checkbox"
              checked={poweredByVisible}
              onChange={(e) => setPoweredByVisible(e.target.checked)}
            />
            <span>Show &ldquo;Powered by DFS RevenueOS&rdquo; badge</span>
          </label>

          <div className="mc-actions">
            <button
              type="submit"
              className="button primary"
              disabled={busyKey === "whitelabel:save"}
            >
              Save White-Label Profile
            </button>
          </div>
        </form>
      )}

      {activeTab === "marketplace" && (
        <div className="ri-section">
          <div className="mc-actions">
            <button
              type="button"
              className="button primary"
              onClick={() => setShowTemplateForm((prev) => !prev)}
            >
              {showTemplateForm ? "Cancel" : "+ New Template"}
            </button>
          </div>
          {showTemplateForm && (
            <form className="inline-form" onSubmit={handleCreateTemplate}>
              <div className="inline-form-grid">
                <label className="deal-stage-control">
                  <span>Template Title</span>
                  <input
                    type="text"
                    required
                    value={tplTitle}
                    onChange={(e) => setTplTitle(e.target.value)}
                    placeholder="Lagos B2B Pipeline Playbook"
                  />
                </label>
                <label className="deal-stage-control">
                  <span>Slug</span>
                  <input
                    type="text"
                    required
                    value={tplSlug}
                    onChange={(e) => setTplSlug(e.target.value)}
                    placeholder="lagos-b2b-playbook"
                  />
                </label>
                <label className="deal-stage-control">
                  <span>Category</span>
                  <select
                    value={tplCategory}
                    onChange={(e) => setTplCategory(e.target.value)}
                  >
                    <option value="brain_playbook">Brain Playbook</option>
                    <option value="funnel_blueprint">Funnel Blueprint</option>
                    <option value="content_pack">Content Pack</option>
                    <option value="sales_sequence">Sales Sequence</option>
                  </select>
                </label>
                <label className="deal-stage-control">
                  <span>Visibility</span>
                  <select
                    value={tplVisibility}
                    onChange={(e) => setTplVisibility(e.target.value)}
                  >
                    <option value="private">Private</option>
                    <option value="account">Account</option>
                    <option value="marketplace">Marketplace</option>
                  </select>
                </label>
              </div>
              <label className="deal-stage-control">
                <span>Description (Optional)</span>
                <textarea
                  rows={2}
                  value={tplDescription}
                  onChange={(e) => setTplDescription(e.target.value)}
                  placeholder="Reusable qualification rubric and outreach playbook."
                />
              </label>
              <div className="inline-form-actions">
                <button
                  type="submit"
                  className="button primary"
                  disabled={busyKey === "marketplace:create"}
                >
                  {busyKey === "marketplace:create"
                    ? "Saving..."
                    : "Draft Template"}
                </button>
              </div>
            </form>
          )}
          {templates.length > 0 ? (
            <ul className="mc-list">
              {templates.slice(0, 12).map((tpl) => {
                const isBusy = busyKey?.startsWith(`tpl:${tpl.id}:`);
                return (
                  <li key={tpl.id} className="mc-task">
                    <div className="mc-task-top">
                      <div>
                        <span className="mc-row-title">{tpl.title}</span>
                        <span className="mc-meta">
                          <span className="tabular-nums">{tpl.slug}</span> ·{" "}
                          {tpl.category.replace("_", " ")} · {tpl.visibility} ·{" "}
                          <span className="tabular-nums">
                            {tpl.install_count}
                          </span>{" "}
                          install(s)
                        </span>
                      </div>
                      <span className={templateStatusClass(tpl.status)}>
                        {tpl.status}
                      </span>
                    </div>
                    <div className="mc-actions">
                      {tpl.status === "draft" && (
                        <button
                          type="button"
                          className="button primary"
                          disabled={Boolean(isBusy)}
                          onClick={() =>
                            void requestJson(
                              `tpl:${tpl.id}:publish`,
                              "POST",
                              `${workspaceBase}/marketplace_templates/${tpl.id}/publish`,
                            )
                          }
                        >
                          Publish
                        </button>
                      )}
                      {tpl.status === "published" && (
                        <button
                          type="button"
                          className="button primary"
                          disabled={Boolean(isBusy)}
                          onClick={async () => {
                            const res = await requestJson<{
                              marketplace_template?: MarketplaceTemplateItem;
                            }>(
                              `tpl:${tpl.id}:install`,
                              "POST",
                              `${workspaceBase}/marketplace_templates/${tpl.id}/install`,
                            );
                            if (res?.marketplace_template) {
                              setStatusNotice(
                                `Installed blueprint "${tpl.title}".`,
                              );
                            }
                          }}
                        >
                          Install
                        </button>
                      )}
                    </div>
                  </li>
                );
              })}
            </ul>
          ) : (
            <p className="mc-empty">No marketplace templates available yet.</p>
          )}
        </div>
      )}

      {activeTab === "keys" && (
        <div className="ri-section">
          {issuedKey && (
            <div className="eco-secret-box" role="status">
              <p className="mc-row-title">
                One-Time API Key (copy now — never shown again)
              </p>
              <code className="eco-secret-code">{issuedKey}</code>
              <div className="mc-actions">
                <button
                  type="button"
                  className="button"
                  onClick={() => setIssuedKey(null)}
                >
                  Dismiss
                </button>
              </div>
            </div>
          )}

          <form className="mc-card eco-form" onSubmit={handleIssueKey}>
            <h3 className="ri-subheading">Issue Scoped API Key</h3>
            <label className="deal-stage-control">
              <span>Key Name</span>
              <input
                type="text"
                required
                value={newKeyName}
                onChange={(e) => setNewKeyName(e.target.value)}
                placeholder="Analytics Read Key"
              />
            </label>
            <div className="eco-scopes">
              {ALLOWED_API_SCOPES.map((scope) => (
                <label key={scope} className="eco-checkbox">
                  <input
                    type="checkbox"
                    checked={newKeyScopes.includes(scope)}
                    onChange={() => toggleScope(scope)}
                  />
                  <span>{scope}</span>
                </label>
              ))}
            </div>
            <div className="mc-actions">
              <button
                type="submit"
                className="button primary"
                disabled={busyKey === "keys:issue" || newKeyScopes.length === 0}
              >
                Issue API Key
              </button>
            </div>
          </form>

          {apiKeys.length > 0 ? (
            <ul className="mc-list">
              {apiKeys.slice(0, 12).map((k) => {
                const isBusy = busyKey === `key:${k.id}`;
                return (
                  <li key={k.id} className="mc-task">
                    <div className="mc-task-top">
                      <div>
                        <span className="mc-row-title">{k.name}</span>
                        <span className="mc-meta">
                          Prefix{" "}
                          <span className="tabular-nums">{k.key_prefix}…</span>{" "}
                          · Scopes: {k.scopes.join(", ")} · Last used:{" "}
                          {formatDateTime(k.last_used_at)}
                          {k.expires_at
                            ? ` · Expires: ${formatDateTime(k.expires_at)}`
                            : ""}
                        </span>
                      </div>
                      <span className={activeRevokedClass(k.status)}>
                        {k.status}
                      </span>
                    </div>
                    {k.status === "active" && (
                      <div className="mc-actions">
                        <button
                          type="button"
                          className="button"
                          disabled={isBusy}
                          onClick={() =>
                            void requestJson(
                              `key:${k.id}`,
                              "POST",
                              `${workspaceBase}/api_keys/${k.id}/revoke`,
                            )
                          }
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
            <p className="mc-empty">No workspace API keys issued yet.</p>
          )}
        </div>
      )}

      {activeTab === "webhooks" && (
        <div className="ri-section">
          <p className="mc-meta">
            Webhook endpoints are currently registry-only (outbound HTTP
            delivery remains disabled under active security governance).
          </p>

          {issuedSecret && (
            <div className="eco-secret-box" role="status">
              <p className="mc-row-title">
                One-Time Webhook Signing Secret (copy now — never shown again)
              </p>
              <code className="eco-secret-code">{issuedSecret}</code>
              <div className="mc-actions">
                <button
                  type="button"
                  className="button"
                  onClick={() => setIssuedSecret(null)}
                >
                  Dismiss
                </button>
              </div>
            </div>
          )}

          <form className="mc-card eco-form" onSubmit={handleRegisterWebhook}>
            <h3 className="ri-subheading">Register Webhook Endpoint</h3>
            <div className="eco-form-grid">
              <label className="deal-stage-control">
                <span>HTTPS Endpoint URL</span>
                <input
                  type="url"
                  required
                  value={newWebhookUrl}
                  onChange={(e) => setNewWebhookUrl(e.target.value)}
                  placeholder="https://hooks.example.com/revenue-os"
                />
              </label>
              <label className="deal-stage-control">
                <span>Events (comma-separated)</span>
                <input
                  type="text"
                  required
                  value={newWebhookEvents}
                  onChange={(e) => setNewWebhookEvents(e.target.value)}
                  placeholder="deal.won, opportunity.qualified"
                />
              </label>
            </div>
            <div className="mc-actions">
              <button
                type="submit"
                className="button primary"
                disabled={busyKey === "webhooks:register"}
              >
                Register Webhook
              </button>
            </div>
          </form>

          {webhooks.length > 0 ? (
            <ul className="mc-list">
              {webhooks.slice(0, 12).map((ep) => {
                const isBusy = busyKey?.startsWith(`wh:${ep.id}:`);
                return (
                  <li key={ep.id} className="mc-task">
                    <div className="mc-task-top">
                      <div>
                        <span className="mc-row-title">{ep.url}</span>
                        <span className="mc-meta">
                          Secret{" "}
                          <span className="tabular-nums">
                            {ep.signing_secret_prefix}…
                          </span>{" "}
                          · Events: {ep.events.join(", ")}
                        </span>
                      </div>
                      <span className={webhookStatusClass(ep.status)}>
                        {ep.status}
                      </span>
                    </div>
                    {ep.status !== "revoked" && (
                      <div className="mc-actions">
                        {ep.status === "active" && (
                          <button
                            type="button"
                            className="button"
                            disabled={Boolean(isBusy)}
                            onClick={() =>
                              void requestJson(
                                `wh:${ep.id}:paused`,
                                "PATCH",
                                `${workspaceBase}/webhook_endpoints/${ep.id}/status`,
                                { status: "paused" },
                              )
                            }
                          >
                            Pause
                          </button>
                        )}
                        {ep.status === "paused" && (
                          <button
                            type="button"
                            className="button primary"
                            disabled={Boolean(isBusy)}
                            onClick={() =>
                              void requestJson(
                                `wh:${ep.id}:active`,
                                "PATCH",
                                `${workspaceBase}/webhook_endpoints/${ep.id}/status`,
                                { status: "active" },
                              )
                            }
                          >
                            Resume
                          </button>
                        )}
                        <button
                          type="button"
                          className="button"
                          disabled={Boolean(isBusy)}
                          onClick={() =>
                            void requestJson(
                              `wh:${ep.id}:revoked`,
                              "PATCH",
                              `${workspaceBase}/webhook_endpoints/${ep.id}/status`,
                              { status: "revoked" },
                            )
                          }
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
            <p className="mc-empty">No webhook endpoints registered yet.</p>
          )}
        </div>
      )}
    </section>
  );
}

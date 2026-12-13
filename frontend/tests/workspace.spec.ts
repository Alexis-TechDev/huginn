import { test, expect, type Page } from "@playwright/test";
import AxeBuilder from "@axe-core/playwright";
import { mkdirSync } from "node:fs";

const preview = "http://dfs-workspace.test";
const shell = `<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="csrf-token" content="synthetic-token"><title>DFS Lead Intelligence</title>
<link rel="stylesheet" href="/dfs-v2/workspace.css">
<script type="module" src="/dfs-v2/workspace.js"></script></head><body class="workspace-page">
<div id="workspace" data-overview="/workspace/overview.json" data-crm="/lead_intelligence"
data-timeout-ms="15000" data-sign-in="/users/sign_in" data-sign-out="/users/sign_out" data-account="/users/edit"
data-agents="/agents" data-scenarios="/scenarios" data-events="/events">
<main><a href="/lead_intelligence">Open existing CRM</a></main></div></body></html>`;

const workspaces = [
  { key: "devforge", name: "DFS DevForge" },
  { key: "properties", name: "Alexis Prime Properties" },
];

const profileRoute = "/workspace/devforge/leads/123.json";
const profile = {
  business: "devforge",
  lead: {
    id: "123",
    title: "CRM fixture",
    source: "Fixture",
    score: 65,
    priority: "warm",
    status: "new",
    received_at: "2030-06-01T10:00:00Z",
    version: "v1",
    source_url: null,
    evidence: "Protected fixture evidence",
    intent: null,
    qualification: {},
    owner: "reviewer",
    reviewer: "reviewer",
    followup_at: null,
    activity: [],
    stages: [{ key: "qualified", label: "Qualified", status: "qualified" }],
    legacy_path: "/lead_intelligence/123?business=devforge",
  },
};

async function openCrmFixture(page: Page) {
  await mount(page);
  await page.route(`${preview}/workspace?**`, (route) =>
    route.fulfill({
      contentType: "text/html",
      body: shell.replace(
        'data-crm="/lead_intelligence"',
        'data-crm="/lead_intelligence" data-leads="/workspace/__business__/leads"',
      ),
    }),
  );
  await page.goto(`${preview}/workspace?business=devforge&page=lead&id=123`);
  await expect(page.getByText(profile.lead.evidence)).toBeVisible();
}

test("lead detail shows geographic evidence and its policy revision", async ({
  page,
}) => {
  await page.route(`${preview}${profileRoute}`, (route) =>
    route.fulfill({
      json: {
        ...profile,
        lead: {
          ...profile.lead,
          geography: {
            status: "primary",
            reason: "Evidence supports a primary market.",
            market: "Nigeria",
            dimension: "business_location",
            policy_revision: 2,
            evidence: [
              {
                dimension: "business_location",
                place: { label: "Lagos, Nigeria" },
                excerpt: "Lagos",
                verification: "explicit_claim",
                provenance: "source_statement",
              },
            ],
            reviewer_correction: {
              dimension: "business_location",
              place: { label: "Abuja, Nigeria" },
              reason: "The source clarified the service location.",
              observed_at: "2030-06-01T10:00:00Z",
              policy_revision: 2,
            },
          },
        },
      },
    }),
  );
  await openCrmFixture(page);
  await expect(
    page.getByRole("heading", { name: "Geographic assessment" }),
  ).toBeVisible();
  await expect(
    page.getByText(/Reviewer interpretation.*Abuja, Nigeria/),
  ).toBeVisible();
  await expect(page.getByText(/primary market/)).toBeVisible();
  await expect(page.getByText(/^Nigeria.*Policy revision 2/)).toBeVisible();
  await expect(
    page.getByText(/Lagos, Nigeria.*source statement/i),
  ).toBeVisible();
  await expect(
    page.getByRole("link", { name: /review geographic evidence/ }),
  ).toHaveAttribute("href", profile.lead.legacy_path);
});

for (const status of [401, 404, 409]) {
  test(`profile handles HTTP ${status} and recovery`, async ({ page }) => {
    let writes = 0;
    await page.route(`${preview}${profileRoute}`, (route) => {
      if (route.request().method() === "PATCH") {
        writes += 1;
        return route.fulfill({ status });
      }
      return route.fulfill({ json: profile });
    });
    await openCrmFixture(page);
    await page.getByLabel("Human note").fill("Unsaved CRM draft");
    await page.getByRole("button", { name: "Add internal note" }).click();
    if (status === 409) {
      await expect(
        page.getByRole("button", { name: "Add internal note" }),
      ).toBeHidden();
      await page.getByRole("button", { name: "Reload CRM data" }).click();
      await expect(page.getByLabel("Human note")).toHaveValue(
        "Unsaved CRM draft",
      );
      await expect(
        page.getByRole("button", { name: "Add internal note" }),
      ).toBeEnabled();
    } else {
      await expect(page.getByText(profile.lead.evidence)).toHaveCount(0);
      await expect(page.getByLabel("Human note")).toHaveCount(0);
      await expect(
        page.getByRole("link", {
          name: status === 401 ? "Sign in" : "Open lead list",
        }),
      ).toBeVisible();
    }
    expect(writes).toBe(1);
  });
}

test("a delayed profile response cannot restore evidence after a workspace denial", async ({
  page,
}) => {
  let seenRequests = 0;
  let release!: () => void;
  const delayed = new Promise<void>((resolve) => {
    release = resolve;
  });
  await page.addInitScript((path) => {
    const original = window.fetch.bind(window);
    window.fetch = async (input, init) => {
      if (String(input) !== path || init?.method === "PATCH")
        return original(input, init);
      const response = await original(input, { ...init, signal: null });
      document.documentElement.dataset.profileDelivered = String(
        Number(document.documentElement.dataset.profileDelivered || 0) + 1,
      );
      return response;
    };
  }, profileRoute);
  await page.route(`${preview}${profileRoute}`, async (route) => {
    if (route.request().method() === "PATCH")
      return route.fulfill({ status: 409 });
    seenRequests += 1;
    if (seenRequests > 1) await delayed;
    await route.fulfill({ json: profile });
  });
  await page.route(`${preview}/workspace/properties/leads.json?**`, (route) =>
    route.fulfill({ status: 403 }),
  );
  await openCrmFixture(page);
  await page.getByLabel("Human note").fill("Discard on workspace change");
  await page.getByRole("button", { name: "Add internal note" }).click();
  await page.getByRole("button", { name: "Reload CRM data" }).click();
  await expect.poll(() => seenRequests).toBe(2);
  await page
    .getByLabel("Workspace", { exact: true })
    .selectOption("properties");
  await expect(
    page.getByText("CRM access was denied", { exact: true }),
  ).toBeVisible();
  release();
  await expect(page.locator("html")).toHaveAttribute(
    "data-profile-delivered",
    "2",
  );
  await expect(page.getByText(profile.lead.evidence)).toHaveCount(0);
  await expect(page.getByLabel("Human note")).toHaveCount(0);
  await page.goBack();
  await expect(page.getByLabel("Human note")).toHaveValue("");
});

async function mount(
  page: Page,
  response: { status?: number; slow?: boolean; empty?: boolean } = {},
) {
  await page.route(`${preview}/**`, async (route) => {
    const url = new URL(route.request().url());
    if (url.pathname.startsWith("/dfs-v2/")) {
      return route.fulfill({ path: `public${url.pathname}` });
    }
    if (url.pathname.startsWith("/dfs-brand/")) {
      return route.fulfill({ path: "public/dfs-brand/icon-192.png" });
    }
    if (url.pathname === "/workspace/overview.json") {
      if (response.slow) {
        await new Promise((resolve) => setTimeout(resolve, 400));
      }
      if (response.status) return route.fulfill({ status: response.status });
      const selected = url.searchParams.get("business") ?? "devforge";
      const recent =
        selected === "properties" || response.empty
          ? []
          : [
              {
                title: "Synthetic website inquiry",
                source: "Browser fixture",
                priority: "warm",
                score: 71,
                status: "new",
                path: "/lead_intelligence/123?business=devforge",
              },
            ];
      return route.fulfill({
        json: {
          username: "reviewer",
          workspaces,
          selected,
          overview: {
            total: recent.length,
            hot: 0,
            warm: recent.length,
            followups: 0,
            recent,
          },
        },
      });
    }
    if (url.pathname === "/workspace")
      return route.fulfill({ contentType: "text/html", body: shell });
    if (/^\/workspace\/[^/]+\/leads(?:\/|\.json)/.test(url.pathname))
      return route.fallback();
    return route.fulfill({
      contentType: "text/html",
      body: "<h1>Existing Rails destination</h1>",
    });
  });
}

for (const width of [390, 768, 1440]) {
  test(`overview at ${width}px, keyboard and accessibility`, async ({
    page,
  }) => {
    await page.setViewportSize({ width, height: 940 });
    await mount(page);
    await page.goto(`${preview}/workspace`);
    await expect(
      page.getByRole("link", { name: "Synthetic website inquiry" }),
    ).toBeVisible();
    await page.keyboard.press("Tab");
    await expect(
      page.getByRole("link", { name: "Skip to content" }),
    ).toBeFocused();
    await page.keyboard.press("Enter");
    await expect(page.locator("#workspace-main")).toBeFocused();
    if (width < 992) {
      await page.getByRole("button", { name: "Menu" }).click();
      await expect(page.getByRole("dialog")).toBeVisible();
      await expect(page.getByRole("button", { name: "Close" })).toBeFocused();
      await page.keyboard.press("Escape");
      await expect(page.getByRole("dialog")).toHaveCount(0);
      await expect(page.getByRole("button", { name: "Menu" })).toBeFocused();
    }
    expect(
      await page.evaluate(() => document.documentElement.scrollWidth),
    ).toBeLessThanOrEqual(width);
    expect(
      (
        await new AxeBuilder({ page })
          .withTags(["wcag2a", "wcag2aa", "wcag21aa"])
          .analyze()
      ).violations,
    ).toEqual([]);
    await page.evaluate(() =>
      (document.activeElement as HTMLElement | null)?.blur(),
    );
    mkdirSync(".tmp/workspace-screenshots", { recursive: true });
    await page.screenshot({
      path: `.tmp/workspace-screenshots/overview-${width}.png`,
      fullPage: true,
    });
  });
}

test("filters, switches workspaces and preserves scoped Rails links", async ({
  page,
}) => {
  await mount(page);
  await page.goto(`${preview}/workspace`);
  await page.getByRole("searchbox").fill("unknown");
  await expect(
    page.getByText("No recent leads match your filter."),
  ).toBeVisible();
  await page.getByRole("searchbox").fill("website");
  await expect(
    page.getByRole("link", { name: "Synthetic website inquiry" }),
  ).toBeVisible();
  await page
    .getByLabel("Workspace", { exact: true })
    .selectOption("properties");
  await expect(page.getByText("No leads yet in this workspace.")).toBeVisible();
  await expect(page.getByRole("link", { name: "Approvals" })).toHaveAttribute(
    "href",
    "/lead_intelligence?business=properties&section=Approvals",
  );
  await expect(page.getByRole("link", { name: "Agents" })).toHaveAttribute(
    "href",
    "/agents",
  );
  await page.locator("summary").click();
  await expect(
    page.getByRole("link", { name: "Account settings" }),
  ).toBeVisible();
  await expect(page.locator("input[name=authenticity_token]")).toHaveValue(
    "synthetic-token",
  );
});

test("loading, retry, forbidden, expired and script failure", async ({
  page,
}) => {
  const response: { status?: number; slow?: boolean } = {
    slow: true,
    status: 500,
  };
  await mount(page, response);
  await page.goto(`${preview}/workspace`);
  await expect(page.getByText("Loading overview")).toBeVisible();
  await expect(page.getByRole("alert")).toContainText(
    "Could not load overview",
  );
  response.status = 403;
  await page.getByRole("button", { name: "Retry" }).click();
  await expect(page.getByRole("alert")).toContainText("Workspace unavailable");
  response.status = 401;
  await page.getByRole("button", { name: "Open my workspace" }).click();
  await expect(page.getByRole("alert")).toContainText("Session expired");
  await expect(page.getByRole("link", { name: "Sign in" })).toHaveAttribute(
    "href",
    "/users/sign_in",
  );
  await page.route("**/workspace.js", (route) => route.abort());
  await page.goto(`${preview}/workspace`);
  await page.getByRole("link", { name: "Open existing CRM" }).click();
  await expect(page.getByRole("heading")).toHaveText(
    "Existing Rails destination",
  );
});

test("response mismatch and malformed data stay out of the workspace", async ({
  page,
}) => {
  await mount(page);
  await page.route("**/workspace/overview.json?business=properties", (route) =>
    route.fulfill({
      json: {
        username: "reviewer",
        workspaces,
        selected: "devforge",
        overview: { total: 0, hot: 0, warm: 0, followups: 0, recent: [] },
      },
    }),
  );
  await page.goto(preview + "/workspace?business=properties");
  await expect(page.getByRole("alert")).toContainText(
    "Workspace response could not be verified",
  );
  await page.route("**/workspace/overview.json?business=properties", (route) =>
    route.fulfill({
      json: {
        username: "reviewer",
        workspaces,
        selected: "properties",
        overview: { recent: null },
      },
    }),
  );
  await page.getByRole("button", { name: "Retry" }).click();
  await expect(page.getByRole("alert")).toContainText(
    "Workspace response could not be verified",
  );
  await expect(
    page.getByRole("link", { name: "Open general CRM" }),
  ).toHaveAttribute("href", "/lead_intelligence");
});

test("scope is disabled during load and Back, Forward and refresh reload the selected business", async ({
  page,
}) => {
  await mount(page);
  let finish!: () => void;
  const pending = new Promise<void>((resolve) => (finish = resolve));
  await page.route(
    "**/workspace/overview.json?business=properties",
    async (route) => {
      await pending;
      await route.fallback();
    },
  );
  await page.goto(preview + "/workspace");
  await expect(
    page.getByRole("link", { name: "Synthetic website inquiry" }),
  ).toBeVisible();
  await expect(page).toHaveURL(/business=devforge/);
  await page
    .getByLabel("Workspace", { exact: true })
    .selectOption("properties");
  await expect(page.getByText("Loading overview")).toBeVisible();
  await expect(
    page.getByRole("link", { name: "Synthetic website inquiry" }),
  ).toHaveCount(0);
  for (const name of [
    "Lead management",
    "Live discovery",
    "Approvals",
    "Follow-ups",
  ]) {
    await expect(page.getByRole("link", { name, exact: true })).toHaveCount(0);
    await expect(page.getByText(name, { exact: true }).first()).toHaveAttribute(
      "aria-disabled",
      "true",
    );
  }
  await page.goBack();
  await expect(
    page.getByRole("link", { name: "Synthetic website inquiry" }),
  ).toBeVisible();
  finish();
  await page.goForward();
  await expect(page.getByText("No leads yet in this workspace.")).toBeVisible();
  for (const [name, section] of [
    ["Lead management", "Pipeline"],
    ["Live discovery", "Discovery"],
    ["Approvals", "Approvals"],
    ["Follow-ups", "Followups"],
  ]) {
    await expect(page.getByRole("link", { name, exact: true })).toHaveAttribute(
      "href",
      "/lead_intelligence?" +
        new URLSearchParams({ business: "properties", section }),
    );
  }
  await page.reload();
  await expect(page.getByLabel("Workspace", { exact: true })).toHaveValue(
    "properties",
  );
});

test("overview timeout and network failure support manual retry", async ({
  page,
}) => {
  await mount(page);
  await page.route("**/workspace", (route) =>
    route.fulfill({
      contentType: "text/html",
      body: shell.replace("15000", "250"),
    }),
  );
  await page.route(
    "**/workspace/overview.json*",
    async (route) => {
      await new Promise((resolve) => setTimeout(resolve, 1000));
      await route.fallback();
    },
    { times: 1 },
  );
  await page.goto(preview + "/workspace");
  await expect(page.getByRole("alert")).toContainText(
    "Overview request timed out",
  );
  await page.route(
    "**/workspace/overview.json*",
    (route) => route.abort("failed"),
    { times: 1 },
  );
  await page.getByRole("button", { name: "Retry" }).click();
  await expect(page.getByRole("alert")).toContainText(
    "Network connection failed",
  );
  await page.getByRole("button", { name: "Retry" }).click();
  await expect(
    page.getByRole("link", { name: "Synthetic website inquiry" }),
  ).toBeVisible();
});

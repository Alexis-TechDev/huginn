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
data-sign-in="/users/sign_in" data-sign-out="/users/sign_out" data-account="/users/edit"
data-agents="/agents" data-scenarios="/scenarios" data-events="/events">
<main><a href="/lead_intelligence">Open existing CRM</a></main></div></body></html>`;

const workspaces = [
  { key: "devforge", name: "DFS DevForge" },
  { key: "properties", name: "Alexis Prime Properties" },
];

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
    await expect(page.getByText("Synthetic website inquiry")).toBeVisible();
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
  await expect(page.getByText("Synthetic website inquiry")).toBeVisible();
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

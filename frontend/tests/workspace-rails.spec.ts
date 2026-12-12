import { test, expect as browserExpect } from "@playwright/test";
import { mkdirSync } from "node:fs";
import { execFileSync } from "node:child_process";

test("real Rails workspace, two scoped businesses, lead navigation and sign-out", async ({
  page,
}) => {
  test.setTimeout(360000);
  const expect = browserExpect.configure({ timeout: 20000 });
  const base = process.env.DFS_BROWSER_URL;
  test.skip(!base, "Requires the isolated Rails browser fixture runner");
  if (!base || new URL(base).hostname !== "127.0.0.1")
    throw new Error("A loopback Rails fixture is required");
  const cspViolations: string[] = [];
  await page.exposeBinding(
    "recordWorkspaceCspViolation",
    (_, directive: string) => {
      cspViolations.push(directive);
    },
  );
  await page.addInitScript(() => {
    if (location.pathname !== "/workspace") return;
    document.addEventListener("securitypolicyviolation", (event) => {
      const bridge = window as unknown as {
        recordWorkspaceCspViolation: (directive: string) => void;
      };
      bridge.recordWorkspaceCspViolation(event.effectiveDirective);
    });
  });
  await page.goto(base + "/users/sign_in");
  await page
    .getByLabel("Username or email")
    .fill(process.env.DFS_BROWSER_USER!);
  await page
    .getByLabel("Password", { exact: true })
    .fill(process.env.DFS_BROWSER_PASSWORD!);
  await page.getByRole("button", { name: "Sign in", exact: true }).click();
  await expect(page).not.toHaveURL(/users\/sign_in/);
  const response = await page.goto(base + "/workspace?business=devforge");
  expect(response?.headers()["content-security-policy"]).toContain(
    "script-src 'self'",
  );
  await expect(
    page.getByRole("link", { name: "Browser fixture devforge" }),
  ).toBeVisible();
  await expect(
    page.getByRole("link", { name: "Browser fixture properties" }),
  ).toHaveCount(0);
  await page
    .getByLabel("Workspace", { exact: true })
    .selectOption("properties");
  await expect(
    page.getByRole("link", { name: "Browser fixture properties" }),
  ).toBeVisible();
  await expect(
    page.getByRole("link", { name: "Browser fixture devforge" }),
  ).toHaveCount(0);
  await expect(
    page.getByRole("link", { name: "Approvals", exact: true }),
  ).toHaveAttribute(
    "href",
    "/lead_intelligence?business=properties&section=Approvals",
  );
  expect(cspViolations).toEqual([]);
  await page.getByRole("link", { name: "Browser fixture properties" }).click();
  await expect(page).toHaveURL(/lead_intelligence\/\d+\?business=properties/);
  await expect(
    page.getByText("Synthetic properties request").first(),
  ).toBeVisible();
  await page.goto(
    base + "/lead_intelligence?business=properties&section=Approvals",
  );
  await expect(
    page.getByRole("heading", { name: "Outreach approvals" }),
  ).toBeVisible();
  await page.goto(base + "/workspace?business=properties");
  await page
    .getByRole("link", { name: "Lead management", exact: true })
    .click();
  await expect(
    page.getByRole("link", { name: "Browser fixture properties" }),
  ).toBeVisible();
  await expect(
    page.getByRole("link", { name: "Browser fixture devforge" }),
  ).toHaveCount(0);
  await page.getByLabel("Search leads").fill("no matches");
  await page.getByRole("button", { name: "Apply filters" }).click();
  await expect(page.getByText("No leads match these filters.")).toBeVisible();
  await page.getByRole("button", { name: "Clear", exact: true }).click();
  await page.getByRole("link", { name: "Browser fixture properties" }).click();
  await expect(
    page.getByText("Synthetic properties request", { exact: true }),
  ).toBeVisible();
  await expect(
    page.getByRole("link", { name: "Open original source" }),
  ).toHaveAttribute("href", "https://example.test/fixture");
  await expect(
    page.getByText("Source location properties", { exact: true }),
  ).toBeVisible();
  await expect(
    page.getByText("Inferred location properties", { exact: true }),
  ).toBeVisible();
  const legacy = await page.context().newPage();
  const legacyHref = await page
    .getByRole("link", { name: "Open existing CRM lead actions" })
    .getAttribute("href");
  await legacy.goto(base + legacyHref);
  await legacy.getByLabel("Add a note").fill("Synthetic stale legacy draft");
  await page.getByLabel("Human note").fill("界".repeat(1334));
  await expect(
    page.getByRole("button", { name: "Add internal note" }),
  ).toBeDisabled();
  await expect(page.getByText("4,002 of 4,000 bytes")).toBeVisible();
  await page.getByLabel("Human note").fill("Independent draft");
  await page
    .getByLabel("Move stage for Browser fixture properties")
    .selectOption("qualified");
  await page.getByRole("button", { name: "Move", exact: true }).click();
  await expect(page.getByText("Stage updated.", { exact: true })).toBeVisible();
  await expect(page.getByLabel("Human note")).toHaveValue("Independent draft");
  await expect(
    page.getByLabel("Move stage for Browser fixture properties"),
  ).toHaveValue("");
  await page.getByLabel("Human note").fill("Synthetic internal browser note");
  await page.getByRole("button", { name: "Add internal note" }).click();
  await expect(
    page.getByText("Internal note added.", { exact: true }),
  ).toBeVisible();
  await expect(
    page.getByText("Synthetic internal browser note", { exact: true }),
  ).toBeVisible();
  await page.getByLabel("Follow-up date and time").fill("2030-07-10T09:30");
  await page.getByRole("button", { name: "Save follow-up" }).click();
  await expect(
    page.getByText("Follow-up updated.", { exact: true }),
  ).toBeVisible();
  const stale = legacy.waitForResponse(
    (response) =>
      response.request().method() === "POST" && response.status() === 409,
  );
  await legacy.getByRole("button", { name: "Add note" }).click();
  await stale;
  await expect(legacy.getByLabel("Add a note")).toHaveValue(
    "Synthetic stale legacy draft",
  );
  await expect(
    legacy.getByLabel("Follow up (", { exact: false }),
  ).not.toHaveValue("");
  await expect(legacy.getByLabel("Pipeline stage")).toHaveValue("qualified");
  await expect(
    legacy
      .locator(".detail-notes .copy")
      .getByText("Synthetic stale legacy draft"),
  ).toHaveCount(0);
  await legacy.close();
  await page
    .getByLabel("Move stage for Browser fixture properties")
    .selectOption("new");
  await page.getByRole("button", { name: "Move", exact: true }).click();
  await expect(
    page.getByLabel("Move stage for Browser fixture properties"),
  ).toHaveValue("");
  await page.getByRole("link", { name: "Pipeline board" }).click();
  const stage = page.getByLabel("Move stage for Browser fixture properties");
  await expect(stage).toBeVisible();
  await stage.focus();
  await stage.press("ArrowDown");
  await expect(stage).toHaveValue("qualified");
  await page.getByRole("button", { name: "Move", exact: true }).press("Enter");
  await expect(page.getByText("Stage updated.", { exact: true })).toBeVisible();
  await expect(
    page
      .getByRole("region", { name: "Pipeline columns" })
      .getByRole("link", { name: "Browser fixture properties" }),
  ).toBeVisible();

  await page
    .getByRole("region", { name: "Qualified stage", exact: true })
    .getByRole("link", { name: "Browser fixture properties" })
    .dragTo(page.getByRole("region", { name: "Contacted stage", exact: true }));
  await expect(
    page
      .getByRole("region", { name: "Contacted stage", exact: true })
      .getByRole("link", { name: "Browser fixture properties" }),
  ).toBeVisible();

  mkdirSync(".tmp/phase4b21-screenshots", { recursive: true });
  await page.setViewportSize({ width: 1440, height: 960 });
  await page.screenshot({
    path: ".tmp/phase4b21-screenshots/pipeline-1440.png",
    fullPage: true,
  });
  await page.getByRole("link", { name: "Lead list", exact: true }).click();
  await expect(
    page.getByRole("link", { name: "Browser fixture properties" }),
  ).toBeVisible();
  await page.setViewportSize({ width: 768, height: 960 });
  await page.screenshot({
    path: ".tmp/phase4b21-screenshots/leads-768.png",
    fullPage: true,
  });
  await page.setViewportSize({ width: 390, height: 900 });
  await expect(
    page.locator(".mobile-leads").getByText(/Score 65/),
  ).toBeVisible();
  expect(
    await page.evaluate(() => document.documentElement.scrollWidth),
  ).toBeLessThanOrEqual(390);
  await page.screenshot({
    path: ".tmp/phase4b21-screenshots/leads-390.png",
    fullPage: true,
  });
  expect(cspViolations).toEqual([]);
  await page.goto(base + "/workspace?business=devforge&page=leads");
  const devforgeLeadPath = await page
    .getByRole("link", { name: "Browser fixture devforge" })
    .getAttribute("href");
  const leadId = new URL(devforgeLeadPath!, base).searchParams.get("id");
  const editUrl = base + "/workspace/devforge/leads/" + leadId + ".json";
  const snapshot = await (await page.request.get(editUrl)).json();
  const csrf = await page
    .locator('meta[name="csrf-token"]')
    .getAttribute("content");
  const competing = await Promise.all([
    page.request.patch(editUrl, {
      headers: { "X-CSRF-Token": csrf! },
      data: {
        operation: "stage",
        edit_value: "qualified",
        version: snapshot.lead.version,
      },
    }),
    page.request.patch(
      base + `/lead_intelligence/${leadId}.json?business=devforge`,
      {
        headers: { "X-CSRF-Token": csrf! },
        data: { lead: { status: "contacted", version: snapshot.lead.version } },
      },
    ),
  ]);
  expect(competing.map((reply) => reply.status()).sort()).toEqual([200, 409]);
  const completed = await (await page.request.get(editUrl)).json();
  expect(
    completed.lead.activity.filter(
      (entry: { kind: string }) => entry.kind === "stage",
    ),
  ).toHaveLength(1);
  await page.goto(base + devforgeLeadPath);
  await expect(
    page.getByText("Source location devforge", { exact: true }),
  ).toBeVisible();
  await expect(
    page.getByText("Inferred location devforge", { exact: true }),
  ).toBeVisible();
  await page.getByLabel("Human note").fill("Draft to discard on access denial");
  await page.route(editUrl, async (route) => {
    if (route.request().method() !== "PATCH") return route.continue();
    const denied = await route.fetch({
      url: editUrl.replace("/devforge/", "/unavailable/"),
    });
    expect(denied.status()).toBe(403);
    await route.fulfill({ response: denied });
  });
  await page.getByRole("button", { name: "Add internal note" }).click();
  await expect(
    page.getByText("CRM access was denied", { exact: true }),
  ).toBeVisible();
  await expect(
    page.getByText("Synthetic devforge request", { exact: true }),
  ).toHaveCount(0);
  await expect(page.getByLabel("Human note")).toHaveCount(0);
  await page.unroute(editUrl);
  await page.goto(base + devforgeLeadPath);
  await expect(page.getByLabel("Human note")).toHaveValue("");
  const fixtureContainer = process.env.DFS_BROWSER_CONTAINER;
  if (fixtureContainer) {
    const conversationVersion = completed.lead.version;
    const conversationUrl =
      base +
      "/lead_intelligence/" +
      leadId +
      "/outreach.json?business=devforge";
    const drafts = await Promise.all(
      ["First synthetic draft", "Second synthetic draft"].map((body) =>
        page.request.post(conversationUrl, {
          headers: { "X-CSRF-Token": csrf! },
          data: {
            conversation: {
              operation: "edit",
              channel: "manual",
              body,
              version: conversationVersion,
            },
          },
          maxRedirects: 0,
        }),
      ),
    );
    expect(drafts.map((response) => response.status()).sort()).toEqual([
      303, 409,
    ]);
    const board = await page.context().newPage();
    const legacyUrl =
      base +
      "/lead_intelligence?section=Pipeline&business=devforge&view=board&lead_id=" +
      leadId;
    await board.goto(legacyUrl);
    await board.getByLabel("Add a note").fill("Unsaved legacy note");
    await page.getByLabel("Human note").fill("Unsaved React note");
    execFileSync(
      "docker",
      [
        "exec",
        "-e",
        "DFS_BROWSER_USER",
        "-e",
        "DFS_BROWSER_ACTION=revoke_devforge",
        fixtureContainer,
        "bundle",
        "exec",
        "rails",
        "runner",
        "spec/phase4b1_browser_fixture.rb",
      ],
      { stdio: "pipe", timeout: 120000 },
    );
    const card = board
      .locator("[data-lead-update]")
      .filter({ hasText: "Browser fixture devforge" });
    const lane = board.locator('[data-drop-stage="lost"]');
    const dragData = await board.evaluateHandle(() => new DataTransfer());
    const legacyDenial = board.waitForResponse(
      (response) => response.request().method() === "PATCH",
    );
    await card.dispatchEvent("dragstart", { dataTransfer: dragData });
    await lane.dispatchEvent("dragover", { dataTransfer: dragData });
    await lane.dispatchEvent("drop", { dataTransfer: dragData });
    const v2Denial = page.waitForResponse(
      (response) => response.request().method() === "PATCH",
    );
    await page.getByRole("button", { name: "Add internal note" }).click();
    expect((await legacyDenial).status()).toBe(404);
    expect((await v2Denial).status()).toBe(403);
    await expect(
      board.getByRole("heading", { name: "Workspace unavailable" }),
    ).toBeVisible();
    await expect(
      board.locator(".lead-inspector, .board-scroll, textarea"),
    ).toHaveCount(0);
    await expect(board.getByText("Synthetic devforge request")).toHaveCount(0);
    await expect(page.getByLabel("Human note")).toHaveCount(0);
    await expect(page.getByText("Synthetic devforge request")).toHaveCount(0);
    await board.getByRole("link", { name: "Open workspace" }).click();
    await board.goBack();
    await expect(
      board.locator(".lead-inspector, .board-scroll, textarea"),
    ).toHaveCount(0);
    await board.close();
  }
  await page.goto(base + "/workspace?business=properties");
  await page.locator("summary").click();
  await page.getByRole("button", { name: "Sign out", exact: true }).click();
  expect(
    (
      await page.request.get(
        base + "/workspace/overview.json?business=properties",
      )
    ).status(),
  ).toBe(401);
});

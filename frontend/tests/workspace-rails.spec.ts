import { test, expect as browserExpect } from "@playwright/test";

test("real Rails workspace, two scoped businesses, lead navigation and sign-out", async ({
  page,
}) => {
  test.setTimeout(90000);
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

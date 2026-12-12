import { expect, test } from "@playwright/test";

for (const status of [200, 401, 403, 404, 409, 422]) {
  test(`legacy stage response ${status} handles the open draft`, async ({
    page,
  }) => {
    const url = "http://legacy.test/lead_intelligence?lead_id=1";
    let writes = 0;
    let release: () => void = () => {};
    const delayed = new Promise<void>((resolve) => {
      release = resolve;
    });
    await page.route("http://legacy.test/**", async (route) => {
      if (route.request().method() === "PATCH") {
        writes++;
        if (status === 200) {
          await delayed;
          await route.fulfill({ status, json: {} }).catch(() => {});
        } else {
          await route.fulfill({ status, json: {} });
        }
        return;
      }
      await route.fulfill({
        contentType: "text/html",
        body: `<meta name="csrf-token" content="synthetic">
          <body data-crm-recovery-path="${url}">
          <div data-board-feedback hidden></div>
          <div class="board-scroll">
            <div data-drop-stage="new"><article data-lead-update="/lead_intelligence/1.json" data-lead-version="fixture"><h3>Synthetic lead</h3></article></div>
            <div data-drop-stage="lost"></div>
          </div>
          <form class="lead-inspector"><label>Note <textarea></textarea></label><p>Synthetic evidence</p><button>Save</button></form>`,
      });
    });
    await page.goto(url);
    await page.addScriptTag({ path: "public/dfs-workspace.js" });
    await page
      .getByRole("textbox", { name: "Note" })
      .fill("Unsaved synthetic note");
    const dataTransfer = await page.evaluateHandle(() => new DataTransfer());
    await page
      .locator("[data-lead-update]")
      .dispatchEvent("dragstart", { dataTransfer });
    await page
      .locator('[data-drop-stage="lost"]')
      .dispatchEvent("drop", { dataTransfer });
    if (status === 200) {
      await expect.poll(() => writes).toBe(1);
      await page.evaluate(() =>
        window.dispatchEvent(new PageTransitionEvent("pagehide")),
      );
      release();
    }
    if (status === 409 || status === 422) {
      await expect(page.locator("[data-board-feedback]")).toContainText(
        status === 409 ? "This lead changed" : "The stage could not be saved",
      );
      await expect(page.locator("textarea")).toHaveValue(
        "Unsaved synthetic note",
      );
    } else {
      await expect(page.getByRole("alert")).toContainText(
        status === 401 ? "Session expired" : "Workspace unavailable",
      );
      await expect(page.locator("form, textarea, .board-scroll")).toHaveCount(
        0,
      );
      await expect(page.getByText("Synthetic evidence")).toHaveCount(0);
    }
    expect(writes).toBe(1);
  });
}

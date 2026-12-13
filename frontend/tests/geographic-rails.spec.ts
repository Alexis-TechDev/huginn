import AxeBuilder from "@axe-core/playwright";
import { expect, test, type Page } from "@playwright/test";

const base = process.env.DFS_BROWSER_URL;
const fixture = process.env.DFS_GEO_FIXTURE;
const password = process.env.DFS_GEO_PASSWORD;
const path = `/workspace/client_${fixture}/geography`;

test.skip(
  !base || !fixture || !password,
  "Requires disposable Rails and a synthetic geography account",
);

async function openPolicy(page: Page) {
  if (
    !base ||
    !/^http:\/\/127\.0\.0\.1:\d+$/.test(base) ||
    !fixture?.match(/^[a-f0-9]{16}$/)
  )
    throw new Error("Only a loopback Rails fixture may run this suite");
  await page.goto(base + "/users/sign_in");
  await page.getByLabel("Username or email").fill(`geo_browser_${fixture}`);
  await page.getByLabel("Password", { exact: true }).fill(password!);
  await page.getByRole("button", { name: "Sign in", exact: true }).click();
  await page.goto(base + path);
  await expect(
    page.getByRole("heading", { name: "Targeting rules" }),
  ).toBeVisible();
}

test("keyboard location selection, explicit suggestions and confirmation at mobile width", async ({
  page,
}) => {
  await page.setViewportSize({ width: 390, height: 850 });
  await openPolicy(page);
  const search = page.getByRole("textbox", { name: "Search locations" });
  await search.fill("Lagos");
  await expect(
    page.getByRole("button", { name: /Lagos, Nigeria · State/ }),
  ).toBeVisible();
  await expect(
    page.getByRole("button", { name: /Lagos, Nigeria · City/ }),
  ).toBeVisible();
  await search.press("ArrowDown");
  await expect(
    page.getByRole("button", { name: /Lagos, Nigeria · State/ }),
  ).toBeFocused();
  await page.keyboard.press("Enter");
  await expect(page.getByLabel("Priority for Lagos")).toHaveValue("primary");
  await search.fill("Port Harcourt");
  await page
    .getByRole("button", {
      name: /Port Harcourt, Rivers State, Nigeria · City/,
    })
    .click();
  const addRukpokwu = page.getByRole("button", {
    name: /Add Rukpokwu.*secondary market/,
  });
  await expect(addRukpokwu).toBeVisible();
  await expect(page.getByLabel("Priority for Rukpokwu")).toHaveCount(0);
  await addRukpokwu.click();
  await expect(page.getByLabel("Priority for Rukpokwu")).toHaveValue(
    "secondary",
  );
  await page.getByLabel("Rule for Port Harcourt").selectOption("radius");
  await page.getByLabel("Radius for Port Harcourt (km)").fill("40");

  const accessibility = await new AxeBuilder({ page })
    .include("#geographic-targeting")
    .withTags(["wcag2a", "wcag2aa", "wcag21aa"])
    .analyze();
  expect(accessibility.violations).toEqual([]);
  expect(
    await page.evaluate(() => document.documentElement.scrollWidth),
  ).toBeLessThanOrEqual(390);

  await page.getByRole("button", { name: "Review and save policy" }).click();
  const dialog = page.getByRole("dialog");
  await expect(dialog).toBeVisible();
  await dialog.getByRole("button", { name: "Keep editing" }).click();
  await expect(page.getByText("Saved revision", { exact: false })).toHaveCount(
    0,
  );
  await page.getByRole("button", { name: "Review and save policy" }).click();
  await dialog.getByRole("button", { name: "Confirm save" }).click();
  await expect(page.getByText(/Saved revision \d+/)).toBeVisible();
  await page.reload();
  await expect(page.getByLabel("Radius for Port Harcourt (km)")).toHaveValue(
    "40",
  );
  await expect(page.getByLabel("Priority for Rukpokwu")).toHaveValue(
    "secondary",
  );
});

test("remote delivery scope is saved separately from market coverage", async ({
  page,
}) => {
  await openPolicy(page);
  const coverage = page.getByRole("combobox", {
    name: "Coverage",
    exact: true,
  });
  await coverage.selectOption("remote");
  const scope = page.getByRole("combobox", {
    name: "Remote delivery",
    exact: true,
  });
  await scope.selectOption("countries");
  await page.getByRole("checkbox", { name: "Nigeria", exact: true }).check();
  await page.getByRole("button", { name: "Review and save policy" }).click();
  await page.getByRole("button", { name: "Confirm save" }).click();
  await expect(page.getByText(/Saved revision \d+/)).toBeVisible();
  await page.reload();
  await expect(coverage).toHaveValue("remote");
  await expect(scope).toHaveValue("countries");
  await expect(
    page.getByRole("checkbox", { name: "Nigeria", exact: true }),
  ).toBeChecked();
});

test("permission denial keeps manual targeting available and prompts only on click", async ({
  page,
}) => {
  await page.addInitScript(() => {
    document.addEventListener("DOMContentLoaded", () => {
      document.body.dataset.prompts = "0";
      Object.defineProperty(navigator, "geolocation", {
        value: {
          getCurrentPosition: (
            _success: unknown,
            fail: (error: { code: number }) => void,
          ) => {
            document.body.dataset.prompts = "1";
            fail({ code: 1 });
          },
        },
      });
    });
  });
  await openPolicy(page);
  await expect(page.locator("body")).toHaveAttribute("data-prompts", "0");
  await page.getByRole("button", { name: "Use my current location" }).click();
  await expect(page.getByText(/permission was denied/)).toBeVisible();
  await expect(page.locator("body")).toHaveAttribute("data-prompts", "1");
  await page.getByText("Add a manual area", { exact: true }).click();
  await page.getByLabel("Place name", { exact: true }).fill("Fixture town");
  await page.getByLabel("Geographic context").fill("Fixture state, Nigeria");
  await page
    .getByRole("button", { name: "Add manual area", exact: true })
    .click();
  await expect(
    page.getByText("Manually entered area", { exact: true }).last(),
  ).toBeVisible();
});

test("permission-based preview never transmits device coordinates or saves targeting", async ({
  page,
  context,
}) => {
  const latitude = 4.781928;
  const longitude = 7.011829;
  await context.grantPermissions(["geolocation"], { origin: base });
  await context.setGeolocation({ latitude, longitude, accuracy: 25 });
  const requests: string[] = [];
  page.on("request", (outbound) => {
    requests.push(outbound.url(), outbound.postData() ?? "");
  });
  await openPolicy(page);
  const readPolicy = async () =>
    (
      await page.request.get(base + path + "/policy", {
        headers: { Accept: "application/json" },
      })
    ).json();
  const before = await readPolicy();
  await page.getByRole("button", { name: "Use my current location" }).click();
  await expect(
    page.getByText("Reported accuracy: about 25 m.", { exact: true }),
  ).toBeVisible();
  await expect(
    page.getByText("Catalogue reference points within 25 km"),
  ).toHaveCount(0);
  await page
    .getByRole("button", { name: "Confirm temporary location" })
    .click();
  await expect(
    page.getByText(/Port Harcourt, Rivers State, Nigeria · approximately/),
  ).toBeVisible();
  await page.getByRole("button", { name: "Clear temporary location" }).click();
  await expect(page.getByText(/Reported accuracy/)).toHaveCount(0);
  expect(await readPolicy()).toEqual(before);
  expect(requests.join("\n")).not.toContain(String(latitude));
  expect(requests.join("\n")).not.toContain(String(longitude));
  expect(
    requests
      .filter((item) => item.startsWith("http"))
      .every((url) => url.startsWith(base!)),
  ).toBe(true);
});

test("location lookup retries after provider failure", async ({ page }) => {
  let attempts = 0;
  await page.route("**/geography/places?**", async (route) => {
    if (++attempts === 1) {
      await route.fulfill({
        status: 503,
        json: { error: "Location lookup is temporarily unavailable." },
      });
    } else {
      await route.continue();
    }
  });
  await openPolicy(page);
  await page
    .getByRole("textbox", { name: "Search locations" })
    .fill("Igwuruta");
  await expect(
    page.getByText("Location lookup is temporarily unavailable.", {
      exact: true,
    }),
  ).toBeVisible();
  await page.getByRole("button", { name: "Retry lookup" }).click();
  await expect(
    page.getByRole("button", {
      name: /Igwuruta, Ikwerre, Rivers State, Nigeria · Town/,
    }),
  ).toBeVisible();
});

test("stale device positions and acquisition timeouts fall back to manual search", async ({
  page,
}) => {
  await page.addInitScript(() => {
    let attempts = 0;
    Object.defineProperty(navigator, "geolocation", {
      value: {
        getCurrentPosition: (
          ok: (position: unknown) => void,
          fail: (error: { code: number }) => void,
        ) => {
          if (++attempts === 1)
            ok({
              timestamp: Date.now() - 90_000,
              coords: { latitude: 0, longitude: 0, accuracy: 20 },
            });
          else fail({ code: 3 });
        },
      },
    });
  });
  await openPolicy(page);
  const locate = page.getByRole("button", { name: "Use my current location" });
  await locate.click();
  await expect(
    page.getByText(
      "The device returned an expired location. Try again or select an area manually.",
    ),
  ).toBeVisible();
  await locate.click();
  await expect(
    page.getByText(
      "The device location request timed out. Try again or select an area manually.",
    ),
  ).toBeVisible();
  await expect(
    page.getByRole("textbox", { name: "Search locations" }),
  ).toBeEnabled();
  await expect(
    page.getByRole("button", { name: "Confirm temporary location" }),
  ).toHaveCount(0);
});

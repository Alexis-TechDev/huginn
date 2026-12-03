import { defineConfig } from "@playwright/test";

export default defineConfig({
  testDir: "./tests",
  outputDir: "../.tmp/workspace-test-results",
  use: {
    ...(process.env.DFS_CHROME_PATH
      ? { launchOptions: { executablePath: process.env.DFS_CHROME_PATH } }
      : {}),
  },
});

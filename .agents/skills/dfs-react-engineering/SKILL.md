---
name: dfs-react-engineering
description: Apply React, TypeScript and Tailwind conventions to the DFS RevenueOS workspace UI. Use for frontend components, themes, layout, accessibility and dashboards, or when checking UI work against the approved RevenueOS visual direction.
---

# DFS React engineering

Read [AGENTS.md](../../../AGENTS.md) and [DESIGN_BRIEF.md](../../../docs/revenueos/DESIGN_BRIEF.md) first. Production UI edits are **not** authorized during R0-E. Exact design tokens, contrast values and component specifications belong to R0-E design work and remain Unresolved; do not invent them.

## Workspace and scripts

- The workspace is React, TypeScript and Tailwind CSS under `frontend/`, built with esbuild and the Tailwind CLI. Scripts live in the root `package.json`: `build:workspace`, `typecheck:workspace`, `lint:workspace` and `test:workspace`. Playwright config is `frontend/playwright.config.ts` (optional `DFS_CHROME_PATH`).
- Build output goes to `public/dfs-v2/`, which is ignored by Git. Do not commit generated bundles.
- Do not add or upgrade dependencies without authorization. Keep repository testing dependencies in the repository.
- Preserve existing behavior: validate server responses before rendering, purge protected data on authorization failure, and keep version-checked writes. The server remains the only authority; the UI never decides permissions.

## Visual direction (Approved; see the design brief)

- Metallic gold accents; charcoal and obsidian dark surfaces; warm white and ivory light surfaces; emerald for success; blue for information. Light, Dark and System themes. Responsive desktop, tablet and mobile.
- The legacy navy palette is Superseded for RevenueOS. Use semantic tokens, not hardcoded colors.
- Keep the application general-purpose. Industry-specific branding belongs to each business workspace.

## Structure and content rules

- **Separate experiences:** Customer Workspace UI and Platform Administration UI have distinct navigation, context and confirmations. Do not mix privileged controls into customer views.
- **Operational dashboards:** show actionable state (pending approvals, stale integrations, exception queues, budget reservations, retention risk). Label each value verified, estimated, simulated or unavailable, with scope, currency and freshness. No vanity metrics and no fake live data.
- **States:** provide loading, empty, error and permission states. Permission messages explain the next legitimate action briefly.
- **Accessibility:** keyboard operation, visible focus order, semantic labels, color contrast, zoom and reflow, reduced motion, and text alternatives for charts.
- Use simple CSS class names, as required by [AGENTS.md](../../../AGENTS.md).

## Optional aids

The global `design-dna` and `unslop` skills may be read for design analysis and UI polish. They are optional, read-only guidance. Using a design or research tool requires the R0-E evaluation in the design brief. Nothing here installs or connects a tool.

## Verify before claiming done

Run typecheck, lint, build and the Playwright suite as described in [dfs-testing-qa](../dfs-testing-qa/SKILL.md). Never point browser tests at live customer or production systems.

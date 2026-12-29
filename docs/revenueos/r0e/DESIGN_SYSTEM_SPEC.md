# DFS RevenueOS — R0-E Design System Specification

**Checkpoint:** R0-E Step 4 (**Specification only — zero frontend code edits authorized in R0-E**)
**Classification:** Visual direction is **`Approved`** ([DESIGN_BRIEF.md](../DESIGN_BRIEF.md)); concrete token hex values, component specs, and shell architecture below are **`Working Baseline / Proposed`** pending owner review. Legacy `frontend/style.css` dark navy (`#0d1420`, `#141e2d`, `#192536`, `#304057`, `#8dc6ff`) and `"DFS Lead Intelligence"` workspace header (`frontend/workspace.tsx:150`) are **`Superseded`**.
**References:** [DESIGN_BRIEF.md](../DESIGN_BRIEF.md), [PRODUCT_SPECIFICATION.md](../PRODUCT_SPECIFICATION.md), [dfs-react-engineering](../../../.agents/skills/dfs-react-engineering/SKILL.md).

---

## 1. Brand & Color Token System (CSS Custom Properties / Tailwind v4 `@theme` Ready)

All UI colors must be consumed through semantic CSS custom properties — never raw hex values inside components. Every foreground/background pair is engineered to meet **WCAG 2.1 AA** (`>= 4.5:1` normal text, `>= 3:1` large text, icons, and interactive borders).

### Semantic Palette Tokens (`Working Baseline / Proposed`)

| Semantic Token | Dark Mode (Obsidian / Charcoal) | Light Mode (Warm White / Ivory) | Usage & WCAG 2.1 AA Target |
| --- | --- | --- | --- |
| `--surface-canvas` | `#0B0C0E` (Obsidian) | `#FAF8F4` (Warm Ivory) | Application page canvas |
| `--surface-sidebar` | `#121417` (Deep Charcoal) | `#F3EFE6` (Soft Ivory) | Primary navigation rail |
| `--surface-elevated` | `#1A1D22` (Charcoal Panel) | `#FFFFFF` (Warm White) | Cards, tables, modals, drawers |
| `--surface-subtle` | `#23272F` (Slate Charcoal) | `#EDE7DA` (Sand Tint) | Hover rows, input fills, secondary pills |
| `--border-subtle` | `#2C313B` | `#DFD8C8` | Dividers, table hairlines |
| `--border-strong` | `#434A59` | `#B8AE99` | Interactive input borders (`>= 3:1`) |
| `--text-primary` | `#F5F2EB` (Ivory Ink) | `#181A1F` (Charcoal Ink) | Headings & primary copy (`> 14:1`) |
| `--text-secondary` | `#B8B3A6` | `#4D525E` | Labels, metadata, table subtitles (`>= 7:1`) |
| `--text-muted` | `#8E8A80` | `#636875` | Captions, placeholders (`>= 4.5:1`) |
| `--accent-gold` | `#D4AF37` (Metallic Gold) | `#996E0B` (Burnished Gold) | Primary CTA / active indicators (`>= 4.5:1` on canvas/surface) |
| `--accent-gold-hover` | `#E3C255` | `#7D5908` | Hover state for primary actions |
| `--accent-gold-ink` | `#0B0C0E` | `#FFFFFF` | Text on solid gold buttons (`>= 7:1`) |
| `--status-success` | `#22C55E` (Emerald) | `#15803D` (Deep Emerald) | Verified, active, approved states (`>= 4.5:1`) |
| `--status-info` | `#60A5FA` (Blue) | `#1D4ED8` (Royal Blue) | Informational cues, links (`>= 4.5:1`) |
| `--status-warning` | `#F59E0B` (Amber) | `#B45309` (Deep Amber) | Pending approval, stale integration, approaching cap (`>= 4.5:1`) |
| `--status-danger` | `#F87171` (Crimson) | `#B91C1C` (Deep Crimson) | Denied, stopped, error, destructive confirm (`>= 4.5:1`) |

### Theme Resolution (`Light` / `Dark` / `System`)
- Persist user preference (`system` default, `light`, `dark`) on `<html data-theme="...">` with `prefers-color-scheme` fallback when `system` is selected.
- Apply `color-scheme: light dark` so native scrollbars, form controls, and dialogs match the active theme (replacing dark-only `color-scheme: dark` in `frontend/style.css:5`).
- Workspace-specific customer branding (logo, accent tint in customer-facing outputs) stays scoped to the Business Workspace and never overrides Platform Administration chrome.

---

## 2. Typography, Spacing, Radius & Elevation (`Working Baseline / Proposed`)

- **Font families:**
  - `--font-sans`: `"Inter", "Segoe UI", system-ui, -apple-system, sans-serif` (UI & body copy).
  - `--font-display`: `"Plus Jakarta Sans", "Inter", system-ui, sans-serif` (page titles & KPI numerals).
  - `--font-mono`: `"JetBrains Mono", ui-monospace, SFMono-Regular, monospace` with `font-variant-numeric: tabular-nums` mandatory for **NGN currency, AI credits, discovery counts, percentages, timestamps, and IDs**.
- **Type scale:** `12px` (metadata/badges), `14px` (body/table cells), `16px` (section headers/controls), `20px` (panel titles), `24–28px` (page H1), `32px` (hero KPI numerals). Minimum body size `14px`, line-height `1.5`.
- **Spacing scale:** 4px base grid (`4, 8, 12, 16, 20, 24, 32, 40, 48px`). Generous card padding (`20–24px`), minimum `44x44px` touch targets for interactive controls.
- **Radius & elevation:** `6px` inputs/badges, `10px` cards/panels, `14px` dialogs/drawers; subtle 1px semantic borders + restrained soft shadows in light mode and crisp border-led depth in dark mode (no heavy neon glows or glossy blobs).

---

## 3. Information Architecture & Strict Shell Separation (`Approved` Requirement)

Customer Workspace UI and Platform Administration UI are **strictly separated** — never mix privileged operator controls into customer views.

### A. Customer Workspace Shell (`/workspace/*`)
- **Top bar:** Account Switcher (Customer Account scope & shared allowance summary) → Business Workspace Switcher (independent workspace scope) → Theme Switcher (`Light/Dark/System`) → Notifications / Approval Queue badge → User Account Menu.
- **Left navigation rail (collapsible drawer on mobile):**
  - *Core Operations:* Overview, Mission Control, Lead Intelligence, Central CRM, Sales Pipeline, Communications, Appointments & Offers.
  - *Growth & Intelligence:* Business Brain & Academy, Marketing & Funnels, Content Studio, Advertising, Revenue & Reports.
  - *Workspace Settings:* Geographic Targeting, Integrations, Team & Roles, Workspace Billing & Usage.
- **Operational Dashboard Standard:** Every dashboard focuses on **actionable state** (approvals awaiting sign-off, stale integrations, exception queues, active budget reservations, retention risks). Every metric must explicitly display its **provenance badge** (`Verified`, `Estimated`, `Simulated`, or `Unavailable`), currency (`NGN`), scope, and freshness timestamp — zero vanity metrics or fake live numbers.

### B. Platform Administration Shell (`/platform_admin/*`)
- **Visual distinction:** Dedicated obsidian/crimson-gold privileged top header with persistent **`PLATFORM ADMIN`** badge, active **MFA / Step-Up Session** indicator, and zero customer workspace navigation chrome.
- **Audited Support Banner:** Whenever an authorized, time-bounded `SupportAccessSession` is active, display a persistent high-contrast banner showing target account, reason ID, remaining TTL, and a one-click `End Support Session` button.
- **Navigation groups:** Tenants & Accounts, Dynamic Plans & Feature Registry, Platform Finance & `Profitability Guard`, AI Providers & Quotas, Integration Health, Security Operations & Audit Logs, Emergency Global Stops.
- **High-impact confirmation:** Destructive or global actions (global communication stop, account suspension, plan version publication) require explicit confirmation dialogs and server-side step-up verification.

---

## 4. Responsive & Accessibility Standards (`Approved` Baseline)

- **Breakpoints:** Mobile `< 768px` (single-column, modal drawer nav, cardified tables), Tablet `768px–1023px` (2-column grids, collapsible rail), Desktop `>= 1024px` (persistent `252px` sidebar, multi-column operational layouts, `1440px` wide tables).
- **Mandatory UI states:** Every async view must implement `Loading`, `Empty`, `Error` (with retry), and `Permission Denied` (briefly explaining the next legitimate action and purging any cached protected data on `403`/`401`).
- **Accessibility:** Full keyboard operability, visible high-contrast focus rings (`2px solid var(--accent-gold)` with `2px` offset), skip-to-content link, semantic landmarks (`header`, `nav`, `main`, `aside`), `aria-current="page"`, 200% zoom reflow without horizontal overflow, `@media (prefers-reduced-motion: reduce)` honoring zero non-essential animation, and accessible text/table alternatives for all charts.
- **CSS naming:** Use simple, readable CSS class names per [AGENTS.md](../../../AGENTS.md).

# PacTrac Reimagined — Architecture and Implementation Roadmap

## 1. Architecture overview

```
 Browser (React SPA, responsive, PWA-capable)
   │  HTTPS, JSON, cookie session + CSRF token
   ▼
 API service (Node 22 + TypeScript, Fastify)
   ├── auth (sessions, Argon2id, TOTP MFA, guest sessions)
   ├── study / participant / record-day modules
   ├── search module  ──► PostgreSQL (pg_trgm, fuzzystrmatch)
   ├── calc module    ──► @pactrac/calc (pure, versioned)
   ├── export module  ──► job queue (pg-boss) ─► worker ─► object storage (S3-compatible)
   └── audit middleware ─► audit.event
   ▼
 PostgreSQL 16 (ref / app / audit schemas, RLS per study)
```

### 1.1 Technology choices (with reasons)

| Concern | Choice | Reason |
|---|---|---|
| Language | TypeScript end to end | One language for calculations shared by server (authoritative) and client (instant previews). |
| Frontend | React 19 + Vite, React Router, TanStack Query, React Hook Form + Zod, Tailwind + Radix primitives | Accessible primitives; fast keyboard-heavy forms; responsive by default. |
| Backend | Fastify + Zod schemas → OpenAPI 3.1 | Typed contracts, generated client SDK, low overhead. |
| DB access | Kysely (typed SQL) + SQL migrations (node-pg-migrate) | Search and export need hand-tuned SQL; typed without an ORM abstraction. |
| Jobs | pg-boss (Postgres-backed queue) | No extra infrastructure for exports, purges and re-computation. |
| Files | S3-compatible storage (exports), signed URLs | |
| Spreadsheets | ExcelJS (XLSX), csv-stringify | Real XLSX; legacy "XLS" emitted as HTML-table `.xls` only if U-5 confirms it. |
| Testing | Vitest (unit/golden), Playwright (E2E + a11y via axe), k6 (load) | Playwright scenarios mirror the investigation scripts. |
| Deploy | Docker images; one managed Postgres; any container platform (Fly/Render/AWS ECS); IaC with Terraform | |
| Observability | OpenTelemetry → Grafana/Tempo/Loki (or vendor) ; Sentry for FE/BE errors with PHI scrubbing | |

A monorepo with pnpm workspaces:

```
apps/web        React SPA
apps/api        Fastify API + worker entrypoint
packages/calc   pure calculation engine + golden fixtures
packages/contracts  Zod schemas, OpenAPI, generated client
packages/refdata    importers (food DB, compendium, DRI, patterns) + seed versions
packages/ui     design system components
db/migrations   SQL (from docs/03-database-schema.sql)
e2e/            Playwright suites
```

### 1.2 Key design decisions vs legacy

| Legacy (observed) | Reimagined |
|---|---|
| Framesets + full postbacks; context "Save" button trap | Single-page day workspace; context applies immediately; autosave drafts. |
| State-changing GETs, session-held lists | REST `POST/PATCH/DELETE` with CSRF; server is the source of truth for drafts. |
| Strict `HH:MM AM/PM` | Lenient time parser with explicit normalisation preview. |
| Negative durations across midnight | Overnight-aware durations; overlap checks. |
| Unhandled exceptions shown to users | Problem+JSON errors, generic UI messages, correlation IDs. |
| Shared study password | Individual staff accounts and roles; initials derived from the user. |
| No reference-data versioning | `ref.dataset_version`; summaries pin versions; re-compute job. |
| History advertised but disabled | Trends (energy, nutrients, PA score) over a 1-year window. |

### 1.3 API surface (v1 sketch)

```
POST   /auth/login | /auth/logout | /auth/guest
GET    /studies/:id                         PATCH /studies/:id
POST   /studies (license key)               GET /licenses/:key/status (public, rate-limited)
GET    /studies/:id/participants            POST /studies/:id/participants
GET    /participants/:id/days?from&to       POST /participants/:id/days
GET    /days/:dayId                         PATCH /days/:dayId (profile snapshot, date move)
POST   /days/:dayId/occasions               PATCH/DELETE /occasions/:id
POST   /days/:dayId/foods                   PATCH/DELETE /foods/:id   DELETE /days/:dayId/foods
POST   /days/:dayId/diet:finalise           GET /days/:dayId/diet/analysis?energyGoal=
POST   /days/:dayId/activities              PATCH/DELETE /activities/:id
POST   /days/:dayId/activity:finalise       GET /days/:dayId/activity/analysis
GET    /foods/search?q=&page=               GET /foods/:id (portions, nutrients)
GET    /activities?type=&q=                 GET /activity-types
GET/POST/DELETE /me/frequent-foods, /me/frequent-activities
CRUD   /studies/:id/food-rules, /studies/:id/lookups
POST   /studies/:id/exports                 GET /exports/:jobId
GET    /data-dictionary?profile=legacy|modern
```

### 1.4 Search implementation

1. Normalise the query (lowercase, unaccent, strip punctuation, collapse whitespace).
2. Phase 1: `search_text LIKE '%' || q || '%'` (trigram GIN-accelerated).
3. Phase 2: tokens minus stopwords → `search_text LIKE ALL (ARRAY['%t1%','%t2%'])`.
4. Phase 3 (only if 1 and 2 are empty): `soundex(token) = soundex(word)` per word, unioned with `similarity(search_text, q) > 0.3` ordered by similarity.
5. Merge with study rules and favourites; return the phase metadata so the UI can render the legacy-style headers.

### 1.5 Security and privacy

- Cookies `__Host-` prefixed, `Secure; HttpOnly; SameSite=Lax`; CSRF double-submit token; strict CSP; HSTS.
- RLS by `app.study_id` setting per request; integration tests assert cross-study isolation.
- Guest data in its own partition purged by TTL; never exported.
- Rate limits: login 5/min/IP+account; search 30/s/session; license check 10/min/IP.
- Audit of every mutation and export; exports watermarked with the requester and time.

## 2. Data migration (legacy → new)

1. Obtain a legacy SQL Server backup or the per-study exports (only with the owner's authorisation).
2. Map: study → `app.study` (+ synthetic license record); `userid` → `participant.external_id`; per date → `record_day` (profile values from the legacy account at the time; flag as "approximate snapshot").
3. Food rows: match `(code, subcode)` → `ref.food`; `unit_of_measure` text → `ref.food_portion` by `(food, label)`; unresolved rows go to a review queue.
4. Recompute summaries with `algo_profile = legacy-3.1` and compare them to the legacy Food Summary/PA Summary exports. The acceptance tolerance is ±1 in the last displayed digit.

## 3. Implementation roadmap

Estimates assume 1 full-stack engineer plus part-time QA/design and nutrition SME review; adjust linearly.

| Phase | Scope | Exit criteria | Est. |
|---|---|---|---|
| **0. Close open items** | Calibrate U-1…U-4 with additional synthetic Check It Out sessions; request a sample export (U-5) and the food-data license (U-6); choose the Compendium version (U-7). | Algorithms frozen; fixtures recorded; data-use decision documented. | 1–2 wk |
| **1. Foundations** | Monorepo, CI (lint, typecheck, test, Playwright smoke), migrations from `03-database-schema.sql`, auth (staff + guest), design system, observability, IaC skeleton. | Deployed "hello" to staging; RLS tests green. | 2 wk |
| **2. Reference data** | Importers for the food DB (dev: USDA FDC + FPED; prod: UHCC FCD once licensed), portions, nutrients, pyramid components, Compendium activities + types, DRIs, MyPyramid patterns, lookup lists. | Versioned seeds; search returns legacy-equivalent results for the probe set (`rice, white`, `cherry`, `eggs`, `piza`, `spam musubi`, `mcdonalds`, `xyzqw`). | 2–3 wk |
| **3. Calc engine** | `@pactrac/calc`: intake, equivalents, EER, pattern, DRI comparison, fat % rules, PA intensity/kcal/score, overnight durations. | Golden tests reproduce every [V]/[D] number in the findings; 100% branch coverage. | 1–2 wk |
| **4. Check It Out (guest) MVP** | Profile, diet workspace (context, search, list, portions, quantities), analysis screens (DG, nutrients, food groups, supplements info), PA condensed entry + review + results, print/PDF. | E2E parity suite passes; WCAG AA audit; mobile usability test with 5 users. | 4 wk |
| **5. Studies & participants** | License issuance + check, study registration, staff roles, participants, login, record days, date move, FUF/FPA, study food rules, lookup customisation, audit log, dashboard. | Pilot study can complete 50 participant-days end to end. | 3–4 wk |
| **6. Exports** | 4 datasets × legacy/modern × CSV/XLSX, async jobs, data dictionary endpoint and docs. | Legacy-profile exports diff-clean against a reference export (U-5). | 2 wk |
| **7. History & energy balance** | 1-year trends, energy balance (intake − expenditure), standard 24 h PA mode. | SME sign-off. | 2–3 wk |
| **8. Hardening & launch** | Pen test, load test (k6: 200 concurrent enterers), backup/restore drill, runbooks, migration rehearsal (if legacy data provided), training docs replacing the 2016 manual. | Go-live checklist complete. | 2 wk |
| **v2 backlog** | HEI-2020 scoring, supplements, recipes/food combinations, offline PWA entry, multilingual UI, DGA 2020–2025 / MyPlate patterns as an alternate algo profile, REDCap integration. | | — |

Total to production parity: roughly 19–25 engineer-weeks.

## 4. Testing strategy

- **Golden calculation tests**: every live observation (EER 2068/2429; fat ranges; PA cases 10/25/30/60 min, 20 min vigorous; kcal table) is a fixture. Re-observed numbers from Phase 0 are added before implementation.
- **Parity E2E**: Playwright scripts equivalent to the investigation flows, asserting the same messages (duplicate food, invalid serving, time format, under-2 age).
- **Property tests**: duration arithmetic (0–1440, wrap), quantity parsing, time parsing.
- **Security tests**: CSRF, RLS isolation, auth rate limits, no stack traces.
- **Accessibility**: axe in CI + manual screen-reader passes (NVDA, VoiceOver).

## 5. Risks

| Risk | Mitigation |
|---|---|
| Food composition data cannot be licensed | Start on USDA FDC/FNDDS + FPED; abstract the food source; engage UHCC NSSR early. |
| Hidden legacy constants (EER, kcal) | Phase 0 calibration; versioned algorithm profiles keep legacy and corrected variants side by side. |
| Researchers depend on exact legacy export quirks | Legacy export profile + reference diff tests. |
| Scope creep (HEI, history) | Feature flags; v2 backlog. |

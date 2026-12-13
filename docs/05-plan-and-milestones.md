# 05 — Plan and milestones

Mockups: https://claude.ai/artifact/1dut3Z7tncEqPW3Z4WTgvW (plan board; desktop and mobile diet entry; day results; activity entry; study admin).

No implementation code exists yet. Each milestone ends with a demo and a go/no-go.

| # | Milestone | Length | Done when |
|---|-----------|--------|-----------|
| M0 | Close open questions | 1 wk | Food-data license answer (UHCC or fall back to USDA FNDDS); sample export obtained or legacy columns frozen from the manual; stray SYNTHSTUDY01 account reported to the owners |
| M1 | Foundations | 2 wk | pnpm monorepo, CI, Postgres 16 + migrations from docs/03, auth skeleton, design tokens matching the mockups |
| M2 | Reference data + calc engine | 4 wk | Food/activity import pipeline; `@pactrac/calc` (EER, food pattern, fat targets, activity kcal, PA score) with golden tests from the calibration table in docs/01 §9a |
| M3 | Guest "Check It Out" MVP | 4 wk | One-day food + activity entry and results with no account (mockups: DietEntry, Activity, Analysis). First public demo |
| M4 | Studies and participants | 3–4 wk | Study/coordinator/participant roles, multi-day recall, completion grid (mockup: StudyAdmin), row-level security |
| M5 | Exports | 2 wk | Four datasets, legacy and modern column sets, CSV/XLSX, background jobs |
| M6 | History, hardening, launch | 4–5 wk | Audit log, accessibility (WCAG 2.2 AA), load test, security review, docs, deploy |

Total: 19–25 engineer-weeks. Main risk: the food database license (blocks M2 real data; USDA data is the fallback for demos).

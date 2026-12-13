# PacTrac Reimagined

A planned modern rebuild of **PacTrac 3.1** (Pacific Tracker), the University of Hawaii dietary and physical activity assessment tool for research studies.

**Status: investigation complete; implementation not started.**

| Document | Contents |
|---|---|
| [docs/01-investigation-findings.md](docs/01-investigation-findings.md) | Behavioral analysis of the live legacy system. Each claim is labelled verified, manual-sourced, derived, inferred or unknown. |
| [docs/02-technical-specification.md](docs/02-technical-specification.md) | Functional and non-functional requirements, calculation contract, open items |
| [docs/03-database-schema.sql](docs/03-database-schema.sql) | Proposed PostgreSQL 16 schema (validated by loading into PostgreSQL 16) |
| [docs/04-architecture-and-roadmap.md](docs/04-architecture-and-roadmap.md) | Architecture, API sketch, migration, phased roadmap, testing, risks |
- [05 — Plan and milestones](docs/05-plan-and-milestones.md)
| [docs/evidence/screenshots](docs/evidence/screenshots) | Screenshots captured with Playwright during the investigation (synthetic data only) |

The investigation used only public functionality ("Check It Out", public forms) with synthetic data. No licensed study data was accessed.

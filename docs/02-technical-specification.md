# PacTrac Reimagined — Technical Specification

Status: Draft 1 (investigation complete; implementation not started)
Source of truth for legacy behavior: `01-investigation-findings.md` (labels [V]/[M]/[D]/[I]/[U] keep their meaning here).

## 1. Goals and non-goals

**Goals**

1. Functional parity with PacTrac 3.1 for anonymous "Check It Out", participant data entry (diet + physical activity), per-day analysis, and study administration including exports.
2. **Export compatibility**: the four legacy datasets, byte-compatible in column names and formats ("legacy profile"), plus a modern tidy profile.
3. A responsive, accessible (WCAG 2.2 AA) and mobile-first UI. Keyboard-first data entry for research assistants transcribing paper records.
4. Fix the documented defects D1–D12 without changing scientific outputs, except where the legacy output is plainly wrong (e.g. negative durations).
5. Versioned, auditable calculations: every computed summary records the reference-data version and algorithm version used.

**Non-goals (v1)**

- Reproducing the legacy look, framesets or IE support.
- Payments processing in-app. License keys are issued by an admin console; payment stays external.
- Dietary supplement capture (the legacy system lacks it too). Slot reserved in the schema.
- HEI scoring. Disabled in legacy; planned as a v2 module (HEI-2015/2020) behind a feature flag.

## 2. Actors and roles

| Role | Capabilities |
|---|---|
| Anonymous guest | Check It Out: profile, diet and activity entry, analysis. Nothing persisted beyond a short-lived guest session (default 24 h, configurable). |
| Participant | Self-entry when the study allows it. Own records only. |
| Data entry staff ("enterer") | Enter/modify records for participants of their study; initials captured automatically from their account. |
| Study admin | Manage study settings, staff, participants, data entry rules, exports, license. |
| Platform admin | Licenses, reference data (foods, portions, activities, DRIs, patterns), feature flags, audit review. |

Legacy mapping: the legacy "study password" (shared secret) is replaced by individual staff accounts. For migration, a study admin account is created per legacy study.

## 3. Functional requirements

IDs: `FR-<area>-<n>`. "Parity" = must match the legacy behavior; "Fix" = intentional deviation.

### 3.1 Profile and record day

- FR-PRF-1 Fields: age (years, 2–120), sex (male/female; extensible life-stage: pregnant/lactating flag reserved), height (ft+in or cm), weight (lb or kg), record date. **Fix D3**: ranges are enforced; height 50–250 cm, weight 2–300 kg. Unit toggles replace the cm/kg pop-ups.
- FR-PRF-2 Age < 2 rejected with the legacy message text (parity).
- FR-PRF-3 Warn (non-blocking) if the record date is more than 360 days from today (parity).
- FR-PRF-4 The record date **can** be changed later. It moves the whole day atomically, with an audit entry (**Fix D11**). Uniqueness: one record day per participant per date.
- FR-PRF-5 The anthropometrics used for a day are **snapshotted on the record day** (legacy uses the current profile; snapshotting makes re-analysis reproducible).

### 3.2 Diet entry

- FR-DIET-1 An eating occasion has: time (required), place prepared, place eaten, concurrent activity (lookup lists, seeded from legacy values, editable per study, "Did not record" default).
- FR-DIET-2 Time entry accepts `7:30`, `0730`, `7:30a`, `19:30` and normalises to a local time. **Fix**: the strict `HH:MM AM/PM` regex goes. Missing time is stored as NULL and exported as `12:01 AM` in the legacy profile (parity of output).
- FR-DIET-3 Context is sticky: new food items inherit the last occasion's context until changed (parity of workflow, without the explicit "Save" trap: changes apply immediately, and the UI shows which occasion an item will join).
- FR-DIET-4 Detailed description: free text ≤ 255 characters, any Unicode. **Fix D6**.
- FR-DIET-5 Duplicate rule: the same food (code+subcode) at the same occasion time cannot be added twice. Message: "<FOOD> is already in your food list for <date> <time>." (parity). Offer "increase quantity instead".
- FR-DIET-6 Remove item (confirm), remove all (confirm). Items keep their entry order; there is also a sort by time.
- FR-DIET-7 Frequently Used Foods (per participant, plus per-study shared list). Adding from FUF leaves the detailed description blank (parity; documented).
- FR-DIET-8 Serving: choose a portion (food-specific list) + quantity (decimal > 0, ≤ 999.99; accept `1/2`, `1 1/2` and convert them). Save & Analyze is blocked until each item has both. The error names the first invalid food (parity text).
- FR-DIET-9 Draft autosave (every change) and explicit **Save & Analyze** finalisation. Reset Values = revert to the last finalised state (parity).
- FR-DIET-10 Print/PDF food record.

### 3.3 Food search

- FR-SRCH-1 Three phases (parity): (1) normalised phrase substring; (2) all-token AND after stopword removal (`of, the, and`). Implement the documented negation filter (`no`, `not`) behind a flag defaulting **off**, because live behavior does not filter. (3) Phonetic fallback (Soundex/Double Metaphone + trigram) only when phases 1 and 2 return nothing.
- FR-SRCH-2 Result header copy matches legacy ("N exact matches for …", "N foods containing the words … and …", "N close matches for …", the no-match message, and the "You may want to be more specific." hint when > 25).
- FR-SRCH-3 Ranking (Fix/enhancement): exact > prefix > token > fuzzy, then alphabetical, with study food rules and FUF promoted. Results paginated (50) and keyboard navigable.
- FR-SRCH-4 Response time p95 < 150 ms on the full food table (~ tens of thousands of foods).
- FR-SRCH-5 **Study data entry rules** (new, from manual App. C): mappings "reported text → food(s) + portion + quantity", e.g. "gummy bears" → Candy, gum drops. They are suggested in search results with a "rule" badge.

### 3.4 Diet analysis

- FR-DA-1 Nutrient intake = Σ (nutrient_per_100g × portion_grams × quantity / 100). Rounding is display-only, per the legacy display (1 decimal for vitamins/minerals, integers for energy and macros). Stored unrounded.
- FR-DA-2 Food group (MyPyramid) equivalents = Σ per-food equivalents × grams/100. Foods missing equivalents are flagged in the analysis UI ("n foods lack food-group data") (**Fix D5** visibility).
- FR-DA-3 Energy requirement (EER): IOM 2002 equations with PA = sedentary by default. If a condensed/standard activity day exists, the PA level may be derived (MyPyramid Tracker behavior; v1.1). **Open item U-1**: calibrate against legacy (2068 F / 2429 M for the reference profiles) and document the constant or adopt the IOM value with a changelog note.
- FR-DA-4 Pattern selection: the EER rounded to the **nearest** 200 kcal (verified: 1757→1800, 2685→2600) within 1000–3200 gives the food-group targets (MyPyramid table seeded as reference data).
- FR-DA-5 DRIs by age band and sex (IOM tables) seeded as reference data. Total fat range = 20–35% and saturated fat < 10% of **the day's actual energy intake** (parity, [D]).
- FR-DA-6 Screens: (a) Dietary Guidelines summary (food groups + fat%, sat fat%, cholesterol, sodium; "maintain" vs "healthy weight" option, where the healthy-weight option uses the EER at the BMI-25 weight when BMI ≥ 25 [I, to verify]); (b) Nutrient intakes with per-nutrient education pages; (c) Food groups with % of target; (d) Supplements information page.
- FR-DA-7 History (one-year trends of energy, nutrients and PA). Advertised but disabled in legacy; delivered in Phase 4.

### 3.5 Physical activity

- FR-PA-1 Condensed mode (parity default); Standard mode (24 h coverage required) behind a study setting.
- FR-PA-2 Activity catalog: Compendium codes, description, type (category), adult/child flag, MET. Browse by type, search by substring within the selected type or all types (parity).
- FR-PA-3 Each activity has a start and end time. **Fix D1**: if end ≤ start the span crosses midnight (duration = end − start + 1440). Durations ≤ 0 or > 1440 are rejected. Overlapping spans produce a warning in condensed mode and an error in standard mode.
- FR-PA-4 Total Minutes view with the legacy message when < 1440.
- FR-PA-5 Intensity: sleep < 1.0; sedentary 1.0–1.5; light (1.5, 3); moderate [3, 6]; vigorous > 6 (parity, [V]).
- FR-PA-6 Calories: moderate/vigorous only; `floor((MET − 1) × min × 0.02245 × weight_kg)` (verified at 5 weights). Light/sedentary show "minimal" and sleep shows "accounted for" (parity). **Open item U-2**: confirm the weight dependence (current fit 0.02245 × kg).
- FR-PA-7 Score: `eq = mod + 1.5 × vig`, `score = eq > 0 ? min(100, round(4 + 1.6·eq)) : 0` (parity, [D]); bands Good > 80, Needs Improvement 51–80, Poor < 51. **Open item U-3**: child formula. The algorithm is versioned so that a "guideline-correct" variant can be enabled per study.
- FR-PA-8 Results table + summary + educational messages (score band pages and leisure-kcal bands).
- FR-PA-9 Frequently Performed Activities list.

### 3.6 Study administration

- FR-ADM-1 License: platform admin issues keys (25 chars, grouped 5×5, Crockford base32), each with an expiry and a seat/participant limit. A public "check key validity and expiration" endpoint (parity with the license page). Payment provider integration is out of scope.
- FR-ADM-2 Study registration with a valid unused key; unique study code 6–20 characters, no spaces (parity rule).
- FR-ADM-3 Participants: unique ID within a study, 6–20 characters (alphanumeric; **Fix D10**), optional participant login (password/magic link), optional email/zip.
- FR-ADM-4 **Enforce that the study exists and its license is valid** before creating participants (**Fix D12**).
- FR-ADM-5 Staff accounts with roles. Data entry initials = the user's initials (3 letters, `X` for a missing middle initial), overridable per session.
- FR-ADM-6 Data entry rules editor (FR-SRCH-5) and lookup list customisation (places, concurrent activities).
- FR-ADM-7 Dashboard: participants × days with completion status (diet finalised, PA finalised).
- FR-ADM-8 Audit trail for every create/update/delete: who, when (UTC stored; displayed in the study's time zone, default `Pacific/Honolulu`), and before/after values.

### 3.7 Exports

- FR-EXP-1 The four datasets of §7 of the findings, filterable by date range and participants.
- FR-EXP-2 Formats: CSV (UTF-8 with BOM option), XLSX (real Office Open XML), and "legacy profile" CSV/XLS with exact legacy column names and order, date `MM/DD/YYYY`, time `HH:MM AM/PM`, datetimes in Hawaii time, `UNK` for missing initials and `12:01 AM` for missing times.
- FR-EXP-3 Modern profile: ISO-8601 dates, snake_case, explicit units in the column names, plus a machine-readable data dictionary (JSON + Markdown) generated from the same metadata registry; versioned (`dictionary_version`).
- FR-EXP-4 Large exports run asynchronously (job + notification + signed download link, 7-day expiry).
- FR-EXP-5 Summary columns marked "unknown" in the legacy manual (`hei6..10`, `heiars`, `energyreq`, `foodenergyp`, `proteinp`): emitted as empty in the legacy profile until defined. `pyr103` is always 0 (parity).

## 4. Non-functional requirements

| Area | Requirement |
|---|---|
| Responsiveness | 320 px → desktop. Diet entry is a single-page workspace (no frames): search + context + day list side by side on ≥ 1024 px, stacked tabs on mobile. |
| Accessibility | WCAG 2.2 AA; full keyboard data entry (search ↑/↓/Enter adds, `q` focuses quantity); screen-reader live regions for add/remove. |
| Performance | p95 API < 300 ms; search < 150 ms; analysis < 500 ms per day. |
| Security | OWASP ASVS L2: Argon2id passwords, MFA for staff, CSRF protection (SameSite + token), no state-changing GET, `Secure; HttpOnly` cookies, generic error pages (**Fix D2/D7/D8**), rate limits on auth and search. |
| Privacy | Research data: per-study data isolation (row-level security), encryption at rest, PII minimisation (emails optional), configurable retention, export logging. |
| Sessions | 45-minute idle timeout (parity), with a warning dialog and draft autosave so nothing is lost. |
| i18n | English first; strings externalised (Pacific languages later). |
| Observability | Structured logs (no PHI in logs), metrics, tracing; error budget SLO 99.5%. |
| Reproducibility | Every analysis stores `algo_version` and `refdata_version`; re-running the analysis with the same versions gives identical numbers (golden tests). |

## 5. Calculation module contract

A pure TypeScript package `@pactrac/calc`. No I/O; deterministic; 100% unit-test coverage on the formulas.

```ts
computeDietDay(input: { profile: ProfileSnapshot; items: Array<{ foodNutrientsPer100g: NutrientVector; equivalentsPer100g?: PyramidVector; grams: number }>; refs: RefData; options: { energyGoal: 'maintain' | 'healthy_weight' } }): DietDaySummary
computeActivityDay(input: { profile: ProfileSnapshot; activities: Array<{ met: number; minutes: number; isSleep: boolean }>; mode: 'condensed' | 'standard'; algo: 'legacy-3.1' | string }): ActivityDaySummary
eer(profile, paLevel): number
pyramidPatternFor(eer): Pattern
legacyExportRow(...): Record<string, string>
```

Golden fixtures are taken from the live observations in the findings (e.g. female 35 / 68 in / 160 lb → EER 2068 once U-1 is resolved; the PA cases table in §5.4).

## 6. Open items (must close before freezing the algorithms)

| ID | Question | Plan |
|---|---|---|
| U-1 | EER (mostly resolved, findings §9a): IOM 2002 with PA=1.0; overweight TEE equations when BMI ≥ 25; adults within ±25 kcal. Still open: boy aged 10 (site 1587 vs IOM 1374) | Nutrition SME review of the child equation; obtain the MyPyramid Tracker spec if possible. |
| U-2 | **Resolved**: `kcal = floor((MET−1) × min × 0.02245 × kg)`, verified at 5 weights. | — |
| U-3 | Child DRIs and patterns **resolved** (IOM life-stage tables; nearest-200 pattern). Child PA score: only one point known (30 equivalent minutes → 80; vigorous ×1.5) | 2 more child runs (15 and 60 min) to fit the curve. |
| U-4 | Resolved enough to build: changes only when BMI ≥ 25; consistent with the EER at the BMI-25 weight (inferred). | Confirm with one more BMI ≥ 30 profile at a different height. |
| U-5 | Excel export actual bytes / formats, `*p` column semantics | Ask the UHCC NSSR owners for a sample export of a test study. |
| U-6 | Food composition data licensing (UHCC FCD, Pacific foods) | Legal: obtain a data-use agreement. **Blocking for production food data**; development can use USDA FoodData Central (SR Legacy/FNDDS) + MPED/FPED as a stand-in. |
| U-7 | Compendium version and MET values for child activities | Use the Compendium 2011/2024 and the Youth Compendium, mapping to legacy codes. |

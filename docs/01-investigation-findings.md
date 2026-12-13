# PacTrac 3.1 — Behavioral Investigation Findings

Investigation date: 2026-12-13 (server date reported as 12/12/2026, Hawaii time).
Target: `https://pactrac31new.ctahr.hawaii.edu/default.htm`
Manual: *PacTrac 3.1 User Manual* (2016-10-31, 46 pp., Word 2010 → PDF).

## Method and evidence labels

| Label | Meaning |
|---|---|
| **[V]** Verified | Observed directly against the live site with Playwright (Chromium) or `curl`, using synthetic data only. |
| **[M]** Manual | Stated by the official user manual; not reproduced live (usually because it needs a licensed study). |
| **[D]** Derived | Computed from several observed values; the formula reproduces every observed data point. |
| **[I]** Inferred | Reasonable conclusion from indirect evidence; not proven. |
| **[U]** Unknown | Could not be determined within the access boundary. |

Tools used:

- Playwright 1.x driving headless Chromium through scripted scenarios (profile → food entry → serving sizes → analysis; profile → activity entry → review → analysis), logging every POST, dialog and frame.
- `curl` for raw responses and headers.
- REA 7.1.0 (`analyze-javascript-application`) over all 84 client-side scripts captured (inline page scripts + `WebResource.axd`). Result: 84 files parsed, 0 parse failures, **0 modules, 0 findings, no `fetch`, 3 `XMLHttpRequest` mentions (all inside the stock ASP.NET WebForms runtime)**. Evidence ID `ev_524af121bed75e9f4f9aa08b892db7512fa2bc2ceb42f2456f980bad191258eb`, artifact SHA-256 `cbb2b93a…a14ad9`. This confirms that the client has no application JavaScript layer beyond validators, pop-ups and postbacks.

Access boundary: only the public "Check It Out (no registration)" flow and public forms were driven to completion. No study license was bought and no attempt was made to reach licensed study data. Admin forms were submitted only with clearly synthetic, invalid values to observe validation messages (see §9 for an incident that came out of this).

Screenshots are in `docs/evidence/screenshots/`.

---

## 1. Public pages and navigation

### 1.1 Site map [V]

| URL | Purpose | Notes |
|---|---|---|
| `default.htm` | Static landing/menu page | Background image, 775×130 header image, links below. Windows-1252 charset. |
| `Default.aspx?Module=5` | **Check It Out** profile (anonymous) | No registration; data kept only in session. |
| `Default.aspx?Module=90` | New Study Registration | Needs license key. |
| `Default.aspx?Module=6` | Add Participant Data (step 1: credentials) | → `Module=7` (step 2: profile). |
| `Login.aspx` / `Default.aspx?Module=1` | Participant login (Study, Participant ID, password) | → `Module=2` (Participant Profile). |
| `Default.aspx?Module=91` | Download Study Data (study login) | |
| `https://nappmnt.ctahr.hawaii.edu/payment.php` | Study License purchase (external) | Not exercised. |
| `Documents/PacTrac3.1UserManual20161031.pdf` | User manual | |
| `sysrqts.htm` (pop-up) | System requirements | Says IE ≥ 8 and 1280×1024 are required. |
| `FAQs.aspx` | FAQ (7 entries) | |
| `cost.aspx`, `UserManual.aspx` | "Under Construction" stubs | Dead pages. |

Footer links go to CHL-Pacific, USDA CNPP, USDA.gov, UH Cancer Center, plus two `mailto:` contacts.

### 1.2 In-app global navigation [V]

The header frame (`Title.aspx`) and the non-frame pages share the bar **Home | Food Entry (M3) | Activity Entry (M4) | Personal Profile (M2) | Login (M1)**. Following **Login (M1) ends the current session**: after visiting M1, every protected module redirected to the login form.

### 1.3 Module map (`Default.aspx?Module=N`) [V unless marked]

| Module | Screen |
|---|---|
| 1 | Login (in-app) |
| 2 | Participant Profile (registered) |
| 3 | Food entry frameset |
| 4 | Activity entry option chooser; `&pae=c` = Condensed frameset |
| 5 | Check It Out profile |
| 6 / 7 | Add Participant, steps 1 and 2 |
| 10 | Food frame: context (time, places, activity) + search form |
| 11 | Food frame: search results (GET `txtSearch`, `txtDetailedDesc`); `&ShowFUF=True` lists Frequently Used Foods |
| 12 | Food frame: current food list (`option=load|add`) |
| 14 | Serving size entry / food review |
| 16 | Meeting 2005 Dietary Guidelines (choose an energy option → result) |
| 17 | Nutrient Intakes |
| 21 | Food Groups (MyPyramid) comparison |
| 23 | "HEI Score" link — **renders an empty page** |
| 24 | Dietary Supplements FAQ |
| 26 | Activity frame: start/end times |
| 27 | Activity frame: activity type / search results |
| 28 | Activity frame: Daily Activities list |
| 29 | Activity review (`&pae=c`) |
| 31 | Total Minutes summary |
| 34 | Physical Activity Results |
| 43 | "What does a healthy weight mean?" pop-up |
| 90 / 91 | Study Registration / Study Data download |

Helper endpoints: `Blank.aspx` / `blank.aspx?option=remove|removeall|already|addFUF` and `activityblank.aspx?option=add|remove` are hidden 0-height frames used as fire-and-forget command channels. Also `calendar.aspx`, `height.aspx` (cm → ft/in) and `weight.aspx` (kg → lb) pop-ups, `Nutrient_Desc.aspx?Nutrient=X`, `NRecommendations.htm`, `NutrientEERMsg.htm`, `cupozrec.htm`, `srch_help.htm`, `fuf_help.htm`, `PhysicalActivities/information/*.htm(l)` and `BMI/adultbmi_tbl.pdf`.

---

## 2. Observable application architecture [V]

| Aspect | Observation |
|---|---|
| Server | `nginx` reverse proxy in front of IIS/ASP.NET (`X-AspNet-Version: 4.0.30319`, `X-Powered-By: ASP.NET`). |
| Framework | ASP.NET **WebForms**: `__VIEWSTATE`, `__VIEWSTATEGENERATOR`, `__doPostBack`, `WebForm_DoPostBackWithOptions`, `WebResource.axd` validator scripts (`Page_ValidationVer = "125"`). |
| Routing | A single `Default.aspx` hosts user controls (`ctl01$…`) chosen by the `Module` query parameter. |
| State | Server-side `ASP.NET_SessionId` cookie (`HttpOnly; SameSite=Lax`, **no `Secure` flag**). ViewState is tiny (68–128 chars); working data (profile, food list, context, activity list) lives in session/DB, not ViewState. The manual gives a 45-minute idle timeout. |
| UI composition | HTML 4 **framesets**: food entry = header + 3 frames + a hidden "blank" command frame; activity entry is the same shape. Table layout, `<font>` tags, fixed 775 px width. |
| Mutations over GET | Adding or removing foods and activities is a plain GET (`Module=12&option=add&food=…&code=…&subcode=…&detaileddesc=…`, `activityblank.aspx?option=add&…`). These are **CSRF-able and replayable**, and they carry free text in the URL. |
| Validation | Mixed: ASP.NET client validators (regex, required) for time fields; custom `alert()` JS on profile/registration forms; some server-side checks that come back as `alert()` on the reloaded page (serving size). |
| Errors | `customErrors` is **off**: invalid numeric input produced the ASP.NET "Server Error in '/' Application" page with exception text (`Exception adding account details. Error converting data type numeric to decimal.`). This reveals a SQL Server `decimal(p,s)` column [I: SQL Server]. |
| Data store | [I] Microsoft SQL Server (the error message wording, plus .NET). |
| Food database | UHCC Food Composition Database. Food identity = `(code, subcode)`, e.g. `118720/100201`. [M/V] The help text says "nearly a half million food items and serving sizes". The single-letter search `a` matched 2,771 foods. |
| Activity database | Compendium of Physical Activities (Ainsworth 2000) codes, e.g. `015030` badminton, `007030` sleeping. 21 adult categories + 18 `_CHILD -` categories. |
| Client JS | REA: only WebForms runtime, validators, pop-up helpers, print and a numeric input mask. No AJAX application calls. |

---

## 3. User workflows and form validation

### 3.1 Check It Out profile (M5) [V]

Fields: Age, Gender (`-1` choose / `0` Male / `1` Female), Entry Date (default = today in server time, `MM/DD/YYYY`), Feet, Inches, Pounds. Pop-up converters for cm and kg; pop-up calendar.

Validation:

| Input | Result |
|---|---|
| All empty | Client alert, no POST: "Please enter an age. / Please select a gender. / Please enter a height in feet. / Please enter a height in inches. / Please enter a weight in pounds." |
| Age `1` or `abc` | Server alert: "This tool is not appropriate for use for children under 2 years of age." (non-numeric is parsed as 0) |
| Age `150` | **Accepted** ("Your changes have been saved.") |
| Feet `12` | **Accepted** |
| Inches `15` | "Please enter a height in inches between 0 and 11." |
| Weight `0`, height `0'0"` | **Accepted** |
| Weight `2000` | **Unhandled server exception** (decimal overflow; see §2) |
| Date outside ±360 days (on blur) | Warning alert "Caution: The date you have entered is not within 360 days of today's date… may affect your use of the history function." Not blocking. |
| Success | Alert "Your changes have been saved." Then the **Proceed to Food Intake** / **Proceed to Physical Activity** buttons work. |

### 3.2 Registration and admin forms [V client side, M server side]

| Form | Fields (max length) | Rules observed |
|---|---|---|
| New Study (M90) | License key (254, required), Study Name (6–20, required, no spaces), Study Password (4–10), Confirm, Hint (254), Admin name/institution/phone (254), Email + Confirm (optional) | Empty → "Please enter a Study Name." Short → "Your Study Name must contain at least 6 characters and no more than 20 characters and may not contain spaces…". Bad key → server label "Invalid license key. Please try again." [M] The license key is a 25-character code; on success the user is returned to the menu. |
| Add Participant (M6→M7) | Study Name (6–20), Participant ID (6–20), Password (4–10), Confirm, Hint (254), Email + Confirm, Zip (5) | Same Study Name messages. M7 [M]: age, gender, height, weight, Food Record Date, **Data Entry Person's Initials** (3 letters, middle `X` if none), "Save Today's Changes". |
| Participant Login (Login.aspx) | Study Name, Participant ID, Password | Empty → "Please enter a Study Name." Asterisk validators. |
| Download login (M91) | Study Name, Study Password | Bad → "Invalid Study Name and Study Password combination. Please try again." |

Note: the data dictionary types `userid` as **Numeric** even though the UI asks for 6–20 characters [M]. A rebuild should store it as text.

### 3.3 Session/date semantics [M+V]

One "record" = (study, participant, record date). Logging in with a date selects or creates that day's food list and activity list. The manual warns that the date **cannot be changed** after foods are entered; the only fix is to delete the foods and create a new record. The FAQ describes data loss when the default date rolls over to the next day.

---

## 4. Dietary assessment workflow

### 4.1 Food entry frameset (M3) [V]

**Context panel (M10):**

- *Time Consumed* (required, maxlength 8). Regex `^([0][1-9]|1[0-2])(:)[0-5][0-9]\s((a|A|p|P)(m|M))$`: a two-digit hour is required, so `7:30 AM` is rejected with "Please enter time correct format!" and nothing is posted.
- *Place Prepared*: Did not record, Home, Work, School, Fast-food restaurant, Sit-down restaurant, Relative's home, Friend's home, Beach, Camp ground, Grocery store, Market stand, Lunch wagon, Concession stand, Store bought.
- *Place Eaten*: Did not record, Home, Work, School, Fast-food restaurant, Sit-down restaurant, Relative's home, Friend's home, Beach, Camp ground, Car, Park bench, Backyard, City park.
- *Other Activities While Eating*: Did not record, Sitting and eating only, T-ball practice, Watching TV, Running around, Sports Practice, Playing video games, Family meal time, At work, At school, At fiesta/party, Sitting on porch, At barbeque, Big family gathering.
- Each dropdown change causes a full postback. **Save time/loc/act info** stores the context in session. Every later food added inherits the last saved context.
- [M] If the context is not saved, the time defaults to `12:01 AM` ("00:01 AM" in the manual text). The export field `rec_time` documents `12:01 AM` for a missing or invalid time.

**Search panel:** *Participant's Detailed Description* (maxlength 255) + *Enter food* (maxlength 50) → GET `Default.aspx?Module=11&txtSearch=…&txtDetailedDesc=…` into the results frame.

- [M] The characters `& ' " @ #` truncate the stored description. [I] Caused by unencoded query-string concatenation; a rebuild must accept any Unicode text.
- [V] In practice the detailed description was **not** cleared after "Save" (the manual says it is).

**Results (M11):** each hit has an add link and an "(Add to Freq Foods)" link (`Blank.aspx?option=addFUF…`).

**Food list (M12):** shows lines of the form `HH:MM AM - FOOD DESCRIPTION`. Clicking a line removes it after a confirm (`blank.aspx?option=remove&code&subcode&rectime`). **Remove All** and **Select Quantity** (→ M14) are also here.

**Duplicate rule [V]:** the same food at the same time is refused with "BANANA BLOSSOMS is already in your food list for 12/12/2026 07:30 AM." Uniqueness key = (record date, time, code, subcode).

### 4.2 Food search algorithm [V + help text]

Three phases (from `srch_help.htm`, confirmed by probes):

1. **Exact phrase** (case/punctuation-insensitive substring of the description): `rice, white` → "7 exact matches"; `cherry` → 5; `eggs` → 52, plus a "You may want to be more specific." hint when there are many.
2. **Token AND search** after removing noise words (`of`, `the`, `and`) and negations (`no`, `not`). The header reads "N foods containing the words *rice and white*". The help text describes OR semantics, but the observed behavior is AND (`spam musubi` → "MUSUBI, SPAM"). Note that `no eggs` still showed "foods containing the words no and eggs", so negation filtering is **not** applied in the live build.
3. **Soundex fallback** only when phases 1 and 2 return nothing: `piza` → "0 exact matches … 18 close matches" (PAK CHOY, PAKSIW…, PIZZA…). No match: "No close matches to xyzqw found… No matches found. Please check your spelling and try again."

Results are sorted alphabetically. The phase 2 list repeats the phase 1 items. Restaurant items are prefixed with the chain name (`MCDONALD'S, BIG MAC`). Pacific foods are tagged by origin, e.g. `(GUAMANIAN)`, `(CNMI)`, `(HAWAII)`, `(KOREAN)`, `(From DASH of Aloha)`.

### 4.3 Serving size entry (M14) [V]

- One row per food: Time, Location Prepared, Location Consumed, Concurrent Activity, Food, a serving size `<select name="slt_{HHMM}{AM|PM}_{code}_{subcode}">` and `<input name="txt_…_Qty" maxlength=5>`.
- Each food has its own list of portion options, each with a numeric portion ID. Examples: rice `134` = "1 scoop (1/2 cup)", `10205` = "1 cup"; milk `10205` = "1 cup", `30000` = "1 fl oz"; banana blossoms `77` = "1 medium (12" length x 12" circumference)"; chicken thigh "1 cup chopped or diced" / "3 oz" / "1 thigh, bone and skin removed". Portion IDs are **shared measure codes** (`10205` = cup across foods) [I].
- A keypress mask allows digits and one `.`; fractions are not allowed (use decimals).
- Save & Analyze with no serving selected → server alert "Please enter a valid serving size for RICE, WHITE, ENRICHED, LONG GRAIN, COOKED, NO SALT." The first invalid row is reported.
- Buttons: **Save & Analyze**, Enter Foods, Enter Activities, Personal Profile, Login, **Reset Values** (reverts to the last saved values), plus a *Print Food Record* link (`window.print()`).

### 4.4 Analysis menu (after Save & Analyze) [V]

Four options: Meeting 2005 Dietary Guidelines (M16), Nutrient Intakes (M17), Food Groups Recommendation (M21), Dietary Supplements (M24). Also "HEI Score" (M23).

**M16 — Meeting 2005 DG.** Radio choice: "Maintains your current weight" vs "Leads you to gradually achieving and maintaining a healthy weight". For a healthy-BMI synthetic profile both choices gave identical output [V]. [I] The weight-loss option probably changes the energy level only when BMI is above the healthy range. The output has two tables:

- Food groups eaten vs recommended (Grain oz-eq, Vegetable cup-eq, Fruit cup-eq, Milk cup-eq, Meat & Beans oz-eq).
- Total Fat % of kcal (goal 20–35%), Saturated Fat % (goal <10%), Cholesterol mg (<300), Sodium mg (<2300). Oils and Discretionary calories show `*`: "Calculations for oils and discretionary calories from foods are under revision."

**M17 — Nutrient Intakes.** 28 rows: intake vs recommendation. Each nutrient links to `Nutrient_Desc.aspx?Nutrient=…` (description + food sources). Observed recommendation values [V]:

| Nutrient | Female 35 | Male 35 | Rule [D] |
|---|---|---|---|
| Energy (kcal) | 2068 | 2429 | EER, sedentary (see §4.5) |
| Protein g | 46 | 56 | DRI RDA |
| Carbohydrate g | 130 | 130 | RDA |
| Fiber g | 25 | 38 | AI |
| Total fat g | 20–35% of **actual intake kcal** ÷ 9 | same | e.g. 414 kcal → 9.2–16.1 |
| Saturated fat g | < 10% of actual intake kcal ÷ 9 | same | 414 → <4.6 |
| MUFA, PUFA | `**` (no recommendation) | | |
| Linoleic g | 12 | 17 | AI |
| α-Linolenic g | 1.1 | 1.6 | AI |
| Cholesterol mg | <300 | <300 | |
| Vit A mcg RAE | 700 | 900 | RDA |
| Vit C mg | 75 | 90 | |
| Vit E mg α-TE | 15 | 15 | |
| Thiamin mg | 1.1 | 1.2 | |
| Riboflavin mg | 1.1 | 1.3 | |
| Niacin mg | 14 | 16 | |
| Folate mcg DFE | 400 | 400 | |
| B6 mg | 1.3 | 1.3 | |
| B12 mcg | 2.4 | 2.4 | |
| Calcium mg | 1000 | 1000 | |
| Phosphorus mg | 700 | 700 | |
| Magnesium mg | 320 | 420 | |
| Iron mg | 18 | 8 | |
| Zinc mg | 8 | 11 | |
| Selenium mcg | 55 | 55 | |
| Potassium mg | 4700 | 4700 | AI (2005) |
| Sodium mg | 1500–2300 | 1500–2300 | AI–UL |

These are the IOM DRI values for the 31–50 age band. [I] Other age/sex/life-stage bands follow the IOM tables, which MyPyramid Tracker used.

"Calculate Nutrient History" and "Calculate History" are **plain text, not links**: the history feature is disabled in this deployment [V], although the landing page still advertises one-year history.

**M21 — Food Groups.** For each of Milk, Meat & Beans, Vegetables, Fruits and Grains: intake, recommendation and "% of recommended" (rounded, e.g. 4,500%). Recommendations follow the MyPyramid pattern for the EER rounded to the 200-kcal step: female EER 2068 → 2000 pattern (3 / 5.5 / 2.5 / 2 / 6); male EER 2429 → 2400 pattern (3 / 6.5 / 3 / 2 / 8) [D]. `cupozrec.htm`: 12 patterns, 1000–3200 kcal.

**M23 — HEI Score:** blank page [V]. The HEI is not computed in this deployment, which is consistent with export fields `hei6…hei10`, `heiars` documented as "Field of unknown value".

**M24 — Supplements FAQ:** static content. PacTrac does not record supplements [M].

### 4.5 Nutritional calculations

- **Intake** [I, high confidence] = Σ over foods of (nutrient per 100 g × portion grams × quantity / 100), using the UHCC FCD nutrient vector and portion weights. Pyramid equivalents come from per-food MyPyramid Equivalents (MPED-style) values. Observed: 1 cup cooked rice + 1 thin slice bread = 2.6 oz-eq grain; 1 fl oz whole milk → 0.1 cup-eq.
- **Data-quality defect [V]:** some Pacific foods carry **no pyramid equivalents**. "APPLE BANANAS, RIPE, 1 slice" contributed 0 fruit. "BANANA BLOSSOMS 100 cups" contributed 112.5 cup-eq vegetables (≈1.125 cup-eq per cup), so that food does have them. The rebuild must flag foods with missing equivalents.
- **EER** [D, partial]: the help text says EER uses age, gender, weight and height "with an assumption of very low physical activity level". The IOM 2002 adult equations with PA = 1.0 give 2045 (F) and 2415 (M) for the test profiles. The site shows 2068 and 2429, so a small, consistent positive offset remains **[U]**. Candidates are a different PA coefficient or unit-conversion constants. It needs one more calibration session (vary only weight) before it is frozen.
- **Fat/sat-fat targets** use **actual** energy intake, not EER [D].
- **Energy balance**: the landing text mentions "Food Calories/Energy Balance" and history, but no live screen exposes them [V]. That text is commented out in the HTML.

---

## 5. Physical activity assessment

### 5.1 Entry option (M4) [V]

Two options are described: *Standard* (all 1,440 minutes required; linked to EER/energy balance) and *Condensed*. Only **Condensed** is linked (`Module=4&pae=c`). The manual confirms that Standard is disabled. On the condensed list page you can skip activities entirely via "here".

### 5.2 Entry frameset [V]

- Start/End time (maxlength 8, same HH:MM AM/PM regex; messages "Please enter Time Started in HH:MM AM/PM format!" and "Please enter Time Ended in HH:MM AM/PM format!") + **Save start and end times**. Unsaved times default to `00:00 AM–00:01 AM`, or to the last saved times [M], as hidden inputs `tStart`/`tEnd` show.
- Participant's Detailed Description (255).
- Activity Type dropdown: `InfoItem` ("All Activities"), 18 `_CHILD - …` types and 21 adult types (BICYCLING, CONDITIONING EXERCISE, DANCING, FISHING AND HUNTING, HOME ACTIVITIES, HOME REPAIR, INACTIVITY LIGHT, INACTIVITY QUIET, LAWN AND GARDEN, MISCELLANEOUS, MUSIC PLAYING, OCCUPATION, RELIGIOUS ACTIVITIES, RUNNING, SELF CARE, SPORTS, TRANSPORTATION, VOLUNTEER ACTIVITIES, WALKING, WATER ACTIVITIES, WINTER ACTIVITIES). **Select** lists a category (SPORTS = 89 activities). **Search** does a substring search within the selected category (`television` → 2 results).
- Option values are `{6-digit compendium code}{DESCRIPTION}`, e.g. `015030BADMINTON, SOCIAL…`.
- **Add Activity** → `activityblank.aspx?option=add&tStart&tEnd&dDesc&selectedActivity`. **Add to FPA** adds to the Frequently Performed Activities list. "Please select a valid Activity Description." appears if nothing is selected.
- Daily list: lines of the form `07:00 AM - 08:00 AM : BADMINTON…`, click to remove, **Total Minutes** (M31), **Review** (M29).

### 5.3 Duration and review [V]

- Duration = end − start in minutes **without midnight wrap-around**: 11:00 PM–06:00 AM sleep = **−1020 min**. Total Minutes then showed −840 with the message "Your total activity time is less than 1440 minutes (24 hrs)…". The manual documents the AM/PM mistake (−660). **This is a defect; the rebuild must handle overnight spans.**
- Review (M29) shows editable start/end inputs per row (`start_{code}_{HHMMAM}_{HHMMAM}`), Duration and buttons Save & Analyze / Enter Activities / Enter Foods / Return to Login / Reset Values, plus *Print Activity Record*.

### 5.4 Results (M34) [V] and formulas [D]

Per activity: Type, Description, Category (LEISURE/HOME/…), METs, Intensity, Minutes, Calories. Summary: Total minutes (light+moderate+vigorous), Total MET-minutes, Total kcal, PA Score (0–100), Assessment, then sleep/sedentary/light/moderate/vigorous minutes and MET-minutes.

**Intensity classes** [V+M]: sleep MET < 1.0; sedentary 1.0 ≤ MET ≤ 1.5; light 1.5 < MET < 3; moderate 3 ≤ MET ≤ 6 (6.0 was shown as MODERATE); vigorous MET > 6 (10 → VIGOROUS).

**Calories** [D, fits all 5 observations to ±1 kcal; same 72.6 kg body weight in all]:
`kcal = floor((MET − 1) × minutes × k)` with k ≈ 1.629 kcal/min at 72.57 kg, i.e. ≈ 0.02245 × kg.

| Activity | MET | min | shown | (MET−1)·min·1.629 |
|---|---|---|---|---|
| Badminton | 4.5 | 60 | 342 | 342.1 |
| Brisk walk | 3.8 | 30 | 137 | 136.8 |
| Brisk walk | 3.8 | 15 | 68 | 68.4 |
| Brisk walk | 3.8 | 10 | 46 | 45.6 |
| Jog/walk | 6.0 | 10 | 81 | 81.5 |
| Run 6 mph | 10 | 20 | 293 | 293.2 |

Light/sedentary activities show ♠ (no kcal counted) and sleep shows ** ("already accounted for"). **[U]** The exact weight dependence of k (e.g. the IOM ΔPAL × BEE method, 1.15/0.9 TEF/EPOC factor) needs a second body weight to confirm.

**Total MET-minutes** = Σ MET × minutes for non-sleep activities (390 = 4.5·60 + 1.0·120).

**PA Score** [D, fits all 5 observations exactly]:
`eq = moderate_min + 1.5 × vigorous_min`; `score = eq > 0 ? min(100, round(4 + 1.6 × eq)) : 0`.

| Observation | eq | score |
|---|---|---|
| 10 min moderate | 10 | 20 |
| 25 min moderate | 25 | 44 |
| 30 min moderate | 30 | 52 |
| 20 min vigorous | 30 | 52 |
| 60 min moderate | 60 | 100 |

Assessment bands (`pascoremethod.htm`): > 80 Good, 51–80 Needs Improvement, < 51 Poor. Note the inconsistency: the help text claims 30 moderate minutes earns a "good" score, but the live build gives 52. **[U]** The child (≤18) formula; the help text says 60 moderate / 40 vigorous minutes.

**Leisure kcal messages** (`ActiveAdult.html`): 1–149, 150–299, 300–400, 401–499, ≥500, each with fixed copy.

---

## 6. Research administration (from the manual) [M]

1. **Study License**: external payment page with a *Buy Now* button and a "Check Study License Key Validity and Expiration Date" field. It issues an annual 25-character key.
2. **New Study Registration**: key + study name + password (+ optional admin contact). Success returns to the menu.
3. **Add Participant**: study + participant ID + password → profile (age, gender, height, weight, Food Record Date, data entry initials) → "Your changes have been saved." → Proceed to Food Intake / Physical Activity.
4. **Modify Participant Data**: participant login → profile (updatable) → same proceed buttons. One participant has many dated records.
5. **Download Study Data**: study login → 4 datasets × {Export to Excel, Export to CSV}.
6. **Data entry rules** (Appendix C): study-level conventions, e.g. default substitutions ("Gummy Bears" → "Candy, Gum Drops"), combinations (tossed salad recipe), default portion sizes. There is no software support today; a rebuild can turn these into first-class "study food rules".
7. Audit: `entry_ID`/`entry_datetime` and `mod_ID`/`mod_datetime` per row (initials, `UNK` if blank, **Hawaii time**).

---

## 7. Data dictionaries and export formats [M]

Four exports, Excel (HTML-table-as-XLS [I]) or CSV:

1. **Individual food records**: one row per food. Columns `studyid, userid, rec_date (MM/DD/YYYY), rec_time (HH:MM AM/PM; 12:01 AM = missing), location_prepared, location_consumed, concurrent_activity, detailed_desc, food_description, unit_of_measure, quantity, entry_ID, entry_datetime, mod_ID, mod_datetime`.
2. **Food summary**: one row per user × date. Columns `studyid, userid, rec_date, hei1..hei10, heiars, foodenergy, foodenergyp, protein, proteinp, carbohydrate, dietaryfiber, dietaryfiberp, totalfat, saturatedfat, monounsaturatedfat, polyunsaturatedfat, cholesterol, vitamina(+p), vitamine(+p), vitaminc(+p), thiamin(+p), riboflavin(+p), niacin(+p), folate(+p), vitaminb6(+p), vitaminb12(+p), calcium(+p), iron(+p), magnesium(+p), phosphorus(+p), zinc(+p), potassium, sodium, selenium, omega3, omega6, pyr101..pyr130, pyr200, pyr300, pyr400`. The `*p` columns are "%" of recommendation [I]. The pyramid codes map to MPED variables (ADD_SUG, A_BEV, DISCFAT (always 0), D_CHEESE, D_MILK, D_TOTAL, D_YOGURT, F_CITMLB, F_OTHER, F_TOTAL, G_NWHL, G_TOTAL, G_WHOLE, M_EGG, M_FISH, M_FRANK, M_MEAT, M_MPF, M_NUTSD, M_ORGAN, M_POULT, M_SOY, V_DPYEL, V_DRKGR, V_LEGUME, V_OTHER, V_POTATO, V_STARCY, V_TOMATO, V_TOTAL, DISCFAT_OIL, DISCFAT_SOLID, EXTRAS).
3. **Individual physical activity**: `studyID, userid, rec_date, PA_Code, PA_Description, detailed_desc, ActivityGroup, Category, Intensity, start_time, end_time, duration, METS, entry_ID, entry_datetime, mod_ID, mod_datetime`.
4. **PA summary**: `studyid, userid, rec_date, calories, minutes, l_minutes, l_mets, m_minutes, m_mets, v_minutes, v_mets, s_minutes, s_mets, sleep_minutes, sleep_mets, total_mets, energyreq (unknown), pae (s|c)`.

The manual itself labels many columns "Field of unknown value", and the Excel output needs column widening. A rebuild should publish a versioned, self-describing dictionary.

---

## 8. Defects and risks observed in the legacy system

| # | Finding | Evidence |
|---|---|---|
| D1 | Overnight activity spans give negative durations (−1020 min); totals can go negative. | [V] screenshots `F_pa_review.png`, `pa_results.png` |
| D2 | Unhandled exception and stack page on numeric overflow (weight 2000). | [V] |
| D3 | Implausible inputs accepted (age 150, 12 ft, 0 lb). | [V] |
| D4 | HEI score page blank; history links disabled; oils/discretionary calories "under revision". | [V] |
| D5 | Some Pacific foods have no MyPyramid equivalents (Apple bananas → 0 fruit). | [V] |
| D6 | Description field truncates at `& ' " @ #` (unencoded GET). | [M] |
| D7 | State-changing GETs: CSRF and replay; free text and food names in URLs/logs. | [V] |
| D8 | Session cookie lacks `Secure`. Verbose server headers. IE-only design, framesets, not responsive, not accessible. | [V] |
| D9 | PA score help text contradicts the live formula (30 min → 52 rather than "good"). | [V]/[D] |
| D10 | `userid` typed Numeric in the exports but alphanumeric in the UI. | [M] |
| D11 | Server-side record date immutable once foods are entered. | [M] |
| D12 | Add Participant step 1 accepted a study name that should not exist (see §9). | [V] |

## 9. Incident note (needs owner awareness)

While probing validation on **Add Participant (M6)** with the synthetic values Study `SYNTHSTUDY01`, Participant `900001`, Password `synth1`, the server did not reject the unknown study. It advanced to step 2 (`Module=7`). A later **Login.aspx** submission with the same synthetic credentials went to the Participant Profile (`Module=2`). The most likely explanation [I] is that step 1 **created a participant row** for a non-existent study, with no license check, and the login then used it. A login that accepts any credentials is the less likely alternative, and it was deliberately **not** tested further, to stay inside the authentication boundary. Step 2 was never saved and no diet or activity data was entered under that ID. The site owner may want to delete `SYNTHSTUDY01/900001` and add server-side study validation. The rebuild must enforce referential integrity (participant → existing, licensed study).

## 9a. Second pass (2026-12-13): REA MCP capture and calibration runs

**REA MCP evidence** (REA 7.1.0; Chromium 158 attached over CDP, because REA's own launch is refused when running as root without a sandbox):

- `capture_browser_scenario`, Evidence `ev_8fd7469f4699123c1eee2e4faaa36faca82673130cc505098e00845f8359899b` (summary `ev_7d2eb5ee…`): the Check It Out profile was filled with gender left unselected and then submitted. All 8 steps completed. 11 network transactions, all on the same origin and all 2xx: 2 documents, 5 scripts, 2 stylesheets, 2 images. **No POST was issued**, which confirms that the required-field check is client-side only [V].
- `inspect_web_page` on `Default.aspx?Module=10`, Evidence `ev_dd3ffa752ace5b7c976e564118074c063b871af7fca89192d561cc5681d88bbc`: 220 DOM nodes, 9 scripts, 5 resources, **0 localStorage/sessionStorage keys**, 0 workers, 0 WebSockets, 0 console events. All state is server-side session [V].

**Calibration runs** (Playwright, synthetic Check It Out profiles, 1 cup whole milk as the only food). Each row is [V].

| Profile | EER shown | Pattern (grain/veg/fruit/milk/meat) | Healthy-weight option |
|---|---|---|---|
| M 35, 5'8", 160 lb | 2429 | 8 / 3 / 2 / 3 / 6.5 | same |
| M 35, 5'8", 200 lb (BMI 30.4) | 2685 | 9 / 3.5 / 2 / 3 / 6.5 | **8 / 3 / 2 / 3 / 6.5** |
| M 35, 6'0", 160 lb | 2480 | 8 / 3 / 2 / 3 / 6.5 | same |
| M 55, 5'8", 160 lb | 2235 | 7 / 3 / 2 / 3 / 6 | same |
| F 35, 5'8", 160 lb | 2068 | 6 / 2.5 / 2 / 3 / 5.5 | same |
| F 25, 5'4", 180 lb (BMI 30.9) | 2172 | 7 / 3 / 2 / 3 / 6 | n/a |
| F 15, 5'4", 120 lb | 1757 | 6 / 2.5 / 1.5 / 3 / 5 | n/a |
| M 10, 4'6", 70 lb | 1587 | 5 / 2 / 1.5 / 3 / 5 | n/a |

Conclusions:

- **EER (U-1, mostly resolved) [D]:** IOM 2002 equations with PA coefficient 1.0. The normal-weight equations are used when BMI < 25 (site within +10 to +23 kcal); the **overweight/obese TEE equations** are used when BMI ≥ 25 (site within −9 to −14 kcal). For the teen girl the site is within −4 kcal of the IOM 14–18 equation (+25 growth). Partial sensitivities from the male runs: −9.7 kcal per year of age and +14.1 kcal per kg. The **10-year-old boy is unexplained**: the site shows 1587, the IOM sedentary equation gives about 1374, and the low-active one about 1619 [U]. The rebuild uses the IOM equations and a golden tolerance of ±25 kcal for adults; the child equation needs SME review.
- **Pattern selection [D]:** the EER is rounded to the **nearest** 200 kcal (1757 → 1800, 2172 → 2200, 2685 → 2600). The tables match the MyPyramid patterns. Children aged 9 and over get 3 cups of milk.
- **Healthy-weight option (U-4) [D/I]:** it only changes the result when BMI ≥ 25. For the 200 lb male the 2600 pattern became the 2400 pattern. That is consistent with the EER recomputed at the weight for BMI 25 (≈ 2447–2473 kcal → 2400).
- **DRIs [V]:** values match the IOM tables by life stage: 9–13 boys (protein 34 g, Ca 1300, P 1250, Fe 8, fiber 31, Na 1500–2200); 14–18 girls (Fe 15, vitamin C 65, Mg 360, fiber 26); 19–30 women (Mg 310); 51–70 men (fiber 30, B6 1.7, Ca 1200, Na 1300–2300, linoleic 14).
- **Activity kcal (U-2, resolved) [D]:** `kcal = floor((MET − 1) × minutes × 0.02245 × weight_kg)`. Confirmed at 31.8, 54.4, 72.6, 81.6 and 90.7 kg (e.g. 120 lb, 10 MET, 20 min → 220; 200 lb, 3.8 MET, 60 min → 342).
- **Adult PA score [D]:** a 6th point (F 25, 45 min moderate → 76) matches `4 + 1.6 × eq` exactly.
- **Child PA score (U-3, partial) [V]:** age 10 with 30 min moderate → **80 "Good"**; age 15 with 20 min vigorous → **80 "Good"**. Vigorous minutes therefore also count 1.5× for children, and 30 equivalent minutes score 80 (adults score 52). Only one point is known, so the child curve is not determined [U].

## 10. Coverage status

| Question | Status |
|---|---|
| Public pages and navigation | Answered [V] |
| User workflows and form validation | Answered for public/anonymous flows [V]; registered flows from the manual [M] |
| Dietary assessment and calculations | Answered; EER constant offset unresolved [U] |
| Food search and serving sizes | Answered [V] |
| Physical activity assessment | Answered; calorie constant's weight dependence and the child score formula [U] |
| Research administration | Partially answered: manual only [M]; licensed screens not observed |
| Data dictionaries and exports | Answered from the manual [M]; actual file bytes not observed |
| Observable architecture | Answered [V], with REA confirmation of the client layer |

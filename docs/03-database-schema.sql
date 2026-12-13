-- PacTrac Reimagined — proposed PostgreSQL 16 schema (draft 1)
-- Conventions: snake_case, UUID v7 primary keys, timestamptz in UTC,
-- study-scoped tables carry study_id for row-level security.

CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS fuzzystrmatch;   -- soundex / dmetaphone (search phase 3)
CREATE EXTENSION IF NOT EXISTS citext;
CREATE EXTENSION IF NOT EXISTS unaccent;

-- helper so generated search columns are immutable
CREATE OR REPLACE FUNCTION public.unaccent_immutable(text) RETURNS text
  LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$ SELECT public.unaccent('public.unaccent'::regdictionary, $1) $$;

CREATE SCHEMA ref;   -- versioned reference data (foods, activities, DRIs)
CREATE SCHEMA app;   -- operational data
CREATE SCHEMA audit;

-------------------------------------------------------------------------------
-- Reference data (read-mostly, versioned)
-------------------------------------------------------------------------------
CREATE TABLE ref.dataset_version (
  id            smallserial PRIMARY KEY,
  kind          text NOT NULL CHECK (kind IN ('foods','activities','dri','patterns','lookups')),
  label         text NOT NULL,               -- e.g. 'UHCC-FCD 2016', 'Compendium 2000'
  source        text,
  released_on   date,
  is_current    boolean NOT NULL DEFAULT false,
  UNIQUE (kind, label)
);

CREATE TABLE ref.nutrient (
  code          text PRIMARY KEY,            -- 'energy_kcal','protein_g','vitamin_a_mcg_rae',...
  label         text NOT NULL,
  unit          text NOT NULL,
  legacy_column text UNIQUE,                 -- 'foodenergy','protein','vitamina',...
  display_decimals smallint NOT NULL DEFAULT 1,
  sort_order    smallint NOT NULL
);

CREATE TABLE ref.food_group_component (   -- MyPyramid/MPED components
  code          text PRIMARY KEY,            -- 'G_WHOLE','V_TOTAL','D_MILK',...
  label         text NOT NULL,
  unit          text NOT NULL,               -- 'oz_eq','cup_eq','tsp','drinks','g','kcal'
  legacy_column text UNIQUE                  -- 'pyr113', 'hei1', ...
);

CREATE TABLE ref.food (
  id            bigserial PRIMARY KEY,
  version_id    smallint NOT NULL REFERENCES ref.dataset_version(id),
  code          integer NOT NULL,            -- legacy 'code'    e.g. 118720
  subcode       integer NOT NULL DEFAULT 0,  -- legacy 'subcode' e.g. 100201
  description   text NOT NULL,               -- 'RICE, WHITE, ENRICHED, LONG GRAIN, COOKED, NO SALT'
  origin_tag    text,                        -- 'HAWAII','GUAMANIAN','CNMI','DASH of Aloha',...
  brand         text,                        -- 'MCDONALD''S'
  search_text   text GENERATED ALWAYS AS (lower(unaccent_immutable(description))) STORED,
  has_equivalents boolean NOT NULL DEFAULT false,
  is_active     boolean NOT NULL DEFAULT true,
  UNIQUE (version_id, code, subcode)
);
CREATE INDEX food_search_trgm ON ref.food USING gin (search_text gin_trgm_ops);
CREATE INDEX food_search_soundex ON ref.food (soundex(search_text));

CREATE TABLE ref.food_nutrient (
  food_id       bigint NOT NULL REFERENCES ref.food(id) ON DELETE CASCADE,
  nutrient_code text   NOT NULL REFERENCES ref.nutrient(code),
  per_100g      numeric(12,4) NOT NULL,
  PRIMARY KEY (food_id, nutrient_code)
);

CREATE TABLE ref.food_equivalent (
  food_id       bigint NOT NULL REFERENCES ref.food(id) ON DELETE CASCADE,
  component_code text  NOT NULL REFERENCES ref.food_group_component(code),
  per_100g      numeric(12,4) NOT NULL,
  PRIMARY KEY (food_id, component_code)
);

CREATE TABLE ref.measure (                 -- shared measure ids (e.g. 10205 = '1 cup')
  id            integer PRIMARY KEY,
  label         text NOT NULL
);

CREATE TABLE ref.food_portion (
  id            bigserial PRIMARY KEY,
  food_id       bigint  NOT NULL REFERENCES ref.food(id) ON DELETE CASCADE,
  measure_id    integer NOT NULL REFERENCES ref.measure(id),
  label         text    NOT NULL,            -- food-specific label, e.g. '1 scoop (1/2 cup)'
  grams         numeric(10,3) NOT NULL CHECK (grams > 0),
  sort_order    smallint NOT NULL DEFAULT 0,
  UNIQUE (food_id, measure_id)
);

CREATE TABLE ref.activity_type (
  id            smallserial PRIMARY KEY,
  name          text NOT NULL,               -- 'SPORTS', '_CHILD - SPORTS'
  is_child      boolean NOT NULL DEFAULT false,
  UNIQUE (name)
);

CREATE TABLE ref.activity (
  id            bigserial PRIMARY KEY,
  version_id    smallint NOT NULL REFERENCES ref.dataset_version(id),
  code          char(6) NOT NULL,            -- compendium code '015030'
  type_id       smallint NOT NULL REFERENCES ref.activity_type(id),
  description   text NOT NULL,
  category      text NOT NULL,               -- 'LEISURE','HOME','OCCUPATION','TRANSPORTATION',...
  met           numeric(5,2) NOT NULL CHECK (met > 0),
  is_sleep      boolean NOT NULL DEFAULT false,
  UNIQUE (version_id, code, type_id)
);
CREATE INDEX activity_desc_trgm ON ref.activity USING gin (lower(description) gin_trgm_ops);

CREATE TABLE ref.dri (                      -- recommendations by life stage
  version_id    smallint NOT NULL REFERENCES ref.dataset_version(id),
  sex           text NOT NULL CHECK (sex IN ('male','female')),
  age_min       numeric(5,2) NOT NULL,
  age_max       numeric(5,2) NOT NULL,
  life_stage    text NOT NULL DEFAULT 'none' CHECK (life_stage IN ('none','pregnant','lactating')),
  nutrient_code text NOT NULL REFERENCES ref.nutrient(code),
  kind          text NOT NULL CHECK (kind IN ('rda','ai','range','upper','pct_energy_range','pct_energy_max')),
  value_low     numeric(12,4),
  value_high    numeric(12,4),
  PRIMARY KEY (version_id, sex, age_min, life_stage, nutrient_code)
);

CREATE TABLE ref.food_pattern (            -- MyPyramid 1000..3200 kcal
  version_id    smallint NOT NULL REFERENCES ref.dataset_version(id),
  energy_kcal   integer NOT NULL,
  component_code text   NOT NULL REFERENCES ref.food_group_component(code),
  amount        numeric(6,2) NOT NULL,
  PRIMARY KEY (version_id, energy_kcal, component_code)
);

CREATE TABLE ref.lookup_value (            -- places / concurrent activities (global defaults)
  list          text NOT NULL CHECK (list IN ('place_prepared','place_consumed','concurrent_activity')),
  value         text NOT NULL,
  sort_order    smallint NOT NULL,
  PRIMARY KEY (list, value)
);

-------------------------------------------------------------------------------
-- Tenancy, identity, licensing
-------------------------------------------------------------------------------
CREATE TABLE app.license (
  id            uuid PRIMARY KEY,
  key_hash      bytea NOT NULL UNIQUE,       -- sha256 of 25-char key; key shown once
  key_last5     char(5) NOT NULL,
  issued_at     timestamptz NOT NULL DEFAULT now(),
  expires_at    timestamptz NOT NULL,
  max_participants integer,
  status        text NOT NULL DEFAULT 'issued' CHECK (status IN ('issued','active','expired','revoked')),
  notes         text
);

CREATE TABLE app.study (
  id            uuid PRIMARY KEY,
  code          citext NOT NULL UNIQUE CHECK (code ~ '^\S{6,20}$'),
  name          text NOT NULL,
  license_id    uuid NOT NULL UNIQUE REFERENCES app.license(id),
  admin_name    text, institution text, phone text, email citext,
  time_zone     text NOT NULL DEFAULT 'Pacific/Honolulu',
  pa_mode       text NOT NULL DEFAULT 'condensed' CHECK (pa_mode IN ('condensed','standard','both')),
  participant_self_entry boolean NOT NULL DEFAULT false,
  algo_profile  text NOT NULL DEFAULT 'legacy-3.1',
  legacy_study_id text UNIQUE,               -- for migrated data
  created_at    timestamptz NOT NULL DEFAULT now(),
  archived_at   timestamptz
);

CREATE TABLE app.user_account (
  id            uuid PRIMARY KEY,
  email         citext UNIQUE,
  password_hash text,                        -- argon2id
  display_name  text NOT NULL,
  initials      char(3) CHECK (initials ~ '^[A-Z]{3}$'),
  mfa_secret    bytea,
  is_platform_admin boolean NOT NULL DEFAULT false,
  created_at    timestamptz NOT NULL DEFAULT now(),
  disabled_at   timestamptz
);

CREATE TABLE app.study_member (
  study_id      uuid NOT NULL REFERENCES app.study(id) ON DELETE CASCADE,
  user_id       uuid NOT NULL REFERENCES app.user_account(id) ON DELETE CASCADE,
  role          text NOT NULL CHECK (role IN ('study_admin','enterer','viewer')),
  PRIMARY KEY (study_id, user_id)
);

CREATE TABLE app.participant (
  id            uuid PRIMARY KEY,
  study_id      uuid NOT NULL REFERENCES app.study(id) ON DELETE RESTRICT,
  external_id   text NOT NULL CHECK (external_id ~ '^\S{6,20}$'),  -- legacy userid
  user_id       uuid REFERENCES app.user_account(id),               -- if self-entry login
  sex           text CHECK (sex IN ('male','female')),
  birth_year    smallint,                    -- optional; age is captured per day
  email         citext,
  zip_code      char(5),
  created_at    timestamptz NOT NULL DEFAULT now(),
  UNIQUE (study_id, external_id)
);

-------------------------------------------------------------------------------
-- Record day (one per participant per date) — guest days have participant NULL
-------------------------------------------------------------------------------
CREATE TABLE app.record_day (
  id            uuid PRIMARY KEY,
  study_id      uuid REFERENCES app.study(id),
  participant_id uuid REFERENCES app.participant(id) ON DELETE CASCADE,
  guest_session_id uuid,                     -- Check It Out; purged by TTL job
  record_date   date NOT NULL,
  age_years     numeric(5,2) NOT NULL CHECK (age_years >= 2 AND age_years <= 120),
  sex           text NOT NULL CHECK (sex IN ('male','female')),
  height_cm     numeric(5,1) NOT NULL CHECK (height_cm BETWEEN 50 AND 250),
  weight_kg     numeric(5,1) NOT NULL CHECK (weight_kg BETWEEN 2 AND 300),
  diet_status   text NOT NULL DEFAULT 'empty' CHECK (diet_status IN ('empty','draft','final')),
  pa_status     text NOT NULL DEFAULT 'empty' CHECK (pa_status IN ('empty','draft','final')),
  pa_mode       text CHECK (pa_mode IN ('condensed','standard')),
  created_by    uuid REFERENCES app.user_account(id),
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_by    uuid REFERENCES app.user_account(id),
  updated_at    timestamptz NOT NULL DEFAULT now(),
  CHECK ((participant_id IS NULL) <> (guest_session_id IS NULL)),
  UNIQUE (participant_id, record_date)
);

CREATE TABLE app.eating_occasion (
  id            uuid PRIMARY KEY,
  record_day_id uuid NOT NULL REFERENCES app.record_day(id) ON DELETE CASCADE,
  time_consumed time,                        -- NULL = not recorded (exports '12:01 AM')
  place_prepared text NOT NULL DEFAULT 'Did not record',
  place_consumed text NOT NULL DEFAULT 'Did not record',
  concurrent_activity text NOT NULL DEFAULT 'Did not record'
);

CREATE TABLE app.food_entry (
  id            uuid PRIMARY KEY,
  record_day_id uuid NOT NULL REFERENCES app.record_day(id) ON DELETE CASCADE,
  occasion_id   uuid NOT NULL REFERENCES app.eating_occasion(id) ON DELETE CASCADE,
  food_id       bigint NOT NULL REFERENCES ref.food(id),
  portion_id    bigint REFERENCES ref.food_portion(id),   -- NULL while draft
  quantity      numeric(7,3) CHECK (quantity > 0 AND quantity <= 999.99),
  grams         numeric(10,3),               -- snapshot = portion.grams * quantity
  detailed_desc varchar(255),
  source        text NOT NULL DEFAULT 'search' CHECK (source IN ('search','fuf','rule')),
  entry_seq     integer NOT NULL,            -- entry order
  entered_by    uuid REFERENCES app.user_account(id),
  entered_initials char(3) NOT NULL DEFAULT 'UNK',
  entered_at    timestamptz NOT NULL DEFAULT now(),
  modified_by   uuid REFERENCES app.user_account(id),
  modified_initials char(3),
  modified_at   timestamptz,
  UNIQUE (occasion_id, food_id)              -- legacy duplicate rule (same food, same time)
);

CREATE TABLE app.activity_entry (
  id            uuid PRIMARY KEY,
  record_day_id uuid NOT NULL REFERENCES app.record_day(id) ON DELETE CASCADE,
  activity_id   bigint NOT NULL REFERENCES ref.activity(id),
  start_time    time NOT NULL,
  end_time      time NOT NULL,
  duration_min  integer NOT NULL CHECK (duration_min BETWEEN 1 AND 1440), -- overnight-aware
  met_snapshot  numeric(5,2) NOT NULL,
  detailed_desc varchar(255),
  entry_seq     integer NOT NULL,
  entered_by    uuid REFERENCES app.user_account(id),
  entered_initials char(3) NOT NULL DEFAULT 'UNK',
  entered_at    timestamptz NOT NULL DEFAULT now(),
  modified_by   uuid REFERENCES app.user_account(id),
  modified_initials char(3),
  modified_at   timestamptz
);

-- Computed summaries (materialised on finalise; re-computable)
CREATE TABLE app.diet_summary (
  record_day_id uuid PRIMARY KEY REFERENCES app.record_day(id) ON DELETE CASCADE,
  algo_version  text NOT NULL,
  refdata_versions jsonb NOT NULL,           -- {"foods":3,"dri":1,"patterns":1}
  eer_kcal      numeric(7,1) NOT NULL,
  pattern_kcal  integer NOT NULL,
  nutrients     jsonb NOT NULL,              -- {nutrient_code: amount}
  equivalents   jsonb NOT NULL,              -- {component_code: amount}
  pct_of_rec    jsonb NOT NULL,              -- {nutrient_code: pct}
  foods_missing_equivalents integer NOT NULL DEFAULT 0,
  computed_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE app.activity_summary (
  record_day_id uuid PRIMARY KEY REFERENCES app.record_day(id) ON DELETE CASCADE,
  algo_version  text NOT NULL,
  calories      integer NOT NULL,
  minutes       integer NOT NULL,
  sleep_minutes integer NOT NULL, sleep_mets numeric(9,1) NOT NULL,
  s_minutes     integer NOT NULL, s_mets numeric(9,1) NOT NULL,
  l_minutes     integer NOT NULL, l_mets numeric(9,1) NOT NULL,
  m_minutes     integer NOT NULL, m_mets numeric(9,1) NOT NULL,
  v_minutes     integer NOT NULL, v_mets numeric(9,1) NOT NULL,
  total_mets    numeric(9,1) NOT NULL,
  score         smallint NOT NULL CHECK (score BETWEEN 0 AND 100),
  assessment    text NOT NULL CHECK (assessment IN ('good','needs_improvement','poor')),
  energy_req    numeric(7,1),
  computed_at   timestamptz NOT NULL DEFAULT now()
);

-------------------------------------------------------------------------------
-- Favourites, study rules, lookups, exports
-------------------------------------------------------------------------------
CREATE TABLE app.frequent_food (
  owner_participant_id uuid REFERENCES app.participant(id) ON DELETE CASCADE,
  owner_study_id uuid REFERENCES app.study(id) ON DELETE CASCADE,
  food_id       bigint NOT NULL REFERENCES ref.food(id),
  added_at      timestamptz NOT NULL DEFAULT now(),
  CHECK ((owner_participant_id IS NULL) <> (owner_study_id IS NULL)),
  UNIQUE NULLS NOT DISTINCT (owner_participant_id, owner_study_id, food_id)
);

CREATE TABLE app.frequent_activity (
  owner_participant_id uuid NOT NULL REFERENCES app.participant(id) ON DELETE CASCADE,
  activity_id   bigint NOT NULL REFERENCES ref.activity(id),
  PRIMARY KEY (owner_participant_id, activity_id)
);

CREATE TABLE app.study_food_rule (        -- Appendix C "Data Entry Rules"
  id            uuid PRIMARY KEY,
  study_id      uuid NOT NULL REFERENCES app.study(id) ON DELETE CASCADE,
  reported_text citext NOT NULL,           -- 'gummy bears', 'tossed salad'
  note          text,
  created_by    uuid REFERENCES app.user_account(id),
  created_at    timestamptz NOT NULL DEFAULT now(),
  UNIQUE (study_id, reported_text)
);
CREATE TABLE app.study_food_rule_item (
  rule_id       uuid NOT NULL REFERENCES app.study_food_rule(id) ON DELETE CASCADE,
  food_id       bigint NOT NULL REFERENCES ref.food(id),
  portion_id    bigint REFERENCES ref.food_portion(id),
  quantity      numeric(7,3),
  PRIMARY KEY (rule_id, food_id)
);

CREATE TABLE app.study_lookup_value (     -- per-study overrides of ref.lookup_value
  study_id      uuid NOT NULL REFERENCES app.study(id) ON DELETE CASCADE,
  list          text NOT NULL,
  value         text NOT NULL,
  sort_order    smallint NOT NULL,
  is_hidden     boolean NOT NULL DEFAULT false,
  PRIMARY KEY (study_id, list, value)
);

CREATE TABLE app.export_job (
  id            uuid PRIMARY KEY,
  study_id      uuid NOT NULL REFERENCES app.study(id),
  requested_by  uuid NOT NULL REFERENCES app.user_account(id),
  dataset       text NOT NULL CHECK (dataset IN ('food_records','food_summary','pa_records','pa_summary')),
  profile       text NOT NULL CHECK (profile IN ('legacy','modern')),
  format        text NOT NULL CHECK (format IN ('csv','xlsx','xls_legacy')),
  filters       jsonb NOT NULL DEFAULT '{}',
  status        text NOT NULL DEFAULT 'queued' CHECK (status IN ('queued','running','done','failed')),
  row_count     integer,
  object_key    text,                        -- storage location
  expires_at    timestamptz,
  created_at    timestamptz NOT NULL DEFAULT now(),
  finished_at   timestamptz
);

-------------------------------------------------------------------------------
-- Audit
-------------------------------------------------------------------------------
CREATE TABLE audit.event (
  id            bigserial PRIMARY KEY,
  occurred_at   timestamptz NOT NULL DEFAULT now(),
  actor_id      uuid,
  study_id      uuid,
  entity        text NOT NULL,
  entity_id     uuid,
  action        text NOT NULL CHECK (action IN ('create','update','delete','export','login','finalise')),
  before        jsonb,
  after         jsonb,
  ip            inet,
  request_id    text
);
CREATE INDEX audit_event_study_time ON audit.event (study_id, occurred_at DESC);

-------------------------------------------------------------------------------
-- Row-level security (study isolation) — sketch
-------------------------------------------------------------------------------
ALTER TABLE app.participant ENABLE ROW LEVEL SECURITY;
ALTER TABLE app.record_day  ENABLE ROW LEVEL SECURITY;
CREATE POLICY participant_by_study ON app.participant
  USING (study_id = current_setting('app.study_id', true)::uuid);
CREATE POLICY record_day_by_study ON app.record_day
  USING (study_id = current_setting('app.study_id', true)::uuid
         OR guest_session_id = current_setting('app.guest_session_id', true)::uuid);

-------------------------------------------------------------------------------
-- Legacy export views (column names/order exactly as Appendix E/F)
-------------------------------------------------------------------------------
CREATE VIEW app.v_export_food_records_legacy AS
SELECT s.code::text                                   AS studyid,
       p.external_id                                  AS userid,
       to_char(d.record_date,'MM/DD/YYYY')            AS rec_date,
       COALESCE(to_char(o.time_consumed,'HH12:MI AM'),'12:01 AM') AS rec_time,
       o.place_prepared                               AS location_prepared,
       o.place_consumed                               AS location_consumed,
       o.concurrent_activity                          AS concurrent_activity,
       fe.detailed_desc                               AS detailed_desc,
       f.description                                  AS food_description,
       fp.label                                       AS unit_of_measure,
       fe.quantity                                    AS quantity,
       fe.entered_initials                            AS "entry_ID",
       to_char(fe.entered_at AT TIME ZONE s.time_zone,'MM/DD/YYYY HH12:MI:SS AM') AS entry_datetime,
       COALESCE(fe.modified_initials, CASE WHEN fe.modified_at IS NOT NULL THEN 'UNK' END) AS "mod_ID",
       to_char(fe.modified_at AT TIME ZONE s.time_zone,'MM/DD/YYYY HH12:MI:SS AM') AS mod_datetime
FROM app.food_entry fe
JOIN app.eating_occasion o ON o.id = fe.occasion_id
JOIN app.record_day d      ON d.id = fe.record_day_id
JOIN app.participant p     ON p.id = d.participant_id
JOIN app.study s           ON s.id = d.study_id
JOIN ref.food f            ON f.id = fe.food_id
LEFT JOIN ref.food_portion fp ON fp.id = fe.portion_id;
-- food_summary / pa_records / pa_summary legacy views follow the same pattern,
-- pivoting diet_summary.nutrients/equivalents via ref.nutrient.legacy_column
-- and ref.food_group_component.legacy_column.

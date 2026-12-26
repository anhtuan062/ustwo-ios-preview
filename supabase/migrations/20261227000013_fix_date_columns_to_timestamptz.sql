-- Fix PostgreSQL DATE columns decoded as Swift `Date` by supabase-swift (PostgREST ISO-8601 TIMESTAMPTZ).
-- PostgREST serializes `DATE` as "YYYY-MM-DD" (without time/timezone), which fails Swift's default
-- ISO-8601 Date decoding ("The data couldn't be read because it isn't in the correct format.")
-- as soon as a user sets `couples.start_date`, `journal_entries.entry_date`,
-- `memory_pins.visited_date`, or `shared_fund_entries.entry_date`.
-- Preserves all existing values safely as UTC midnight TIMESTAMPTZ.

ALTER TABLE public.couples
  ALTER COLUMN start_date TYPE TIMESTAMPTZ
  USING CASE
    WHEN start_date IS NULL THEN NULL
    ELSE (start_date::timestamp AT TIME ZONE 'UTC')
  END;

ALTER TABLE public.journal_entries
  ALTER COLUMN entry_date TYPE TIMESTAMPTZ
  USING (entry_date::timestamp AT TIME ZONE 'UTC');

ALTER TABLE public.memory_pins
  ALTER COLUMN visited_date TYPE TIMESTAMPTZ
  USING CASE
    WHEN visited_date IS NULL THEN NULL
    ELSE (visited_date::timestamp AT TIME ZONE 'UTC')
  END;

ALTER TABLE public.shared_fund_entries
  ALTER COLUMN entry_date DROP DEFAULT,
  ALTER COLUMN entry_date TYPE TIMESTAMPTZ
  USING (entry_date::timestamp AT TIME ZONE 'UTC'),
  ALTER COLUMN entry_date SET DEFAULT now();

-- V10: Customizable day counter label (defaults to neutral "ngày quen nhau")
-- Synchronized across both phones, Calendar anniversaries, and WidgetKit.

ALTER TABLE public.couples
  ADD COLUMN IF NOT EXISTS day_counter_label TEXT NOT NULL DEFAULT 'ngày quen nhau';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conname = 'couples_day_counter_label_len'
      AND conrelid = 'public.couples'::regclass
  ) THEN
    ALTER TABLE public.couples
      ADD CONSTRAINT couples_day_counter_label_len
      CHECK (char_length(btrim(day_counter_label)) BETWEEN 1 AND 40);
  END IF;
END $$;

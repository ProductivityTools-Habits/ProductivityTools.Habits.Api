ALTER TABLE habits ADD COLUMN sortorder INTEGER;

-- Backfill: keep the current (id based) ordering.
UPDATE habits h
SET sortorder = r.rn
FROM (SELECT id, ROW_NUMBER() OVER (ORDER BY id) AS rn FROM habits) r
WHERE h.id = r.id;

ALTER TABLE habits ALTER COLUMN sortorder SET DEFAULT 0;
ALTER TABLE habits ALTER COLUMN sortorder SET NOT NULL;

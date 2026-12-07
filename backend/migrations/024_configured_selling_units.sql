ALTER TABLE products
  ADD COLUMN IF NOT EXISTS selling_units JSONB NOT NULL DEFAULT '[]'::jsonb
    CHECK (jsonb_typeof(selling_units) = 'array');

ALTER TABLE invoice_items
  ADD COLUMN IF NOT EXISTS selling_unit_snapshot VARCHAR(64),
  ADD COLUMN IF NOT EXISTS pack_size_snapshot NUMERIC(12, 3);

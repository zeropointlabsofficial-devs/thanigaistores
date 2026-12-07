ALTER TABLE products
  ADD COLUMN IF NOT EXISTS quantity_increment NUMERIC(12, 3)
    CHECK (quantity_increment IS NULL OR quantity_increment > 0);

ALTER TABLE invoice_items
  ADD COLUMN IF NOT EXISTS unit_measurement_snapshot VARCHAR(96),
  ADD COLUMN IF NOT EXISTS conversion_factor_snapshot NUMERIC(18, 9),
  ADD COLUMN IF NOT EXISTS price_basis_quantity_snapshot NUMERIC(12, 3),
  ADD COLUMN IF NOT EXISTS price_basis_unit_snapshot VARCHAR(64),
  ADD COLUMN IF NOT EXISTS price_basis_type_snapshot VARCHAR(32),
  ADD COLUMN IF NOT EXISTS price_basis_price_snapshot NUMERIC(12, 2);

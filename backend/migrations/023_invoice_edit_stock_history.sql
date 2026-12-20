ALTER TABLE inventory_movements
  ADD COLUMN IF NOT EXISTS reversed_at TIMESTAMPTZ;

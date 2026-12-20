ALTER TABLE products
  ALTER COLUMN purchase_price TYPE NUMERIC USING purchase_price::numeric,
  ALTER COLUMN selling_price TYPE NUMERIC USING selling_price::numeric,
  ALTER COLUMN mrp TYPE NUMERIC USING mrp::numeric,
  ALTER COLUMN selling_quantity TYPE NUMERIC USING selling_quantity::numeric,
  ALTER COLUMN stock_quantity TYPE NUMERIC USING stock_quantity::numeric,
  ALTER COLUMN low_stock_threshold TYPE NUMERIC USING low_stock_threshold::numeric,
  ALTER COLUMN gst_rate TYPE NUMERIC USING gst_rate::numeric;

ALTER TABLE products
  ALTER COLUMN gst_rate DROP NOT NULL;

ALTER TABLE stock_batches
  ALTER COLUMN received_quantity TYPE NUMERIC USING received_quantity::numeric,
  ALTER COLUMN remaining_quantity TYPE NUMERIC USING remaining_quantity::numeric,
  ALTER COLUMN purchase_quantity TYPE NUMERIC USING purchase_quantity::numeric,
  ALTER COLUMN purchase_price TYPE NUMERIC USING purchase_price::numeric;

ALTER TABLE inventory_movements
  ALTER COLUMN change_quantity TYPE NUMERIC USING change_quantity::numeric;

ALTER TABLE invoices
  ALTER COLUMN subtotal TYPE NUMERIC USING subtotal::numeric,
  ALTER COLUMN discount_amount TYPE NUMERIC USING discount_amount::numeric,
  ALTER COLUMN grand_total TYPE NUMERIC USING grand_total::numeric,
  ALTER COLUMN taxable_amount TYPE NUMERIC USING taxable_amount::numeric,
  ALTER COLUMN cgst_amount TYPE NUMERIC USING cgst_amount::numeric,
  ALTER COLUMN sgst_amount TYPE NUMERIC USING sgst_amount::numeric,
  ALTER COLUMN igst_amount TYPE NUMERIC USING igst_amount::numeric,
  ALTER COLUMN total_tax TYPE NUMERIC USING total_tax::numeric;

ALTER TABLE invoice_items
  ALTER COLUMN unit_price TYPE NUMERIC USING unit_price::numeric,
  ALTER COLUMN quantity TYPE NUMERIC USING quantity::numeric,
  ALTER COLUMN line_total TYPE NUMERIC USING line_total::numeric,
  ALTER COLUMN gst_rate_snapshot TYPE NUMERIC USING gst_rate_snapshot::numeric,
  ALTER COLUMN taxable_amount TYPE NUMERIC USING taxable_amount::numeric,
  ALTER COLUMN cgst_amount TYPE NUMERIC USING cgst_amount::numeric,
  ALTER COLUMN sgst_amount TYPE NUMERIC USING sgst_amount::numeric,
  ALTER COLUMN igst_amount TYPE NUMERIC USING igst_amount::numeric,
  ALTER COLUMN price_basis_price_snapshot TYPE NUMERIC
    USING price_basis_price_snapshot::numeric,
  ALTER COLUMN price_basis_quantity_snapshot TYPE NUMERIC
    USING price_basis_quantity_snapshot::numeric,
  ALTER COLUMN pack_size_snapshot TYPE NUMERIC USING pack_size_snapshot::numeric,
  ALTER COLUMN conversion_factor_snapshot TYPE NUMERIC
    USING conversion_factor_snapshot::numeric;

ALTER TABLE invoice_items
  ALTER COLUMN gst_rate_snapshot DROP NOT NULL;

ALTER TABLE invoice_payments
  ALTER COLUMN amount TYPE NUMERIC USING amount::numeric;

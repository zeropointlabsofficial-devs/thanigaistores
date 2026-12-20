import { HttpError } from './auth';
import {
  CreateInvoiceRequest,
  PaymentInput,
  PaymentMethod,
  RequestedInvoiceItem,
} from './billing-types';
import {
  addDecimalAmounts,
  compareDecimalAmounts,
  DecimalAmount,
  divideDecimalAmount,
  formatDecimalAmount,
  multiplyDecimalAmount,
  parseDecimalAmount,
  subtractDecimalAmounts,
} from './money';

const maximumInvoiceAmount = parseDecimalAmount('999999999999.99');

export function validateInvoiceRequest(
  body: Record<string, unknown>,
): CreateInvoiceRequest {
  const idempotencyKey = body.idempotencyKey;
  if (
    typeof idempotencyKey !== 'string' ||
    !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(
      idempotencyKey,
    )
  ) {
    throw new HttpError(400, 'A valid idempotency key is required.');
  }

  if (!Array.isArray(body.items) || body.items.length === 0) {
    throw new HttpError(400, 'At least one invoice item is required.');
  }
  if (
    typeof body.saleStateCode !== 'string' ||
    !/^\d{2}$/.test(body.saleStateCode)
  ) {
    throw new HttpError(400, 'A valid two-digit sale state code is required.');
  }
  const discountAmount = validateInvoiceAmount(
    body.discountAmount ?? '0.00',
    'Discount',
  );
  const gstAmount = validateInvoiceAmount(body.gstAmount ?? '0.00', 'GST');
  if (parseDecimalAmount(gstAmount).coefficient !== 0n) {
    throw new HttpError(400, 'GST is calculated from the saved Settings rate.');
  }
  const invoiceType = body.invoiceType === 'bulk' ? 'bulk' : 'retail';

  if (!Array.isArray(body.payments) || body.payments.length === 0 || body.payments.length > 3) {
    throw new HttpError(400, 'Provide one payment method or a split of up to three methods.');
  }
  const seenMethods = new Set<string>();
  const payments: PaymentInput[] = body.payments.map((payment) => {
    if (payment === null || typeof payment !== 'object' || Array.isArray(payment)) {
      throw new HttpError(400, 'Each payment must be an object.');
    }
    const value = payment as Record<string, unknown>;
    if (
      value.method !== 'cash' &&
      value.method !== 'upi' &&
      value.method !== 'card'
    ) {
      throw new HttpError(400, 'Payment method must be cash, UPI, or card.');
    }
    const method = value.method as PaymentMethod;
    if (seenMethods.has(method)) {
      throw new HttpError(400, 'Each payment method can only be used once.');
    }
    seenMethods.add(method);
    if (
      typeof value.amount !== 'string' ||
      !/^\d+(?:\.\d*)?$/.test(value.amount) ||
      !isPositiveInvoiceAmount(value.amount)
    ) {
      throw new HttpError(400, 'Payment amount must be positive and within the supported amount range.');
    }
    return {
      method,
      amount: normalizeInvoiceAmount(value.amount, 'Payment'),
    };
  });
  if (body.items.length > 100) {
    throw new HttpError(400, 'An invoice cannot contain more than 100 items.');
  }

  const seenProducts = new Set<string>();
  const items: RequestedInvoiceItem[] = body.items.map((item) => {
    if (item === null || typeof item !== 'object' || Array.isArray(item)) {
      throw new HttpError(400, 'Each invoice item must be an object.');
    }
    const value = item as Record<string, unknown>;
    if (
      typeof value.productId !== 'string' ||
      !/^[1-9]\d*$/.test(value.productId)
    ) {
      throw new HttpError(400, 'Each item must have a valid product ID.');
    }
    if (seenProducts.has(value.productId)) {
      throw new HttpError(400, 'Each product can only appear once in the cart.');
    }
    seenProducts.add(value.productId);

    if (
      typeof value.quantity !== 'string' ||
      !/^\d+(?:\.\d{0,3})?$/.test(value.quantity)
    ) {
      throw new HttpError(
        400,
        'Quantity must be a positive number with at most 3 decimal places.',
      );
    }
    const quantityMilli = quantityToMilli(value.quantity);
    if (quantityMilli <= 0n) {
      throw new HttpError(400, 'Quantity must be greater than zero.');
    }
    if (quantityMilli > 999999999999n) {
      throw new HttpError(400, 'Quantity is too large.');
    }

    let unitPrice: string | undefined;
    if (value.unitPrice !== undefined) {
      if (
        typeof value.unitPrice !== 'string' ||
        !/^\d+(?:\.\d*)?$/.test(value.unitPrice) ||
        !isPositiveInvoiceAmount(value.unitPrice)
      ) {
        throw new HttpError(
          400,
          'Product amount must be positive and within the supported amount range.',
        );
      }
      unitPrice = normalizeInvoiceAmount(value.unitPrice, 'Product');
    }

    let hsnCode: string | undefined;
    let gstRate: string | undefined;
    let sellingUnit: string | undefined;
    if (value.sellingUnit !== undefined) {
      if (
        typeof value.sellingUnit !== 'string' ||
        !value.sellingUnit.trim() ||
        value.sellingUnit.trim().length > 64
      ) {
        throw new HttpError(400, 'Selling unit must contain 1-64 characters.');
      }
      sellingUnit = value.sellingUnit.trim();
    }
    if (value.hsnCode !== undefined || value.gstRate !== undefined) {
      if (invoiceType !== 'bulk') {
        throw new HttpError(
          400,
          'Per-item HSN and GST values are only supported on bulk invoices.',
        );
      }
    }
    if (value.hsnCode !== undefined) {
      if (
        typeof value.hsnCode !== 'string' ||
        (invoiceType === 'bulk' && !value.hsnCode.trim()) ||
        value.hsnCode.trim().length > 20 ||
        !/^[A-Za-z0-9]*$/.test(value.hsnCode.trim())
      ) {
        throw new HttpError(
          400,
          invoiceType === 'bulk'
            ? 'HSN code is required for every bulk-order product and must contain at most 20 letters or digits.'
            : 'HSN code must contain at most 20 letters or digits.',
        );
      }
      hsnCode = value.hsnCode.trim().toUpperCase();
    }
    if (value.gstRate !== undefined) {
      let gstRateAmount: DecimalAmount | null = null;
      if (
        typeof value.gstRate === 'string' &&
        /^\d+(?:\.\d*)?$/.test(value.gstRate) &&
        value.gstRate.trim()
      ) {
        try {
          gstRateAmount = parseDecimalAmount(value.gstRate);
        } catch {
          gstRateAmount = null;
        }
      }
      if (
        typeof value.gstRate !== 'string' ||
        (invoiceType === 'bulk' && !value.gstRate.trim()) ||
        !/^\d+(?:\.\d*)?$/.test(value.gstRate) ||
        gstRateAmount === null ||
        compareDecimalAmounts(gstRateAmount, parseDecimalAmount('100')) > 0
      ) {
        throw new HttpError(
          400,
          invoiceType === 'bulk'
            ? 'GST rate must be between 0 and 100 percent. It is required for every bulk-order product.'
            : 'GST rate must be between 0 and 100 percent.',
        );
      }
      gstRate = formatDecimalAmount(gstRateAmount, 0);
    }
    if (invoiceType === 'bulk' && (!hsnCode || hsnCode.trim() === '')) {
      throw new HttpError(
        400,
        'HSN code is required for every bulk-order product.',
      );
    }
    if (invoiceType === 'bulk' && (!gstRate || gstRate.trim() === '')) {
      throw new HttpError(
        400,
        'GST rate is required for every bulk-order product. Enter 0 for an explicitly exempt item.',
      );
    }

    return {
      productId: value.productId,
      quantity: milliToQuantity(quantityMilli),
      ...(unitPrice === undefined ? {} : { unitPrice }),
      ...(sellingUnit === undefined ? {} : { sellingUnit }),
      ...(hsnCode === undefined ? {} : { hsnCode }),
      ...(gstRate === undefined ? {} : { gstRate }),
    };
  });

  return {
    idempotencyKey,
    items,
    saleStateCode: body.saleStateCode,
    discountAmount,
    gstAmount,
    payments,
    invoiceType,
    customerName:
      typeof body.customerName === 'string'
        ? body.customerName.trim().slice(0, 160)
        : '',
    customerAddress:
      typeof body.customerAddress === 'string'
        ? body.customerAddress.trim().slice(0, 1000)
        : '',
    customerGstin:
      typeof body.customerGstin === 'string'
        ? body.customerGstin.trim().toUpperCase().slice(0, 15)
        : '',
    placeOfSupply:
      typeof body.placeOfSupply === 'string'
        ? body.placeOfSupply.trim().slice(0, 160)
        : '',
  };
}

function validateInvoiceAmount(value: unknown, label: string): string {
  if (
    typeof value !== 'string' ||
    !/^\d+(?:\.\d*)?$/.test(value) ||
    !isInvoiceAmountInRange(value)
  ) {
    throw new HttpError(
      400,
      `${label} amount must be non-negative and within the supported amount range.`,
    );
  }
  return normalizeInvoiceAmount(value, label);
}

function isInvoiceAmountInRange(value: string): boolean {
  try {
    return compareDecimalAmounts(
      parseDecimalAmount(value),
      maximumInvoiceAmount,
    ) <= 0;
  } catch (error) {
    if (error instanceof RangeError) return false;
    throw error;
  }
}

function isPositiveInvoiceAmount(value: string): boolean {
  try {
    const amount = parseDecimalAmount(value);
    return (
      amount.coefficient > 0n &&
      compareDecimalAmounts(amount, maximumInvoiceAmount) <= 0
    );
  } catch {
    return false;
  }
}

function normalizeInvoiceAmount(value: string, label: string): string {
  try {
    return formatDecimalAmount(parseDecimalAmount(value), 0);
  } catch (error) {
    if (!(error instanceof RangeError)) throw error;
    throw new HttpError(
      400,
      `${label} amount must be a valid decimal within the supported amount range.`,
    );
  }
}

export function invoiceAmount(value: string): DecimalAmount {
  return parseDecimalAmount(value);
}

export function amountToMoney(amount: DecimalAmount): string {
  return formatDecimalAmount(amount, 2);
}

export function addAmounts(
  left: DecimalAmount,
  right: DecimalAmount,
): DecimalAmount {
  return addDecimalAmounts(left, right);
}

export function subtractAmounts(
  left: DecimalAmount,
  right: DecimalAmount,
): DecimalAmount {
  return subtractDecimalAmounts(left, right);
}

export function multiplyAmount(
  amount: DecimalAmount,
  multiplier: bigint,
): DecimalAmount {
  return multiplyDecimalAmount(amount, { coefficient: multiplier, scale: 0 });
}

export function multiplyAmounts(
  left: DecimalAmount,
  right: DecimalAmount,
): DecimalAmount {
  return multiplyDecimalAmount(left, right);
}

export function divideAmount(
  amount: DecimalAmount,
  divisor: bigint,
): DecimalAmount {
  return divideDecimalAmount(amount, divisor);
}

export function divideAmounts(
  amount: DecimalAmount,
  divisor: DecimalAmount,
): DecimalAmount {
  return divideDecimalAmount(
    multiplyDecimalAmount(amount, {
      coefficient: 10n ** BigInt(divisor.scale),
      scale: 0,
    }),
    divisor.coefficient,
  );
}

export function compareAmounts(
  left: DecimalAmount,
  right: DecimalAmount,
): number {
  return compareDecimalAmounts(left, right);
}

export function quantityToMilli(quantity: string): bigint {
  const [integerPart, fractionalPart = ''] = quantity.split('.');
  return BigInt(integerPart) * 1000n + BigInt(fractionalPart.padEnd(3, '0'));
}

export function milliToQuantity(quantity: bigint): string {
  const sign = quantity < 0n ? '-' : '';
  const absolute = quantity < 0n ? -quantity : quantity;
  return `${sign}${absolute / 1000n}.${(absolute % 1000n)
    .toString()
    .padStart(3, '0')}`;
}

export function priceToCents(price: string): bigint {
  const [integerPart, fractionalPart = ''] = price.split('.');
  return BigInt(integerPart) * 100n + BigInt(fractionalPart.padEnd(2, '0'));
}

export function centsToMoney(cents: bigint): string {
  return `${cents / 100n}.${(cents % 100n).toString().padStart(2, '0')}`;
}

export function lineTotalCents(unitPrice: string, quantity: string): bigint {
  const product = priceToCents(unitPrice) * quantityToMilli(quantity);
  return (product + 500n) / 1000n;
}

export function lineTotalAmount(
  unitPrice: string,
  quantity: string,
): DecimalAmount {
  return divideDecimalAmount(
    multiplyDecimalAmount(parseDecimalAmount(unitPrice), {
      coefficient: quantityToMilli(quantity),
      scale: 0,
    }),
    1000n,
  );
}

export function configuredLineTotalCents(
  unitPrice: string,
  quantity: string,
  sellingQuantity: string,
): bigint {
  const configuredMilli = quantityToMilli(sellingQuantity);
  if (configuredMilli <= 0n) {
    throw new RangeError('Configured selling quantity must be positive.');
  }
  const amount = priceToCents(unitPrice) * quantityToMilli(quantity);
  return (amount + configuredMilli / 2n) / configuredMilli;
}

export function configuredPackPriceCents(
  basePrice: string,
  packSize: string,
  baseQuantity: string,
): bigint | null {
  const packSizeMilli = quantityToMilli(packSize);
  const baseQuantityMilli = quantityToMilli(baseQuantity);
  if (packSizeMilli <= 0n || baseQuantityMilli <= 0n) return null;
  return (
    priceToCents(basePrice) * packSizeMilli + baseQuantityMilli / 2n
  ) / baseQuantityMilli;
}

export function unitPriceMicros(
  unitPrice: string,
  sellingQuantity: string,
): bigint {
  const configuredMilli = quantityToMilli(sellingQuantity);
  if (configuredMilli <= 0n) {
    throw new RangeError('Configured selling quantity must be positive.');
  }
  return (
    priceToCents(unitPrice) * 10_000_000n +
    configuredMilli / 2n
  ) / configuredMilli;
}

export function microsToUnitPrice(micros: bigint): string {
  return `${micros / 1_000_000n}.${(micros % 1_000_000n)
    .toString()
    .padStart(6, '0')}`;
}

export interface ItemTaxBreakdown {
  lineTotalCents: bigint;
  taxableCents: bigint;
  cgstCents: bigint;
  sgstCents: bigint;
  igstCents: bigint;
  taxCents: bigint;
}

export function calculateItemTax(
  lineTotal: bigint,
  ratePercent: string,
  enabled: boolean,
  inclusive: boolean,
  interstate: boolean,
): ItemTaxBreakdown {
  if (!enabled || priceToCents(ratePercent) === 0n) {
    return {
      lineTotalCents: lineTotal,
      taxableCents: lineTotal,
      cgstCents: 0n,
      sgstCents: 0n,
      igstCents: 0n,
      taxCents: 0n,
    };
  }

  const rateHundredths = priceToCents(ratePercent);
  const taxableCents = inclusive
    ? (lineTotal * 10000n + (10000n + rateHundredths) / 2n) /
      (10000n + rateHundredths)
    : lineTotal;
  const taxCents = inclusive
    ? lineTotal - taxableCents
    : (taxableCents * rateHundredths + 5000n) / 10000n;
  const finalLineTotal = inclusive ? lineTotal : taxableCents + taxCents;

  if (interstate) {
    return {
      lineTotalCents: finalLineTotal,
      taxableCents,
      cgstCents: 0n,
      sgstCents: 0n,
      igstCents: taxCents,
      taxCents,
    };
  }

  const cgstCents = (taxCents + 1n) / 2n;
  return {
    lineTotalCents: finalLineTotal,
    taxableCents,
    cgstCents,
    sgstCents: taxCents - cgstCents,
    igstCents: 0n,
    taxCents,
  };
}

export interface ItemTaxAmountBreakdown {
  lineTotal: DecimalAmount;
  taxable: DecimalAmount;
  cgst: DecimalAmount;
  sgst: DecimalAmount;
  igst: DecimalAmount;
  tax: DecimalAmount;
}

export function calculateItemTaxAmount(
  lineTotal: DecimalAmount,
  ratePercent: string,
  enabled: boolean,
  inclusive: boolean,
  interstate: boolean,
): ItemTaxAmountBreakdown {
  const parsedRate = parseDecimalAmount(ratePercent || '0');
  if (!enabled || parsedRate.coefficient === 0n) {
    const zero = { coefficient: 0n, scale: 0 };
    return {
      lineTotal,
      taxable: lineTotal,
      cgst: zero,
      sgst: zero,
      igst: zero,
      tax: zero,
    };
  }

  const taxable = inclusive
    ? divideAmounts(
        multiplyDecimalAmount(lineTotal, parseDecimalAmount('100')),
        addDecimalAmounts(parseDecimalAmount('100'), parsedRate),
      )
    : lineTotal;
  const tax = inclusive
    ? subtractDecimalAmounts(lineTotal, taxable)
    : divideAmounts(
        multiplyDecimalAmount(taxable, parsedRate),
        parseDecimalAmount('100'),
      );
  const finalLineTotal = inclusive
    ? lineTotal
    : addDecimalAmounts(taxable, tax);

  if (interstate) {
    return {
      lineTotal: finalLineTotal,
      taxable,
      cgst: { coefficient: 0n, scale: 0 },
      sgst: { coefficient: 0n, scale: 0 },
      igst: tax,
      tax,
    };
  }

  const cgst = divideDecimalAmount(tax, 2n);
  return {
    lineTotal: finalLineTotal,
    taxable,
    cgst,
    sgst: subtractDecimalAmounts(tax, cgst),
    igst: { coefficient: 0n, scale: 0 },
    tax,
  };
}

export function validateShopStateCode(value: unknown): string {
  if (typeof value !== 'string' || !/^\d{2}$/.test(value)) {
    throw new HttpError(400, 'Shop state code must contain exactly two digits.');
  }
  return value;
}

export function validateGstSettings(body: Record<string, unknown>) {
  if (typeof body.gstEnabled !== 'boolean') {
    throw new HttpError(400, 'GST enabled must be true or false.');
  }
  if (
    typeof body.gstRate !== 'string' ||
    !/^\d+(?:\.\d{1,2})?$/.test(body.gstRate) ||
    priceToCents(body.gstRate) > 10000n
  ) {
    throw new HttpError(400, 'GST rate must be between 0 and 100 percent.');
  }
  if (body.priceMode !== 'inclusive' && body.priceMode !== 'exclusive') {
    throw new HttpError(400, 'Price mode must be inclusive or exclusive.');
  }
  const stateCode = validateShopStateCode(body.stateCode);
  if (body.gstEnabled && stateCode === '00') {
    throw new HttpError(400, 'Set the shop state code before enabling GST.');
  }
  const businessName = validateBusinessText(
    body.businessName ?? 'Thanigai Stores',
    'Business name',
    160,
  );
  const businessAddress = validateBusinessText(
    body.businessAddress ?? '',
    'Business address',
    1000,
    true,
  );
  const businessPhone = validateBusinessText(
    body.businessPhone ?? '',
    'Business phone',
    64,
    true,
  );
  const gstin =
    typeof body.gstin === 'string'
      ? body.gstin.trim().toUpperCase()
      : body.gstin ?? '';
  if (
    typeof gstin !== 'string' ||
    gstin.length > 15 ||
    (gstin !== '' && !/^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$/.test(gstin))
  ) {
    throw new HttpError(400, 'GSTIN must be a valid 15-character GST identification number.');
  }
  return {
    gstEnabled: body.gstEnabled,
    gstRate: centsToMoney(priceToCents(body.gstRate)),
    priceMode: body.priceMode,
    stateCode,
    businessName,
    businessAddress,
    businessPhone,
    gstin,
  } as const;
}

function validateBusinessText(
  value: unknown,
  label: string,
  maxLength: number,
  allowEmpty = false,
): string {
  if (
    typeof value !== 'string' ||
    (!allowEmpty && value.trim().length === 0) ||
    value.length > maxLength
  ) {
    throw new HttpError(
      400,
      `${label} must contain ${allowEmpty ? '0' : '1'}-${maxLength} characters.`,
    );
  }
  return value.trim();
}

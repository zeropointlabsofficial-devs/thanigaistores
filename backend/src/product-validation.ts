import { HttpError } from './auth';
import {
  productUnits,
  ProductInput,
  ProductUnit,
  SellingUnitConfig,
} from './product-types';
import {
  compareDecimalAmounts,
  DecimalAmount,
  formatDecimalAmount,
  parseDecimalAmount,
} from './money';

function requiredText(
  value: unknown,
  field: string,
  maxLength: number,
): string {
  if (typeof value !== 'string' || !value.trim()) {
    throw new HttpError(400, `${field} is required.`);
  }
  const result = value.trim();
  if (result.length > maxLength) {
    throw new HttpError(400, `${field} must be ${maxLength} characters or fewer.`);
  }
  return result;
}

function decimal(
  value: unknown,
  field: string,
  scale: number | null,
  minimum: number,
  maximum: number,
): string {
  if (typeof value !== 'string' && typeof value !== 'number') {
    throw new HttpError(400, `${field} must be a valid non-negative number.`);
  }

  const stringValue = String(value).trim();
  if (!/^\d+(?:\.\d*)?$/.test(stringValue)) {
    throw new HttpError(400, `${field} must be a valid non-negative number.`);
  }
  let amount: DecimalAmount;
  try {
    amount = parseDecimalAmount(stringValue);
  } catch (error) {
    if (error instanceof RangeError) {
      throw new HttpError(400, `${field} must be a valid non-negative number.`);
    }
    throw error;
  }
  const fractionalDigits = stringValue.split('.')[1]?.length ?? 0;
  if (
    compareDecimalAmounts(amount, parseDecimalAmount(String(minimum))) < 0 ||
    compareDecimalAmounts(amount, parseDecimalAmount(String(maximum))) > 0 ||
    (scale !== null && fractionalDigits > scale)
  ) {
    const scaleMessage =
      scale === null ? '' : ` with at most ${scale} decimal places`;
    throw new HttpError(
      400,
      `${field} must be between ${minimum} and ${maximum}${scaleMessage}.`,
    );
  }

  if (scale === null) return formatDecimalAmount(amount, 0);
  const [integerPart, fractionPart = ''] = stringValue.split('.');
  const normalizedInteger = BigInt(integerPart).toString();
  return `${normalizedInteger}.${fractionPart.padEnd(scale, '0')}`;
}

export function validateProductInput(body: Record<string, unknown>): ProductInput {
  const unit = body.unit;
  if (
    typeof unit !== 'string' ||
    !productUnits.includes(unit as ProductUnit)
  ) {
    throw new HttpError(
      400,
      `Unit must be one of: ${productUnits.join(', ')}.`,
    );
  }

  const gstRate =
    body.gstRate === undefined ||
    body.gstRate === null ||
    String(body.gstRate).trim() === ''
      ? ''
      : decimal(body.gstRate, 'GST rate', null, 0, 100);
  const sellingQuantity = decimal(
    body.sellingQuantity ?? '1',
    'Quantity',
    null,
    0.001,
    999999999.999,
  );
  const quantityIncrement =
    body.quantityIncrement === undefined
      ? undefined
      : body.quantityIncrement === null || body.quantityIncrement === ''
        ? null
        : decimal(
            body.quantityIncrement,
            'Quantity increment',
            null,
            0.001,
            999999999.999,
          );
  const openingStockQuantity = decimal(
    body.openingStockQuantity ?? '0',
    'Opening stock quantity',
    null,
    0,
    999999999.999,
  );
  const mrp =
    body.mrp == null || body.mrp === ''
      ? null
      : decimal(body.mrp, 'MRP', null, 0, 9999999999.99);

  const hsnCode =
    typeof body.hsnCode === 'string'
      ? body.hsnCode.trim().toUpperCase()
      : '';
  if (hsnCode.length > 20 || !/^[A-Z0-9]*$/.test(hsnCode)) {
    throw new HttpError(
      400,
      'HSN Code must contain only letters or digits and be 20 characters or fewer.',
    );
  }

  const sku =
    typeof body.sku === 'string' && body.sku.trim()
      ? requiredText(body.sku, 'Product code', 64)
      : null;

  let sellingUnits: SellingUnitConfig[] | undefined;
  if (body.sellingUnits !== undefined) {
    if (!Array.isArray(body.sellingUnits) || body.sellingUnits.length > 20) {
      throw new HttpError(400, 'Selling units must be a list of up to 20 options.');
    }
    const seenUnits = new Set<string>();
    sellingUnits = body.sellingUnits.map((entry) => {
      if (entry === null || typeof entry !== 'object' || Array.isArray(entry)) {
        throw new HttpError(400, 'Each selling unit must be an object.');
      }
      const option = entry as Record<string, unknown>;
      const name = requiredText(option.name, 'Selling unit name', 64);
      const key = name.toLowerCase();
      if (key === 'original unit' || seenUnits.has(key)) {
        throw new HttpError(400, 'Selling unit names must be unique and cannot be Original Unit.');
      }
      seenUnits.add(key);
      const quantityIncrement =
        option.quantityIncrement === undefined ||
        option.quantityIncrement === null ||
        option.quantityIncrement === ''
          ? undefined
          : decimal(
              option.quantityIncrement,
              'Selling unit quantity increment',
              null,
              0.001,
              999999999.999,
            );
      const price =
        option.price === undefined ||
        option.price === null ||
        option.price === ''
          ? undefined
          : decimal(
              option.price,
              'Selling unit price',
              null,
              0.01,
              9999999999.99,
            );
      return {
        name,
        packSize: decimal(
          option.packSize,
          'Selling unit pack size',
          null,
          0.001,
          999999999.999,
        ),
        ...(price === undefined ? {} : { price }),
        ...(quantityIncrement === undefined ? {} : { quantityIncrement }),
      };
    });
  }

  return {
    name: requiredText(body.name, 'Name', 160),
    sku,
    category: requiredText(body.category, 'Category', 80),
    unit: unit as ProductUnit,
    purchasePrice: decimal(body.purchasePrice, 'Purchase price', null, 0, 9999999999.99),
    sellingPrice: decimal(body.sellingPrice, 'Selling price', null, 0.01, 9999999999.99),
    mrp,
    sellingQuantity,
    ...(quantityIncrement === undefined ? {} : { quantityIncrement }),
    ...(sellingUnits === undefined ? {} : { sellingUnits }),
    openingStockQuantity,
    hsnCode,
    gstRate,
  };
}

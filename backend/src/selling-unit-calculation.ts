import { HttpError } from './auth';
import {
  milliToQuantity,
  priceToCents,
  quantityToMilli,
} from './billing-validation';
import {
  DecimalAmount,
  divideDecimalAmount,
  multiplyDecimalAmount,
  parseDecimalAmount,
} from './money';

export interface SellingUnitProduct {
  name: string;
  unit: string;
  sellingPrice: string;
  sellingQuantity: string;
  sellingUnits: Array<{ name: string; packSize: string; price?: string }>;
}

export interface SellingUnitCalculation {
  unitPrice: string;
  lineTotalCents: bigint;
  lineTotalAmount: DecimalAmount;
  stockQuantityMilli: bigint;
  sellingUnit?: string;
  packSize?: string;
  unitMeasurement: string;
  conversionFactor: string;
  priceBasisQuantity: string;
  priceBasisUnit: string;
  priceBasisPrice: string;
  priceBasisType: 'original_portion' | 'configured_unit' | 'derived_pack';
}

export interface SavedSellingUnitSnapshot {
  unit: string;
  sellingUnit?: string;
  packSize?: string;
  unitMeasurement?: string;
  conversionFactor?: string;
  priceBasisQuantity?: string;
  priceBasisUnit?: string;
  priceBasisType?: string;
  priceBasisPrice?: string;
  unitPrice: string;
}

const canonicalMeasurement = (unit: string) => {
  switch (unit.trim().toLowerCase()) {
    case 'g':
    case 'gm':
    case 'gram':
    case 'grams':
      return { dimension: 'mass', factor: 1n, label: 'gm' };
    case 'kg':
    case 'kilogram':
    case 'kilograms':
      return { dimension: 'mass', factor: 1000n, label: 'kg' };
    case 'ml':
    case 'millilitre':
    case 'millilitres':
    case 'milliliter':
    case 'milliliters':
      return { dimension: 'volume', factor: 1n, label: 'ml' };
    case 'l':
    case 'litre':
    case 'litres':
    case 'liter':
    case 'liters':
      return { dimension: 'volume', factor: 1000n, label: 'litre' };
    default:
      return null;
  }
};

function roundedRatio(numerator: bigint, denominator: bigint): bigint {
  if (denominator <= 0n) throw new RangeError('A positive divisor is required.');
  return (numerator + denominator / 2n) / denominator;
}

function formatQuantity(quantity: bigint): string {
  return milliToQuantity(quantity).replace(/(?:\.0+|(\.\d*?)0+)$/, '$1');
}

function stockQuantity(
  quantityMilli: bigint,
  conversionFactorMilli: bigint,
  productName: string,
): bigint {
  const converted = quantityMilli * conversionFactorMilli;
  if (converted % 1000n !== 0n) {
    throw new HttpError(
      400,
      `${productName} quantity is finer than the product stock precision.`,
    );
  }
  const result = converted / 1000n;
  if (result > 999999999999n) {
    throw new HttpError(400, `Stock quantity for ${productName} is too large.`);
  }
  return result;
}

function measurementFactorMilli(productUnit: string, sellingUnit: string): bigint {
  const productMeasurement = canonicalMeasurement(productUnit);
  const selectedMeasurement = canonicalMeasurement(sellingUnit);
  if (
    !productMeasurement ||
    !selectedMeasurement ||
    productMeasurement.dimension !== selectedMeasurement.dimension
  ) {
    throw new HttpError(
      409,
      `The ${sellingUnit} selling unit cannot be converted to ${productUnit} stock without a matching measurement unit.`,
    );
  }
  return (
    (selectedMeasurement.factor * 1000n) /
    productMeasurement.factor
  );
}

export function calculateSavedSellingUnitLine(input: {
  snapshot: SavedSellingUnitSnapshot;
  quantity: string;
  productName: string;
  currentProductUnit: string;
}): SellingUnitCalculation {
  const { snapshot } = input;
  const quantityMilli = quantityToMilli(input.quantity);
  const conversionFactorMilli = quantityToMilli(
    snapshot.conversionFactor ?? snapshot.packSize ?? '1.000',
  );
  const priceBasisQuantity =
    snapshot.priceBasisQuantity ??
    snapshot.packSize ??
    milliToQuantity(conversionFactorMilli);
  const priceBasisType =
    snapshot.priceBasisType === 'original_portion' ||
    snapshot.priceBasisType === 'derived_pack'
      ? snapshot.priceBasisType
      : 'configured_unit';
  const priceBasisPrice =
    snapshot.priceBasisPrice ?? snapshot.unitPrice;

  if (conversionFactorMilli <= 0n) {
    throw new HttpError(409, `${input.productName} has an invalid saved unit conversion.`);
  }

  let stockConversionFactorMilli = conversionFactorMilli;
  if (snapshot.unit.toLowerCase() !== input.currentProductUnit.toLowerCase()) {
    const savedMeasurement = canonicalMeasurement(snapshot.unit);
    const currentMeasurement = canonicalMeasurement(input.currentProductUnit);
    if (
      !savedMeasurement ||
      !currentMeasurement ||
      savedMeasurement.dimension !== currentMeasurement.dimension
    ) {
      throw new HttpError(
        409,
        `${input.productName} has no matching saved stock conversion for this invoice edit.`,
      );
    }
    const numerator = conversionFactorMilli * savedMeasurement.factor;
    if (numerator % currentMeasurement.factor !== 0n) {
      throw new HttpError(
        400,
        `${input.productName} saved unit conversion is finer than the product stock precision.`,
      );
    }
    stockConversionFactorMilli = numerator / currentMeasurement.factor;
  }

  let lineTotalCents: bigint;
  let lineTotalAmount: DecimalAmount;
  if (priceBasisType === 'original_portion') {
    const priceBasisQuantityMilli = quantityToMilli(priceBasisQuantity);
    if (priceBasisQuantityMilli <= 0n) {
      throw new HttpError(409, `${input.productName} has an invalid saved price basis.`);
    }
    lineTotalAmount = divideDecimalAmount(
      multiplyDecimalAmount(parseDecimalAmount(priceBasisPrice), {
        coefficient: quantityMilli,
        scale: 0,
      }),
      1000n,
    );
    lineTotalCents = roundedRatio(
      priceToCents(priceBasisPrice) * quantityMilli,
      1000n,
    );
  } else if (priceBasisType === 'configured_unit') {
    lineTotalAmount = divideDecimalAmount(
      multiplyDecimalAmount(parseDecimalAmount(snapshot.unitPrice), {
        coefficient: quantityMilli,
        scale: 0,
      }),
      1000n,
    );
    lineTotalCents = roundedRatio(
      priceToCents(snapshot.unitPrice) * quantityMilli,
      1000n,
    );
  } else {
    const priceBasisQuantityMilli = quantityToMilli(priceBasisQuantity);
    if (priceBasisQuantityMilli <= 0n) {
      throw new HttpError(409, `${input.productName} has an invalid saved price basis.`);
    }
    lineTotalAmount = divideDecimalAmount(
      multiplyDecimalAmount(parseDecimalAmount(priceBasisPrice), {
        coefficient: quantityMilli * conversionFactorMilli,
        scale: 0,
      }),
      1000n * priceBasisQuantityMilli,
    );
    lineTotalCents = roundedRatio(
      priceToCents(priceBasisPrice) *
        quantityMilli *
        conversionFactorMilli,
      1000n * priceBasisQuantityMilli,
    );
  }

  const packSize = snapshot.packSize ?? milliToQuantity(conversionFactorMilli);
  const savedStockQuantityMilli =
    priceBasisType === 'original_portion'
      ? (() => {
          const priceBasisQuantityMilli = quantityToMilli(priceBasisQuantity);
          if (priceBasisQuantityMilli <= 0n) {
            throw new HttpError(
              409,
              `${input.productName} has an invalid saved price basis.`,
            );
          }
          const savedQuantityMilli =
            (quantityMilli * priceBasisQuantityMilli) / 1000n;
          if (snapshot.unit.toLowerCase() === input.currentProductUnit.toLowerCase()) {
            return savedQuantityMilli;
          }
          const savedMeasurement = canonicalMeasurement(snapshot.unit);
          const currentMeasurement = canonicalMeasurement(input.currentProductUnit);
          if (
            !savedMeasurement ||
            !currentMeasurement ||
            savedMeasurement.dimension !== currentMeasurement.dimension
          ) {
            throw new HttpError(
              409,
              `${input.productName} has no matching saved stock conversion for this invoice edit.`,
            );
          }
          const convertedNumerator =
            savedQuantityMilli * savedMeasurement.factor;
          if (convertedNumerator % currentMeasurement.factor !== 0n) {
            throw new HttpError(
              400,
              `${input.productName} saved unit conversion is finer than the product stock precision.`,
            );
          }
          return convertedNumerator / currentMeasurement.factor;
        })()
      : stockQuantity(
          quantityMilli,
          stockConversionFactorMilli,
          input.productName,
        );
  return {
    unitPrice: snapshot.unitPrice,
    lineTotalCents,
    lineTotalAmount,
    stockQuantityMilli: savedStockQuantityMilli,
    ...(snapshot.sellingUnit === undefined
      ? {}
      : { sellingUnit: snapshot.sellingUnit }),
    packSize,
    unitMeasurement:
      snapshot.unitMeasurement ??
      `${formatQuantity(quantityToMilli(packSize))} ${snapshot.unit}`,
    conversionFactor: milliToQuantity(conversionFactorMilli),
    priceBasisQuantity,
    priceBasisUnit: snapshot.priceBasisUnit ?? snapshot.unit,
    priceBasisPrice,
    priceBasisType,
  };
}

export function calculateSellingUnitLine(input: {
  product: SellingUnitProduct;
  quantity: string;
  selectedUnit?: string;
  requestedPrice?: string;
  allowRequestedPrice?: boolean;
}): SellingUnitCalculation {
  const { product } = input;
  const quantityMilli = quantityToMilli(input.quantity);
  const baseQuantityMilli = quantityToMilli(product.sellingQuantity);
  const basePriceCents = priceToCents(product.sellingPrice);
  const basePriceAmount = parseDecimalAmount(product.sellingPrice);
  if (baseQuantityMilli <= 0n || basePriceCents <= 0n) {
    throw new HttpError(409, `${product.name} has an invalid price configuration.`);
  }

  const selectedUnit = input.selectedUnit?.trim();
  const requestedPrice =
    input.allowRequestedPrice && input.requestedPrice
      ? input.requestedPrice
      : undefined;
  const baseUnitLabel = product.unit === 'g' ? 'gm' : product.unit;

  if (!selectedUnit) {
    const unitPrice = requestedPrice ?? product.sellingPrice;
    return {
      unitPrice,
      lineTotalAmount: divideDecimalAmount(
        multiplyDecimalAmount(parseDecimalAmount(unitPrice), {
          coefficient: quantityMilli,
          scale: 0,
        }),
        1000n,
      ),
      lineTotalCents: roundedRatio(
        priceToCents(unitPrice) * quantityMilli,
        1000n,
      ),
      stockQuantityMilli: stockQuantity(quantityMilli, 1000n, product.name),
      unitMeasurement: `1 ${baseUnitLabel}`,
      conversionFactor: '1.000',
      priceBasisQuantity: '1.000',
      priceBasisUnit: product.unit,
      priceBasisPrice: unitPrice,
      priceBasisType: 'configured_unit',
    };
  }

  if (selectedUnit.toLowerCase() === 'original unit') {
    const unitPrice = requestedPrice ?? product.sellingPrice;
    const portionLineAmount = divideDecimalAmount(
      multiplyDecimalAmount(parseDecimalAmount(unitPrice), {
        coefficient: quantityMilli,
        scale: 0,
      }),
      1000n,
    );
    const portionLineCents = roundedRatio(
      priceToCents(unitPrice) * quantityMilli,
      1000n,
    );
    return {
      unitPrice,
      lineTotalAmount: portionLineAmount,
      lineTotalCents: portionLineCents,
      stockQuantityMilli: stockQuantity(
        quantityMilli,
        baseQuantityMilli,
        product.name,
      ),
      sellingUnit: 'Original Unit',
      packSize: product.sellingQuantity,
      unitMeasurement: `${formatQuantity(baseQuantityMilli)} ${baseUnitLabel}`,
      conversionFactor: '1.000',
      priceBasisQuantity: product.sellingQuantity,
      priceBasisUnit: product.unit,
      priceBasisPrice: unitPrice,
      priceBasisType: 'original_portion',
    };
  }

  const option = product.sellingUnits.find(
    (unit) => unit.name.toLowerCase() === selectedUnit.toLowerCase(),
  );
  const selectedMeasurement = canonicalMeasurement(selectedUnit);
  const baseMeasurement = canonicalMeasurement(product.unit);

  if (selectedMeasurement) {
    if (
      !baseMeasurement ||
      selectedMeasurement.dimension !== baseMeasurement.dimension
    ) {
      throw new HttpError(
        409,
        `${product.name} has no matching ${selectedUnit} stock conversion configured.`,
      );
    }
    const conversionFactorMilli = measurementFactorMilli(
      product.unit,
      selectedUnit,
    );
    const usesConfiguredPrice =
      requestedPrice !== undefined || option?.price !== undefined;
    const unitPrice = requestedPrice ?? option?.price ?? product.sellingPrice;
    const unitPriceCents = priceToCents(unitPrice);
    const lineTotalAmount = usesConfiguredPrice
      ? divideDecimalAmount(
          multiplyDecimalAmount(parseDecimalAmount(unitPrice), {
            coefficient: quantityMilli,
            scale: 0,
          }),
          1000n,
        )
      : divideDecimalAmount(
          multiplyDecimalAmount(basePriceAmount, {
            coefficient: quantityMilli * conversionFactorMilli,
            scale: 0,
          }),
          1000n * baseQuantityMilli,
        );
    const lineTotalCents = usesConfiguredPrice
      ? roundedRatio(unitPriceCents * quantityMilli, 1000n)
      : roundedRatio(
          basePriceCents * quantityMilli * conversionFactorMilli,
          1000n * baseQuantityMilli,
        );
    return {
      unitPrice,
      lineTotalCents,
      lineTotalAmount,
      stockQuantityMilli: stockQuantity(
        quantityMilli,
        conversionFactorMilli,
        product.name,
      ),
      sellingUnit: option?.name ?? selectedUnit,
      packSize: milliToQuantity(conversionFactorMilli),
      unitMeasurement: `1 ${selectedMeasurement.label}`,
      conversionFactor: milliToQuantity(conversionFactorMilli),
      priceBasisQuantity: usesConfiguredPrice
        ? milliToQuantity(conversionFactorMilli)
        : product.sellingQuantity,
      priceBasisUnit: product.unit,
      priceBasisPrice: usesConfiguredPrice ? unitPrice : product.sellingPrice,
      priceBasisType: usesConfiguredPrice
        ? 'configured_unit'
        : 'original_portion',
    };
  }

  const packSize = option?.packSize ?? product.sellingQuantity;
  const packSizeMilli = quantityToMilli(packSize);
  if (packSizeMilli <= 0n) {
    throw new HttpError(
      409,
      `${product.name} has an invalid pack-size conversion for ${selectedUnit}.`,
    );
  }
  const configuredPrice =
    requestedPrice ?? option?.price ?? undefined;
  const lineTotalAmount =
    configuredPrice === undefined
      ? divideDecimalAmount(
          multiplyDecimalAmount(basePriceAmount, {
            coefficient: quantityMilli * packSizeMilli,
            scale: 0,
          }),
          1000n * baseQuantityMilli,
        )
      : divideDecimalAmount(
          multiplyDecimalAmount(parseDecimalAmount(configuredPrice), {
            coefficient: quantityMilli,
            scale: 0,
          }),
          1000n,
        );
  const lineTotalCents =
    configuredPrice === undefined
      ? roundedRatio(
          basePriceCents * quantityMilli * packSizeMilli,
          1000n * baseQuantityMilli,
        )
      : roundedRatio(priceToCents(configuredPrice) * quantityMilli, 1000n);
  return {
    unitPrice: configuredPrice ?? product.sellingPrice,
    lineTotalCents,
    lineTotalAmount,
    stockQuantityMilli: stockQuantity(quantityMilli, packSizeMilli, product.name),
    sellingUnit: option?.name ?? selectedUnit,
    packSize,
    unitMeasurement: `${formatQuantity(packSizeMilli)} ${baseUnitLabel}`,
    conversionFactor: milliToQuantity(packSizeMilli),
    priceBasisQuantity:
      configuredPrice === undefined ? product.sellingQuantity : packSize,
    priceBasisUnit: product.unit,
    priceBasisPrice: configuredPrice ?? product.sellingPrice,
    priceBasisType:
      configuredPrice === undefined ? 'derived_pack' : 'configured_unit',
  };
}

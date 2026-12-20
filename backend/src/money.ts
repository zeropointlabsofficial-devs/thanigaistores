export interface DecimalAmount {
  coefficient: bigint;
  scale: number;
}

export function parseDecimalAmount(value: string): DecimalAmount {
  const match = /^(\d+)(?:\.(\d*))?$/.exec(value);
  if (!match) throw new RangeError('Amount must be a non-negative decimal.');
  const fraction = match[2] ?? '';
  return normalizeDecimalAmount({
    coefficient: BigInt(`${match[1]}${fraction}`),
    scale: fraction.length,
  });
}

export function normalizeDecimalAmount(amount: DecimalAmount): DecimalAmount {
  let { coefficient, scale } = amount;
  while (scale > 0 && coefficient % 10n === 0n) {
    coefficient /= 10n;
    scale -= 1;
  }
  return { coefficient, scale };
}

export function formatDecimalAmount(
  amount: DecimalAmount,
  minimumScale = 0,
): string {
  const normalized = normalizeDecimalAmount(amount);
  const scale = Math.max(normalized.scale, minimumScale);
  const coefficient =
    normalized.coefficient * 10n ** BigInt(scale - normalized.scale);
  const digits = coefficient.toString();
  if (scale === 0) return digits;
  const padded = digits.padStart(scale + 1, '0');
  const split = padded.length - scale;
  return `${padded.slice(0, split)}.${padded.slice(split)}`;
}

export function addDecimalAmounts(
  left: DecimalAmount,
  right: DecimalAmount,
): DecimalAmount {
  const scale = Math.max(left.scale, right.scale);
  return normalizeDecimalAmount({
    coefficient:
      left.coefficient * 10n ** BigInt(scale - left.scale) +
      right.coefficient * 10n ** BigInt(scale - right.scale),
    scale,
  });
}

export function subtractDecimalAmounts(
  left: DecimalAmount,
  right: DecimalAmount,
): DecimalAmount {
  const scale = Math.max(left.scale, right.scale);
  return normalizeDecimalAmount({
    coefficient:
      left.coefficient * 10n ** BigInt(scale - left.scale) -
      right.coefficient * 10n ** BigInt(scale - right.scale),
    scale,
  });
}

export function multiplyDecimalAmount(
  left: DecimalAmount,
  right: DecimalAmount,
): DecimalAmount {
  return normalizeDecimalAmount({
    coefficient: left.coefficient * right.coefficient,
    scale: left.scale + right.scale,
  });
}

export function compareDecimalAmounts(
  left: DecimalAmount,
  right: DecimalAmount,
): number {
  const scale = Math.max(left.scale, right.scale);
  const leftValue = left.coefficient * 10n ** BigInt(scale - left.scale);
  const rightValue = right.coefficient * 10n ** BigInt(scale - right.scale);
  return leftValue < rightValue ? -1 : leftValue > rightValue ? 1 : 0;
}

export function divideDecimalAmount(
  amount: DecimalAmount,
  divisor: bigint,
): DecimalAmount {
  if (divisor <= 0n) throw new RangeError('A positive divisor is required.');

  let numerator = amount.coefficient;
  const fullDenominator = divisor * 10n ** BigInt(amount.scale);
  let denominator = fullDenominator;
  const gcd = greatestCommonDivisor(numerator, denominator);
  numerator /= gcd;
  denominator /= gcd;

  let twos = 0;
  let fives = 0;
  while (denominator % 2n === 0n) {
    denominator /= 2n;
    twos += 1;
  }
  while (denominator % 5n === 0n) {
    denominator /= 5n;
    fives += 1;
  }

  const terminatingScale = Math.max(twos, fives);
  const scale =
    denominator === 1n
      ? terminatingScale
      : Math.max(amount.scale + 24, terminatingScale);
  const scaledNumerator = numerator * 10n ** BigInt(scale);
  const scaledDenominator = fullDenominator / gcd;
  const quotient = scaledNumerator / scaledDenominator;
  const remainder = scaledNumerator % scaledDenominator;
  const rounded =
    remainder * 2n >= scaledDenominator ? quotient + 1n : quotient;
  return normalizeDecimalAmount({ coefficient: rounded, scale });
}

function greatestCommonDivisor(left: bigint, right: bigint): bigint {
  let a = left < 0n ? -left : left;
  let b = right;
  while (b !== 0n) {
    [a, b] = [b, a % b];
  }
  return a;
}

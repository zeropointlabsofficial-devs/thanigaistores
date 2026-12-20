class DecimalAmount implements Comparable<DecimalAmount> {
  const DecimalAmount._(this.coefficient, this.scale);

  static final zero = DecimalAmount._(BigInt.zero, 0);
  static final _pattern = RegExp(r'^(-?)(\d+)(?:\.(\d*))?$');

  final BigInt coefficient;
  final int scale;

  static DecimalAmount? tryParse(String value) {
    final trimmed = value.trim();
    final match = _pattern.firstMatch(trimmed);
    if (match == null) return null;
    final fraction = match.group(3) ?? '';
    final digits = '${match.group(2)}$fraction';
    final coefficient =
        BigInt.parse(digits) *
        (match.group(1) == '-' ? BigInt.from(-1) : BigInt.one);
    return _normalized(coefficient, fraction.length);
  }

  static DecimalAmount parse(String value) {
    final parsed = tryParse(value);
    if (parsed == null) throw FormatException('Invalid decimal amount.', value);
    return parsed;
  }

  static DecimalAmount ratio(
    DecimalAmount numerator,
    DecimalAmount denominator,
  ) {
    if (denominator.coefficient == BigInt.zero) {
      throw ArgumentError.value(denominator, 'denominator');
    }
    final scaledNumerator =
        numerator.coefficient * BigInt.from(10).pow(denominator.scale);
    final scaledDenominator =
        denominator.coefficient * BigInt.from(10).pow(numerator.scale);
    return _fromRational(scaledNumerator, scaledDenominator);
  }

  DecimalAmount operator +(DecimalAmount other) {
    final targetScale = scale > other.scale ? scale : other.scale;
    return _normalized(
      coefficient * BigInt.from(10).pow(targetScale - scale) +
          other.coefficient * BigInt.from(10).pow(targetScale - other.scale),
      targetScale,
    );
  }

  DecimalAmount operator -(DecimalAmount other) {
    final targetScale = scale > other.scale ? scale : other.scale;
    return _normalized(
      coefficient * BigInt.from(10).pow(targetScale - scale) -
          other.coefficient * BigInt.from(10).pow(targetScale - other.scale),
      targetScale,
    );
  }

  DecimalAmount operator *(DecimalAmount other) =>
      _normalized(coefficient * other.coefficient, scale + other.scale);

  DecimalAmount times(BigInt multiplier) =>
      _normalized(coefficient * multiplier, scale);

  DecimalAmount dividedBy(BigInt divisor) {
    if (divisor == BigInt.zero) throw ArgumentError.value(divisor, 'divisor');
    return _fromRational(coefficient, divisor * BigInt.from(10).pow(scale));
  }

  DecimalAmount operator ~/(BigInt divisor) => dividedBy(divisor);

  bool get isNegative => coefficient < BigInt.zero;

  bool operator >(Object other) => compareTo(_coerce(other)) > 0;

  bool operator <(Object other) => compareTo(_coerce(other)) < 0;

  bool operator >=(Object other) => compareTo(_coerce(other)) >= 0;

  bool operator <=(Object other) => compareTo(_coerce(other)) <= 0;

  @override
  bool operator ==(Object other) =>
      other is DecimalAmount && compareTo(other) == 0 ||
      other is BigInt && compareTo(DecimalAmount._(other, 0)) == 0;

  @override
  int get hashCode => toString().hashCode;

  @override
  int compareTo(DecimalAmount other) {
    final targetScale = scale > other.scale ? scale : other.scale;
    final left = coefficient * BigInt.from(10).pow(targetScale - scale);
    final right =
        other.coefficient * BigInt.from(10).pow(targetScale - other.scale);
    return left.compareTo(right);
  }

  @override
  String toString() {
    final value = _normalized(coefficient, scale);
    final sign = value.coefficient < BigInt.zero ? '-' : '';
    final digits = value.coefficient.abs().toString();
    if (value.scale == 0) return '$sign$digits';
    final padded = digits.padLeft(value.scale + 1, '0');
    final split = padded.length - value.scale;
    return '$sign${padded.substring(0, split)}.${padded.substring(split)}';
  }

  static DecimalAmount _fromRational(BigInt numerator, BigInt denominator) {
    if (denominator == BigInt.zero) throw ArgumentError.value(denominator);
    var sign = BigInt.one;
    if (numerator < BigInt.zero) {
      numerator = -numerator;
      sign = -sign;
    }
    if (denominator < BigInt.zero) {
      denominator = -denominator;
      sign = -sign;
    }
    final divisor = _gcd(numerator, denominator);
    numerator ~/= divisor;
    denominator ~/= divisor;
    var remaining = denominator;
    var twos = 0;
    var fives = 0;
    while (remaining % BigInt.from(2) == BigInt.zero) {
      remaining ~/= BigInt.from(2);
      twos++;
    }
    while (remaining % BigInt.from(5) == BigInt.zero) {
      remaining ~/= BigInt.from(5);
      fives++;
    }
    final scale = remaining == BigInt.one
        ? (twos > fives ? twos : fives)
        : (twos > fives ? twos : fives) + 24;
    final scaledNumerator = numerator * BigInt.from(10).pow(scale);
    final quotient = scaledNumerator ~/ denominator;
    final remainder = scaledNumerator % denominator;
    final rounded = remainder * BigInt.from(2) >= denominator
        ? quotient + BigInt.one
        : quotient;
    return _normalized(rounded * sign, scale);
  }

  static DecimalAmount _normalized(BigInt coefficient, int scale) {
    while (scale > 0 && coefficient % BigInt.from(10) == BigInt.zero) {
      coefficient ~/= BigInt.from(10);
      scale--;
    }
    return DecimalAmount._(coefficient, scale);
  }

  static BigInt _gcd(BigInt left, BigInt right) {
    var a = left.abs();
    var b = right.abs();
    while (b != BigInt.zero) {
      final remainder = a % b;
      a = b;
      b = remainder;
    }
    return a;
  }

  static DecimalAmount _coerce(Object value) {
    if (value is DecimalAmount) return value;
    if (value is BigInt) return DecimalAmount._(value, 0);
    if (value is int) return DecimalAmount._(BigInt.from(value), 0);
    throw ArgumentError.value(value, 'value');
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:malligai_kadai/shared/decimal_amount.dart';

void main() {
  test('preserves arbitrary precision and trims only insignificant zeros', () {
    expect(DecimalAmount.parse('10.000').toString(), '10');
    expect(DecimalAmount.parse('10.500').toString(), '10.5');
    expect(DecimalAmount.parse('10.567').toString(), '10.567');
    expect(
      DecimalAmount.parse('10.567').times(BigInt.from(3)).toString(),
      '31.701',
    );
    expect(
      DecimalAmount.parse('10.123456').times(BigInt.from(3)).toString(),
      '30.370368',
    );
  });
}

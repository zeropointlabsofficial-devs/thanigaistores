import 'package:flutter_test/flutter_test.dart';
import 'package:malligai_kadai/products/product_gateway.dart';

void main() {
  test(
    'reads optional increments and configured alternate-unit increments',
    () {
      final product = ProductItem.fromJson({
        'id': '1',
        'name': 'Tea',
        'sku': 'TEA-1',
        'category': 'Grocery',
        'unit': 'g',
        'sellingPrice': '10.00',
        'sellingQuantity': '100.000',
        'quantityIncrement': '50.000',
        'sellingUnits': [
          {
            'name': 'Packet',
            'packSize': '100.000',
            'price': '10.00',
            'quantityIncrement': '2.000',
          },
        ],
        'gstRate': '0.00',
      });

      expect(product.quantityIncrement, '50.000');
      expect(product.sellingUnits.single.quantityIncrement, '2.000');
      expect(
        ProductItem.fromJson({
          'id': '2',
          'name': 'Legacy Tea',
          'sku': '',
          'category': 'Grocery',
          'unit': 'g',
          'sellingPrice': '10.00',
          'sellingQuantity': '100.000',
          'gstRate': '0.00',
        }).quantityIncrement,
        isNull,
      );
    },
  );

  test('serializes configured increments while allowing legacy drafts', () {
    ProductDraft draft({String? quantityIncrement}) => ProductDraft(
      name: 'Tea',
      sku: '',
      category: 'Grocery',
      unit: 'g',
      purchasePrice: '5.00',
      sellingPrice: '10.00',
      sellingQuantity: '100',
      quantityIncrement: quantityIncrement,
      sellingUnits: const [
        SellingUnitOption(
          name: 'Packet',
          packSize: '100',
          price: '10',
          quantityIncrement: '2',
        ),
      ],
      gstRate: '0',
    );

    final serialized = draft(quantityIncrement: '50').toJson();
    expect(serialized['quantityIncrement'], '50');
    expect((serialized['sellingUnits']! as List).single, {
      'name': 'Packet',
      'packSize': '100',
      'price': '10',
      'quantityIncrement': '2',
    });
    expect(draft().toJson().containsKey('quantityIncrement'), isFalse);
    expect(draft(quantityIncrement: '').toJson()['quantityIncrement'], isNull);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:malligai_kadai/billing/billing_gateway.dart';
import 'package:malligai_kadai/billing/billing_screen.dart';
import 'package:malligai_kadai/billing/receipt_printer.dart';
import 'package:malligai_kadai/products/product_gateway.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('keeps full decimal prices through cart and invoice payment', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final billing = _CapturingBilling();
    final product = ProductItem(
      id: 'decimal',
      name: 'Decimal price product',
      sku: 'DECIMAL',
      category: 'Test',
      unit: 'piece',
      sellingPrice: '10.567',
      sellingQuantity: '1.000',
      gstRate: '0.00',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: BillingScreen(
          productGateway: _Products([product]),
          billingGateway: billing,
          receiptPrinterGateway: _Printer(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addToCart-decimal')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('increaseQuantity-decimal')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('increaseQuantity-decimal')));
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const Key('lineTotal-decimal'))).data,
      '₹31.701',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('summary-subtotal'))).data,
      '₹31.701',
    );
    await tester.tap(find.byKey(const Key('saveInvoiceButton')));
    await tester.pumpAndSettle();
    expect(billing.createdPayments?.single.amount, '31.701');
  });

  testWidgets('bills gram original units as portions', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final billing = _CapturingBilling(gstEnabled: true, gstRate: '5.00');
    final product = ProductItem(
      id: '1',
      name: '3 roses',
      sku: 'ROSES',
      category: 'Flowers',
      unit: 'g',
      sellingPrice: '10.00',
      sellingQuantity: '6.000',
      sellingUnits: const [
        SellingUnitOption(name: 'Packet', packSize: '6.000', price: '12.00'),
      ],
      gstRate: '5.00',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: BillingScreen(
          productGateway: _Products([product]),
          billingGateway: billing,
          receiptPrinterGateway: _Printer(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addToCart-1')));
    await tester.pumpAndSettle();
    expect(find.text('Selling Unit'), findsNothing);
    expect(find.byKey(const Key('sellingUnit-1')), findsNothing);
    expect(
      tester.widget<Text>(find.byKey(const Key('unitMeasurement-1'))).data,
      '6 gm',
    );
    expect(tester.widget<Text>(find.byKey(const Key('amount-1'))).data, '₹10');
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('quantityInput-1-g')))
          .controller!
          .text,
      '1',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('lineTotal-1'))).data,
      '₹10',
    );

    await tester.enterText(find.byKey(const Key('quantityInput-1-g')), '2');
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('lineTotal-1'))).data,
      '₹20',
    );

    await tester.tap(find.byKey(const Key('increaseQuantity-1')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('quantityInput-1-g')))
          .controller!
          .text,
      '3',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('lineTotal-1'))).data,
      '₹30',
    );

    await tester.tap(find.byKey(const Key('saveInvoiceButton')));
    await tester.pumpAndSettle();
    expect(billing.createdItems!.single.sellingUnit, 'Original Unit');
    expect(billing.createdItems!.single.quantity, '18.000');
  });

  testWidgets('uses one-unit billing quantities for every product unit', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const units = [
      'kg',
      'g',
      'litre',
      'ml',
      'piece',
      'packet',
      'boxes',
      'box',
      'bottle',
      'pai',
      'Can',
      'Bundle',
      'saram',
      'Bag',
    ];

    for (final unit in units) {
      final billing = _CapturingBilling();
      final product = ProductItem(
        id: 'unit-$unit',
        name: '$unit item',
        sku: '',
        category: 'Test',
        unit: unit,
        sellingPrice: '60.123456',
        sellingQuantity: '6.000',
        gstRate: '0.00',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: BillingScreen(
            key: ValueKey(unit),
            productGateway: _Products([product]),
            billingGateway: billing,
            receiptPrinterGateway: _Printer(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('addToCart-${product.id}')));
      await tester.pumpAndSettle();

      final quantityField = find.byKey(
        Key('quantityInput-${product.id}-$unit'),
      );
      expect(tester.widget<TextFormField>(quantityField).controller!.text, '1');
      await tester.tap(find.byKey(Key('increaseQuantity-${product.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('increaseQuantity-${product.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('decreaseQuantity-${product.id}')));
      await tester.pumpAndSettle();

      expect(tester.widget<TextFormField>(quantityField).controller!.text, '2');
      expect(
        tester.widget<Text>(find.byKey(Key('lineTotal-${product.id}'))).data,
        '₹120.246912',
      );
      await tester.tap(find.byKey(const Key('saveInvoiceButton')));
      await tester.pumpAndSettle();
      expect(billing.createdItems!.single.quantity, '12.000', reason: unit);
    }
  });

  testWidgets('advances configured alternate-unit billing by one', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final billing = _CapturingBilling();
    final product = ProductItem(
      id: 'alternate',
      name: 'Boxed item',
      sku: 'BOX',
      category: 'Test',
      unit: 'piece',
      sellingPrice: '60.00',
      sellingQuantity: '6.000',
      sellingUnits: const [
        SellingUnitOption(name: 'Carton', packSize: '24.000', price: '240.50'),
      ],
      gstRate: '0.00',
    );
    final invoice = SavedInvoice(
      id: 'invoice-alternate',
      invoiceNumber: 'INV-ALTERNATE',
      subtotal: '240.50',
      grandTotal: '240.50',
      createdAt: '2026-12-05T10:00:00.000Z',
      items: const [
        SavedInvoiceItem(
          productId: 'alternate',
          productName: 'Boxed item',
          sku: 'BOX',
          unit: 'piece',
          sellingUnit: 'Carton',
          packSize: '24.000',
          unitMeasurement: '24 piece',
          conversionFactor: '24.000',
          priceBasisQuantity: '24.000',
          priceBasisType: 'configured_unit',
          priceBasisPrice: '240.50',
          unitPrice: '240.50',
          quantity: '1.000',
          lineTotal: '240.50',
        ),
      ],
      payments: const [InvoicePayment(method: 'cash', amount: '240.50')],
      replayed: false,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: BillingScreen(
          productGateway: _Products([product]),
          billingGateway: billing,
          receiptPrinterGateway: _Printer(),
          editingInvoice: invoice,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final quantityField = find.byKey(
      const Key('quantityInput-alternate-piece'),
    );
    expect(tester.widget<TextFormField>(quantityField).controller!.text, '1');
    await tester.tap(find.byKey(const Key('increaseQuantity-alternate')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(quantityField).controller!.text, '2');
    expect(
      tester.widget<Text>(find.byKey(const Key('lineTotal-alternate'))).data,
      '₹481',
    );
    await tester.tap(find.byKey(const Key('saveInvoiceButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmUpdateInvoiceButton')));
    await tester.pumpAndSettle();
    expect(billing.updatedItems!.single.quantity, '2.000');
  });

  testWidgets('matches invoice total to per-product GST rates', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final billing = _CapturingBilling(gstEnabled: true, gstRate: '5.00');
    final products = [
      ProductItem(
        id: 'roses',
        name: '3 roses',
        sku: 'ROSES',
        category: 'Flowers',
        unit: 'g',
        sellingPrice: '10.00',
        sellingQuantity: '6.000',
        gstRate: '5.00',
      ),
      ProductItem(
        id: 'rice',
        name: 'basmathi rice',
        sku: 'RICE',
        category: 'Grocery',
        unit: 'kg',
        sellingPrice: '120.00',
        sellingQuantity: '1.000',
        gstRate: '0.00',
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: BillingScreen(
          productGateway: _Products(products),
          billingGateway: billing,
          receiptPrinterGateway: _Printer(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final product in products) {
      await tester.tap(find.byKey(Key('addToCart-${product.id}')));
      await tester.pumpAndSettle();
    }
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('quantityInput-roses-g')))
          .controller!
          .text,
      '1',
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('quantityInput-rice-kg')))
          .controller!
          .text,
      '1',
    );

    expect(
      tester.widget<Text>(find.byKey(const Key('summary-subtotal'))).data,
      '₹130',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('summary-gst'))).data,
      '₹0.5',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('summary-finaltotal'))).data,
      '₹130.5',
    );
    await tester.tap(find.byKey(const Key('increaseQuantity-rice')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('quantityInput-rice-kg')))
          .controller!
          .text,
      '2',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('lineTotal-rice'))).data,
      '₹240',
    );
    await tester.tap(find.byKey(const Key('decreaseQuantity-rice')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('saveInvoiceButton')));
    await tester.pumpAndSettle();
    expect(billing.createdPayments?.single.amount, '130.5');
  });

  testWidgets(
    'preserves saved line prices when editing inconsistent unit snapshots',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final billing = _CapturingBilling(gstEnabled: true, gstRate: '5.00');
      final product = ProductItem(
        id: '3',
        name: '3 roses',
        sku: 'ROSES',
        category: 'Flowers',
        unit: 'g',
        sellingPrice: '10.00',
        sellingQuantity: '6.000',
        gstRate: '5.00',
      );
      final invoice = SavedInvoice(
        id: 'invoice-32',
        invoiceNumber: 'INV-2026-00000032',
        subtotal: '20.00',
        grandTotal: '21.00',
        createdAt: '2026-12-05T10:00:00.000Z',
        items: const [
          SavedInvoiceItem(
            productId: '3',
            productName: '3 roses',
            sku: 'ROSES',
            unit: 'g',
            sellingUnit: 'Packet',
            packSize: '1.000',
            unitMeasurement: '6 gm',
            conversionFactor: '1.000',
            priceBasisQuantity: '6.000',
            priceBasisType: 'original_portion',
            priceBasisPrice: '10.00',
            unitPrice: '10.00',
            quantity: '2.000',
            lineTotal: '20.00',
            gstRate: '0.00',
          ),
        ],
        payments: const [InvoicePayment(method: 'cash', amount: '21.00')],
        replayed: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: BillingScreen(
            productGateway: _Products([product]),
            billingGateway: billing,
            receiptPrinterGateway: _Printer(),
            editingInvoice: invoice,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<Text>(find.byKey(const Key('lineTotal-3'))).data,
        '₹20',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('summary-gst'))).data,
        '₹1',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('summary-finaltotal'))).data,
        '₹21',
      );
      await tester.tap(find.byKey(const Key('increaseQuantity-3')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('lineTotal-3'))).data,
        '₹30',
      );

      await tester.tap(find.byKey(const Key('saveInvoiceButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirmUpdateInvoiceButton')));
      await tester.pumpAndSettle();
      expect(billing.updatedPayments?.single.amount, '31.5');
    },
  );

  testWidgets('edits gram original-unit invoices by portion', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final billing = _CapturingBilling();
    final product = ProductItem(
      id: 'grams',
      name: 'Loose spice',
      sku: 'SPICE',
      category: 'Grocery',
      unit: 'gm',
      sellingPrice: '10.00',
      sellingQuantity: '6.000',
      gstRate: '0.00',
    );
    final invoice = SavedInvoice(
      id: 'invoice-grams',
      invoiceNumber: 'INV-GRAM-PORTION',
      subtotal: '10.00',
      grandTotal: '10.00',
      createdAt: '2026-12-05T10:00:00.000Z',
      items: const [
        SavedInvoiceItem(
          productId: 'grams',
          productName: 'Loose spice',
          sku: 'SPICE',
          unit: 'gm',
          sellingUnit: 'Original Unit',
          packSize: '6.000',
          unitMeasurement: '6 gm',
          conversionFactor: '1.000',
          priceBasisQuantity: '6.000',
          priceBasisType: 'original_portion',
          priceBasisPrice: '10.00',
          unitPrice: '10.00',
          quantity: '6.000',
          lineTotal: '10.00',
        ),
      ],
      payments: const [InvoicePayment(method: 'cash', amount: '10.00')],
      replayed: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: BillingScreen(
          productGateway: _Products([product]),
          billingGateway: billing,
          receiptPrinterGateway: _Printer(),
          editingInvoice: invoice,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const Key('quantityInput-grams-gm')),
          )
          .controller!
          .text,
      '1',
    );
    await tester.tap(find.byKey(const Key('increaseQuantity-grams')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const Key('quantityInput-grams-gm')),
          )
          .controller!
          .text,
      '2',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('lineTotal-grams'))).data,
      '₹20',
    );
  });
}

class _Products implements ProductGateway {
  _Products(this.products);

  final List<ProductItem> products;

  @override
  Future<List<ProductItem>> searchProducts(String search) async => products;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Billing implements BillingGateway {
  _Billing({this.gstEnabled = false, this.gstRate = '0.00'});

  final bool gstEnabled;
  final String gstRate;

  @override
  Future<GstSettings> getGstSettings() async => GstSettings(
    gstEnabled: gstEnabled,
    gstRate: gstRate,
    priceMode: 'exclusive',
    stateCode: '33',
    updatedAt: '2026-01-01T00:00:00.000Z',
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CapturingBilling extends _Billing {
  _CapturingBilling({super.gstEnabled, super.gstRate});

  List<InvoiceCartItem>? createdItems;
  List<InvoicePayment>? createdPayments;
  List<InvoiceCartItem>? updatedItems;
  List<InvoicePayment>? updatedPayments;

  @override
  Future<SavedInvoice> createInvoice({
    required String idempotencyKey,
    required List<InvoiceCartItem> items,
    required String saleStateCode,
    String discountAmount = '0.00',
    String gstAmount = '0.00',
    required List<InvoicePayment> payments,
    String invoiceType = 'retail',
    String customerName = '',
    String customerAddress = '',
    String customerGstin = '',
    String placeOfSupply = '',
  }) async {
    createdItems = items;
    createdPayments = payments;
    throw const BillingFailure('Invoice captured by test.');
  }

  @override
  Future<SavedInvoice> updateInvoice({
    required String id,
    required String idempotencyKey,
    required List<InvoiceCartItem> items,
    required String saleStateCode,
    String discountAmount = '0.00',
    required List<InvoicePayment> payments,
    String invoiceType = 'retail',
    String customerName = '',
    String customerAddress = '',
    String customerGstin = '',
    String placeOfSupply = '',
  }) async {
    updatedItems = items;
    updatedPayments = payments;
    throw const BillingFailure('Invoice captured by test.');
  }
}

class _Printer implements ReceiptPrinterGateway {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

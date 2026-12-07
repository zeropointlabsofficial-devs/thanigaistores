import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:malligai_kadai/billing/billing_gateway.dart';
import 'package:malligai_kadai/billing/billing_screen.dart';
import 'package:malligai_kadai/billing/receipt_printer.dart';
import 'package:malligai_kadai/products/product_gateway.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('cart omits alternate selling-unit picker', (tester) async {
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
    expect(
      tester.widget<Text>(find.byKey(const Key('amount-1'))).data,
      '₹10.00',
    );

    await tester.tap(find.byKey(const Key('saveInvoiceButton')));
    await tester.pumpAndSettle();
    expect(billing.createdItems!.single.sellingUnit, 'Original Unit');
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
      tester.widget<Text>(find.byKey(const Key('summary-subtotal'))).data,
      '₹130.00',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('summary-gst'))).data,
      '₹0.50',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('summary-finaltotal'))).data,
      '₹130.50',
    );

    await tester.tap(find.byKey(const Key('saveInvoiceButton')));
    await tester.pumpAndSettle();
    expect(billing.createdPayments?.single.amount, '130.50');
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
        '₹20.00',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('summary-gst'))).data,
        '₹1.00',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('summary-finaltotal'))).data,
        '₹21.00',
      );
      await tester.tap(find.byKey(const Key('increaseQuantity-3')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('lineTotal-3'))).data,
        '₹30.00',
      );

      await tester.tap(find.byKey(const Key('saveInvoiceButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirmUpdateInvoiceButton')));
      await tester.pumpAndSettle();
      expect(billing.updatedPayments?.single.amount, '31.50');
    },
  );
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

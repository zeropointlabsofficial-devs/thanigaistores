import 'dart:typed_data';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:malligai_kadai/billing/billing_gateway.dart';
import 'package:malligai_kadai/billing/billing_screen.dart';
import 'package:malligai_kadai/billing/bulk_order_screen.dart';
import 'package:malligai_kadai/billing/receipt_printer.dart';
import 'package:malligai_kadai/billing/receipt_preview_screen.dart';
import 'package:malligai_kadai/billing/invoice_history_screen.dart';
import 'package:malligai_kadai/auth/auth_gate.dart';
import 'package:malligai_kadai/auth/auth_gateway.dart';
import 'package:malligai_kadai/auth/home_screens.dart';
import 'package:malligai_kadai/auth/login_screen.dart';
import 'package:malligai_kadai/auth/local_backend_supervisor.dart';
import 'package:malligai_kadai/main.dart';
import 'package:malligai_kadai/products/product_gateway.dart';
import 'package:malligai_kadai/products/product_screen.dart';
import 'package:malligai_kadai/reports/reports_gateway.dart';
import 'package:http/testing.dart';

class FakeAuthGateway implements AuthGateway {
  FakeAuthGateway({this.initialUser, this.loginError, this.currentUserError});

  AuthUser? initialUser;
  final AuthFailure? loginError;
  AuthFailure? currentUserError;
  AuthFailure? refreshSessionError;
  String? token;
  AuthUser? signedInUser;
  bool gstEnabled = false;
  String gstRate = '0.00';
  String gstPriceMode = 'exclusive';
  String gstStateCode = '33';
  BillingFailure? invoiceListFailure;
  BillingFailure? voidInvoiceFailure;
  int invoiceListCalls = 0;
  List<InvoicePayment>? lastPayments;
  String? lastSaleStateCode;
  final createdCashiers = <String, String>{};
  final passwordChanges = <List<String>>[];
  final productItems = <ProductItem>[];
  final removedProductIds = <String>[];
  final savedInvoices = <String, SavedInvoice>{};
  final voidedInvoiceIds = <String>{};
  DashboardData? dashboardData;
  int dashboardCalls = 0;
  String? lastNewUsername;
  String? lastInvoiceKey;
  List<InvoiceCartItem> lastInvoiceItems = [];
  String? lastUpdatedInvoiceId;
  List<InvoiceCartItem> lastUpdatedInvoiceItems = [];

  @override
  Future<AuthUser> currentUser(String token) async {
    if (currentUserError != null) throw currentUserError!;
    return initialUser ?? signedInUser!;
  }

  @override
  Future<AuthUser> refreshSession(String token) async {
    if (refreshSessionError != null) throw refreshSessionError!;
    return initialUser ?? signedInUser!;
  }

  @override
  Future<void> changePassword(
    String currentPassword,
    String newPassword, {
    String? newUsername,
  }) async {
    passwordChanges.add([currentPassword, newPassword]);
    lastNewUsername = newUsername;
  }

  @override
  Future<AuthUser> createCashier(String username, String password) async {
    createdCashiers[username] = password;
    return AuthUser(id: '2', username: username, role: UserRole.cashier);
  }

  @override
  Future<List<ProductItem>> searchProducts(String search) async {
    final query = search.toLowerCase();
    return productItems
        .where(
          (product) =>
              query.isEmpty ||
              product.name.toLowerCase().contains(query) ||
              product.sku.toLowerCase().contains(query) ||
              product.category.toLowerCase().contains(query),
        )
        .toList();
  }

  @override
  Future<ProductItem> createProduct(ProductDraft draft) async {
    final product = ProductItem(
      id: '10',
      name: draft.name,
      sku: draft.sku,
      category: draft.category,
      unit: draft.unit,
      purchasePrice: draft.purchasePrice,
      sellingPrice: draft.sellingPrice,
      mrp: draft.mrp,
      sellingQuantity: draft.sellingQuantity,
      quantityIncrement: draft.quantityIncrement?.trim().isEmpty == true
          ? null
          : draft.quantityIncrement,
      sellingUnits: draft.sellingUnits ?? const [],
      openingStockQuantity: draft.openingStockQuantity,
      stockQuantity: draft.openingStockQuantity,
      gstRate: draft.gstRate,
    );
    productItems.add(product);
    return product;
  }

  @override
  Future<ProductItem> updateProduct(String id, ProductDraft draft) async {
    final product = ProductItem(
      id: id,
      name: draft.name,
      sku: draft.sku,
      category: draft.category,
      unit: draft.unit,
      purchasePrice: draft.purchasePrice,
      sellingPrice: draft.sellingPrice,
      mrp: draft.mrp,
      sellingQuantity: draft.sellingQuantity,
      quantityIncrement: draft.quantityIncrement?.trim().isEmpty == true
          ? null
          : draft.quantityIncrement,
      sellingUnits: draft.sellingUnits ?? const [],
      openingStockQuantity: draft.openingStockQuantity,
      gstRate: draft.gstRate,
    );
    productItems.removeWhere((item) => item.id == id);
    productItems.add(product);
    return product;
  }

  @override
  Future<void> deleteProduct(String id) async {
    removedProductIds.add(id);
    productItems.removeWhere((item) => item.id == id);
  }

  @override
  Future<GstSettings> getGstSettings() async => GstSettings(
    gstEnabled: gstEnabled,
    gstRate: gstRate,
    priceMode: gstPriceMode,
    stateCode: gstStateCode,
    updatedAt: '',
  );

  @override
  Future<GstSettings> updateGstSettings({
    required bool gstEnabled,
    String gstRate = '0.00',
    required String priceMode,
    required String stateCode,
    String businessName = 'Thanigai Stores',
    String businessAddress = '',
    String businessPhone = '',
    String gstin = '',
  }) async => GstSettings(
    gstEnabled: this.gstEnabled = gstEnabled,
    gstRate: this.gstRate = gstRate,
    priceMode: gstPriceMode = priceMode,
    stateCode: gstStateCode = stateCode,
    updatedAt: '',
    businessName: businessName,
    businessAddress: businessAddress,
    businessPhone: businessPhone,
    gstin: gstin,
  );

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
    lastInvoiceKey = idempotencyKey;
    lastInvoiceItems = items;
    lastPayments = payments;
    lastSaleStateCode = saleStateCode;
    final existing = savedInvoices[idempotencyKey];
    if (existing != null) {
      return SavedInvoice(
        id: existing.id,
        invoiceNumber: existing.invoiceNumber,
        cashierName: existing.cashierName,
        subtotal: existing.subtotal,
        grandTotal: existing.grandTotal,
        createdAt: existing.createdAt,
        items: existing.items,
        payments: existing.payments,
        replayed: true,
      );
    }
    final cents = items.fold<int>(0, (sum, item) {
      final product = productItems.firstWhere(
        (product) => product.id == item.productId,
      );
      final priceParts = item.unitPrice.split('.');
      final priceCents =
          int.parse(priceParts[0]) * 100 +
          int.parse(
            priceParts.length > 1 ? priceParts[1].padRight(2, '0') : '00',
          );
      final quantityParts = item.quantity.split('.');
      final quantityMilli =
          int.parse(quantityParts[0]) * 1000 +
          int.parse(
            quantityParts.length > 1
                ? quantityParts[1].padRight(3, '0')
                : '000',
          );
      final configuredParts = product.sellingQuantity.split('.');
      final configuredQuantityMilli =
          int.parse(configuredParts[0]) * 1000 +
          int.parse(
            configuredParts.length > 1
                ? configuredParts[1].padRight(3, '0')
                : '000',
          );
      return sum +
          (priceCents * quantityMilli + configuredQuantityMilli ~/ 2) ~/
              configuredQuantityMilli;
    });
    final discountParts = discountAmount.split('.');
    final discountCents =
        int.parse(discountParts[0]) * 100 +
        int.parse(
          discountParts.length > 1 ? discountParts[1].padRight(2, '0') : '00',
        );
    final amountAfterDiscountCents = cents - discountCents;
    final gstCents = !gstEnabled
        ? 0
        : invoiceType == 'bulk'
        ? items.fold<int>(0, (sum, item) {
            final product = productItems.firstWhere(
              (product) => product.id == item.productId,
            );
            final priceParts = item.unitPrice.split('.');
            final priceCents =
                int.parse(priceParts[0]) * 100 +
                int.parse(
                  priceParts.length > 1 ? priceParts[1].padRight(2, '0') : '00',
                );
            final quantityParts = item.quantity.split('.');
            final quantityMilli =
                int.parse(quantityParts[0]) * 1000 +
                int.parse(
                  quantityParts.length > 1
                      ? quantityParts[1].padRight(3, '0')
                      : '000',
                );
            final baseQuantityParts = product.sellingQuantity.split('.');
            final baseQuantityMilli =
                int.parse(baseQuantityParts[0]) * 1000 +
                int.parse(
                  baseQuantityParts.length > 1
                      ? baseQuantityParts[1].padRight(3, '0')
                      : '000',
                );
            final lineCents =
                (priceCents * quantityMilli + baseQuantityMilli ~/ 2) ~/
                baseQuantityMilli;
            final rateParts = (item.gstRate ?? '0').split('.');
            final rateHundredths =
                int.parse(rateParts[0]) * 100 +
                int.parse(
                  rateParts.length > 1 ? rateParts[1].padRight(2, '0') : '00',
                );
            return sum + (lineCents * rateHundredths + 5000) ~/ 10000;
          })
        : (() {
            final rateParts = gstRate.split('.');
            final rateHundredths =
                int.parse(rateParts[0]) * 100 +
                int.parse(
                  rateParts.length > 1 ? rateParts[1].padRight(2, '0') : '00',
                );
            return gstPriceMode == 'inclusive'
                ? amountAfterDiscountCents -
                      (amountAfterDiscountCents * 10000 +
                              (10000 + rateHundredths) ~/ 2) ~/
                          (10000 + rateHundredths)
                : (amountAfterDiscountCents * rateHundredths + 5000) ~/ 10000;
          })();
    final totalCents = invoiceType == 'bulk'
        ? amountAfterDiscountCents + gstCents
        : gstPriceMode == 'inclusive'
        ? amountAfterDiscountCents
        : amountAfterDiscountCents + gstCents;
    final amount =
        '${totalCents ~/ 100}.${(totalCents % 100).toString().padLeft(2, '0')}';
    final subtotal =
        '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';
    final invoice = SavedInvoice(
      id: '${savedInvoices.length + 1}',
      invoiceNumber: 'INV-TEST-0001',
      cashierName: 'till',
      subtotal: subtotal,
      grandTotal: amount,
      createdAt: DateTime.utc(2026).toIso8601String(),
      items: items.map((item) {
        final product = productItems.firstWhere(
          (product) => product.id == item.productId,
        );
        return SavedInvoiceItem(
          productId: item.productId,
          productName: product.name,
          sku: product.sku,
          unit: product.unit,
          unitPrice: item.unitPrice,
          quantity: item.quantity,
          lineTotal: amount,
        );
      }).toList(),
      payments: payments,
      replayed: false,
    );
    savedInvoices[idempotencyKey] = invoice;
    return invoice;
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
    lastUpdatedInvoiceId = id;
    lastUpdatedInvoiceItems = items;
    lastInvoiceItems = items;
    lastPayments = payments;
    final existing = await findInvoiceById(id);
    final updated = SavedInvoice(
      id: existing.id,
      invoiceNumber: existing.invoiceNumber,
      cashierName: existing.cashierName,
      subtotal: existing.subtotal,
      grandTotal: existing.grandTotal,
      discountAmount: discountAmount,
      createdAt: existing.createdAt,
      items: items.map((item) {
        final product = productItems.firstWhere(
          (product) => product.id == item.productId,
        );
        return SavedInvoiceItem(
          productId: item.productId,
          productName: product.name,
          sku: product.sku,
          unit: product.unit,
          unitPrice: item.unitPrice,
          quantity: item.quantity,
          lineTotal: existing.grandTotal,
          hsnCode: item.hsnCode ?? '',
          gstRate: item.gstRate ?? product.gstRate,
        );
      }).toList(),
      payments: payments,
      replayed: false,
      invoiceType: invoiceType,
      customerName: customerName,
      customerAddress: customerAddress,
      customerGstin: customerGstin,
      placeOfSupply: placeOfSupply,
    );
    final entry = savedInvoices.entries.firstWhere(
      (entry) => entry.value.id == id,
    );
    savedInvoices[entry.key] = updated;
    return updated;
  }

  @override
  Future<List<SavedInvoice>> listInvoices({int limit = 50}) async {
    invoiceListCalls++;
    if (invoiceListFailure != null) throw invoiceListFailure!;
    return savedInvoices.values
        .where((invoice) => !voidedInvoiceIds.contains(invoice.id))
        .toList()
        .reversed
        .take(limit)
        .toList();
  }

  @override
  Future<SavedInvoice> findInvoiceById(String id) async =>
      savedInvoices.values.firstWhere((invoice) => invoice.id == id);

  @override
  Future<void> voidInvoice(String id) async {
    if (voidInvoiceFailure != null) throw voidInvoiceFailure!;
    await findInvoiceById(id);
    voidedInvoiceIds.add(id);
  }

  @override
  Future<DashboardData> dashboard(DateTime date) async {
    dashboardCalls++;
    return dashboardData ??
        DashboardData(
          date: date.toIso8601String().substring(0, 10),
          totalSales: '0.00',
          invoiceCount: savedInvoices.length,
          stockProductCount: 0,
          paymentSummary: const [],
        );
  }

  @override
  Future<SalesReportData> sales(DateTime start, DateTime end) async =>
      SalesReportData(
        startDate: start.toIso8601String().substring(0, 10),
        endDate: end.toIso8601String().substring(0, 10),
        totalSales: '0.00',
        invoiceCount: 0,
        paymentSummary: const [],
        invoices: const [],
      );

  @override
  Future<List<DatabaseBackup>> listBackups() async => [];

  @override
  Future<DatabaseBackup> createBackup() =>
      throw UnimplementedError('Backup is not used by this test gateway.');

  @override
  Future<void> restoreBackup(DatabaseBackup backup, String confirmation) =>
      throw UnimplementedError('Backup is not used by this test gateway.');

  @override
  Future<void> clearToken() async {
    token = null;
    signedInUser = null;
  }

  @override
  Future<AuthUser> login(String username, String password) async {
    final error = loginError;
    if (error != null) {
      throw error;
    }
    final role = username == 'cashier' ? UserRole.cashier : UserRole.admin;
    signedInUser = AuthUser(id: '1', username: username, role: role);
    token = 'test-token';
    return signedInUser!;
  }

  @override
  Future<String?> readToken() async =>
      initialUser == null ? null : 'test-token';
}

class _FailingStartupSupervisor extends LocalBackendSupervisor {
  @override
  Future<LocalBackendSettings?> readSettings() async {
    await Future<void>.delayed(Duration.zero);
    throw const BackendStartFailure('Setup unavailable for test.');
  }
}

class FakeReceiptPrinterGateway implements ReceiptPrinterGateway {
  ReceiptPrinterSettings? printerSettings;
  final printedInvoices = <String>[];
  final printModes = <bool?>[];
  final builtPdfPreviewModes = <bool>[];
  final builtPdfFormats =
      <({int widthMm, double printableWidthMm, bool isA4})>[];

  @override
  Future<Uint8List> buildPdf(
    SavedInvoice invoice, {
    required int paperWidthMm,
    double? printableWidthMm,
    bool testMode = false,
    bool a4Invoice = false,
    bool a4Preview = false,
  }) async {
    builtPdfPreviewModes.add(a4Preview);
    builtPdfFormats.add((
      widthMm: paperWidthMm,
      printableWidthMm: printableWidthMm ?? (paperWidthMm - 8).toDouble(),
      isA4: a4Invoice,
    ));
    return Uint8List(0);
  }

  @override
  Future<List<InstalledReceiptPrinter>> listPrinters() async => [];

  @override
  Future<ReceiptPrinterSettings?> loadSettings() async => printerSettings;

  @override
  Future<void> saveSettings(ReceiptPrinterSettings settings) async {}

  @override
  Future<bool> printReceipt(
    SavedInvoice invoice, {
    bool testMode = false,
    bool? a4Invoice,
    void Function(String notice)? onPrintNotice,
  }) async {
    printedInvoices.add(invoice.id);
    printModes.add(a4Invoice);
    return true;
  }
}

class _MemoryPrinterPreferences implements SharedPreferencesAsync {
  final Map<String, Object> _values = {};

  @override
  Future<String?> getString(String key) async => _values[key] as String?;

  @override
  Future<int?> getInt(String key) async => _values[key] as int?;

  @override
  Future<double?> getDouble(String key) async => _values[key] as double?;

  @override
  Future<bool?> getBool(String key) async => _values[key] as bool?;

  @override
  Future<void> setString(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> setInt(String key, int value) async {
    _values[key] = value;
  }

  @override
  Future<void> setDouble(String key, double value) async {
    _values[key] = value;
  }

  @override
  Future<void> setBool(String key, bool value) async {
    _values[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('serializes bulk-specific HSN and GST overrides', () {
    const item = InvoiceCartItem(
      productId: '10',
      quantity: '2',
      unitPrice: '25.00',
      hsnCode: 'AB123',
      gstRate: '5.50',
    );

    expect(item.toJson(), {
      'productId': '10',
      'quantity': '2',
      'unitPrice': '25.00',
      'hsnCode': 'AB123',
      'gstRate': '5.50',
    });
  });

  testWidgets(
    'saved invoice history previews before printing and confirms safe void',
    (tester) async {
      final billing = FakeAuthGateway();
      billing.savedInvoices['existing'] = const SavedInvoice(
        id: '42',
        invoiceNumber: 'INV-TEST-0042',
        cashierName: 'till',
        subtotal: '25.00',
        grandTotal: '25.00',
        createdAt: '2026-10-19T12:00:00.000Z',
        invoiceType: 'bulk',
        items: [],
        replayed: false,
      );
      final printer = FakeReceiptPrinterGateway();

      await tester.pumpWidget(
        MaterialApp(
          home: InvoiceHistoryScreen(
            billingGateway: billing,
            printerGateway: printer,
            productGateway: billing,
            canManage: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();

      expect(find.byKey(const Key('previewInvoice-42')), findsNothing);
      expect(find.byKey(const Key('printInvoice-42')), findsNothing);
      expect(find.byKey(const Key('printAgainInvoice-42')), findsOneWidget);
      await tester.tap(find.byKey(const Key('printAgainInvoice-42')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.byKey(const Key('receiptPreviewDialog')), findsOneWidget);
      expect(find.byKey(const Key('printReceiptButton')), findsOneWidget);
      expect(
        tester
            .widget<PdfPreview>(find.byKey(const Key('receiptPdfPreview')))
            .initialPageFormat!
            .width,
        closeTo(PdfPageFormat.a4.width, 0.01),
      );
      expect(
        find.byKey(const Key('closeReceiptPreviewButton')),
        findsOneWidget,
      );
      expect(printer.printedInvoices, isEmpty);
      await tester.tap(find.byKey(const Key('closeReceiptPreviewButton')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(printer.printedInvoices, isEmpty);

      await tester.tap(find.byKey(const Key('printAgainInvoice-42')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const Key('printReceiptButton')))
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.byKey(const Key('printReceiptButton')));
      await tester.pump();
      expect(printer.printedInvoices, ['42']);
      expect(printer.printModes, [true]);
      expect(
        billing.savedInvoices.values.single.invoiceNumber,
        'INV-TEST-0042',
      );
      await tester.tap(find.byKey(const Key('closeReceiptPreviewButton')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('deleteInvoice-42')));
      await tester.pumpAndSettle();
      expect(find.text('This action cannot be undone.'), findsNothing);
      expect(
        find.textContaining('It will be voided, not erased.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Keep invoice'));
      await tester.pumpAndSettle();
      expect(billing.voidedInvoiceIds, isEmpty);

      await tester.tap(find.byKey(const Key('deleteInvoice-42')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirmDeleteInvoiceButton-42')));
      await tester.pumpAndSettle();
      expect(billing.voidedInvoiceIds, {'42'});
      expect(
        billing.savedInvoices.values.single.invoiceNumber,
        'INV-TEST-0042',
      );
      expect(billing.invoiceListCalls, 2);
      expect(find.text('No saved invoices yet.'), findsOneWidget);
    },
  );

  testWidgets('edits a saved invoice after confirmation without renumbering', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final billing = FakeAuthGateway();
    billing.productItems.addAll(const [
      ProductItem(
        id: '1',
        name: 'Rice',
        sku: 'RICE',
        category: 'Food',
        unit: 'kg',
        sellingPrice: '10.00',
        gstRate: '0.00',
      ),
      ProductItem(
        id: '2',
        name: 'Tea',
        sku: 'TEA',
        category: 'Drinks',
        unit: 'piece',
        sellingPrice: '2.00',
        gstRate: '0.00',
      ),
      ProductItem(
        id: '3',
        name: 'Oil',
        sku: 'OIL',
        category: 'Food',
        unit: 'litre',
        sellingPrice: '5.00',
        gstRate: '0.00',
      ),
    ]);
    billing.savedInvoices['original-key'] = const SavedInvoice(
      id: '42',
      invoiceNumber: 'INV-TEST-0042',
      cashierName: 'till',
      subtotal: '14.00',
      grandTotal: '14.00',
      createdAt: '2026-10-19T12:00:00Z',
      items: [
        SavedInvoiceItem(
          productId: '1',
          productName: 'Rice',
          sku: 'RICE',
          unit: 'kg',
          unitPrice: '10.000000',
          quantity: '1.000',
          lineTotal: '10.00',
        ),
        SavedInvoiceItem(
          productId: '2',
          productName: 'Tea',
          sku: 'TEA',
          unit: 'piece',
          unitPrice: '2.000000',
          quantity: '2.000',
          lineTotal: '4.00',
        ),
      ],
      payments: [InvoicePayment(method: 'cash', amount: '14.00')],
      replayed: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: InvoiceHistoryScreen(
          billingGateway: billing,
          printerGateway: FakeReceiptPrinterGateway(),
          productGateway: billing,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('editInvoice-42')));
    await tester.pumpAndSettle();

    expect(find.text('Edit INV-TEST-0042'), findsOneWidget);
    expect(find.text('Item'), findsOneWidget);
    expect(find.text('Qty'), findsOneWidget);
    expect(find.text('Unit'), findsOneWidget);
    expect(find.text('Price'), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('quantityInput-1-kg')), '2');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('remove-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addToCart-3')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('saveInvoiceButton')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('confirmUpdateInvoiceButton')), findsOneWidget);
    expect(billing.lastUpdatedInvoiceId, isNull);
    await tester.tap(find.text('Continue editing'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('saveInvoiceButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmUpdateInvoiceButton')));
    await tester.pumpAndSettle();

    expect(billing.lastUpdatedInvoiceId, '42');
    expect(billing.lastUpdatedInvoiceItems.map((item) => item.productId), [
      '1',
      '3',
    ]);
    expect(billing.lastUpdatedInvoiceItems.map((item) => item.quantity), [
      '2.000',
      '1.000',
    ]);
    expect(billing.lastPayments!.single.amount, '25');
    expect(
      billing.savedInvoices['original-key']!.invoiceNumber,
      'INV-TEST-0042',
    );
    expect(find.text('INV-TEST-0042'), findsOneWidget);
  });

  testWidgets(
    'invoice history routes bulk edit to Bulk and labels both types',
    (tester) async {
      final billing = FakeAuthGateway();
      billing.productItems.add(
        const ProductItem(
          id: '1',
          name: 'Chilli',
          sku: '',
          category: 'General',
          unit: 'g',
          sellingPrice: '10.00',
          sellingQuantity: '6.000',
          gstRate: '5.00',
          hsnCode: '1234',
        ),
      );
      billing.savedInvoices['bulk-key'] = const SavedInvoice(
        id: '43',
        invoiceNumber: 'BULK-TEST-0043',
        cashierName: 'till',
        subtotal: '20.00',
        grandTotal: '21.00',
        createdAt: '2026-10-19T12:00:00Z',
        taxableAmount: '20.00',
        gstEnabled: true,
        totalTax: '1.00',
        cgstAmount: '0.50',
        sgstAmount: '0.50',
        invoiceType: 'bulk',
        customerName: 'Bulk Customer',
        customerAddress: 'Bulk Address',
        customerGstin: '',
        placeOfSupply: 'Tamil Nadu',
        saleStateCode: '33',
        items: [
          SavedInvoiceItem(
            productId: '1',
            productName: 'Chilli',
            sku: '',
            unit: 'g',
            sellingUnit: 'Original Unit',
            packSize: '6.000',
            unitMeasurement: '6 gm',
            conversionFactor: '1.000',
            priceBasisQuantity: '6.000',
            priceBasisUnit: 'g',
            priceBasisType: 'original_portion',
            priceBasisPrice: '10.00',
            unitPrice: '10.00',
            quantity: '12.000',
            lineTotal: '20.00',
            gstRate: '5.00',
            taxableAmount: '20.00',
            cgstAmount: '0.50',
            sgstAmount: '0.50',
            hsnCode: '1234',
          ),
        ],
        payments: [InvoicePayment(method: 'cash', amount: '21.00')],
        replayed: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: InvoiceHistoryScreen(
            billingGateway: billing,
            printerGateway: FakeReceiptPrinterGateway(),
            productGateway: billing,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('BULK · till · 2026-10-19T12:00:00Z'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('editInvoice-43')));
      await tester.pumpAndSettle();

      expect(find.text('Edit Bulk Invoice'), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('bulkQuantity-1')))
            .initialValue,
        '2',
      );
    },
  );

  testWidgets('shows invoice deletion errors and keeps the invoice listed', (
    tester,
  ) async {
    final billing = FakeAuthGateway()
      ..voidInvoiceFailure = const BillingFailure(
        'Database is unavailable.',
        statusCode: 503,
      );
    billing.savedInvoices['existing'] = const SavedInvoice(
      id: '42',
      invoiceNumber: 'INV-TEST-0042',
      cashierName: 'till',
      subtotal: '25.00',
      grandTotal: '25.00',
      createdAt: '2026-10-19T12:00:00Z',
      items: [],
      replayed: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: InvoiceHistoryScreen(
          billingGateway: billing,
          printerGateway: FakeReceiptPrinterGateway(),
          productGateway: billing,
          canManage: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('deleteInvoice-42')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmDeleteInvoiceButton-42')));
    await tester.pumpAndSettle();

    expect(find.text('INV-TEST-0042'), findsOneWidget);
    expect(billing.voidedInvoiceIds, isEmpty);
    expect(find.text('Database is unavailable.'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(find.byKey(const Key('deleteInvoice-42')))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('shows live startup progress and a retryable client message', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AuthGate(
          authGateway: FakeAuthGateway(),
          backendSupervisor: _FailingStartupSupervisor(),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Preparing your local shop database...'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.pumpAndSettle();

    expect(find.text('Setup unavailable for test.'), findsOneWidget);
    expect(find.byKey(const Key('firstRunSubmitButton')), findsOneWidget);
  });

  testWidgets('Admin and Cashier can change their own password in the app', (
    tester,
  ) async {
    for (final role in [UserRole.admin, UserRole.cashier]) {
      final gateway = FakeAuthGateway(
        initialUser: AuthUser(id: '1', username: 'staff', role: role),
      );
      await tester.pumpWidget(
        MalligaiKadaiApp(key: ValueKey(role), authGateway: gateway),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('changePasswordButton')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('currentPasswordField')),
        'current-password',
      );
      await tester.enterText(
        find.byKey(const Key('newPasswordField')),
        'new-password',
      );
      await tester.enterText(
        find.byKey(const Key('confirmPasswordField')),
        'new-password',
      );
      await tester.enterText(
        find.byKey(const Key('changeUsernameField')),
        'staff-${role.name}',
      );
      await tester.tap(find.byKey(const Key('submitPasswordChangeButton')));
      await tester.pumpAndSettle();

      expect(gateway.passwordChanges, [
        ['current-password', 'new-password'],
      ]);
      expect(gateway.lastNewUsername, 'staff-${role.name}');
      expect(
        find.text('Username and password updated successfully.'),
        findsOneWidget,
      );
    }
  });

  test(
    'explains how to recover when the local API cannot be reached',
    () async {
      final gateway = HttpAuthGateway(
        httpClient: MockClient(
          (_) async => throw const SocketException('Connection refused'),
        ),
      );

      await expectLater(
        gateway.currentUser('saved-token'),
        throwsA(
          isA<AuthFailure>().having(
            (error) => error.message,
            'message',
            'Thanigai Stores could not connect to its local services. Select '
                'Retry, or close and reopen the app. Your shop data has not '
                'been deleted.',
          ),
        ),
      );
    },
  );

  testWidgets(
    'shows client-friendly recovery when a saved session is offline',
    (tester) async {
      final gateway = FakeAuthGateway(
        initialUser: const AuthUser(
          id: '1',
          username: 'admin',
          role: UserRole.admin,
        ),
        currentUserError: const AuthFailure(
          0,
          'Thanigai Stores could not connect to its local services. Select Retry, '
          'or close and reopen the app. Your shop data has not been deleted.',
        ),
      );

      await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('could not connect to its local services'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Clear saved sign-in'), findsOneWidget);
    },
  );

  testWidgets('shows a username and password login with hidden password', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: _StandaloneLoginScreen()));

    expect(find.text('THANIGAI STORES'), findsOneWidget);
    expect(find.text('Grocery Billing System'), findsOneWidget);
    expect(find.text('Username'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.byKey(const Key('loginRoleSelector')), findsNothing);
    expect(
      tester
          .widget<EditableText>(
            find.descendant(
              of: find.byKey(const Key('passwordField')),
              matching: find.byType(EditableText),
            ),
          )
          .obscureText,
      isTrue,
    );
  });

  testWidgets('toggles password visibility', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: _StandaloneLoginScreen()));

    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(
      tester
          .widget<EditableText>(
            find.descendant(
              of: find.byKey(const Key('passwordField')),
              matching: find.byType(EditableText),
            ),
          )
          .obscureText,
      isFalse,
    );
  });

  testWidgets('routes an existing admin session and logs out', (tester) async {
    final gateway = FakeAuthGateway(
      initialUser: const AuthUser(
        id: '1',
        username: 'owner',
        role: UserRole.admin,
      ),
    );
    await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
    await tester.pumpAndSettle();

    expect(find.text('Admin Home'), findsOneWidget);
    expect(find.text('Welcome, owner'), findsOneWidget);
    await tester.tap(find.byKey(const Key('logoutButton')));
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets('resume preserves a live session and clears an expired one', (
    tester,
  ) async {
    final gateway = FakeAuthGateway(
      initialUser: const AuthUser(
        id: '1',
        username: 'owner',
        role: UserRole.admin,
      ),
    );
    await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
    await tester.pumpAndSettle();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Admin Home'), findsOneWidget);
    expect(find.byKey(const Key('openProductsButton')), findsOneWidget);

    gateway.refreshSessionError = const AuthFailure(
      0,
      'Local service temporarily unavailable.',
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Admin Home'), findsOneWidget);

    gateway.refreshSessionError = const AuthFailure(401, 'Token expired.');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets('keeps a saved session active beyond the old 15-minute limit', (
    tester,
  ) async {
    final gateway = FakeAuthGateway(
      initialUser: const AuthUser(
        id: '1',
        username: 'owner',
        role: UserRole.admin,
      ),
    );
    await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
    await tester.pumpAndSettle();

    await tester.pump(const Duration(minutes: 16));
    expect(find.text('Admin Home'), findsOneWidget);
    expect(find.text('Sign in'), findsNothing);
  });

  testWidgets('admin can create a cashier login from the home screen', (
    tester,
  ) async {
    final gateway = FakeAuthGateway(
      initialUser: const AuthUser(
        id: '1',
        username: 'owner',
        role: UserRole.admin,
      ),
    );
    await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('createCashierButton')));
    await tester.pumpAndSettle();
    expect(find.text('Create cashier login'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('cashierUsernameField')), 'a');
    await tester.enterText(
      find.byKey(const Key('cashierPasswordField')),
      'A-strong-cashier-password',
    );
    await tester.tap(find.byKey(const Key('saveCashierButton')));
    await tester.pumpAndSettle();
    expect(gateway.createdCashiers, isEmpty);
    expect(
      find.text('Use 2–64 letters, numbers, dots, _ or -.'),
      findsOneWidget,
    );

    await tester.enterText(find.byKey(const Key('cashierUsernameField')), 'ab');
    await tester.tap(find.byKey(const Key('saveCashierButton')));
    await tester.pumpAndSettle();

    expect(gateway.createdCashiers['ab'], 'A-strong-cashier-password');
    expect(find.text('Cashier login created for ab.'), findsOneWidget);
  });

  testWidgets('Admin can add a product and cashier can only view products', (
    tester,
  ) async {
    final gateway = FakeAuthGateway(
      initialUser: const AuthUser(
        id: '1',
        username: 'owner',
        role: UserRole.admin,
      ),
    );
    await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('openProductsButton')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('addProductButton')), findsOneWidget);
    await tester.tap(find.byKey(const Key('addProductButton')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('productNameField')),
      'Basmati Rice',
    );
    expect(find.byKey(const Key('productHsnCodeField')), findsOneWidget);
    expect(find.byKey(const Key('productGstRateField')), findsOneWidget);
    expect(find.byKey(const Key('productSkuField')), findsNothing);
    expect(find.byKey(const Key('productCategoryField')), findsNothing);
    expect(find.byKey(const Key('productPurchasePriceField')), findsOneWidget);
    expect(find.text('Price per kg / litre (₹)'), findsNothing);
    await tester.enterText(
      find.byKey(const Key('productQuantityField')),
      '100',
    );
    expect(
      find.byKey(const Key('productQuantityIncrementField')),
      findsNothing,
    );
    await tester.enterText(
      find.byKey(const Key('productPurchasePriceField')),
      '50.00',
    );
    await tester.enterText(
      find.byKey(const Key('productOpeningStockQuantityField')),
      '1000',
    );
    await tester.enterText(
      find.byKey(const Key('productSellingPriceField')),
      '8.00',
    );
    expect(find.text('Optional alternate selling units'), findsNothing);
    expect(
      find.byKey(const Key('addAlternateSellingUnitButton')),
      findsNothing,
    );
    expect(find.byKey(const Key('alternateUnitName-0')), findsNothing);
    expect(find.byKey(const Key('productStockField')), findsNothing);
    expect(find.byKey(const Key('productThresholdField')), findsNothing);
    expect(find.byKey(const Key('productGstField')), findsNothing);
    await tester.tap(find.byKey(const Key('saveProductButton')));
    await tester.pumpAndSettle();

    expect(find.text('Basmati Rice'), findsOneWidget);
    expect(find.text('Sell ₹8 / 100 gm'), findsOneWidget);
    expect(find.text('Buy ₹50'), findsOneWidget);
    expect(gateway.productItems.single.openingStockQuantity, '1000');
    expect(gateway.productItems.single.quantityIncrement, isNull);
    expect(gateway.productItems.single.sellingUnits, isEmpty);

    await tester.tap(find.byKey(const Key('editProduct-10')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('productQuantityIncrementField')),
      findsNothing,
    );
    expect(find.text('Optional alternate selling units'), findsNothing);
    expect(
      find.byKey(const Key('addAlternateSellingUnitButton')),
      findsNothing,
    );
    await tester.enterText(
      find.byKey(const Key('productSellingPriceField')),
      '10.00',
    );
    await tester.tap(find.byKey(const Key('saveProductButton')));
    await tester.pumpAndSettle();
    expect(find.text('Sell ₹10 / 100 gm'), findsOneWidget);
    expect(gateway.productItems.single.sellingUnits, isEmpty);

    await tester.pageBack();
    await tester.pumpAndSettle();
    gateway.initialUser = const AuthUser(
      id: '2',
      username: 'till',
      role: UserRole.cashier,
    );
    await tester.pumpWidget(
      MalligaiKadaiApp(
        key: const ValueKey('cashierSession'),
        authGateway: gateway,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openProductsButton')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('addProductButton')), findsNothing);
    expect(find.byKey(const Key('editProduct-10')), findsNothing);
    expect(find.text('Basmati Rice'), findsOneWidget);
    expect(find.text('Buy ₹80.00'), findsNothing);
  });

  testWidgets('product page offers add, delete and Excel import actions', (
    tester,
  ) async {
    final gateway = FakeAuthGateway();
    await tester.pumpWidget(
      MaterialApp(home: ProductScreen(canManage: true, gateway: gateway)),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('importProductsXlsxButton')), findsOneWidget);
    expect(find.text('Import from Excel'), findsOneWidget);
    expect(find.byKey(const Key('addProductButton')), findsOneWidget);
    expect(find.byKey(const Key('deleteProductButton')), findsOneWidget);
    expect(find.byKey(const Key('exportProductsXlsxButton')), findsOneWidget);
  });

  testWidgets('Admin can add and view a product with the Bag selling unit', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final gateway = FakeAuthGateway(
      initialUser: const AuthUser(
        id: '1',
        username: 'owner',
        role: UserRole.admin,
      ),
    );
    await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openProductsButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addProductButton')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('productNameField')),
      'Rice Bag',
    );
    await tester.tap(find.byKey(const Key('productUnitField')));
    await tester.pumpAndSettle();
    expect(find.text('bottle'), findsOneWidget);
    expect(find.text('box'), findsOneWidget);
    expect(find.text('pai'), findsOneWidget);
    await tester.tap(find.text('Bag').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('productQuantityField')), '4');
    await tester.enterText(
      find.byKey(const Key('productSellingPriceField')),
      '5',
    );
    await tester.tap(find.byKey(const Key('saveProductButton')));
    await tester.pumpAndSettle();

    expect(gateway.productItems.single.unit, 'Bag');
    expect(find.text('Sell ₹5 / 4 Bag'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openBillingButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addToCart-10')));
    await tester.pumpAndSettle();
    expect(find.text('Enter Rice Bag quantity'), findsNothing);
    await tester.tap(find.byKey(const Key('saveInvoiceButton')));
    await tester.pumpAndSettle();

    expect(gateway.lastInvoiceItems.single.quantity, '4.000');
    expect(gateway.savedInvoices.values.single.items.single.unit, 'Bag');
  });

  testWidgets('Admin can soft-delete a product from the product list', (
    tester,
  ) async {
    final gateway = FakeAuthGateway(
      initialUser: const AuthUser(
        id: '1',
        username: 'owner',
        role: UserRole.admin,
      ),
    );
    gateway.productItems.add(
      const ProductItem(
        id: '22',
        name: 'Green Gram',
        sku: 'DAL-022',
        category: 'Pulses',
        unit: 'kg',
        purchasePrice: '50.00',
        sellingPrice: '60.00',
        gstRate: '5.00',
      ),
    );
    await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openProductsButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('deleteProductButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('selectProductToDelete-22')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Invoice and financial history will be preserved.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('confirmDeleteProductButton')));
    await tester.pumpAndSettle();

    expect(gateway.removedProductIds, contains('22'));
    expect(find.text('Green Gram'), findsNothing);
  });

  testWidgets('Admin can select all and soft-delete selected products', (
    tester,
  ) async {
    final gateway = FakeAuthGateway();
    gateway.productItems.addAll([
      const ProductItem(
        id: '24',
        name: 'Chana Dal',
        sku: 'DAL-024',
        category: 'Pulses',
        unit: 'kg',
        purchasePrice: '50.00',
        sellingPrice: '60.00',
        gstRate: '5.00',
      ),
      const ProductItem(
        id: '25',
        name: 'Moong Dal',
        sku: 'DAL-025',
        category: 'Pulses',
        unit: 'kg',
        purchasePrice: '55.00',
        sellingPrice: '65.00',
        gstRate: '5.00',
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(home: ProductScreen(canManage: true, gateway: gateway)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('selectProductsForDeletionButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('toggleSelectAllProductsButton')));
    await tester.pumpAndSettle();

    expect(
      tester.widget<Checkbox>(find.byKey(const Key('selectProduct-24'))).value,
      isTrue,
    );
    expect(
      tester.widget<Checkbox>(find.byKey(const Key('selectProduct-25'))).value,
      isTrue,
    );
    expect(find.text('Deselect all'), findsOneWidget);

    await tester.tap(find.byKey(const Key('toggleSelectAllProductsButton')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Checkbox>(find.byKey(const Key('selectProduct-24'))).value,
      isFalse,
    );
    expect(find.text('Select all'), findsOneWidget);

    await tester.tap(find.byKey(const Key('toggleSelectAllProductsButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('deleteSelectedProductsButton')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Invoice and financial history will be preserved.'),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const Key('confirmDeleteSelectedProductsButton')),
    );
    await tester.pumpAndSettle();

    expect(gateway.removedProductIds, ['24', '25']);
    expect(find.text('Chana Dal'), findsNothing);
    expect(find.text('Moong Dal'), findsNothing);
  });

  testWidgets(
    'Admin can edit a selling price without changing product details',
    (tester) async {
      final gateway = FakeAuthGateway(
        initialUser: const AuthUser(
          id: '1',
          username: 'owner',
          role: UserRole.admin,
        ),
      );
      gateway.productItems.add(
        const ProductItem(
          id: '23',
          name: 'Toor Dal',
          sku: '',
          category: 'Pulses',
          unit: 'kg',
          purchasePrice: '50.00',
          sellingPrice: '60.00',
          gstRate: '5.00',
        ),
      );
      await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('openProductsButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('editSellingPrice-23')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('sellingPriceQuickEditField')),
        '72.123456',
      );
      await tester.tap(find.byKey(const Key('saveSellingPriceButton')));
      await tester.pumpAndSettle();

      final updated = gateway.productItems.single;
      expect(updated.sellingPrice, '72.123456');
      expect(updated.name, 'Toor Dal');
      expect(updated.sku, '');
    },
  );

  testWidgets('both roles can build a cart and save an invoice', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final gateway = FakeAuthGateway(
      initialUser: const AuthUser(
        id: '2',
        username: 'till',
        role: UserRole.cashier,
      ),
    );
    gateway.productItems.add(
      const ProductItem(
        id: '31',
        name: 'Red Apple',
        sku: 'FRUIT-31',
        category: 'Fruit',
        unit: 'kg',
        purchasePrice: null,
        sellingPrice: '2.50',
        gstRate: '0.00',
      ),
    );
    await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openBillingButton')));
    await tester.pumpAndSettle();

    expect(find.text('Red Apple'), findsOneWidget);
    await tester.tap(find.byKey(const Key('addToCart-31')));
    await tester.pumpAndSettle();
    expect(find.text('Enter Red Apple quantity'), findsNothing);
    await tester.enterText(find.byKey(const Key('quantityInput-31-kg')), '0.1');
    await tester.pumpAndSettle();
    expect(find.text('₹2.5 / 1 kg'), findsOneWidget);
    expect(find.byKey(const Key('quantityInput-31-kg')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('summary-subtotal'))).data,
      '₹0.25',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('summary-finaltotal'))).data,
      '₹0.25',
    );
    await tester.enterText(find.byKey(const Key('quantityInput-31-kg')), '0.2');
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('summary-subtotal'))).data,
      '₹0.5',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('summary-finaltotal'))).data,
      '₹0.5',
    );

    await tester.tap(find.byKey(const Key('paymentModeField')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Split payment'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('payment-cash')), '0.20');
    await tester.enterText(find.byKey(const Key('payment-upi')), '0.20');
    await tester.tap(find.byKey(const Key('saveInvoiceButton')));
    await tester.pumpAndSettle();
    expect(find.text('Payment total must equal ₹0.5.'), findsOneWidget);
    expect(gateway.lastInvoiceKey, isNull);

    await tester.enterText(find.byKey(const Key('payment-upi')), '0.30');
    await tester.tap(find.byKey(const Key('saveInvoiceButton')));
    await tester.pumpAndSettle();
    expect(find.textContaining('INV-TEST-0001'), findsOneWidget);
    expect(find.byKey(const Key('printSavedInvoiceButton')), findsOneWidget);
    expect(find.byKey(const Key('previewSavedInvoiceButton')), findsOneWidget);
    expect(find.text('Print Invoice'), findsOneWidget);
    expect(find.text('Preview Invoice'), findsOneWidget);
    expect(find.text('Later'), findsNothing);
    expect(gateway.lastInvoiceKey, isNotNull);
    expect(gateway.lastInvoiceKey, matches(RegExp(r'^[0-9a-f-]{36}$')));
    expect(gateway.lastSaleStateCode, '33');
    expect(gateway.lastPayments!.map((payment) => payment.method), [
      'cash',
      'upi',
    ]);
    expect(gateway.lastPayments!.map((payment) => payment.amount), [
      '0.2',
      '0.3',
    ]);
  });

  testWidgets('saved invoice dialog previews and prints without saving again', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final billing = FakeAuthGateway();
    billing.productItems.add(
      const ProductItem(
        id: '90',
        name: 'Tea',
        sku: 'TEA-90',
        category: 'Drinks',
        unit: 'piece',
        purchasePrice: '1.00',
        sellingPrice: '2.50',
        gstRate: '0.00',
      ),
    );
    final printer = FakeReceiptPrinterGateway()
      ..printerSettings = const ReceiptPrinterSettings(
        printerName: 'Thermal',
        printerUrl: 'windows:thermal',
        paperWidthMm: 80,
        printableWidthMm: 72,
      );

    await tester.pumpWidget(
      MaterialApp(
        home: BillingScreen(
          productGateway: billing,
          billingGateway: billing,
          receiptPrinterGateway: printer,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('billingSearchField')), 'Tea');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addToCart-90')));
    await tester.pumpAndSettle();
    expect(find.text('Enter Tea quantity'), findsNothing);
    expect(find.byKey(const Key('quantityInput-90-piece')), findsOneWidget);
    await tester.tap(find.byKey(const Key('saveInvoiceButton')));
    await tester.pumpAndSettle();

    expect(billing.savedInvoices, hasLength(1));
    await tester.tap(find.byKey(const Key('previewSavedInvoiceButton')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.byKey(const Key('receiptPreviewDialog')), findsOneWidget);
    expect(find.byKey(const Key('printReceiptButton')), findsOneWidget);
    expect(find.byKey(const Key('closeReceiptPreviewButton')), findsOneWidget);
    expect(billing.savedInvoices, hasLength(1));
    expect(printer.printedInvoices, isEmpty);
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const Key('printReceiptButton')))
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.byKey(const Key('printReceiptButton')));
    await tester.pump();
    expect(printer.printedInvoices, ['1']);
    expect(billing.savedInvoices, hasLength(1));
  });

  testWidgets('billing opens dedicated bulk order mode', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final gateway = FakeAuthGateway(
      initialUser: const AuthUser(
        id: '2',
        username: 'till',
        role: UserRole.cashier,
      ),
    );
    await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openBillingButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bulkOrderButton')));
    await tester.pumpAndSettle();
    expect(find.text('Bulk Order'), findsOneWidget);
    expect(
      find.byKey(const Key('printBulkOrderInvoiceButton')),
      findsOneWidget,
    );
  });

  testWidgets('bulk order configures HSN and GST per item and totals GST', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final gateway = FakeAuthGateway()..gstEnabled = true;
    gateway.productItems.addAll([
      const ProductItem(
        id: '501',
        name: 'Item Five Percent',
        sku: '',
        category: 'General',
        unit: 'piece',
        sellingPrice: '1.00',
        sellingQuantity: '1.000',
        gstRate: '0.00',
      ),
      const ProductItem(
        id: '502',
        name: 'Item Eighteen Percent',
        sku: '',
        category: 'General',
        unit: 'kg',
        sellingPrice: '1.00',
        sellingQuantity: '1.000',
        gstRate: '0.00',
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: BulkOrderScreen(
          productGateway: gateway,
          billingGateway: gateway,
          receiptPrinterGateway: FakeReceiptPrinterGateway(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bulkAdd-501')));
    await tester.tap(find.byKey(const Key('bulkAdd-502')));
    await tester.pumpAndSettle();

    expect(find.text('Quantity'), findsNWidgets(2));
    expect(find.text('Price'), findsNWidgets(2));
    await tester.enterText(find.byKey(const Key('bulkHsnCode-501')), '1001');
    await tester.enterText(find.byKey(const Key('bulkGstRate-501')), '5');
    await tester.enterText(find.byKey(const Key('bulkHsnCode-502')), '2002');
    await tester.enterText(find.byKey(const Key('bulkGstRate-502')), '18');
    await tester.pumpAndSettle();

    expect(find.text('GST: ₹0.23'), findsOneWidget);
    expect(find.text('CGST: ₹0.115'), findsOneWidget);
    expect(find.text('SGST: ₹0.115'), findsOneWidget);
    expect(find.text('Grand Total: ₹2.23'), findsOneWidget);
  });

  testWidgets('bulk original portions calculate 10, 20 and 30 with GST once', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final gateway = FakeAuthGateway()..gstEnabled = true;
    gateway.productItems.add(
      const ProductItem(
        id: '603',
        name: 'Chilli 6 gm',
        sku: '',
        category: 'General',
        unit: 'g',
        sellingPrice: '10.00',
        sellingQuantity: '6.000',
        gstRate: '5.00',
        hsnCode: '1234',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: BulkOrderScreen(
          productGateway: gateway,
          billingGateway: gateway,
          receiptPrinterGateway: FakeReceiptPrinterGateway(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bulkAdd-603')));
    await tester.pumpAndSettle();
    expect(find.text('Grand Total: ₹10.5'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('bulkQuantity-603')), '2');
    await tester.pumpAndSettle();
    expect(find.text('Grand Total: ₹21'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('bulkQuantity-603')), '3');
    await tester.pumpAndSettle();
    expect(find.text('Grand Total: ₹31.5'), findsOneWidget);
  });

  testWidgets(
    'bulk order shows saved product measurements separately from order quantities',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final gateway = FakeAuthGateway();
      gateway.productItems.addAll(const [
        ProductItem(
          id: '601',
          name: 'Chilli Powder',
          sku: '',
          category: 'Grocery',
          unit: 'g',
          sellingPrice: '50.00',
          sellingQuantity: '100.000',
          gstRate: '0.00',
        ),
        ProductItem(
          id: '602',
          name: 'Rice',
          sku: '',
          category: 'Grocery',
          unit: 'kg',
          sellingPrice: '230.00',
          sellingQuantity: '2.000',
          gstRate: '0.00',
        ),
        ProductItem(
          id: '603',
          name: 'Coffee Powder',
          sku: '',
          category: 'Grocery',
          unit: 'packet',
          sellingPrice: '30.00',
          sellingQuantity: '1.000',
          gstRate: '0.00',
        ),
        ProductItem(
          id: '604',
          name: 'Juice Bottle',
          sku: '',
          category: 'Beverages',
          unit: 'ml',
          sellingPrice: '55.00',
          sellingQuantity: '750.000',
          gstRate: '0.00',
        ),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          home: BulkOrderScreen(
            productGateway: gateway,
            billingGateway: gateway,
            receiptPrinterGateway: FakeReceiptPrinterGateway(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final (productId, unitLabel, priceLabel) in [
        ('601', 'gm', '₹50.00 / 100 gm'),
        ('602', 'kg', '₹230.00 / 2 kg'),
        ('603', 'packet', '₹30.00 / 1 packet'),
        ('604', 'ml', '₹55.00 / 750 ml'),
      ]) {
        expect(
          tester
              .widget<Text>(find.byKey(Key('bulkProductUnit-$productId')))
              .data,
          unitLabel,
        );
        expect(
          tester
              .widget<Text>(find.byKey(Key('bulkProductPriceUnit-$productId')))
              .data,
          priceLabel,
        );
        await tester.tap(find.byKey(Key('bulkAdd-$productId')));
      }
      await tester.pumpAndSettle();

      for (final (productId, measurement) in [
        ('601', '100 gm'),
        ('602', '2 kg'),
        ('603', '1 packet'),
        ('604', '750 ml'),
      ]) {
        expect(
          tester.widget<Text>(find.byKey(Key('bulkUnit-$productId'))).data,
          measurement,
        );
      }

      final quantityField = find.byKey(const Key('bulkQuantity-601'));
      await tester.ensureVisible(quantityField);
      await tester.enterText(quantityField, '50');
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('bulkUnit-601'))).data,
        '100 gm',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('bulkTotals-601'))).data,
        contains('Line Total: ₹2500'),
      );
    },
  );

  testWidgets('billing quantity plus and minus controls update the cart', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final gateway = FakeAuthGateway(
      initialUser: const AuthUser(
        id: '2',
        username: 'till',
        role: UserRole.cashier,
      ),
    );
    gateway.productItems.add(
      const ProductItem(
        id: '44',
        name: '3 Roses',
        sku: '',
        category: 'General',
        unit: 'g',
        sellingPrice: '10.00',
        sellingQuantity: '6.000',
        gstRate: '5.00',
      ),
    );
    await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openBillingButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addToCart-44')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('quantityInput-44-g')))
          .initialValue,
      '1',
    );
    expect(find.text('Item'), findsOneWidget);
    expect(find.text('Qty'), findsOneWidget);
    expect(find.text('Unit'), findsOneWidget);
    expect(find.text('Price'), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    expect(find.text('gm'), findsWidgets);
    await tester.tap(find.byKey(const Key('increaseQuantity-44')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('quantityInput-44-g')))
          .initialValue,
      '2',
    );
    await tester.tap(find.byKey(const Key('decreaseQuantity-44')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('quantityInput-44-g')))
          .initialValue,
      '1',
    );
  });

  testWidgets('weight quantities default by unit and use the kg price once', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final gateway = FakeAuthGateway(
      initialUser: const AuthUser(
        id: '2',
        username: 'till',
        role: UserRole.cashier,
      ),
    );
    gateway.productItems.add(
      const ProductItem(
        id: '34',
        name: 'Rice',
        sku: 'RICE-34',
        category: 'Grains',
        unit: 'kg',
        purchasePrice: null,
        sellingPrice: '80.00',
        gstRate: '0.00',
      ),
    );
    await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openBillingButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addToCart-34')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('quantityInput-34-kg')))
          .initialValue,
      '1',
    );
    expect(find.text('1 kg'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('lineTotal-34'))).data,
      '₹80',
    );

    await tester.tap(find.byKey(const Key('addToCart-34')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('quantityInput-34-kg')))
          .initialValue,
      '2',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('lineTotal-34'))).data,
      '₹160',
    );

    await tester.tap(find.byKey(const Key('addToCart-34')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('quantityInput-34-kg')))
          .initialValue,
      '3',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('summary-subtotal'))).data,
      '₹240',
    );
    await tester.tap(find.byKey(const Key('saveInvoiceButton')));
    await tester.pumpAndSettle();
    expect(gateway.lastInvoiceItems.single.quantity, '3.000');
  });

  testWidgets('configured selling quantity prices proportional weight sales', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final gateway = FakeAuthGateway(
      initialUser: const AuthUser(
        id: '2',
        username: 'till',
        role: UserRole.cashier,
      ),
    );
    gateway.productItems.add(
      const ProductItem(
        id: '42',
        name: 'Rice',
        sku: '',
        category: 'General',
        unit: 'g',
        sellingPrice: '8.00',
        sellingQuantity: '6.000',
        gstRate: '0.00',
      ),
    );
    await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openBillingButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addToCart-42')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('quantityInput-42-g')))
          .initialValue,
      '1',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('lineTotal-42'))).data,
      '₹8',
    );
    await tester.enterText(find.byKey(const Key('quantityInput-42-g')), '250');
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const Key('lineTotal-42'))).data,
      '₹2000',
    );
    await tester.tap(find.byKey(const Key('saveInvoiceButton')));
    await tester.pumpAndSettle();
    expect(gateway.lastInvoiceItems.single.quantity, '1500.000');
  });

  testWidgets('configured volume prices convert ml sales to litres', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final gateway = FakeAuthGateway(
      initialUser: const AuthUser(
        id: '2',
        username: 'till',
        role: UserRole.cashier,
      ),
    );
    gateway.productItems.add(
      const ProductItem(
        id: '43',
        name: 'Oil',
        sku: '',
        category: 'General',
        unit: 'ml',
        sellingPrice: '60.00',
        sellingQuantity: '250.000',
        gstRate: '0.00',
      ),
    );
    await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openBillingButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addToCart-43')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('quantityInput-43-ml')))
          .initialValue,
      '1',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('lineTotal-43'))).data,
      '₹60',
    );
    await tester.enterText(find.byKey(const Key('quantityInput-43-ml')), '2');
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const Key('lineTotal-43'))).data,
      '₹120',
    );
    await tester.tap(find.byKey(const Key('saveInvoiceButton')));
    await tester.pumpAndSettle();
    expect(gateway.lastInvoiceItems.single.quantity, '500.000');
  });

  testWidgets(
    'billing applies discount before Settings GST in inclusive mode',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final gateway = FakeAuthGateway(
        initialUser: const AuthUser(
          id: '2',
          username: 'till',
          role: UserRole.cashier,
        ),
      );
      gateway.gstEnabled = true;
      gateway.gstRate = '5.00';
      gateway.gstPriceMode = 'inclusive';
      gateway.productItems.add(
        const ProductItem(
          id: '32',
          name: 'GST Apple',
          sku: 'FRUIT-32',
          category: 'Fruit',
          unit: 'piece',
          purchasePrice: null,
          sellingPrice: '2.50',
          gstRate: '5.00',
        ),
      );
      await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('openBillingButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('addToCart-32')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('manualGstAmountField')), findsNothing);
      await tester.enterText(
        find.byKey(const Key('discountAmountField')),
        '0.50',
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<Text>(find.byKey(const Key('summary-subtotal'))).data,
        '₹2.5',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('summary-amountbeforegst')))
            .data,
        '₹1.904761904761904761904762',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('summary-discount'))).data,
        '₹0.5',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('summary-gst'))).data,
        '₹0.095238095238095238095238',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('summary-finaltotal'))).data,
        '₹2',
      );
    },
  );

  testWidgets('billing accepts fractional packet quantities', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final gateway = FakeAuthGateway(
      initialUser: const AuthUser(
        id: '2',
        username: 'till',
        role: UserRole.cashier,
      ),
    );
    gateway.productItems.add(
      const ProductItem(
        id: '35',
        name: 'Papad Pack',
        sku: 'PAPAD-35',
        category: 'Snacks',
        unit: 'packet',
        purchasePrice: null,
        sellingPrice: '2.50',
        gstRate: '0.00',
      ),
    );
    await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openBillingButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addToCart-35')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('quantityInput-35-packet')),
      '1.5',
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('lineTotal-35'))).data,
      '₹3.75',
    );

    await tester.tap(find.byKey(const Key('saveInvoiceButton')));
    await tester.pumpAndSettle();
    expect(gateway.lastInvoiceItems.single.quantity, '1.500');
    expect(find.textContaining('Not enough'), findsNothing);
  });

  testWidgets('billing calculates GST from the saved Settings rate', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final gateway =
        FakeAuthGateway(
            initialUser: const AuthUser(
              id: '2',
              username: 'till',
              role: UserRole.cashier,
            ),
          )
          ..gstEnabled = true
          ..gstRate = '5.00';
    gateway.productItems.add(
      const ProductItem(
        id: '33',
        name: 'GST Tea',
        sku: 'TEA-33',
        category: 'Drinks',
        unit: 'piece',
        purchasePrice: null,
        sellingPrice: '10.00',
        gstRate: '5.00',
      ),
    );
    await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openBillingButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addToCart-33')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('manualGstAmountField')), findsNothing);
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<Text>(find.byKey(const Key('summary-amountbeforegst')))
          .data,
      '₹10',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('summary-finaltotal'))).data,
      '₹10.5',
    );
  });

  testWidgets(
    'normal and bulk invoice previews route to separate print workflows',
    (tester) async {
      const normalInvoice = SavedInvoice(
        invoiceNumber: 'INV-NORMAL',
        cashierName: 'cashier',
        subtotal: '10.00',
        grandTotal: '10.00',
        createdAt: '2026-01-01T12:00:00.000Z',
        items: [],
        payments: [],
        replayed: false,
      );
      const bulkInvoice = SavedInvoice(
        invoiceNumber: 'BULK-TEST',
        cashierName: 'cashier',
        subtotal: '4660.00',
        grandTotal: '4660.00',
        createdAt: '2026-01-01T12:00:00.000Z',
        invoiceType: 'bulk',
        items: [],
        payments: [],
        replayed: false,
      );
      final printer = FakeReceiptPrinterGateway();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiptPreviewScreen(
              invoice: normalInvoice,
              printerGateway: printer,
              a4Invoice: false,
              a4Preview: true,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      await tester.tap(find.byKey(const Key('printReceiptButton')));
      await tester.pump();
      expect(printer.printModes, [false]);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiptPreviewScreen(
              invoice: bulkInvoice,
              printerGateway: printer,
              a4Invoice: true,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(
        printer.builtPdfFormats,
        contains((widthMm: 80, printableWidthMm: 72, isA4: true)),
      );
      await tester.tap(find.byKey(const Key('printReceiptButton')));
      await tester.pump();
      expect(printer.printModes, [false, true]);
    },
  );

  test(
    'restores both printer selections through a new gateway instance',
    () async {
      final preferences = _MemoryPrinterPreferences();
      final firstGateway = WindowsReceiptPrinterGateway(
        preferences: preferences,
      );
      await firstGateway.saveSettings(
        const ReceiptPrinterSettings(
          printerName: 'thermal-model',
          printerUrl: 'windows:thermal',
          paperWidthMm: 58,
          printableWidthMm: 54,
          a4Invoices: true,
          a4PrinterName: 'office-model',
          a4PrinterUrl: 'windows:a4',
          a4Orientation: 'landscape',
        ),
      );

      final restartedGateway = WindowsReceiptPrinterGateway(
        preferences: preferences,
      );
      final settings = await restartedGateway.loadSettings();

      expect(settings?.printerName, 'thermal-model');
      expect(settings?.printerUrl, 'windows:thermal');
      expect(settings?.paperWidthMm, 58);
      expect(settings?.targetPrintableWidthMm, 54);
      expect(settings?.a4PrinterName, 'office-model');
      expect(settings?.a4PrinterUrl, 'windows:a4');
      expect(settings?.a4Orientation, 'landscape');
    },
  );

  testWidgets('saved retail preview is A4 while printing remains thermal', (
    tester,
  ) async {
    const invoice = SavedInvoice(
      id: '91',
      invoiceNumber: 'INV-SAVED-00000091',
      cashierName: 'till',
      subtotal: '3.00',
      grandTotal: '3.00',
      createdAt: '2026-10-19T12:30:00.000Z',
      items: [],
      payments: [InvoicePayment(method: 'cash', amount: '3.00')],
      replayed: false,
    );
    final printer = FakeReceiptPrinterGateway();
    printer.printerSettings = const ReceiptPrinterSettings(
      printerName: 'Thermal',
      printerUrl: 'windows:thermal',
      paperWidthMm: 80,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReceiptPreviewScreen(
            invoice: invoice,
            printerGateway: printer,
            a4Preview: true,
          ),
        ),
      ),
    );
    await tester.pump();

    final dialog = tester.widget<Dialog>(
      find.byKey(const Key('receiptPreviewDialog')),
    );
    expect(dialog.backgroundColor, const Color(0xFFF1EEE8));
    expect(find.byKey(const Key('closeReceiptPreviewButton')), findsOneWidget);
    expect(find.byKey(const Key('saveInvoicePdfButton')), findsOneWidget);
    expect(find.byKey(const Key('printReceiptButton')), findsOneWidget);
    final preview = tester.widget<PdfPreview>(
      find.byKey(const Key('receiptPdfPreview')),
    );
    final initialFormat = preview.initialPageFormat;
    expect(initialFormat, isNotNull);
    expect(initialFormat!.width, closeTo(PdfPageFormat.a4.width, 0.01));
    expect(preview.pageFormats.keys, ['A4 portrait']);
    await tester.pump(const Duration(milliseconds: 500));
    expect(printer.builtPdfPreviewModes, contains(true));
    await tester.tap(find.byKey(const Key('printReceiptButton')));
    await tester.pump();
    expect(printer.printModes, [false]);
    expect(printer.printedInvoices, ['91']);
  });

  testWidgets('routes a cashier to the cashier home after login', (
    tester,
  ) async {
    final gateway = FakeAuthGateway();
    await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('usernameField')), 'cashier');
    await tester.enterText(
      find.byKey(const Key('passwordField')),
      'test-password',
    );
    await tester.tap(find.byKey(const Key('loginButton')));
    await tester.pumpAndSettle();

    expect(find.text('Cashier Home'), findsOneWidget);
    expect(find.text('Welcome, cashier'), findsOneWidget);
    expect(
      find.byKey(const Key('cashierPrimaryNewBillButton')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('openProductsButton')), findsOneWidget);
    expect(find.byKey(const Key('openInvoiceHistoryButton')), findsOneWidget);
    expect(find.byKey(const Key('openSettingsButton')), findsNothing);
    expect(gateway.dashboardCalls, 0);
  });

  testWidgets('admin dashboard uses live reports and admin-only navigation', (
    tester,
  ) async {
    final gateway =
        FakeAuthGateway(
            initialUser: const AuthUser(
              id: '1',
              username: 'owner',
              role: UserRole.admin,
            ),
          )
          ..dashboardData = const DashboardData(
            date: '2026-05-12',
            totalSales: '1350.50',
            invoiceCount: 7,
            stockProductCount: 23,
            paymentSummary: [
              PaymentSummary(method: 'Cash', invoiceCount: 4, amount: '850.50'),
            ],
          );

    await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
    await tester.pumpAndSettle();

    expect(find.text('₹ 1350.5'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
    expect(find.text('23'), findsOneWidget);
    expect(find.text('Stocks'), findsOneWidget);
    expect(find.text('₹ 850.5'), findsOneWidget);
    expect(find.byKey(const Key('openReportsButton')), findsOneWidget);
    expect(find.byKey(const Key('changePasswordButton')), findsOneWidget);
    expect(find.byKey(const Key('openDatabaseBackupButton')), findsNothing);
    expect(find.byKey(const Key('openSettingsButton')), findsOneWidget);
    expect(
      find.byKey(const Key('openReceiptPrinterSettingsButton')),
      findsOneWidget,
    );
    final storeTitle = tester.widget<Text>(
      find.byKey(const Key('mainStoreTitle')),
    );
    expect(storeTitle.textAlign, TextAlign.center);
    expect(
      tester.getCenter(find.byKey(const Key('mainStoreTitle'))).dx,
      closeTo(400, 1),
    );
    expect(gateway.dashboardCalls, 1);
    await tester.tap(find.byKey(const Key('openSettingsButton')));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(find.byKey(const Key('changeShopLogoButton')), findsOneWidget);
    expect(find.byKey(const Key('resetShopLogoButton')), findsOneWidget);
    expect(find.byKey(const Key('gstEnabledSwitch')), findsOneWidget);
    expect(find.byKey(const Key('settingsGstRateField')), findsOneWidget);
    expect(find.byKey(const Key('businessPhoneField')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('settingsGstRateField')), '18');
    await tester.ensureVisible(find.byKey(const Key('saveGstSettingsButton')));
    await tester.tap(find.byKey(const Key('saveGstSettingsButton')));
    await tester.pumpAndSettle();
    expect(gateway.gstRate, '18');
  });

  testWidgets('dashboard opens printer settings from its navigation', (
    tester,
  ) async {
    final gateway = FakeAuthGateway(
      initialUser: const AuthUser(
        id: '1',
        username: 'owner',
        role: UserRole.admin,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AdminHomeScreen(
          user: gateway.initialUser!,
          onLogout: () async {},
          onCreateCashier: gateway.createCashier,
          productGateway: gateway,
          billingGateway: gateway,
          receiptPrinterGateway: FakeReceiptPrinterGateway(),
          reportsGateway: gateway,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('openReceiptPrinterSettingsButton')));
    await tester.pumpAndSettle();

    expect(find.text('Printer settings'), findsOneWidget);
    expect(find.byKey(const Key('rollPrinterDropdown')), findsOneWidget);
    final normalPrinterDropdown = tester
        .widget<DropdownButtonFormField<String>>(
          find.byKey(const Key('rollPrinterDropdown')),
        );
    expect(normalPrinterDropdown.decoration.labelText, 'Normal Bill Printer');
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('a4PrinterDropdown')), findsOneWidget);
    final bulkPrinterDropdown = tester.widget<DropdownButtonFormField<String>>(
      find.byKey(const Key('a4PrinterDropdown')),
    );
    expect(bulkPrinterDropdown.decoration.labelText, 'Bulk Order Printer');
  });

  testWidgets('dashboard adapts between desktop sidebar and mobile drawer', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    final gateway = FakeAuthGateway(
      initialUser: const AuthUser(
        id: '1',
        username: 'owner',
        role: UserRole.admin,
      ),
    );

    tester.view.physicalSize = const Size(1440, 900);
    await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
    await tester.pumpAndSettle();
    expect(find.text('Cashier Management'), findsOneWidget);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(600, 900);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byTooltip('Open navigation'), findsOneWidget);
    expect(find.text('Cashier Management'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('Open navigation'));
    await tester.pumpAndSettle();
    expect(find.text('Cashier Management'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows login errors without leaving the login screen', (
    tester,
  ) async {
    final gateway = FakeAuthGateway(
      loginError: const AuthFailure(401, 'Invalid username or password.'),
    );
    await tester.pumpWidget(MalligaiKadaiApp(authGateway: gateway));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('usernameField')), 'owner');
    await tester.enterText(
      find.byKey(const Key('passwordField')),
      'wrong-password',
    );
    await tester.tap(find.byKey(const Key('loginButton')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('loginError')), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
  });
}

class _StandaloneLoginScreen extends StatelessWidget {
  const _StandaloneLoginScreen();

  @override
  Widget build(BuildContext context) {
    return LoginScreen(
      onLogin: (username, _) async =>
          AuthUser(id: '1', username: username, role: UserRole.admin),
    );
  }
}

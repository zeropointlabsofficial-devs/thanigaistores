import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../products/product_gateway.dart';
import 'billing_gateway.dart';
import 'receipt_preview_screen.dart';
import 'receipt_printer.dart';
import '../shared/decimal_amount.dart';

class BulkOrderScreen extends StatefulWidget {
  const BulkOrderScreen({
    super.key,
    required this.productGateway,
    required this.billingGateway,
    required this.receiptPrinterGateway,
    this.editingInvoice,
  });

  final ProductGateway productGateway;
  final BillingGateway billingGateway;
  final ReceiptPrinterGateway receiptPrinterGateway;
  final SavedInvoice? editingInvoice;

  @override
  State<BulkOrderScreen> createState() => _BulkOrderScreenState();
}

class _BulkOrderScreenState extends State<BulkOrderScreen> {
  final _search = TextEditingController();
  final _businessName = TextEditingController();
  final _customerAddress = TextEditingController();
  final _customerGstin = TextEditingController();
  final _placeOfSupply = TextEditingController();
  final _cart = <String, Map<String, Object>>{};
  var _products = <ProductItem>[];
  String _saleStateCode = '33';
  bool _saving = false;
  bool _gstEnabled = false;
  String? _error;
  String _shopStateCode = '33';
  String _paymentMode = 'cash';
  final _splitAmounts = <String, TextEditingController>{
    'cash': TextEditingController(),
    'upi': TextEditingController(),
    'card': TextEditingController(),
  };

  @override
  void initState() {
    super.initState();
    if (widget.editingInvoice == null) {
      _load('');
      _loadSettings();
    } else {
      _loadEditingInvoice(widget.editingInvoice!);
      _loadSettings();
    }
  }

  Future<void> _loadSettings() async {
    try {
      final settings = await widget.billingGateway.getGstSettings();
      if (mounted) {
        setState(() {
          _shopStateCode = settings.stateCode;
          _gstEnabled = settings.gstEnabled;
        });
      }
    } on BillingFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _load(String search) async {
    try {
      final products = await widget.productGateway.searchProducts(search);
      if (mounted) setState(() => _products = products);
    } on ProductFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _loadEditingInvoice(SavedInvoice invoice) async {
    try {
      final products = await widget.productGateway.searchProducts('');
      if (!mounted) return;
      final byId = {for (final product in products) product.id: product};
      final cart = <String, Map<String, Object>>{};
      for (final item in invoice.items) {
        final product = byId[item.productId];
        if (product == null) {
          throw const ProductFailure(
            'A saved bulk-order product is no longer available.',
          );
        }
        final actualQuantity = DecimalAmount.tryParse(item.quantity);
        final portion = item.priceBasisQuantity == null
            ? null
            : DecimalAmount.tryParse(item.priceBasisQuantity!);
        final billingQuantity = portion == null
            ? actualQuantity?.toString()
            : DecimalAmount.ratio(
                actualQuantity ?? DecimalAmount.zero,
                portion,
              ).toString();
        if (actualQuantity == null ||
            actualQuantity.compareTo(DecimalAmount.zero) <= 0 ||
            billingQuantity == null ||
            billingQuantity == '0') {
          throw const BillingFailure(
            'A saved bulk-order quantity could not be restored.',
          );
        }
        cart[product.id] = {
          'product': product,
          'quantity': billingQuantity,
          'unitPrice': item.unitPrice,
          'hsnCode': item.hsnCode,
          'gstRate': item.gstRate,
        };
      }
      setState(() {
        _products = products;
        _cart
          ..clear()
          ..addAll(cart);
        _businessName.text = invoice.customerName;
        _customerAddress.text = invoice.customerAddress;
        _customerGstin.text = invoice.customerGstin;
        _placeOfSupply.text = invoice.placeOfSupply;
        _saleStateCode = invoice.saleStateCode;
        if (invoice.payments.length == 1) {
          _paymentMode = invoice.payments.single.method;
          for (final controller in _splitAmounts.values) {
            controller.clear();
          }
        } else {
          _paymentMode = 'split';
          for (final method in const ['cash', 'upi', 'card']) {
            final payment = invoice.payments.where(
              (value) => value.method == method,
            );
            _splitAmounts[method]!.text = payment.isEmpty
                ? ''
                : payment.first.amount;
          }
        }
      });
    } on ProductFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on BillingFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  DecimalAmount? _gstRate(String value) => DecimalAmount.tryParse(value.trim());

  String _money(DecimalAmount amount) => amount.toString();

  BigInt _quantityMilli(String value) {
    if (!RegExp(r'^\d+(?:\.\d{0,3})?$').hasMatch(value.trim())) {
      return BigInt.zero;
    }
    final parts = value.trim().split('.');
    return BigInt.parse(parts[0]) * BigInt.from(1000) +
        BigInt.parse((parts.length > 1 ? parts[1] : '').padRight(3, '0'));
  }

  DecimalAmount _billingPortionAmount(Map<String, Object> item) {
    final quantity = _quantityMilli(item['quantity'] as String);
    final price = DecimalAmount.tryParse(item['unitPrice'] as String);
    if (price == null || price.compareTo(DecimalAmount.zero) <= 0) {
      return DecimalAmount.zero;
    }
    return price.times(quantity).dividedBy(BigInt.from(1000));
  }

  ({DecimalAmount taxable, DecimalAmount gst}) _taxFor(
    DecimalAmount amount,
    String rate,
  ) {
    final gstRate = _gstRate(rate);
    if (!_gstEnabled ||
        gstRate == null ||
        gstRate.compareTo(DecimalAmount.zero) == 0) {
      return (taxable: amount, gst: DecimalAmount.zero);
    }
    final taxable = amount;
    final gst = DecimalAmount.ratio(
      taxable * gstRate,
      DecimalAmount.parse('100'),
    );
    return (taxable: taxable, gst: gst);
  }

  DecimalAmount get _subtotal => _cart.values.fold(
    DecimalAmount.zero,
    (sum, item) => sum + _billingPortionAmount(item),
  );

  DecimalAmount get _taxable => _cart.values.fold(
    DecimalAmount.zero,
    (sum, item) =>
        sum +
        _taxFor(_billingPortionAmount(item), item['gstRate'] as String).taxable,
  );

  DecimalAmount get _gst => _cart.values.fold(
    DecimalAmount.zero,
    (sum, item) =>
        sum +
        _taxFor(_billingPortionAmount(item), item['gstRate'] as String).gst,
  );

  DecimalAmount get _grandTotal => _taxable + _gst;

  DecimalAmount get _cgst => _saleStateCode == _shopStateCode
      ? _gst.dividedBy(BigInt.from(2))
      : DecimalAmount.zero;

  DecimalAmount get _sgst =>
      _saleStateCode == _shopStateCode ? _gst - _cgst : DecimalAmount.zero;

  DecimalAmount get _igst =>
      _saleStateCode == _shopStateCode ? DecimalAmount.zero : _gst;

  void _add(ProductItem product) {
    setState(() {
      _cart.putIfAbsent(
        product.id,
        () => {
          'product': product,
          'quantity': '1',
          'unitPrice': product.sellingPrice,
          'hsnCode': product.hsnCode,
          'gstRate': product.gstRate,
        },
      );
    });
  }

  Future<void> _print(SavedInvoice invoice) async {
    await showDialog<void>(
      context: context,
      builder: (_) => ReceiptPreviewScreen(
        invoice: invoice,
        printerGateway: widget.receiptPrinterGateway,
        a4Invoice: true,
      ),
    );
  }

  Future<void> _save() async {
    if (_cart.isEmpty || _saving) return;
    if (_businessName.text.trim().isEmpty) {
      setState(() => _error = 'Enter a Business Name.');
      return;
    }
    for (final item in _cart.values) {
      final quantity = item['quantity'] as String;
      final price = item['unitPrice'] as String;
      final hsnCode = (item['hsnCode'] as String).trim();
      final gstRate = item['gstRate'] as String;
      if (_quantityMilli(quantity) <= BigInt.zero) {
        setState(() => _error = 'Enter a valid quantity for every product.');
        return;
      }
      final parsedPrice = DecimalAmount.tryParse(price);
      if (parsedPrice == null ||
          parsedPrice.compareTo(DecimalAmount.zero) <= 0) {
        setState(() => _error = 'Enter a valid Price for every product.');
        return;
      }
      if (hsnCode.length > 20 || !RegExp(r'^[A-Za-z0-9]*$').hasMatch(hsnCode)) {
        setState(() => _error = 'Enter a valid HSN code (letters or digits).');
        return;
      }
      if (hsnCode.isEmpty) {
        setState(() => _error = 'Enter an HSN code for every product.');
        return;
      }
      final parsedGstRate = _gstRate(gstRate);
      if (gstRate.trim().isEmpty ||
          parsedGstRate == null ||
          parsedGstRate < DecimalAmount.zero ||
          parsedGstRate > DecimalAmount.parse('100')) {
        setState(
          () => _error = 'Enter a GST Rate from 0 to 100% for every product. Enter 0 for an explicitly exempt item.',
        );
        return;
      }
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final items = _cart.entries
          .map((entry) {
            final product = entry.value['product'] as ProductItem;
            return InvoiceCartItem(
              productId: product.id,
              quantity: entry.value['quantity'] as String,
              unitPrice: entry.value['unitPrice'] as String,
              sellingUnit: 'Original Unit',
              hsnCode: (entry.value['hsnCode'] as String).trim(),
              gstRate: entry.value['gstRate'] as String,
            );
          })
          .toList(growable: false);
      final payments = <InvoicePayment>[];
      if (_paymentMode == 'split') {
        for (final method in const ['cash', 'upi', 'card']) {
          final text = _splitAmounts[method]!.text.trim();
          if (text.isEmpty) continue;
          final amount = DecimalAmount.tryParse(text);
          if (amount == null || amount.compareTo(DecimalAmount.zero) <= 0) {
            setState(() => _error = 'Payment amounts must be positive.');
            return;
          }
          payments.add(
            InvoicePayment(method: method, amount: amount.toString()),
          );
        }
      } else {
        payments.add(
          InvoicePayment(method: _paymentMode, amount: _money(_grandTotal)),
        );
      }
      final paymentTotal = payments.fold(
        DecimalAmount.zero,
        (sum, payment) =>
            sum +
            (DecimalAmount.tryParse(payment.amount) ?? DecimalAmount.zero),
      );
      if (payments.isEmpty || paymentTotal.compareTo(_grandTotal) != 0) {
        setState(
          () => _error = 'Payment total must equal ₹${_money(_grandTotal)}.',
        );
        return;
      }
      final invoice = widget.editingInvoice == null
          ? await widget.billingGateway.createInvoice(
              idempotencyKey: const Uuid().v4(),
              items: items,
              saleStateCode: _saleStateCode,
              discountAmount: '0.00',
              gstAmount: '0.00',
              payments: payments,
              invoiceType: 'bulk',
              customerName: _businessName.text.trim(),
              customerAddress: _customerAddress.text,
              customerGstin: _customerGstin.text,
              placeOfSupply: _placeOfSupply.text,
            )
          : await widget.billingGateway.updateInvoice(
              id: widget.editingInvoice!.id,
              idempotencyKey: const Uuid().v4(),
              items: items,
              saleStateCode: _saleStateCode,
              discountAmount: '0.00',
              payments: payments,
              invoiceType: 'bulk',
              customerName: _businessName.text.trim(),
              customerAddress: _customerAddress.text,
              customerGstin: _customerGstin.text,
              placeOfSupply: _placeOfSupply.text,
            );
      if (!mounted) return;
      if (widget.editingInvoice != null) {
        setState(() => _saving = false);
        Navigator.of(context).pop(true);
        return;
      }
      setState(() {
        _cart.clear();
        _saving = false;
      });
      if (!mounted) return;
      await _print(invoice);
    } on BillingFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not save the bulk order.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _businessName.dispose();
    _customerAddress.dispose();
    _customerGstin.dispose();
    _placeOfSupply.dispose();
    for (final controller in _splitAmounts.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final grand = _grandTotal;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.editingInvoice == null ? 'Bulk Order' : 'Edit Bulk Invoice',
        ),
        actions: [
          TextButton(
            key: const Key('printBulkOrderInvoiceButton'),
            onPressed: _cart.isEmpty || _saving ? null : _save,
            child: Text(
              widget.editingInvoice == null
                  ? 'Print Bulk Order Invoice'
                  : 'Save Bulk Invoice Changes',
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: Row(
        children: [
          Expanded(
            flex: 5,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const Key('bulkProductSearch'),
                    controller: _search,
                    decoration: const InputDecoration(
                      labelText: 'Search products',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: _load,
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: ListView.builder(
                      itemCount: _products.length,
                      itemBuilder: (_, index) {
                        final product = _products[index];
                        return ListTile(
                          title: Text(product.name),
                          subtitle: Text(
                            displayProductUnit(product.unit),
                            key: Key('bulkProductUnit-${product.id}'),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '₹${product.sellingPrice} / '
                                '${formatSellingQuantity(product.sellingQuantity)} '
                                '${displayProductUnit(product.unit)}',
                                key: Key('bulkProductPriceUnit-${product.id}'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              IconButton(
                                key: Key('bulkAdd-${product.id}'),
                                onPressed: () => _add(product),
                                icon: const Icon(Icons.add_circle_outline),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            flex: 7,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _businessName,
                      decoration: const InputDecoration(
                        labelText: 'Business Name',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _customerAddress,
                      decoration: const InputDecoration(
                        labelText: 'Business address',
                        border: OutlineInputBorder(),
                      ),
                      maxLines: 2,
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _customerGstin,
                      decoration: const InputDecoration(
                        labelText: 'Business GSTIN',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _placeOfSupply,
                      decoration: const InputDecoration(
                        labelText: 'Place of supply',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      key: const Key('bulkSaleStateCode'),
                      initialValue: _saleStateCode,
                      decoration: const InputDecoration(
                        labelText: 'Place of supply state',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: '33',
                          child: Text('Tamil Nadu (33)'),
                        ),
                        DropdownMenuItem(
                          value: '32',
                          child: Text('Kerala (32)'),
                        ),
                        DropdownMenuItem(
                          value: '29',
                          child: Text('Karnataka (29)'),
                        ),
                        DropdownMenuItem(
                          value: '01',
                          child: Text('Jammu and Kashmir (01)'),
                        ),
                        DropdownMenuItem(
                          value: '07',
                          child: Text('Delhi (07)'),
                        ),
                        DropdownMenuItem(
                          value: '27',
                          child: Text('Maharashtra (27)'),
                        ),
                      ],
                      onChanged: (value) =>
                          setState(() => _saleStateCode = value ?? '33'),
                    ),
                    const SizedBox(height: 12),
                    if (widget.editingInvoice != null) ...[
                      DropdownButtonFormField<String>(
                        key: const Key('bulkPaymentMode'),
                        initialValue: _paymentMode,
                        decoration: const InputDecoration(
                          labelText: 'Payment method',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'cash', child: Text('Cash')),
                          DropdownMenuItem(value: 'upi', child: Text('UPI')),
                          DropdownMenuItem(value: 'card', child: Text('Card')),
                          DropdownMenuItem(
                            value: 'split',
                            child: Text('Split payment'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setState(() => _paymentMode = value);
                          }
                        },
                      ),
                      if (_paymentMode == 'split')
                        for (final method in const ['cash', 'upi', 'card'])
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: TextField(
                              key: Key('bulkPayment-$method'),
                              controller: _splitAmounts[method],
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: InputDecoration(
                                labelText:
                                    '${method[0].toUpperCase()}${method.substring(1)} amount',
                                border: const OutlineInputBorder(),
                              ),
                            ),
                          ),
                      const SizedBox(height: 12),
                    ],
                    for (final entry in _cart.entries)
                      _BulkCartRow(
                        product: entry.value['product'] as ProductItem,
                        quantity: entry.value['quantity'] as String,
                        unitPrice: entry.value['unitPrice'] as String,
                        hsnCode: entry.value['hsnCode'] as String,
                        gstRate: entry.value['gstRate'] as String,
                        taxableAmount: _taxFor(
                          _billingPortionAmount(entry.value),
                          entry.value['gstRate'] as String,
                        ).taxable,
                        gstAmount: _taxFor(
                          _billingPortionAmount(entry.value),
                          entry.value['gstRate'] as String,
                        ).gst,
                        amount: _billingPortionAmount(entry.value),
                        onFieldChanged: (field, value) {
                          setState(() => entry.value[field] = value);
                        },
                        onRemove: () => setState(() => _cart.remove(entry.key)),
                      ),
                    const Divider(),
                    Text('Subtotal: ₹${_money(_subtotal)}'),
                    Text('Taxable Amount: ₹${_money(_taxable)}'),
                    Text('GST: ₹${_money(_gst)}'),
                    if (_cgst > DecimalAmount.zero)
                      Text('CGST: ₹${_money(_cgst)}'),
                    if (_sgst > DecimalAmount.zero)
                      Text('SGST: ₹${_money(_sgst)}'),
                    if (_igst > DecimalAmount.zero)
                      Text('IGST: ₹${_money(_igst)}'),
                    Text(
                      'Grand Total: ₹${_money(grand)}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    if (_error != null)
                      Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BulkCartRow extends StatelessWidget {
  const _BulkCartRow({
    required this.product,
    required this.quantity,
    required this.unitPrice,
    required this.hsnCode,
    required this.gstRate,
    required this.taxableAmount,
    required this.gstAmount,
    required this.amount,
    required this.onFieldChanged,
    required this.onRemove,
  });

  final ProductItem product;
  final String quantity;
  final String unitPrice;
  final String hsnCode;
  final String gstRate;
  final DecimalAmount taxableAmount;
  final DecimalAmount gstAmount;
  final DecimalAmount amount;
  final void Function(String field, String value) onFieldChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        '${formatSellingQuantity(product.sellingQuantity)} '
                        '${displayProductUnit(product.unit)}',
                        key: Key('bulkUnit-${product.id}'),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: Key('bulkRemove-${product.id}'),
                  onPressed: onRemove,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _field(
                  field: 'quantity',
                  label: 'Quantity',
                  value: quantity,
                  width: 100,
                  decimal: true,
                ),
                _field(
                  field: 'unitPrice',
                  label: 'Price',
                  value: unitPrice,
                  width: 120,
                  decimal: true,
                  prefix: '₹',
                ),
                _field(
                  field: 'hsnCode',
                  label: 'HSN Code',
                  value: hsnCode,
                  width: 125,
                ),
                _field(
                  field: 'gstRate',
                  label: 'GST Rate (%)',
                  value: gstRate,
                  width: 120,
                  decimal: true,
                ),
              ],
            ),
            if (hsnCode.trim().isEmpty || gstRate.trim().isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Missing: ${[if (hsnCode.trim().isEmpty) 'HSN Code', if (gstRate.trim().isEmpty) 'GST Rate'].join(', ')}',
                  key: Key('bulkMissingDetails-$product.id'),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Text(
              'Taxable: ₹${_formatMoney(taxableAmount)} · '
              'GST: ₹${_formatMoney(gstAmount)} · '
              'Line Total: ₹${_formatMoney(taxableAmount + gstAmount)}',
              key: Key('bulkTotals-${product.id}'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field({
    required String field,
    required String label,
    required String value,
    required double width,
    bool decimal = false,
    String? prefix,
  }) => SizedBox(
    width: width,
    child: TextFormField(
      initialValue: value,
      key: Key(
        'bulk${field[0].toUpperCase()}${field.substring(1)}-${product.id}',
      ),
      keyboardType: decimal
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: label,
        prefixText: prefix,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      onChanged: (value) => onFieldChanged(field, value),
    ),
  );
}

String _formatMoney(DecimalAmount amount) => amount.toString();

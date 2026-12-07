import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'billing_gateway.dart';
import 'receipt_preview_screen.dart';
import 'receipt_printer.dart';
import '../products/product_gateway.dart';
import 'bulk_order_screen.dart';

class BillingScreen extends StatefulWidget {
  const BillingScreen({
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
  State<BillingScreen> createState() => _BillingScreenState();
}

BigInt? _parseQuantityInput(String value) {
  final trimmed = value.trim();
  if (!RegExp(r'^\d+(?:\.\d{0,3})?$').hasMatch(trimmed)) return null;
  final parts = trimmed.split('.');
  return BigInt.parse(parts[0]) * BigInt.from(1000) +
      BigInt.parse((parts.length > 1 ? parts[1] : '').padRight(3, '0'));
}

String _displayQuantity(_CartLine line) {
  final quantityMilli = BigInt.from(line.quantityMilli);
  final value =
      '${quantityMilli ~/ BigInt.from(1000)}.'
      '${(quantityMilli % BigInt.from(1000)).toString().padLeft(3, '0')}';
  return value.replaceFirst(RegExp(r'\.?0+$'), '');
}

String _originalUnitLabel(ProductItem product) =>
    displayProductUnit(product.unit);

enum _LinePriceMode {
  originalPortion,
  measurementPortion,
  configuredUnit,
  derivedPack,
  legacyUnitPrice,
}

class _CartLine {
  const _CartLine(
    this.product,
    this.quantityMilli,
    this.unitPrice, {
    required this.sellingUnit,
    required this.packSize,
    required this.unitMeasurement,
    required this.conversionFactorMilli,
    required this.priceBasisQuantityMilli,
    required this.priceBasisPrice,
    required this.priceMode,
    required this.quantityIncrementMilli,
    this.editingSavedLineTotalCents,
    this.editingSavedQuantityMilli,
    this.usesOriginalUnitPricing = false,
    this.usesLegacyOriginalMeasurementPricing = false,
    this.hsnCode,
    this.gstRate,
  });

  final ProductItem product;
  final int quantityMilli;
  final String unitPrice;
  final String sellingUnit;
  final String packSize;
  final String unitMeasurement;
  final int conversionFactorMilli;
  final int priceBasisQuantityMilli;
  final String priceBasisPrice;
  final _LinePriceMode priceMode;
  final int quantityIncrementMilli;
  final BigInt? editingSavedLineTotalCents;
  final int? editingSavedQuantityMilli;
  final bool usesOriginalUnitPricing;
  final bool usesLegacyOriginalMeasurementPricing;
  final String? hsnCode;
  final String? gstRate;

  String get selectedUnit => product.unit;

  _CartLine withQuantity(
    int value, {
    bool? usesLegacyOriginalMeasurementPricing,
    int? quantityIncrementMilli,
    BigInt? editingSavedLineTotalCents,
    int? editingSavedQuantityMilli,
  }) => _CartLine(
    product,
    value,
    unitPrice,
    sellingUnit: sellingUnit,
    packSize: packSize,
    unitMeasurement: unitMeasurement,
    conversionFactorMilli: conversionFactorMilli,
    priceBasisQuantityMilli: priceBasisQuantityMilli,
    priceBasisPrice: priceBasisPrice,
    priceMode: priceMode,
    quantityIncrementMilli:
        quantityIncrementMilli ?? this.quantityIncrementMilli,
    editingSavedLineTotalCents:
        editingSavedLineTotalCents ?? this.editingSavedLineTotalCents,
    editingSavedQuantityMilli:
        editingSavedQuantityMilli ?? this.editingSavedQuantityMilli,
    usesOriginalUnitPricing: usesOriginalUnitPricing,
    usesLegacyOriginalMeasurementPricing:
        usesLegacyOriginalMeasurementPricing ??
        this.usesLegacyOriginalMeasurementPricing,
    hsnCode: hsnCode,
    gstRate: gstRate,
  );
}

class _BillingScreenState extends State<BillingScreen> {
  final _searchController = TextEditingController();
  final _discountController = TextEditingController(text: '0.00');
  final _uuid = const Uuid();
  Timer? _searchDebounce;
  List<ProductItem> _results = [];
  final Map<String, _CartLine> _cart = {};
  final Set<String> _invalidQuantityIds = {};
  bool _isSearching = false;
  bool _isSaving = false;
  bool _isClearing = false;
  String? _searchError;
  String? _billingError;
  String? _pendingIdempotencyKey;
  int _searchGeneration = 0;
  GstSettings? _gstSettings;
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
      _searchProducts();
    } else {
      _loadEditingInvoice(widget.editingInvoice!);
    }
    _loadGstSettings();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _discountController.dispose();
    for (final controller in _splitAmounts.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadGstSettings() async {
    try {
      final settings = await widget.billingGateway.getGstSettings();
      if (mounted) {
        setState(() {
          _gstSettings = settings;
        });
      }
    } on BillingFailure catch (error) {
      if (mounted) setState(() => _billingError = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _billingError = 'Could not load shop tax settings.');
      }
    }
  }

  Future<void> _searchProducts() async {
    final generation = ++_searchGeneration;
    setState(() {
      _isSearching = true;
      _searchError = null;
    });
    try {
      final products = await widget.productGateway.searchProducts(
        _searchController.text,
      );
      if (mounted && generation == _searchGeneration) {
        setState(() {
          _results = products;
          _isSearching = false;
        });
      }
    } on ProductFailure catch (error) {
      if (mounted && generation == _searchGeneration) {
        setState(() {
          _searchError = error.message;
          _isSearching = false;
        });
      }
    } catch (_) {
      if (mounted && generation == _searchGeneration) {
        setState(() {
          _searchError = 'Could not search products. Please try again.';
          _isSearching = false;
        });
      }
    }
  }

  Future<void> _loadEditingInvoice(SavedInvoice invoice) async {
    try {
      final products = await widget.productGateway.searchProducts('');
      final productsById = {
        for (final product in products) product.id: product,
      };
      final editedCart = <String, _CartLine>{};
      for (final item in invoice.items) {
        final product = productsById[item.productId];
        final quantity = _tryQuantityMilli(item.quantity);
        final savedSellingUnit = item.sellingUnit;
        final isOriginalUnitSentinel =
            savedSellingUnit?.toLowerCase() == 'original unit';
        final usesOriginalUnitPricing =
            product != null && isOriginalUnitSentinel;
        final usesLegacyOriginalMeasurementPricing =
            product != null &&
            !usesOriginalUnitPricing &&
            (savedSellingUnit == null ||
                _isProductUnitLabel(item.unit, savedSellingUnit));
        final unitPriceMicros = _tryUnitPriceMicros(item.unitPrice);
        final savedPackSize = item.packSize ?? '1.000';
        final savedConversionFactor = item.conversionFactor ?? savedPackSize;
        final savedPriceBasisQuantity =
            item.priceBasisQuantity ?? savedPackSize;
        final hasSavedPriceBasis =
            item.conversionFactor != null &&
            item.priceBasisQuantity != null &&
            item.priceBasisType != null &&
            item.priceBasisPrice != null;
        if (product == null ||
            quantity == null ||
            quantity <= BigInt.zero ||
            unitPriceMicros == null) {
          throw const BillingFailure(
            'A product or saved selling-unit value from this invoice is no longer available for editing.',
          );
        }
        if (unitPriceMicros <= BigInt.zero) {
          throw const BillingFailure(
            'A saved product price could not be restored for editing.',
          );
        }
        final savedLineTotalCents = _tryPriceCents(item.lineTotal);
        if (savedLineTotalCents == null || savedLineTotalCents < BigInt.zero) {
          throw const BillingFailure(
            'A saved invoice line total could not be restored for editing.',
          );
        }
        if (!hasSavedPriceBasis) {
          final originalLine = _originalLineForEditing(
            product,
            hsnCode: item.hsnCode,
            gstRate: invoice.invoiceType == 'bulk'
                ? item.gstRate
                : product.gstRate,
          );
          final unitToRebuild = usesLegacyOriginalMeasurementPricing
              ? product.unit
              : savedSellingUnit ?? 'Original Unit';
          final rebuiltLine = _buildSellingUnitLine(
            originalLine,
            unitToRebuild,
          );
          editedCart[product.id] = rebuiltLine.withQuantity(
            quantity.toInt(),
            usesLegacyOriginalMeasurementPricing:
                usesLegacyOriginalMeasurementPricing,
            quantityIncrementMilli: 1000,
            editingSavedLineTotalCents: savedLineTotalCents,
            editingSavedQuantityMilli: quantity.toInt(),
          );
          continue;
        }
        final snapshotPriceMode = switch (item.priceBasisType) {
          'original_portion' =>
            _isMeasurementUnit(savedSellingUnit ?? '')
                ? _LinePriceMode.measurementPortion
                : _LinePriceMode.originalPortion,
          'configured_unit' => _LinePriceMode.configuredUnit,
          'derived_pack' => _LinePriceMode.derivedPack,
          _ => _LinePriceMode.legacyUnitPrice,
        };
        final savedUnitPrice = item.unitPrice;
        editedCart[product.id] = _CartLine(
          product,
          quantity.toInt(),
          savedUnitPrice,
          sellingUnit: usesOriginalUnitPricing
              ? _originalUnitLabel(product)
              : savedSellingUnit ?? 'Original Unit',
          packSize: savedPackSize,
          unitMeasurement:
              item.unitMeasurement ??
              '${formatSellingQuantity(savedPackSize)} ${displayProductUnit(item.unit)}',
          conversionFactorMilli:
              _tryQuantityMilli(savedConversionFactor)?.toInt() ?? 1000,
          priceBasisQuantityMilli:
              _tryQuantityMilli(savedPriceBasisQuantity)?.toInt() ?? 1000,
          priceBasisPrice: item.priceBasisPrice ?? savedUnitPrice,
          priceMode: snapshotPriceMode,
          quantityIncrementMilli: 1000,
          editingSavedLineTotalCents: savedLineTotalCents,
          editingSavedQuantityMilli: quantity.toInt(),
          usesOriginalUnitPricing: usesOriginalUnitPricing,
          usesLegacyOriginalMeasurementPricing:
              usesLegacyOriginalMeasurementPricing,
          hsnCode: item.hsnCode,
          gstRate: invoice.invoiceType == 'bulk'
              ? item.gstRate
              : product.gstRate,
        );
      }
      if (!mounted) return;
      setState(() {
        _results = products;
        _cart
          ..clear()
          ..addAll(editedCart);
        _discountController.text = invoice.discountAmount;
        if (invoice.payments.length == 1) {
          _paymentMode = invoice.payments.single.method;
          for (final controller in _splitAmounts.values) {
            controller.clear();
          }
        } else {
          _paymentMode = 'split';
          for (final method in const ['cash', 'upi', 'card']) {
            final matching = invoice.payments.where(
              (value) => value.method == method,
            );
            _splitAmounts[method]!.text = matching.isEmpty
                ? ''
                : matching.first.amount;
          }
        }
      });
    } on ProductFailure catch (error) {
      if (mounted) setState(() => _billingError = error.message);
    } on BillingFailure catch (error) {
      if (mounted) setState(() => _billingError = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _billingError = 'Could not load products for invoice editing.',
        );
      }
    }
  }

  void _onSearchChanged(String _) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 250), _searchProducts);
  }

  BigInt? _tryPriceCents(String value) {
    final trimmed = value.trim();
    if (!RegExp(r'^\d+(?:\.\d{0,2})?$').hasMatch(trimmed)) return null;
    final parts = trimmed.split('.');
    return BigInt.parse(parts[0]) * BigInt.from(100) +
        BigInt.parse((parts.length > 1 ? parts[1] : '').padRight(2, '0'));
  }

  BigInt? _tryUnitPriceMicros(String value) {
    final trimmed = value.trim();
    if (!RegExp(r'^\d+(?:\.\d{0,6})?$').hasMatch(trimmed)) return null;
    final parts = trimmed.split('.');
    return BigInt.parse(parts[0]) * BigInt.from(1000000) +
        BigInt.parse((parts.length > 1 ? parts[1] : '').padRight(6, '0'));
  }

  BigInt _lineTotalCents(_CartLine line) {
    final savedLineTotalCents = line.editingSavedLineTotalCents;
    final savedQuantityMilli = line.editingSavedQuantityMilli;
    if (savedLineTotalCents != null &&
        savedQuantityMilli != null &&
        savedQuantityMilli > 0) {
      return _roundedRatio(
        savedLineTotalCents * BigInt.from(line.quantityMilli),
        BigInt.from(savedQuantityMilli),
      );
    }
    final unitPriceMicros = _tryUnitPriceMicros(line.unitPrice);
    if (unitPriceMicros == null || unitPriceMicros <= BigInt.zero) {
      return BigInt.zero;
    }
    final quantityMilli = BigInt.from(line.quantityMilli);
    if (line.priceMode == _LinePriceMode.legacyUnitPrice ||
        line.priceMode == _LinePriceMode.configuredUnit) {
      return _roundedRatio(
        unitPriceMicros * quantityMilli,
        BigInt.from(10000000),
      );
    }
    final basisPriceCents = _tryPriceCents(line.priceBasisPrice);
    if (basisPriceCents == null ||
        basisPriceCents <= BigInt.zero ||
        line.priceBasisQuantityMilli <= 0) {
      return BigInt.zero;
    }
    return _roundedRatio(
      basisPriceCents * quantityMilli * BigInt.from(line.conversionFactorMilli),
      BigInt.from(1000) * BigInt.from(line.priceBasisQuantityMilli),
    );
  }

  BigInt _roundedRatio(BigInt numerator, BigInt denominator) =>
      (numerator + denominator ~/ BigInt.from(2)) ~/ denominator;

  bool _isProductUnitLabel(String unit, String name) {
    final normalizedName = name.trim().toLowerCase();
    return normalizedName == unit.toLowerCase() ||
        normalizedName == displayProductUnit(unit).toLowerCase();
  }

  bool _isMeasurementUnit(String unit) => _measurementDimension(unit) != null;

  String? _measurementDimension(String unit) {
    switch (unit.trim().toLowerCase()) {
      case 'g':
      case 'gm':
      case 'gram':
      case 'grams':
      case 'kg':
      case 'kilogram':
      case 'kilograms':
        return 'mass';
      case 'ml':
      case 'millilitre':
      case 'millilitres':
      case 'milliliter':
      case 'milliliters':
      case 'l':
      case 'litre':
      case 'litres':
      case 'liter':
      case 'liters':
        return 'volume';
      default:
        return null;
    }
  }

  int? _canonicalMeasurementFactor(String unit) {
    switch (unit.trim().toLowerCase()) {
      case 'g':
      case 'gm':
      case 'gram':
      case 'grams':
      case 'ml':
      case 'millilitre':
      case 'millilitres':
      case 'milliliter':
      case 'milliliters':
        return 1;
      case 'kg':
      case 'kilogram':
      case 'kilograms':
      case 'l':
      case 'litre':
      case 'litres':
      case 'liter':
      case 'liters':
        return 1000;
      default:
        return null;
    }
  }

  int? _measurementFactorMilli(String productUnit, String sellingUnit) {
    final baseFactor = _canonicalMeasurementFactor(productUnit);
    final sellingFactor = _canonicalMeasurementFactor(sellingUnit);
    if (baseFactor == null ||
        sellingFactor == null ||
        _measurementDimension(productUnit) !=
            _measurementDimension(sellingUnit)) {
      return null;
    }
    return sellingFactor * 1000 ~/ baseFactor;
  }

  String _measurementLabel(String unit) {
    switch (unit.trim().toLowerCase()) {
      case 'g':
      case 'gm':
      case 'gram':
      case 'grams':
        return 'gm';
      case 'kg':
      case 'kilogram':
      case 'kilograms':
        return 'kg';
      case 'ml':
      case 'millilitre':
      case 'millilitres':
      case 'milliliter':
      case 'milliliters':
        return 'ml';
      case 'l':
      case 'litre':
      case 'litres':
      case 'liter':
      case 'liters':
        return 'litre';
      default:
        return displayProductUnit(unit);
    }
  }

  String _formatMicros(BigInt micros) {
    final whole = micros ~/ BigInt.from(1000000);
    var fraction = (micros % BigInt.from(1000000)).toString().padLeft(6, '0');
    while (fraction.length > 2 && fraction.endsWith('0')) {
      fraction = fraction.substring(0, fraction.length - 1);
    }
    return '$whole.$fraction';
  }

  BigInt? _tryQuantityMilli(String value) {
    final trimmed = value.trim();
    if (!RegExp(r'^\d+(?:\.\d{0,3})?$').hasMatch(trimmed)) return null;
    final parts = trimmed.split('.');
    return BigInt.parse(parts[0]) * BigInt.from(1000) +
        BigInt.parse((parts.length > 1 ? parts[1] : '').padRight(3, '0'));
  }

  BigInt get _subtotalCents => _cart.values.fold(
    BigInt.zero,
    (sum, line) => sum + _lineTotalCents(line),
  );

  String _formatMoney(BigInt cents) =>
      '${cents ~/ BigInt.from(100)}.${(cents % BigInt.from(100)).toString().padLeft(2, '0')}';

  String _displayUnitPrice(_CartLine line) {
    final micros = _tryUnitPriceMicros(line.unitPrice);
    return micros == null ? '₹${line.unitPrice}' : '₹${_formatMicros(micros)}';
  }

  int? _quantityIncrementMilli(
    ProductItem product,
    String sellingUnit, {
    SellingUnitOption? option,
    required int conversionFactorMilli,
  }) {
    final unitDimension = _measurementDimension(sellingUnit);
    if (unitDimension == null) return 1000;
    final configuredSellingIncrement = option?.quantityIncrement;
    if (configuredSellingIncrement?.trim().isNotEmpty == true) {
      final parsed = _tryQuantityMilli(configuredSellingIncrement!);
      if (parsed == null ||
          parsed <= BigInt.zero ||
          parsed > BigInt.from(999999999999)) {
        return null;
      }
      return parsed.toInt();
    }
    final configuredProductIncrement = product.quantityIncrement;
    if (configuredProductIncrement?.trim().isNotEmpty == true) {
      final incrementMilli = _tryQuantityMilli(configuredProductIncrement!);
      if (incrementMilli == null || incrementMilli <= BigInt.zero) return null;
      final selectedMilli =
          incrementMilli *
          BigInt.from(1000) ~/
          BigInt.from(conversionFactorMilli);
      return selectedMilli > BigInt.zero ? selectedMilli.toInt() : null;
    }
    final defaultIncrement = switch (sellingUnit.trim().toLowerCase()) {
      'g' ||
      'gm' ||
      'gram' ||
      'grams' ||
      'ml' ||
      'millilitre' ||
      'millilitres' ||
      'milliliter' ||
      'milliliters' => 50000,
      'kg' ||
      'kilogram' ||
      'kilograms' ||
      'l' ||
      'litre' ||
      'litres' ||
      'liter' ||
      'liters' => 500,
      _ => 1000,
    };
    final portionMilli = _tryQuantityMilli(product.sellingQuantity);
    if (portionMilli == null || portionMilli <= BigInt.zero) {
      return defaultIncrement;
    }
    final selectedPortionMilli =
        portionMilli * BigInt.from(1000) ~/ BigInt.from(conversionFactorMilli);
    if (selectedPortionMilli > BigInt.zero &&
        selectedPortionMilli <= BigInt.from(defaultIncrement)) {
      return selectedPortionMilli.toInt();
    }
    return defaultIncrement;
  }

  BigInt get _discountCents =>
      _parseMoney(_discountController.text) < BigInt.zero
      ? BigInt.zero
      : _parseMoney(_discountController.text);

  BigInt get _amountAfterDiscountCents => _subtotalCents >= _discountCents
      ? _subtotalCents - _discountCents
      : BigInt.zero;

  ({BigInt taxableCents, BigInt gstCents}) get _taxTotals {
    final lines = _cart.values.toList(growable: false);
    final subtotalCents = _subtotalCents;
    final discountCents = _discountCents <= subtotalCents
        ? _discountCents
        : subtotalCents;
    var remainingDiscountCents = discountCents;
    var taxableCents = BigInt.zero;
    var gstCents = BigInt.zero;

    for (var index = 0; index < lines.length; index += 1) {
      final line = lines[index];
      final lineTotalCents = _lineTotalCents(line);
      final discountShareCents = index == lines.length - 1
          ? remainingDiscountCents
          : subtotalCents == BigInt.zero
          ? BigInt.zero
          : discountCents * lineTotalCents ~/ subtotalCents;
      remainingDiscountCents -= discountShareCents;
      final amountCents = lineTotalCents - discountShareCents;
      final rateHundredths = _tryPriceCents(
        line.gstRate ?? line.product.gstRate,
      );
      if (rateHundredths == null) {
        throw StateError('Product ${line.product.id} has an invalid GST rate.');
      }
      if (_gstSettings?.gstEnabled != true || rateHundredths == BigInt.zero) {
        taxableCents += amountCents;
        continue;
      }

      final inclusive = _gstSettings?.priceMode == 'inclusive';
      final denominator = BigInt.from(10000) + rateHundredths;
      final lineTaxableCents = inclusive
          ? (amountCents * BigInt.from(10000) +
                    denominator ~/ BigInt.from(2)) ~/
                denominator
          : amountCents;
      final lineGstCents = inclusive
          ? amountCents - lineTaxableCents
          : (lineTaxableCents * rateHundredths + BigInt.from(5000)) ~/
                BigInt.from(10000);
      taxableCents += lineTaxableCents;
      gstCents += lineGstCents;
    }

    return (taxableCents: taxableCents, gstCents: gstCents);
  }

  BigInt get _gstCents => _taxTotals.gstCents;

  BigInt get _taxableCents => _taxTotals.taxableCents;

  BigInt get _grandTotalCents => _gstSettings?.priceMode == 'inclusive'
      ? _amountAfterDiscountCents
      : _taxableCents + _gstCents;

  Widget _summaryRow(String label, BigInt cents, {bool bold = false}) {
    final style = bold
        ? Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.bold)
        : Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(label, style: style),
          const Spacer(),
          Text(
            '₹${_formatMoney(cents)}',
            key: Key('summary-${label.toLowerCase().replaceAll(' ', '')}'),
            style: style,
          ),
        ],
      ),
    );
  }

  String _formatQuantity(int milli) {
    return '${milli ~/ 1000}.${(milli % 1000).toString().padLeft(3, '0')}';
  }

  _CartLine _originalLineForEditing(
    ProductItem product, {
    String? hsnCode,
    String? gstRate,
  }) {
    final quantityMilli = _tryQuantityMilli(product.sellingQuantity);
    if (quantityMilli == null ||
        quantityMilli <= BigInt.zero ||
        quantityMilli > BigInt.from(999999999999)) {
      throw const BillingFailure(
        'This product has an invalid configured selling quantity.',
      );
    }
    final quantity = quantityMilli.toInt();
    return _CartLine(
      product,
      quantity,
      product.sellingPrice,
      sellingUnit: _originalUnitLabel(product),
      packSize: product.sellingQuantity,
      unitMeasurement:
          '${formatSellingQuantity(product.sellingQuantity)} ${displayProductUnit(product.unit)}',
      conversionFactorMilli: 1000,
      priceBasisQuantityMilli: quantity,
      priceBasisPrice: product.sellingPrice,
      priceMode: _LinePriceMode.originalPortion,
      quantityIncrementMilli: quantity,
      usesOriginalUnitPricing: true,
      usesLegacyOriginalMeasurementPricing: false,
      hsnCode: hsnCode,
      gstRate: gstRate,
    );
  }

  void _requestProductQuantity(ProductItem product) {
    final configuredQuantityMilli = _tryQuantityMilli(product.sellingQuantity);
    if (configuredQuantityMilli == null ||
        configuredQuantityMilli <= BigInt.zero ||
        configuredQuantityMilli > BigInt.from(999999999999)) {
      setState(
        () => _billingError =
            'This product has an invalid configured selling quantity.',
      );
      return;
    }
    final existing = _cart[product.id];
    final baseQuantityMilli = configuredQuantityMilli.toInt();
    final quantityIncrementMilli =
        existing?.quantityIncrementMilli ?? baseQuantityMilli;
    final sellingUnit = existing?.sellingUnit ?? _originalUnitLabel(product);
    setState(() {
      _cart[product.id] = _CartLine(
        product,
        existing == null
            ? baseQuantityMilli
            : existing.quantityMilli + quantityIncrementMilli,
        existing?.unitPrice ?? product.sellingPrice,
        sellingUnit: sellingUnit,
        packSize: existing?.packSize ?? product.sellingQuantity,
        unitMeasurement:
            existing?.unitMeasurement ??
            '${formatSellingQuantity(product.sellingQuantity)} ${displayProductUnit(product.unit)}',
        conversionFactorMilli: existing?.conversionFactorMilli ?? 1000,
        priceBasisQuantityMilli:
            existing?.priceBasisQuantityMilli ?? baseQuantityMilli,
        priceBasisPrice: existing?.priceBasisPrice ?? product.sellingPrice,
        priceMode: existing?.priceMode ?? _LinePriceMode.originalPortion,
        quantityIncrementMilli: quantityIncrementMilli,
        usesOriginalUnitPricing: existing?.usesOriginalUnitPricing ?? true,
        usesLegacyOriginalMeasurementPricing:
            existing?.usesLegacyOriginalMeasurementPricing ?? false,
        hsnCode: existing?.hsnCode,
        gstRate: existing?.gstRate,
        editingSavedLineTotalCents: existing?.editingSavedLineTotalCents,
        editingSavedQuantityMilli: existing?.editingSavedQuantityMilli,
      );
      _pendingIdempotencyKey = null;
      _billingError = null;
    });
  }

  void _changeCartQuantity(_CartLine line, int direction) {
    final next = line.quantityMilli + (direction * line.quantityIncrementMilli);
    if (next <= 0) return;
    if (next > 999999999999) {
      setState(
        () => _billingError =
            'Quantity cannot exceed 999999999.999 for this product.',
      );
      return;
    }
    setState(() {
      _cart[line.product.id] = line.withQuantity(next);
      _invalidQuantityIds.remove(line.product.id);
      _pendingIdempotencyKey = null;
      _billingError = null;
    });
  }

  _CartLine _buildSellingUnitLine(_CartLine line, String name) {
    SellingUnitOption? option;
    for (final configured in line.product.sellingUnits) {
      if (configured.name.toLowerCase() == name.toLowerCase()) {
        option = configured;
        break;
      }
    }
    final usesOriginalUnitPricing = name.toLowerCase() == 'original unit';
    final measurementFactor = _measurementFactorMilli(line.product.unit, name);
    final isMeasurementUnit = _measurementDimension(name) != null;
    if (!usesOriginalUnitPricing &&
        isMeasurementUnit &&
        measurementFactor == null) {
      throw const BillingFailure(
        'The selected selling unit is no longer configured for this product.',
      );
    }
    final originalQuantity = _tryQuantityMilli(line.product.sellingQuantity);
    if (originalQuantity == null ||
        originalQuantity <= BigInt.zero ||
        originalQuantity > BigInt.from(999999999999)) {
      throw const BillingFailure(
        'This product has an invalid configured selling quantity.',
      );
    }
    final baseQuantityMilli = originalQuantity.toInt();
    late final String unitPrice;
    late final String packSize;
    late final String unitMeasurement;
    late final int conversionFactorMilli;
    late final int priceBasisQuantityMilli;
    late final String priceBasisPrice;
    late final _LinePriceMode priceMode;
    late final int quantityIncrementMilli;
    late final int initialQuantityMilli;

    if (usesOriginalUnitPricing) {
      unitPrice = line.product.sellingPrice;
      packSize = line.product.sellingQuantity;
      unitMeasurement =
          '${formatSellingQuantity(packSize)} ${displayProductUnit(line.product.unit)}';
      conversionFactorMilli = 1000;
      priceBasisQuantityMilli = baseQuantityMilli;
      priceBasisPrice = unitPrice;
      priceMode = _LinePriceMode.originalPortion;
      quantityIncrementMilli = baseQuantityMilli;
      initialQuantityMilli = baseQuantityMilli;
    } else if (_measurementDimension(name) != null) {
      final factor = measurementFactor;
      if (factor == null) {
        throw const BillingFailure(
          'This selling unit has no matching product measurement conversion.',
        );
      }
      conversionFactorMilli = factor;
      final configuredPrice = option?.price?.trim();
      if (configuredPrice?.isNotEmpty == true) {
        final cents = _tryPriceCents(configuredPrice!);
        if (cents == null || cents <= BigInt.zero) {
          throw const BillingFailure(
            'This selling unit has no valid configured price.',
          );
        }
        unitPrice = _formatMoney(cents);
        priceBasisPrice = unitPrice;
        priceBasisQuantityMilli = factor;
        priceMode = _LinePriceMode.configuredUnit;
      } else {
        unitPrice = line.product.sellingPrice;
        priceBasisPrice = unitPrice;
        priceBasisQuantityMilli = baseQuantityMilli;
        priceMode = _LinePriceMode.measurementPortion;
      }
      packSize = _formatQuantity(factor);
      unitMeasurement = '1 ${_measurementLabel(name)}';
      final increment = _quantityIncrementMilli(
        line.product,
        name,
        option: option,
        conversionFactorMilli: factor,
      );
      if (increment == null || increment <= 0) {
        throw const BillingFailure(
          'This product has an invalid configured quantity increment.',
        );
      }
      quantityIncrementMilli = increment;
      final selectedPortionMilli =
          originalQuantity * BigInt.from(1000) ~/ BigInt.from(factor);
      if (selectedPortionMilli <= BigInt.zero ||
          selectedPortionMilli > BigInt.from(999999999999)) {
        throw const BillingFailure(
          'This product has an invalid converted selling quantity.',
        );
      }
      initialQuantityMilli = selectedPortionMilli.toInt();
    } else {
      final configuredPackSize =
          option?.packSize ?? line.product.sellingQuantity;
      final packSizeMilli = _tryQuantityMilli(configuredPackSize);
      if (packSizeMilli == null ||
          packSizeMilli <= BigInt.zero ||
          packSizeMilli > BigInt.from(999999999999)) {
        throw const BillingFailure(
          'This selling unit has no valid configured pack-size conversion.',
        );
      }
      conversionFactorMilli = packSizeMilli.toInt();
      packSize = configuredPackSize;
      unitMeasurement =
          '${formatSellingQuantity(packSize)} ${displayProductUnit(line.product.unit)}';
      final configuredPrice = option?.price?.trim();
      if (configuredPrice?.isNotEmpty == true) {
        final cents = _tryPriceCents(configuredPrice!);
        if (cents == null || cents <= BigInt.zero) {
          throw const BillingFailure(
            'This selling unit has no valid configured price.',
          );
        }
        unitPrice = _formatMoney(cents);
        priceBasisPrice = unitPrice;
        priceBasisQuantityMilli = conversionFactorMilli;
        priceMode = _LinePriceMode.configuredUnit;
      } else {
        unitPrice = line.product.sellingPrice;
        priceBasisPrice = line.product.sellingPrice;
        priceBasisQuantityMilli = baseQuantityMilli;
        priceMode = _LinePriceMode.derivedPack;
      }
      final increment = _quantityIncrementMilli(
        line.product,
        name,
        option: option,
        conversionFactorMilli: conversionFactorMilli,
      );
      if (increment == null || increment <= 0) {
        throw const BillingFailure(
          'This product has an invalid configured quantity increment.',
        );
      }
      quantityIncrementMilli = increment;
      initialQuantityMilli = 1000;
    }
    return _CartLine(
      line.product,
      initialQuantityMilli,
      unitPrice,
      sellingUnit: usesOriginalUnitPricing
          ? _originalUnitLabel(line.product)
          : option?.name ?? name,
      packSize: packSize,
      unitMeasurement: unitMeasurement,
      conversionFactorMilli: conversionFactorMilli,
      priceBasisQuantityMilli: priceBasisQuantityMilli,
      priceBasisPrice: priceBasisPrice,
      priceMode: priceMode,
      quantityIncrementMilli: quantityIncrementMilli,
      usesOriginalUnitPricing: usesOriginalUnitPricing,
      usesLegacyOriginalMeasurementPricing: false,
      hsnCode: line.hsnCode,
      gstRate: line.gstRate,
    );
  }

  void _removeProduct(String productId) {
    setState(() {
      _cart.remove(productId);
      _invalidQuantityIds.remove(productId);
      _pendingIdempotencyKey = null;
      _billingError = null;
    });
  }

  Future<void> _saveInvoice() async {
    if (_cart.isEmpty || _isSaving) return;
    if (_invalidQuantityIds.isNotEmpty) {
      setState(
        () => _billingError = 'Enter a valid quantity using the selected unit.',
      );
      return;
    }
    if (_cart.values.any(
      (line) =>
          _tryUnitPriceMicros(line.unitPrice) == null ||
          _tryUnitPriceMicros(line.unitPrice)! <= BigInt.zero,
    )) {
      setState(
        () => _billingError =
            'Enter a positive product amount with up to 6 decimal places.',
      );
      return;
    }
    final discount = _parseMoney(_discountController.text);
    if (discount < BigInt.zero || discount > _subtotalCents) {
      setState(
        () => _billingError =
            'Discount must be a valid amount no greater than the subtotal.',
      );
      return;
    }
    List<InvoicePayment> payments;
    if (_paymentMode == 'split') {
      payments = [];
      for (final method in const ['cash', 'upi', 'card']) {
        final controller = _splitAmounts[method]!;
        if (controller.text.trim().isEmpty) continue;
        final cents = _parseMoney(controller.text);
        if (cents <= BigInt.zero) {
          setState(() => _billingError = 'Payment amounts must be positive.');
          return;
        }
        payments.add(
          InvoicePayment(method: method, amount: _formatMoney(cents)),
        );
      }
    } else {
      payments = [
        InvoicePayment(
          method: _paymentMode,
          amount: _formatMoney(_grandTotalCents),
        ),
      ];
    }
    if (payments.isEmpty ||
        payments.fold(
              BigInt.zero,
              (sum, payment) => sum + _parseMoney(payment.amount),
            ) !=
            _grandTotalCents) {
      setState(
        () => _billingError =
            'Payment total must equal ₹${_formatMoney(_grandTotalCents)}.',
      );
      return;
    }

    final editingInvoice = widget.editingInvoice;
    if (editingInvoice != null) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Save invoice changes?'),
          content: Text(
            'Update ${editingInvoice.invoiceNumber} with the recalculated '
            'items, discount, tax, and payment? Its original version will '
            'remain in audit history.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Continue editing'),
            ),
            FilledButton(
              key: const Key('confirmUpdateInvoiceButton'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save changes'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    final idempotencyKey = _pendingIdempotencyKey ?? _uuid.v4();
    final items = _cart.values
        .map(
          (line) => InvoiceCartItem(
            productId: line.product.id,
            quantity: _formatQuantity(line.quantityMilli),
            unitPrice: editingInvoice?.invoiceType == 'bulk'
                ? line.unitPrice.trim()
                : line.product.sellingPrice,
            sellingUnit: line.usesLegacyOriginalMeasurementPricing
                ? line.product.unit
                : line.usesOriginalUnitPricing
                ? 'Original Unit'
                : line.sellingUnit,
            hsnCode: editingInvoice?.invoiceType == 'bulk'
                ? line.hsnCode
                : null,
            gstRate: editingInvoice?.invoiceType == 'bulk'
                ? line.gstRate
                : null,
          ),
        )
        .toList(growable: false);
    setState(() {
      _isSaving = true;
      _billingError = null;
      _pendingIdempotencyKey = idempotencyKey;
    });
    try {
      final invoice = editingInvoice == null
          ? await widget.billingGateway.createInvoice(
              idempotencyKey: idempotencyKey,
              items: items,
              saleStateCode: _gstSettings!.stateCode,
              discountAmount: _formatMoney(discount),
              gstAmount: '0.00',
              payments: payments,
            )
          : await widget.billingGateway.updateInvoice(
              id: editingInvoice.id,
              idempotencyKey: idempotencyKey,
              items: items,
              saleStateCode: editingInvoice.saleStateCode,
              discountAmount: _formatMoney(discount),
              payments: payments,
              invoiceType: editingInvoice.invoiceType,
              customerName: editingInvoice.customerName,
              customerAddress: editingInvoice.customerAddress,
              customerGstin: editingInvoice.customerGstin,
              placeOfSupply: editingInvoice.placeOfSupply,
            );
      if (!mounted) return;

      if (editingInvoice != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Invoice ${invoice.invoiceNumber} updated.')),
        );
        Navigator.of(context).pop(true);
        return;
      }

      setState(() {
        _cart.clear();
        _pendingIdempotencyKey = null;
        _isSaving = false;
      });
      final action = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Invoice saved'),
          content: Text(
            '${invoice.invoiceNumber}\nTotal ₹${invoice.grandTotal}'
            '${invoice.replayed ? '\nThis is the saved result of a retry.' : ''}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, 'done'),
              child: const Text('Done'),
            ),
            TextButton(
              key: const Key('previewSavedInvoiceButton'),
              onPressed: () => Navigator.pop(context, 'preview'),
              child: const Text('Preview Invoice'),
            ),
            TextButton(
              key: const Key('printSavedInvoiceButton'),
              onPressed: () => Navigator.pop(context, 'print'),
              child: const Text('Print Invoice'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (action == 'preview') {
        await showDialog<void>(
          context: context,
          builder: (_) => ReceiptPreviewScreen(
            invoice: invoice,
            printerGateway: widget.receiptPrinterGateway,
            a4Preview: true,
          ),
        );
      } else if (action == 'print') {
        try {
          final printed = await widget.receiptPrinterGateway.printReceipt(
            invoice,
            a4Invoice: false,
          );
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  printed
                      ? 'Invoice ${invoice.invoiceNumber} sent to the receipt printer.'
                      : 'Printing was cancelled.',
                ),
              ),
            );
          }
        } on ReceiptPrinterFailure catch (error) {
          if (mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(error.message)));
          }
        } catch (_) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Could not print the saved invoice.'),
              ),
            );
          }
        }
      }
    } on BillingFailure catch (error) {
      if (mounted) setState(() => _billingError = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _billingError =
              'Could not save the invoice. Retry without changing the cart.',
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _confirmClearCurrentBill() async {
    if (_isClearing || _isSaving || _cart.isEmpty) return;
    setState(() => _isClearing = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Clear current bill?'),
          content: const Text(
            'This removes the unsaved items and resets the current bill. '
            'Previously saved invoices and stock will not be changed.',
          ),
          actions: [
            TextButton(
              key: const Key('cancelClearCurrentBillButton'),
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('confirmClearCurrentBillButton'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Clear current bill'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      setState(() {
        _cart.clear();
        _invalidQuantityIds.clear();
        _discountController.text = '0.00';
        _searchController.clear();
        for (final controller in _splitAmounts.values) {
          controller.clear();
        }
        _paymentMode = 'cash';
        _pendingIdempotencyKey = null;
        _billingError = null;
        _searchError = null;
      });
      await _searchProducts();
    } finally {
      if (mounted) setState(() => _isClearing = false);
    }
  }

  BigInt _parseMoney(String value) {
    if (!RegExp(r'^\d+(?:\.\d{0,2})?$').hasMatch(value.trim())) {
      return BigInt.from(-1);
    }
    final parts = value.trim().split('.');
    return BigInt.parse(parts[0]) * BigInt.from(100) +
        BigInt.parse((parts.length > 1 ? parts[1] : '').padRight(2, '0'));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.editingInvoice == null
              ? 'Billing & Cart'
              : 'Edit ${widget.editingInvoice!.invoiceNumber}',
        ),
        actions: [
          if (widget.editingInvoice == null)
            TextButton.icon(
              key: const Key('bulkOrderButton'),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => BulkOrderScreen(
                      productGateway: widget.productGateway,
                      billingGateway: widget.billingGateway,
                      receiptPrinterGateway: widget.receiptPrinterGateway,
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.receipt_long_rounded),
              label: const Text('Bulk Order'),
            ),
          if (_cart.isNotEmpty && widget.editingInvoice == null)
            TextButton.icon(
              key: const Key('clearCartButton'),
              onPressed: _isSaving || _isClearing
                  ? null
                  : _confirmClearCurrentBill,
              icon: const Icon(Icons.remove_shopping_cart_outlined),
              label: const Text('Clear Current Bill'),
            ),
          const SizedBox(width: 12),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 850;
            final results = _productPanel();
            final cart = _cartPanel();
            if (wide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: 5, child: results),
                  const SizedBox(width: 20),
                  Expanded(flex: 6, child: cart),
                ],
              );
            }
            return Column(
              children: [
                Expanded(child: results),
                const SizedBox(height: 16),
                Expanded(child: cart),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _productPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('billingSearchField'),
          controller: _searchController,
          onChanged: _onSearchChanged,
          decoration: InputDecoration(
            labelText: 'Search products',
            hintText: 'Name, SKU or barcode',
            prefixIcon: Icon(Icons.search_rounded),
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        if (_isSearching)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else if (_searchError != null)
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _searchError!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  TextButton(
                    onPressed: _searchProducts,
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          )
        else if (_results.isEmpty)
          const Expanded(child: Center(child: Text('No matching products.')))
        else
          Expanded(
            child: ListView.separated(
              itemCount: _results.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final product = _results[index];
                return Card(
                  child: ListTile(
                    title: Text(product.name),
                    subtitle: Text(
                      [
                        if (product.sku.isNotEmpty) product.sku,
                        displayProductUnit(product.unit),
                      ].join(' · '),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '₹${product.sellingPrice} / ${formatSellingQuantity(product.sellingQuantity)} ${displayProductUnit(product.unit)}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        IconButton(
                          key: Key('addToCart-${product.id}'),
                          tooltip: 'Add ${product.name} to cart',
                          onPressed: () => _requestProductQuantity(product),
                          icon: const Icon(Icons.add_shopping_cart_rounded),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _cartPanel() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  'Current bill',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const Spacer(),
                Text('${_cart.length} item(s)'),
              ],
            ),
            const Divider(height: 24),
            if (_cart.isEmpty)
              const Expanded(
                child: Center(child: Text('Search and add products to begin.')),
              )
            else
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: 665,
                    child: ListView(
                      padding: EdgeInsets.zero,
                      children: [
                        _cartTableHeader(),
                        ..._cart.values.map(_cartItem),
                      ],
                    ),
                  ),
                ),
              ),
            if (_billingError != null) ...[
              const SizedBox(height: 8),
              Text(
                _billingError!,
                key: const Key('billingError'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              const SizedBox(height: 8),
            ],
            const Divider(height: 24),
            _summaryRow('Subtotal', _subtotalCents),
            TextField(
              key: const Key('discountAmountField'),
              controller: _discountController,
              enabled: !_isSaving,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Discount amount',
                prefixText: '₹',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {
                _pendingIdempotencyKey = null;
                _billingError = null;
              }),
            ),
            _summaryRow('Discount', _discountCents),
            _summaryRow('Amount before GST', _taxableCents),
            if (_gstSettings?.gstEnabled == true) ...[
              _summaryRow('GST', _gstCents),
            ],
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              key: const Key('paymentModeField'),
              initialValue: _paymentMode,
              decoration: const InputDecoration(
                labelText: 'Payment method',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('Cash')),
                DropdownMenuItem(value: 'upi', child: Text('UPI')),
                DropdownMenuItem(value: 'card', child: Text('Card')),
                DropdownMenuItem(value: 'split', child: Text('Split payment')),
              ],
              onChanged: _isSaving
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() {
                          _paymentMode = value;
                          _pendingIdempotencyKey = null;
                        });
                      }
                    },
            ),
            if (_paymentMode == 'split')
              for (final method in const ['cash', 'upi', 'card'])
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: TextField(
                    key: Key('payment-$method'),
                    controller: _splitAmounts[method],
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: '$method amount',
                      prefixText: '₹',
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {
                      _pendingIdempotencyKey = null;
                    }),
                  ),
                ),
            const SizedBox(height: 8),
            _summaryRow('Final total', _grandTotalCents, bold: true),
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const Key('saveInvoiceButton'),
              onPressed: _cart.isNotEmpty && !_isSaving && _gstSettings != null
                  ? _saveInvoice
                  : null,
              icon: _isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.receipt_long_outlined),
              label: Text(
                _isSaving
                    ? (widget.editingInvoice == null
                          ? 'Saving invoice…'
                          : 'Saving changes…')
                    : (widget.editingInvoice == null
                          ? 'Save invoice'
                          : 'Save invoice changes'),
              ),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cartTableHeader() => SizedBox(
    width: 665,
    child: Table(
      columnWidths: const {
        0: FixedColumnWidth(230),
        1: FixedColumnWidth(60),
        2: FixedColumnWidth(130),
        3: FixedColumnWidth(105),
        4: FixedColumnWidth(130),
      },
      children: [
        TableRow(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
          ),
          children: const [
            Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Item',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Unit',
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Qty',
                textAlign: TextAlign.right,
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Price',
                textAlign: TextAlign.right,
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Total',
                textAlign: TextAlign.right,
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _cartItem(_CartLine line) {
    final product = line.product;
    final lineTotal = _formatMoney(_lineTotalCents(line));
    return SizedBox(
      width: 665,
      child: Table(
        columnWidths: const {
          0: FixedColumnWidth(230),
          1: FixedColumnWidth(60),
          2: FixedColumnWidth(130),
          3: FixedColumnWidth(105),
          4: FixedColumnWidth(130),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0x22000000))),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        product.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    IconButton(
                      key: Key('remove-${product.id}'),
                      tooltip: 'Remove ${product.name}',
                      visualDensity: VisualDensity.compact,
                      onPressed: _isSaving
                          ? null
                          : () => _removeProduct(product.id),
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                  ],
                ),
              ),
              Center(
                child: Text(
                  line.unitMeasurement,
                  key: Key('unitMeasurement-${product.id}'),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    key: Key('decreaseQuantity-${product.id}'),
                    tooltip: 'Decrease quantity',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 26,
                      height: 28,
                    ),
                    onPressed: _isSaving
                        ? null
                        : () => _changeCartQuantity(line, -1),
                    icon: const Icon(Icons.remove_circle_outline, size: 18),
                  ),
                  SizedBox(
                    width: 42,
                    child: TextFormField(
                      key: Key(
                        'quantityInput-${product.id}-${line.selectedUnit}',
                      ),
                      controller: TextEditingController(
                        text: _displayQuantity(line),
                      ),
                      enabled: !_isSaving,
                      textAlign: TextAlign.center,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 3,
                          vertical: 8,
                        ),
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (value) {
                        final parsed = _parseQuantityInput(value);
                        setState(() {
                          if (parsed == null ||
                              parsed <= BigInt.zero ||
                              parsed > BigInt.from(999999999999)) {
                            _invalidQuantityIds.add(product.id);
                            _billingError = 'Enter a valid quantity using the selected selling unit.';
                          } else {
                            _invalidQuantityIds.remove(product.id);
                            _cart[product.id] = line.withQuantity(
                              parsed.toInt(),
                            );
                            _billingError = null;
                          }
                          _pendingIdempotencyKey = null;
                        });
                      },
                    ),
                  ),
                  IconButton(
                    key: Key('increaseQuantity-${product.id}'),
                    tooltip: 'Increase quantity',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 26,
                      height: 28,
                    ),
                    onPressed: _isSaving
                        ? null
                        : () => _changeCartQuantity(line, 1),
                    icon: const Icon(Icons.add_circle_outline, size: 18),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  _displayUnitPrice(line),
                  key: Key('amount-${product.id}'),
                  textAlign: TextAlign.right,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  '₹$lineTotal',
                  key: Key('lineTotal-${product.id}'),
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

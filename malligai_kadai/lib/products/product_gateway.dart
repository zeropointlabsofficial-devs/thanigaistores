import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../auth/auth_token.dart';

const productUnits = [
  'g',
  'kg',
  'ml',
  'litre',
  'packet',
  'piece',
  'boxes',
  'box',
  'bottle',
  'pai',
  'Can',
  'Bundle',
  'saram',
  'Bag',
];

String displayProductUnit(String unit) => unit == 'g' ? 'gm' : unit;

String formatSellingQuantity(String value) {
  final parts = value.split('.');
  if (parts.length < 2) return value;
  final fraction = parts[1].replaceFirst(RegExp(r'0+$'), '');
  return fraction.isEmpty ? parts[0] : '${parts[0]}.$fraction';
}

class SellingUnitOption {
  const SellingUnitOption({
    required this.name,
    required this.packSize,
    this.price,
    this.quantityIncrement,
  });

  final String name;
  final String packSize;
  final String? price;
  final String? quantityIncrement;

  factory SellingUnitOption.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['name'] is! String ||
        value['packSize'] == null ||
        value['packSize'] is Map ||
        value['packSize'] is List ||
        value['price'] is Map ||
        value['price'] is List ||
        value['quantityIncrement'] is Map ||
        value['quantityIncrement'] is List) {
      throw const ProductFailure('The API returned an invalid selling unit.');
    }
    return SellingUnitOption(
      name: value['name'] as String,
      packSize: value['packSize'].toString(),
      price: value['price']?.toString(),
      quantityIncrement: value['quantityIncrement']?.toString(),
    );
  }

  Map<String, Object?> toJson() => {
    'name': name.trim(),
    'packSize': packSize.trim(),
    if (price?.trim().isNotEmpty == true) 'price': price!.trim(),
    if (quantityIncrement?.trim().isNotEmpty == true)
      'quantityIncrement': quantityIncrement!.trim(),
  };
}

class ProductItem {
  const ProductItem({
    required this.id,
    required this.name,
    required this.sku,
    required this.category,
    required this.unit,
    this.purchasePrice,
    required this.sellingPrice,
    this.mrp,
    this.sellingQuantity = '1.000',
    this.quantityIncrement,
    this.sellingUnits = const [],
    this.openingStockQuantity = '0.000',
    this.stockQuantity = '0.000',
    this.hsnCode = '',
    required this.gstRate,
  });

  final String id;
  final String name;
  final String sku;
  final String category;
  final String unit;
  final String? purchasePrice;
  final String sellingPrice;
  final String? mrp;
  final String sellingQuantity;
  final String? quantityIncrement;
  final List<SellingUnitOption> sellingUnits;
  final String openingStockQuantity;
  final String stockQuantity;
  final String hsnCode;
  final String gstRate;

  factory ProductItem.fromJson(Object? json) {
    if (json is! Map<String, dynamic>) {
      throw const ProductFailure('The API returned an invalid product.');
    }
    if (json['sellingUnits'] != null && json['sellingUnits'] is! List) {
      throw const ProductFailure(
        'The API returned an invalid selling unit list.',
      );
    }

    String text(String key) {
      final value = json[key];
      if (value == null || value is Map || value is List) {
        throw const ProductFailure('The API returned an invalid product.');
      }
      return value.toString();
    }

    return ProductItem(
      id: text('id'),
      name: text('name'),
      sku: json['sku']?.toString() ?? '',
      category: text('category'),
      unit: text('unit'),
      purchasePrice: json['purchasePrice'] == null
          ? null
          : text('purchasePrice'),
      sellingPrice: text('sellingPrice'),
      mrp: json['mrp'] == null ? null : text('mrp'),
      sellingQuantity: json['sellingQuantity'] == null
          ? '1.000'
          : text('sellingQuantity'),
      quantityIncrement: json['quantityIncrement'] == null
          ? null
          : text('quantityIncrement'),
      sellingUnits: json['sellingUnits'] == null
          ? const []
          : (json['sellingUnits'] as List)
                .map(SellingUnitOption.fromJson)
                .toList(growable: false),
      openingStockQuantity: json['openingStockQuantity'] == null
          ? '0.000'
          : text('openingStockQuantity'),
      stockQuantity: json['stockQuantity'] == null
          ? '0.000'
          : text('stockQuantity'),
      hsnCode: json['hsnCode']?.toString() ?? '',
      gstRate: text('gstRate'),
    );
  }
}

class ProductDraft {
  const ProductDraft({
    required this.name,
    required this.sku,
    required this.category,
    required this.unit,
    required this.purchasePrice,
    required this.sellingPrice,
    this.mrp,
    this.sellingQuantity = '1.000',
    this.quantityIncrement,
    this.sellingUnits,
    this.openingStockQuantity = '0.000',
    this.hsnCode = '',
    required this.gstRate,
  });

  final String name;
  final String sku;
  final String category;
  final String unit;
  final String purchasePrice;
  final String sellingPrice;
  final String? mrp;
  final String sellingQuantity;
  final String? quantityIncrement;
  final List<SellingUnitOption>? sellingUnits;
  final String openingStockQuantity;
  final String hsnCode;
  final String gstRate;

  Map<String, Object?> toJson() => {
    'name': name.trim(),
    'sku': sku.trim().isEmpty ? null : sku.trim(),
    'category': category.trim(),
    'unit': unit,
    'purchasePrice': purchasePrice.trim(),
    'sellingPrice': sellingPrice.trim(),
    'mrp': mrp?.trim().isEmpty == true ? null : mrp?.trim(),
    'sellingQuantity': sellingQuantity.trim(),
    if (quantityIncrement != null)
      'quantityIncrement': quantityIncrement!.trim().isEmpty
          ? null
          : quantityIncrement!.trim(),
    if (sellingUnits != null)
      'sellingUnits': sellingUnits!.map((unit) => unit.toJson()).toList(),
    'openingStockQuantity': openingStockQuantity.trim(),
    'hsnCode': hsnCode.trim(),
    'gstRate': gstRate.trim(),
  };
}

class StockBatch {
  const StockBatch({
    required this.id,
    required this.quantity,
    required this.remainingQuantity,
    required this.purchasePrice,
    required this.purchaseDate,
  });

  final String id;
  final String quantity;
  final String remainingQuantity;
  final String purchasePrice;
  final String purchaseDate;

  factory StockBatch.fromJson(Object? json) {
    if (json is! Map<String, dynamic>) {
      throw const ProductFailure('The API returned an invalid stock batch.');
    }
    String text(String key) {
      final value = json[key];
      if (value == null || value is Map || value is List) {
        throw const ProductFailure('The API returned an invalid stock batch.');
      }
      return value.toString();
    }

    return StockBatch(
      id: text('id'),
      quantity: text('quantity'),
      remainingQuantity: text('remainingQuantity'),
      purchasePrice: text('purchasePrice'),
      purchaseDate: text('purchaseDate'),
    );
  }
}

class StockProduct {
  const StockProduct({
    required this.productId,
    required this.name,
    required this.sku,
    required this.unit,
    required this.openingQuantity,
    required this.openingRemainingQuantity,
    required this.openingPurchasePrice,
    required this.totalQuantity,
    required this.purchases,
  });

  final String productId;
  final String name;
  final String? sku;
  final String unit;
  final String openingQuantity;
  final String openingRemainingQuantity;
  final String openingPurchasePrice;
  final String totalQuantity;
  final List<StockBatch> purchases;

  factory StockProduct.fromJson(Object? json) {
    if (json is! Map<String, dynamic> || json['purchases'] is! List) {
      throw const ProductFailure('The API returned an invalid stock product.');
    }
    String text(String key) {
      final value = json[key];
      if (value == null || value is Map || value is List) {
        throw const ProductFailure(
          'The API returned an invalid stock product.',
        );
      }
      return value.toString();
    }

    return StockProduct(
      productId: text('productId'),
      name: text('name'),
      sku: json['sku']?.toString(),
      unit: text('unit'),
      openingQuantity: text('openingQuantity'),
      openingRemainingQuantity: text('openingRemainingQuantity'),
      openingPurchasePrice: text('openingPurchasePrice'),
      totalQuantity: text('totalQuantity'),
      purchases: (json['purchases'] as List)
          .map(StockBatch.fromJson)
          .toList(growable: false),
    );
  }
}

abstract interface class StockGateway {
  Future<List<StockProduct>> loadStocks();
  Future<StockProduct> updateOpeningStock(
    String productId,
    String quantity,
    String purchasePrice,
  );
  Future<StockProduct> receiveStockPurchase(
    String productId,
    String quantity,
    String purchasePrice,
    String purchaseDate,
  );
}

class ProductFailure implements Exception {
  const ProductFailure(this.message, {this.statusCode = 0});

  final String message;
  final int statusCode;

  @override
  String toString() => message;
}

abstract interface class ProductGateway {
  Future<List<ProductItem>> searchProducts(String search);
  Future<ProductItem> createProduct(ProductDraft product);
  Future<ProductItem> updateProduct(String id, ProductDraft product);
  Future<void> deleteProduct(String id);
}

class HttpProductGateway implements ProductGateway, StockGateway {
  HttpProductGateway({
    String baseUrl = const String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: 'http://127.0.0.1:3000',
    ),
    FlutterSecureStorage? secureStorage,
    http.Client? httpClient,
  }) : _baseUri = Uri.parse(baseUrl),
       _secureStorage = secureStorage ?? const FlutterSecureStorage(),
       _httpClient = httpClient ?? http.Client();

  final Uri _baseUri;
  final FlutterSecureStorage _secureStorage;
  final http.Client _httpClient;

  Future<http.Response> _authorized(
    Future<http.Response> Function(String token) request,
  ) async {
    String? token;
    try {
      token = await _secureStorage.read(key: authTokenStorageKey);
    } catch (_) {
      throw const ProductFailure(
        'Could not read the saved sign-in from Windows secure storage.',
      );
    }
    if (token == null || token.isEmpty) {
      throw const ProductFailure(
        'Sign in again to view or manage products.',
        statusCode: 401,
      );
    }

    try {
      return await request(token).timeout(const Duration(seconds: 8));
    } on TimeoutException {
      throw const ProductFailure(
        'The local API did not respond. Check that the backend is running.',
      );
    } on SocketException {
      throw const ProductFailure(
        'Could not connect to the local API. Check that the backend is running.',
      );
    } on http.ClientException {
      throw const ProductFailure(
        'Could not connect to the local API. Check that the backend is running.',
      );
    }
  }

  Map<String, dynamic> _decode(http.Response response) {
    try {
      final value = jsonDecode(response.body);
      if (value is Map<String, dynamic>) return value;
    } on FormatException {
      throw const ProductFailure('The API returned an invalid response.');
    }
    throw const ProductFailure('The API returned an invalid response.');
  }

  void _checkStatus(
    http.Response response,
    Map<String, dynamic> body,
    int expected,
  ) {
    if (response.statusCode != expected) {
      throw ProductFailure(
        body['message'] as String? ?? 'The product request failed.',
        statusCode: response.statusCode,
      );
    }
  }

  @override
  Future<List<ProductItem>> searchProducts(String search) async {
    final uri = _baseUri.replace(
      path: '/products',
      queryParameters: search.trim().isEmpty ? null : {'search': search.trim()},
    );
    final response = await _authorized(
      (token) =>
          _httpClient.get(uri, headers: {'Authorization': 'Bearer $token'}),
    );
    final body = _decode(response);
    _checkStatus(response, body, 200);
    final products = body['products'];
    if (products is! List) {
      throw const ProductFailure('The API returned an invalid product list.');
    }
    return products.map(ProductItem.fromJson).toList(growable: false);
  }

  @override
  Future<ProductItem> createProduct(ProductDraft product) async {
    final response = await _authorized(
      (token) => _httpClient.post(
        _baseUri.resolve('/products'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(product.toJson()),
      ),
    );
    final body = _decode(response);
    _checkStatus(response, body, 201);
    return ProductItem.fromJson(body['product']);
  }

  @override
  Future<ProductItem> updateProduct(String id, ProductDraft product) async {
    final response = await _authorized(
      (token) => _httpClient.put(
        _baseUri.resolve('/products/$id'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(product.toJson()),
      ),
    );
    final body = _decode(response);
    _checkStatus(response, body, 200);
    return ProductItem.fromJson(body['product']);
  }

  @override
  Future<void> deleteProduct(String id) async {
    final response = await _authorized(
      (token) => _httpClient.delete(
        _baseUri.resolve('/products/$id'),
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    if (response.statusCode != 204) {
      final body = _decode(response);
      _checkStatus(response, body, 204);
    }
  }

  @override
  Future<List<StockProduct>> loadStocks() async {
    final response = await _authorized(
      (token) => _httpClient.get(
        _baseUri.resolve('/stocks'),
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    final body = _decode(response);
    _checkStatus(response, body, 200);
    final products = body['products'];
    if (products is! List) {
      throw const ProductFailure('The API returned an invalid stock list.');
    }
    return products.map(StockProduct.fromJson).toList(growable: false);
  }

  @override
  Future<StockProduct> updateOpeningStock(
    String productId,
    String quantity,
    String purchasePrice,
  ) async {
    final response = await _authorized(
      (token) => _httpClient.put(
        _baseUri.resolve('/stocks/$productId/opening'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'quantity': quantity,
          'purchasePrice': purchasePrice,
        }),
      ),
    );
    final body = _decode(response);
    _checkStatus(response, body, 200);
    return StockProduct.fromJson(body['product']);
  }

  @override
  Future<StockProduct> receiveStockPurchase(
    String productId,
    String quantity,
    String purchasePrice,
    String purchaseDate,
  ) async {
    final response = await _authorized(
      (token) => _httpClient.post(
        _baseUri.resolve('/stocks/$productId/purchases'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'quantity': quantity,
          'purchasePrice': purchasePrice,
          'purchaseDate': purchaseDate,
        }),
      ),
    );
    final body = _decode(response);
    _checkStatus(response, body, 201);
    return StockProduct.fromJson(body['product']);
  }
}

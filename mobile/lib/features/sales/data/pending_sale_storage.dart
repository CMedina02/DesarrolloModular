import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:inventario_comercial/core/models/sale.dart';

typedef PendingSale = ({String key, SaleCreateRequest request});

/// Persists the original confirmation before sending it to the server.
class PendingSaleStorage {
  PendingSaleStorage(String apiBaseUrl, String businessId, String sellerId)
    : _key =
          'dm_pending_sale_${base64Url.encode(utf8.encode(jsonEncode([apiBaseUrl, businessId, sellerId])))}';

  final String _key;
  final _storage = const FlutterSecureStorage();

  Future<PendingSale?> read() async {
    final value = await _storage.read(key: _key);
    if (value == null) return null;
    final json = jsonDecode(value) as Map<String, dynamic>;
    return (
      key: json['key'] as String,
      request: SaleCreateRequest.fromJson(
        json['request'] as Map<String, dynamic>,
      ),
    );
  }

  Future<void> save(PendingSale sale) => _storage.write(
    key: _key,
    value: jsonEncode({'key': sale.key, 'request': sale.request.toJson()}),
  );

  Future<void> clear() => _storage.delete(key: _key);
}

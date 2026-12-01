import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Almacén de secretos (API keys, tokens) cifrado por el sistema operativo.
class SecretStore {
  static const _s = FlutterSecureStorage();
  static Future<String?> leer(String k) => _s.read(key: k);
  static Future<void> guardar(String k, String v) => _s.write(key: k, value: v);
  static Future<void> borrar(String k) => _s.delete(key: k);
}

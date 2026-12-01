import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

/// Hash de contraseñas con PBKDF2-HMAC-SHA256 + sal aleatoria por usuario.
///
/// Formato almacenado: `pbkdf2$iteraciones$salBase64$hashBase64`
/// Los hashes antiguos (SHA-256 sin sal, 64 caracteres hex) se siguen
/// verificando; ApiService.login los migra al formato nuevo al primer acceso.
class PasswordHasher {
  static const int _iteraciones = 60000;
  static const String _prefijo = 'pbkdf2';

  static String hash(String password) {
    final rnd = Random.secure();
    final sal = Uint8List.fromList(List.generate(16, (_) => rnd.nextInt(256)));
    final dk = _pbkdf2(utf8.encode(password), sal, _iteraciones);
    return '$_prefijo\$$_iteraciones\$${base64.encode(sal)}\$${base64.encode(dk)}';
  }

  static bool esLegacy(String almacenado) =>
      !almacenado.startsWith('$_prefijo\$');

  static bool verificar(String password, String almacenado) {
    if (esLegacy(almacenado)) {
      final legacy = sha256.convert(utf8.encode(password)).toString();
      return _igual(utf8.encode(legacy), utf8.encode(almacenado));
    }
    final partes = almacenado.split('\$');
    if (partes.length != 4) return false;
    final iter = int.tryParse(partes[1]);
    if (iter == null) return false;
    try {
      final sal = base64.decode(partes[2]);
      final esperado = base64.decode(partes[3]);
      final dk = _pbkdf2(utf8.encode(password), sal, iter);
      return _igual(dk, esperado);
    } catch (_) {
      return false;
    }
  }

  // PBKDF2 con un solo bloque (32 bytes = salida de SHA-256).
  static Uint8List _pbkdf2(List<int> password, List<int> sal, int iter) {
    final hmac = Hmac(sha256, password);
    var u = hmac.convert([...sal, 0, 0, 0, 1]).bytes;
    final t = List<int>.from(u);
    for (var i = 1; i < iter; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < t.length; j++) {
        t[j] ^= u[j];
      }
    }
    return Uint8List.fromList(t);
  }

  // Comparación en tiempo constante.
  static bool _igual(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var r = 0;
    for (var i = 0; i < a.length; i++) {
      r |= a[i] ^ b[i];
    }
    return r == 0;
  }
}
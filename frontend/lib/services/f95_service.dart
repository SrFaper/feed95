import 'dart:io';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as iaw;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class F95Resultado {
  final int id;
  final String nombre;
  final String portada;
  final String url;

  F95Resultado({
    required this.id,
    required this.nombre,
    required this.portada,
    required this.url,
  });
}

class F95Detalle {
  final String nombre;
  final String descripcion;
  final String portada;
  final String generos;
  final String version;
  final String imagenesExtra;

  F95Detalle({
    required this.nombre,
    required this.descripcion,
    required this.portada,
    required this.generos,
    required this.version,
    required this.imagenesExtra,
  });
}

class F95Service {
  static const _baseUrl = 'https://f95zone.to';
  static const _prefSesion = 'f95_sesion_activa';
  static const _prefUserAgent = 'f95_user_agent';
  static const _uaPorDefecto =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

  static Dio? _dio;
  static PersistCookieJar? _cookieJar;

  static Future<Dio> _getDio() async {
    if (_dio != null) return _dio!;

    await _limpiarRutaVieja();
    final cookiePath = await _rutaCookies();
    await Directory(cookiePath).create(recursive: true);

    final prefs = await SharedPreferences.getInstance();
    final userAgent = prefs.getString(_prefUserAgent) ?? _uaPorDefecto;

    _cookieJar = PersistCookieJar(storage: FileStorage(cookiePath));
    _dio = Dio(
      BaseOptions(
        baseUrl: _baseUrl,
        followRedirects: true,
        maxRedirects: 5,
        receiveTimeout: const Duration(seconds: 15),
        connectTimeout: const Duration(seconds: 10),
        headers: {
          'User-Agent': userAgent,
          'Accept':
              'text/html,application/xhtml+xml,application/json,*/*;q=0.9',
          'Accept-Language': 'en-US,en;q=0.9',
        },
      ),
    );

    _dio!.interceptors.add(CookieManager(_cookieJar!));
    return _dio!;
  }

  static Future<String> _rutaCookies() async {
    if (!kIsWeb && Platform.isWindows) {
      final appData = Platform.environment['APPDATA']!;
      return p.join(appData, 'feed95', 'f95_cookies');
    }
    final appDir = await getApplicationDocumentsDirectory();
    return p.join(appDir.path, 'f95_cookies');
  }

  static Future<void> _limpiarRutaVieja() async {
    if (kIsWeb || !Platform.isWindows) return;
    try {
      final docsDir = await getApplicationDocumentsDirectory();
      final rutaVieja = Directory(p.join(docsDir.path, 'f95_cookies'));
      if (await rutaVieja.exists()) {
        await rutaVieja.delete(recursive: true);
      }
    } catch (_) {}
  }

  /// Las URLs vienen escapadas en el HTML (&amp;). Las URLs firmadas de
  /// attachments necesitan el & real.
  static String _limpiarUrl(String url) => url.replaceAll('&amp;', '&');

  // ── Sesión ────────────────────────────────────────────────

  /// La sesión se considera activa si el login por WebView se completó.
  /// Su validez real se comprueba al usarla (ver _sesionExpirada).
  static Future<bool> tieneSesion() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefSesion) ?? false;
  }

  static Future<bool> asegurarSesion() => tieneSesion();

  /// Detecta que XenForo nos trató como invitados.
  static bool _sesionExpirada(String body) =>
      body.contains('data-logged-in="false"');

  /// Copia las cookies del WebView al CookieJar de Dio y guarda el
  /// User-Agent del WebView (cf_clearance está atado a él).
  static Future<bool> guardarSesionDesdeWebView({
    required List<iaw.Cookie> cookies,
    required String? userAgent,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (userAgent != null && userAgent.isNotEmpty) {
        await prefs.setString(_prefUserAgent, userAgent);
      }

      // Forzar que Dio se reconstruya con el User-Agent nuevo
      _dio = null;
      await _getDio();
      await _cookieJar!.deleteAll();

      final lista = <Cookie>[];
      for (final c in cookies) {
        try {
          final cookie = Cookie(c.name, '${c.value}')
            ..domain = (c.domain ?? 'f95zone.to').replaceFirst(
              RegExp(r'^\.'),
              '',
            )
            ..path = c.path ?? '/'
            ..secure = c.isSecure ?? false
            ..httpOnly = c.isHttpOnly ?? false;
          final exp = c.expiresDate;
          if (exp != null && exp > 0) {
            // Si viene en segundos (~1.7e9) lo paso a milisegundos (~1.7e12)
            final ms = exp < 100000000000 ? exp * 1000 : exp;
            final fecha = DateTime.fromMillisecondsSinceEpoch(ms);
            // Si quedara en el pasado, es un dato mal interpretado: se trata
            // como cookie de sesión (sin expires) en vez de descartarla.
            if (fecha.isAfter(DateTime.now())) cookie.expires = fecha;
          }
          lista.add(cookie);
        } catch (e) {
          debugPrint('F95 cookie descartada (${c.name}): $e');
        }
      }

      if (lista.isEmpty) return false;
      await _cookieJar!.saveFromResponse(Uri.parse(_baseUrl), lista);
      await prefs.setBool(_prefSesion, true);
      return true;
    } catch (e) {
      debugPrint('F95 guardarSesionDesdeWebView error: $e');
      return false;
    }
  }

  // Cerrar sesión
  static Future<void> cerrarSesion() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefSesion);
    await prefs.remove(_prefUserAgent);
    // Limpieza de versiones anteriores que guardaban la contraseña en claro
    await prefs.remove('f95_usuario');
    await prefs.remove('f95_password');

    try {
      await _getDio();
      await _cookieJar?.deleteAll();
    } catch (_) {}
    try {
      await iaw.CookieManager.instance().deleteAllCookies();
    } catch (_) {}

    _dio = null;
    _cookieJar = null;
  }

  // Buscar juegos
  static Future<List<F95Resultado>> buscar(String query) async {
    try {
      final ok = await asegurarSesion();
      if (!ok) return [];

      final dio = await _getDio();
      final response = await dio.get(
        '/search/1',
        queryParameters: {
          'q': query,
          't': 'post',
          'c[child_nodes]': '1',
          'c[nodes][0]': '2',
          'o': 'relevance',
        },
      );

      final body = response.data.toString();
      if (_sesionExpirada(body)) {
        await cerrarSesion();
        return [];
      }

      final resultados = <F95Resultado>[];
      final vistos = <int>{};

      // Regex ajustado para URLs relativas
      final threadRegex = RegExp(r'href="/threads/([^"]+?)\.(\d+)/"');
      final imageRegex = RegExp(
        r'<img[^>]+(?:data-src|src)="(https://[^"]+(?:attachments|preview)[^"]+)"',
      );

      final threadMatches = threadRegex.allMatches(body).toList();
      final imageMatches = imageRegex.allMatches(body).toList();

      int imageIndex = 0;

      for (int i = 0; i < threadMatches.length && resultados.length < 10; i++) {
        final match = threadMatches[i];
        final slug = match.group(1) ?? '';
        final id = int.tryParse(match.group(2) ?? '') ?? 0;

        // Saltar duplicados
        if (id == 0 || vistos.contains(id)) continue;
        vistos.add(id);

        final url = 'https://f95zone.to/threads/$slug.$id/';

        String nombre = slug
            .replaceAll('-', ' ')
            .split(' ')
            .map((w) => w.isNotEmpty ? w[0].toUpperCase() + w.substring(1) : w)
            .join(' ');

        final portada = imageIndex < imageMatches.length
            ? _limpiarUrl(imageMatches[imageIndex].group(1) ?? '')
            : '';
        imageIndex++;

        resultados.add(
          F95Resultado(id: id, nombre: nombre, portada: portada, url: url),
        );
      }

      return resultados;
    } catch (e) {
      debugPrint('F95 buscar error: $e');
      return [];
    }
  }

  // Obtener detalle de un juego
  static Future<F95Detalle?> obtenerDetalle(String url) async {
    try {
      final ok = await asegurarSesion();
      if (!ok) return null;
      final dio = await _getDio();
      final response = await dio.get(url);
      final body = response.data.toString();
      if (_sesionExpirada(body)) {
        await cerrarSesion();
        return null;
      }

      // Título desde og:title
      final ogTitleMatch = RegExp(
        r'<meta property="og:title" content="([^"]+)"',
      ).firstMatch(body);
      String nombre = ogTitleMatch?.group(1)?.trim() ?? '';
      nombre = nombre.replaceAll(' | F95zone', '').trim();

      // Prefijo "VN - Ren'Py - " (uno o varios niveles)
      nombre = nombre.replaceAll(RegExp(r'^(?:[^-]+ - )+'), '').trim();

      // Grupos entre corchetes: [Ch.4 v0.4] [Simbaclaw]
      // La versión es el primero que parece una versión; el nombre es todo
      // lo que va antes del primer corchete.
      String version = '';
      final grupos = RegExp(
        r'\[([^\]]+)\]',
      ).allMatches(nombre).map((m) => m.group(1)!.trim());
      for (final g in grupos) {
        if (RegExp(
          r'^(v\s?\d|ch\.?\s?\d|ep\.?\s?\d|chapter|episode|season|build|final|\d+(\.\d+)+)',
          caseSensitive: false,
        ).hasMatch(g)) {
          version = g.replaceFirst(
            RegExp(r'^v(?=\d)', caseSensitive: false),
            '',
          );
          break;
        }
      }
      final corte = nombre.indexOf('[');
      if (corte > 0) nombre = nombre.substring(0, corte).trim();

      // Decodificar entidades HTML básicas
      nombre = nombre
          .replaceAll('&amp;', '&')
          .replaceAll('&#039;', "'")
          .replaceAll('&quot;', '"')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>');

      // Portada — intentar varias fuentes en orden de prioridad
      String portada = '';

      // 1. Primera imagen grande del post (lbContainer-zoomer)
      final lbMatch = RegExp(
        r'lbContainer-zoomer[^>]+data-src="(https://attachments\.f95zone\.to/[^"]+)"',
      ).firstMatch(body);
      if (lbMatch != null) {
        portada = lbMatch.group(1) ?? '';
      }

      // 2. Primera bbImage con attachments
      if (portada.isEmpty) {
        final bbMatch = RegExp(
          r'<img[^>]+data-src="(https://attachments\.f95zone\.to/(?!.*thumb)[^"]+)"',
        ).firstMatch(body);
        if (bbMatch != null) {
          portada = bbMatch.group(1) ?? '';
        }
      }

      // 3. og:image como último recurso (puede ser el favicon)
      if (portada.isEmpty || portada.contains('favicon')) {
        final ogImageMatch = RegExp(
          r'<meta property="og:image" content="([^"]+)"',
        ).firstMatch(body);
        final ogImage = ogImageMatch?.group(1) ?? '';
        if (!ogImage.contains('favicon')) {
          portada = ogImage;
        }
      }
      portada = _limpiarUrl(portada);

      // Imágenes adicionales: todas las de attachments en el primer post
      final primerPostMatch = RegExp(
        r'<article[^>]*class="[^"]*message-body[^"]*"[^>]*>(.*?)</article>',
        dotAll: true,
      ).firstMatch(body);

      final primerPost = primerPostMatch?.group(1) ?? body;

      final screenshotMatches = RegExp(
        r'(?:data-src|src)="(https://attachments\.f95zone\.to/[^"]+)"',
      ).allMatches(primerPost);

      final urls = screenshotMatches
          .map((m) => _limpiarUrl(m.group(1) ?? ''))
          .where((u) => u.isNotEmpty)
          .map((u) => u.replaceFirst('/thumb/', '/'))
          .where((u) => u != portada)
          .toSet()
          .take(20)
          .toList();

      final imagenesExtra = urls.join(',');

      // Descripción desde og:description
      final ogDescMatch = RegExp(
        r'<meta property="og:description" content="([^"]+)"',
      ).firstMatch(body);
      String descripcion = ogDescMatch?.group(1)?.trim() ?? '';
      descripcion = descripcion
          .replaceAll('&quot;', '"')
          .replaceAll('&amp;', '&')
          .replaceAll('&#039;', "'")
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>');

      // Tags — sin límite
      final tagMatches = RegExp(
        r'<a[^>]+class="tagItem[^"]*"[^>]*>\s*([^<]+?)\s*</a>',
      ).allMatches(body);
      final generos = tagMatches
          .map((m) => m.group(1)?.trim() ?? '')
          .where((t) => t.isNotEmpty)
          .toSet()
          .join(', ');

      return F95Detalle(
        nombre: nombre,
        descripcion: descripcion,
        portada: portada,
        generos: generos,
        version: version,
        imagenesExtra: imagenesExtra,
      );
    } catch (e) {
      debugPrint('F95 detalle error: $e');
      return null;
    }
  }
}

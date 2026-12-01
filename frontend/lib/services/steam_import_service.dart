import 'dart:convert';
import 'package:http/http.dart' as http;
import 'api_service.dart';

class SteamImportException implements Exception {
  final String mensaje;
  SteamImportException(this.mensaje);
  @override
  String toString() => mensaje;
}

class SteamJuegoBiblioteca {
  final int appId;
  final String nombre;
  final int minutosJugados;
  final DateTime? ultimaVez;
  SteamJuegoBiblioteca(
    this.appId,
    this.nombre,
    this.minutosJugados,
    this.ultimaVez,
  );
}

class SteamImportResultado {
  final int nuevos;
  final int actualizados;
  final int total;
  SteamImportResultado(this.nuevos, this.actualizados, this.total);
}

/// Importa la biblioteca de Steam (requiere API key gratuita de
/// https://steamcommunity.com/dev/apikey y perfil con "Detalles del juego"
/// en público). Solo se consulta Steam al importar; todo queda local.
class SteamImportService {
  static const prefApiKey = 'steam_api_key';
  static const prefSteamId = 'steam_id';

  static Future<String> resolverSteamId(String entrada, String apiKey) async {
    final limpio = entrada
        .trim()
        .replaceAll(RegExp(r'/+$'), '')
        .split('/')
        .last;
    if (RegExp(r'^\d{17}$').hasMatch(limpio)) return limpio;
    if (limpio.isEmpty) throw SteamImportException('SteamID vacío');

    final uri = Uri.https(
      'api.steampowered.com',
      '/ISteamUser/ResolveVanityURL/v1/',
      {'key': apiKey, 'vanityurl': limpio},
    );
    final r = await http.get(uri).timeout(const Duration(seconds: 15));
    if (r.statusCode == 403) throw SteamImportException('API key inválida');
    if (r.statusCode != 200) {
      throw SteamImportException('Steam respondió ${r.statusCode}');
    }
    final resp = (jsonDecode(r.body) as Map)['response'] as Map? ?? {};
    if (resp['success'] != 1) {
      throw SteamImportException('No se encontró ese perfil');
    }
    return resp['steamid'] as String;
  }

  static Future<List<SteamJuegoBiblioteca>> obtenerBiblioteca(
    String steamId,
    String apiKey,
  ) async {
    final uri =
        Uri.https('api.steampowered.com', '/IPlayerService/GetOwnedGames/v1/', {
          'key': apiKey,
          'steamid': steamId,
          'include_appinfo': '1',
          'include_played_free_games': '1',
          'format': 'json',
        });
    final r = await http.get(uri).timeout(const Duration(seconds: 30));
    if (r.statusCode == 403) {
      throw SteamImportException('API key inválida');
    }
    if (r.statusCode != 200) {
      throw SteamImportException('Steam respondió ${r.statusCode}');
    }
    final resp = (jsonDecode(r.body) as Map)['response'] as Map? ?? {};
    final games = resp['games'] as List?;
    if (games == null) {
      throw SteamImportException(
        'Biblioteca vacía o privada. Pon "Detalles del juego" en público en tu perfil de Steam.',
      );
    }
    return games
        .map((g) {
          final ts = g['rtime_last_played'] as int? ?? 0;
          return SteamJuegoBiblioteca(
            g['appid'] as int,
            (g['name'] as String?) ?? '',
            g['playtime_forever'] as int? ?? 0,
            ts > 0 ? DateTime.fromMillisecondsSinceEpoch(ts * 1000) : null,
          );
        })
        .where((g) => g.nombre.isNotEmpty)
        .toList();
  }

  static Future<SteamImportResultado> importar({
    required String entradaId,
    required String apiKey,
    required int usuarioId,
    int catalogo = 0,
  }) async {
    final steamId = await resolverSteamId(entradaId, apiKey);
    final lista = await obtenerBiblioteca(steamId, apiKey);
    final db = await ApiService.db;

    final existentes = await db.query(
      'juegos',
      columns: ['id', 'steam_appid', 'tiempo_jugado'],
      where: 'usuario_id = ? AND steam_appid IS NOT NULL',
      whereArgs: [usuarioId],
    );
    final porAppId = {for (final e in existentes) e['steam_appid'] as int: e};

    final maxRes = await db.rawQuery(
      'SELECT MAX(posicion) AS m FROM juegos WHERE usuario_id = ? AND catalogo = ?',
      [usuarioId, catalogo],
    );
    var pos = ((maxRes.first['m'] as int?) ?? -1) + 1;
    final ahora = DateTime.now().toIso8601String();

    var nuevos = 0, actualizados = 0;
    final batch = db.batch();
    for (final g in lista) {
      final segundos = g.minutosJugados * 60;
      final ex = porAppId[g.appId];
      if (ex != null) {
        // Nunca bajamos el tiempo: puede incluir sesiones medidas por Feed95.
        if (segundos > (ex['tiempo_jugado'] as int? ?? 0)) {
          batch.update(
            'juegos',
            {
              'tiempo_jugado': segundos,
              if (g.ultimaVez != null)
                'ultima_sesion': g.ultimaVez!.toIso8601String(),
            },
            where: 'id = ?',
            whereArgs: [ex['id']],
          );
          actualizados++;
        }
        continue;
      }
      batch.insert('juegos', {
        'nombre_orig': g.nombre,
        'descripcion_orig': '',
        'generos_orig': '',
        'imagen_orig':
            'https://cdn.akamai.steamstatic.com/steam/apps/${g.appId}/header.jpg',
        'imagen_grid_orig':
            'https://cdn.akamai.steamstatic.com/steam/apps/${g.appId}/library_600x900.jpg',
        'version': '',
        'calificacion': 0,
        'estado': g.minutosJugados > 0 ? 'Playing' : 'Pending',
        'imagenes_extra': '',
        'usuario_id': usuarioId,
        'catalogo': catalogo,
        'posicion': pos++,
        'tiempo_jugado': segundos,
        'ultima_sesion': g.ultimaVez?.toIso8601String(),
        'fecha_agregado': ahora,
        'plataforma': 'PC',
        'steam_appid': g.appId,
      });
      nuevos++;
    }
    await batch.commit(noResult: true); // atómico: una sola transacción
    return SteamImportResultado(nuevos, actualizados, lista.length);
  }
}

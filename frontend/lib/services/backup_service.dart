import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'api_service.dart';
import 'image_cache_service.dart';

/// Backup v4:
///  - incluye imagen de perfil y (opcionalmente) las imágenes locales, en base64
///  - la importación es transaccional (todo o nada)
///  - no duplica perfiles, categorías ni juegos si se importa dos veces
class BackupService {
  static const _camposRutaJuego = [
    'imagen_orig_local',
    'imagen_override_local',
    'imagen_grid_orig_local',
    'imagen_grid_override_local',
  ];

  // Columnas de juegos que se copian tal cual (si vienen en el backup).
  static const _columnasJuego = [
    'nombre_orig',
    'nombre_override',
    'descripcion_orig',
    'descripcion_override',
    'generos_orig',
    'generos_override',
    'imagen_orig',
    'imagen_orig_local',
    'imagen_override',
    'imagen_override_local',
    'imagen_crop_x',
    'imagen_crop_y',
    'imagen_crop_w',
    'imagen_crop_h',
    'imagen_grid_orig',
    'imagen_grid_orig_local',
    'imagen_grid_override',
    'imagen_grid_override_local',
    'imagen_grid_crop_x',
    'imagen_grid_crop_y',
    'imagen_grid_crop_w',
    'imagen_grid_crop_h',
    'version',
    'calificacion',
    'estado',
    'ruta_ejecutable',
    'imagenes_extra',
    'catalogo',
    'posicion',
    'tiempo_jugado',
    'ultima_sesion',
    'fecha_agregado',
    'fecha_inicio',
    'fecha_fin',
    'plataforma',
    'notas',
    'steam_appid',
  ];

  static Future<String> exportar({bool incluirImagenes = true}) async {
    final database = await ApiService.db;
    final usuarios = await database.query('usuarios');
    final juegos = await database.query('juegos');
    final categorias = await database.query('categorias');
    final jc = await database.query('juego_categorias');

    final archivos = <String, String>{};
    Future<void> adjuntar(String? ruta) async {
      if (!incluirImagenes || ruta == null || ruta.isEmpty) return;
      if (archivos.containsKey(ruta)) return;
      final f = File(ruta);
      if (await f.exists()) {
        archivos[ruta] = base64Encode(await f.readAsBytes());
      }
    }

    for (final u in usuarios) {
      await adjuntar(u['imagen_perfil'] as String?);
    }
    for (final j in juegos) {
      for (final c in _camposRutaJuego) {
        await adjuntar(j[c] as String?);
      }
    }

    return jsonEncode({
      'version': 4,
      'fecha': DateTime.now().toIso8601String(),
      'usuarios': usuarios,
      'juegos': juegos,
      'categorias': categorias,
      'juego_categorias': jc,
      'archivos': archivos,
    });
  }

  static Future<Map<String, dynamic>> importar(String jsonStr) async {
    final database = await ApiService.db;
    final escritos = <File>[];
    try {
      final backup = jsonDecode(jsonStr) as Map<String, dynamic>;
      final usuarios = (backup['usuarios'] as List)
          .cast<Map<String, dynamic>>();
      final juegos = (backup['juegos'] as List).cast<Map<String, dynamic>>();
      final categorias = (backup['categorias'] as List? ?? [])
          .cast<Map<String, dynamic>>();
      final jcBackup = (backup['juego_categorias'] as List? ?? [])
          .cast<Map<String, dynamic>>();
      final archivos =
          (backup['archivos'] as Map?)?.cast<String, dynamic>() ?? {};

      Directory? dirCoversCache;
      Future<Directory> dirCovers() async =>
          dirCoversCache ??= await ImageCacheService.coversDir();
      final restauradas = <String, String?>{};

      // Si el archivo viene embebido y no existe ya en esa ruta, se escribe
      // en covers/ con nombre único. Si no viene embebido, se conserva la ruta.
      Future<String?> restaurar(String? ruta, String prefijo) async {
        if (ruta == null || ruta.isEmpty) return ruta;
        if (restauradas.containsKey(ruta)) return restauradas[ruta];
        final b64 = archivos[ruta];
        String? resultado = ruta;
        if (b64 is String && !await File(ruta).exists()) {
          final nombre =
              '${prefijo}_${DateTime.now().microsecondsSinceEpoch}_${restauradas.length}${p.extension(ruta)}';
          final f = File(p.join((await dirCovers()).path, nombre));
          await f.writeAsBytes(base64Decode(b64));
          escritos.add(f);
          resultado = f.path;
        }
        restauradas[ruta] = resultado;
        return resultado;
      }

      final res = await database.transaction((txn) async {
        var perfilesNuevos = 0,
            categoriasNuevas = 0,
            juegosNuevos = 0,
            omitidos = 0;
        final mapaUsuarios = <int, int>{};
        final mapaCategorias = <int, int>{};
        final mapaJuegos = <int, int>{};

        for (final u in usuarios) {
          final existente = await txn.query(
            'usuarios',
            where: 'nombre = ?',
            whereArgs: [u['nombre']],
            limit: 1,
          );
          if (existente.isNotEmpty) {
            mapaUsuarios[u['id'] as int] = existente.first['id'] as int;
            continue;
          }
          final nuevoId = await txn.insert('usuarios', {
            'nombre': u['nombre'],
            'password': u['password'] ?? '',
            'color': u['color'] ?? 4280391411,
            'imagen_perfil': await restaurar(
              u['imagen_perfil'] as String?,
              'perfil',
            ),
          });
          mapaUsuarios[u['id'] as int] = nuevoId;
          perfilesNuevos++;
        }

        for (final c in categorias) {
          final uid = mapaUsuarios[c['usuario_id'] as int];
          if (uid == null) continue;
          final cat = (c['catalogo'] as int?) ?? 0;
          final ex = await txn.query(
            'categorias',
            columns: ['id'],
            where: 'usuario_id = ? AND catalogo = ? AND nombre = ?',
            whereArgs: [uid, cat, c['nombre']],
            limit: 1,
          );
          if (ex.isNotEmpty) {
            mapaCategorias[c['id'] as int] = ex.first['id'] as int;
            continue;
          }
          mapaCategorias[c['id'] as int] = await txn.insert('categorias', {
            'nombre': c['nombre'],
            'imagen': c['imagen'],
            'catalogo': cat,
            'usuario_id': uid,
          });
          categoriasNuevas++;
        }

        // Claves de juegos ya presentes, por usuario, para no duplicar.
        String clave(Map<String, dynamic> j) =>
            '${j['catalogo'] ?? 0}|${j['nombre_orig'] ?? ''}|${j['nombre_override'] ?? ''}|${j['version'] ?? ''}';
        final existentes = <int, Set<String>>{};
        for (final uid in mapaUsuarios.values.toSet()) {
          final rows = await txn.query(
            'juegos',
            columns: ['catalogo', 'nombre_orig', 'nombre_override', 'version'],
            where: 'usuario_id = ?',
            whereArgs: [uid],
          );
          existentes[uid] = rows.map(clave).toSet();
        }

        for (final j in juegos) {
          final uid = mapaUsuarios[j['usuario_id'] as int];
          if (uid == null) continue;
          if (!existentes[uid]!.add(clave(j))) {
            omitidos++;
            continue;
          }
          final data = <String, dynamic>{'usuario_id': uid};
          for (final c in _columnasJuego) {
            if (j[c] != null) {
              data[c] = j[c];
            }
          }
          for (final c in _camposRutaJuego) {
            if (data[c] != null) {
              data[c] = await restaurar(data[c] as String?, 'img');
            }
          }
          mapaJuegos[j['id'] as int] = await txn.insert('juegos', data);
          juegosNuevos++;
        }

        // Relaciones: formato v3+ o (legacy v2) categoria_id dentro del juego.
        final batch = txn.batch();
        void relacion(dynamic jid, dynamic cid) {
          final nj = mapaJuegos[jid];
          final nc = mapaCategorias[cid];
          if (nj == null || nc == null) return;
          batch.insert('juego_categorias', {
            'juego_id': nj,
            'categoria_id': nc,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }

        if (jcBackup.isNotEmpty) {
          for (final r in jcBackup) {
            relacion(r['juego_id'], r['categoria_id']);
          }
        } else {
          for (final j in juegos) {
            if (j['categoria_id'] != null) relacion(j['id'], j['categoria_id']);
          }
        }
        await batch.commit(noResult: true);

        return {
          'perfiles': perfilesNuevos,
          'categorias': categoriasNuevas,
          'juegos': juegosNuevos,
          'omitidos': omitidos,
        };
      });

      return {'success': true, 'messageKey': ApiKeys.backupRestaurado, ...res};
    } catch (_) {
      // Rollback de la BD ya ocurrió; limpiamos también los archivos escritos.
      for (final f in escritos) {
        try {
          await f.delete();
        } catch (_) {}
      }
      return {'success': false, 'messageKey': ApiKeys.backupArchivoInvalido};
    }
  }
}

import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:path/path.dart';
import '../models/juego.dart';
import '../models/usuario.dart';
import '../models/categoria.dart';
import 'database_schema.dart';
import 'image_cache_service.dart';
import 'password_hasher.dart';

class ApiKeys {
  static const perfilCreadoOk = 'apiPerfilCreadoOk';
  static const nombreDuplicado = 'apiNombreDuplicado';
  static const passwordIncorrecta = 'apiPasswordIncorrecta';
  static const perfilActualizadoOk = 'apiPerfilActualizadoOk';
  static const nombreEnUso = 'apiNombreEnUso';
  static const perfilEliminado = 'apiPerfilEliminado';
  static const categoriaCreada = 'apiCategoriaCreada';
  static const categoriaActualizada = 'apiCategoriaActualizada';
  static const juegoAgregadoOk = 'juegoFormAgregado';
  static const juegoActualizadoOk = 'juegoFormActualizado';
  static const juegoEliminadoOk = 'juegoFormEliminado';
  static const backupArchivoInvalido = 'apiBackupArchivoInvalido';
  static const backupRestaurado = 'apiBackupRestaurado';
}

const _kNoPassword = '';

class ApiService {
  static Database? _db;

  static Future<Database> get db async {
    if (_db != null) return _db!;
    _db = await _initDb();
    return _db!;
  }

  static Future<Database> _initDb() async {
    if (!kIsWeb && (Platform.isWindows || Platform.isLinux)) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
    String path;
    if (!kIsWeb && Platform.isWindows) {
      final appData = Platform.environment['APPDATA']!;
      final dir = Directory(join(appData, 'feed95'));
      if (!await dir.exists()) await dir.create(recursive: true);
      path = join(dir.path, 'feed95.db');
    } else {
      path = join(await getDatabasesPath(), 'feed95.db');
    }
    return abrirBaseDeDatos(path);
  }

  // ── Hooks para tests ──────────────────────────────────────────────────────
  @visibleForTesting
  static Future<void> iniciarParaTests() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    _db = await abrirBaseDeDatos(inMemoryDatabasePath);
  }

  @visibleForTesting
  static Future<void> cerrar() async {
    await _db?.close();
    _db = null;
  }

  // ── Contraseñas ───────────────────────────────────────────────────────────
  static bool _sinPassword(String s) => s == _kNoPassword;

  // ── Usuarios ──────────────────────────────────────────────────────────────
  static Future<Map<String, dynamic>> registrarUsuario({
    required String nombre,
    required String password,
    required int color,
    String? imagenPerfil,
  }) async {
    final database = await db;
    final stored = password.isEmpty
        ? _kNoPassword
        : PasswordHasher.hash(password);
    try {
      final id = await database.insert('usuarios', {
        'nombre': nombre,
        'password': stored,
        'color': color,
        'imagen_perfil': ?imagenPerfil,
      });
      final result = await database.query(
        'usuarios',
        where: 'id = ?',
        whereArgs: [id],
      );
      return {
        'success': true,
        'messageKey': ApiKeys.perfilCreadoOk,
        'usuario': result.first,
      };
    } catch (_) {
      return {'success': false, 'messageKey': ApiKeys.nombreDuplicado};
    }
  }

  static Future<Map<String, dynamic>> login({
    required String nombre,
    required String password,
  }) async {
    final database = await db;
    final byName = await database.query(
      'usuarios',
      where: 'nombre = ?',
      whereArgs: [nombre],
    );
    if (byName.isEmpty) {
      return {'success': false, 'messageKey': ApiKeys.passwordIncorrecta};
    }
    final fila = byName.first;
    final stored = fila['password'] as String;
    if (_sinPassword(stored)) return {'success': true, 'usuario': fila};

    if (PasswordHasher.verificar(password, stored)) {
      // Migración transparente de SHA-256 sin sal → PBKDF2 con sal.
      if (PasswordHasher.esLegacy(stored)) {
        await database.update(
          'usuarios',
          {'password': PasswordHasher.hash(password)},
          where: 'id = ?',
          whereArgs: [fila['id']],
        );
      }
      return {'success': true, 'usuario': fila};
    }
    return {'success': false, 'messageKey': ApiKeys.passwordIncorrecta};
  }

  static Future<bool> perfilTienePassword(int id) async {
    final database = await db;
    final r = await database.query(
      'usuarios',
      columns: ['password'],
      where: 'id = ?',
      whereArgs: [id],
    );
    if (r.isEmpty) return false;
    return !_sinPassword(r.first['password'] as String);
  }

  static Future<List<Usuario>> listarUsuarios() async {
    final database = await db;
    final r = await database.query('usuarios', orderBy: 'nombre ASC');
    return r.map(Usuario.fromJson).toList();
  }

  static Future<Map<String, dynamic>> editarUsuario({
    required int id,
    required String nombre,
    String? password,
    int? color,
    String? imagenPerfil,
    bool limpiarImagen = false,
    bool quitarPassword = false,
  }) async {
    final database = await db;
    try {
      final data = <String, dynamic>{'nombre': nombre};
      if (quitarPassword) {
        data['password'] = _kNoPassword;
      } else if (password != null && password.isNotEmpty) {
        data['password'] = PasswordHasher.hash(password);
      }
      if (color != null) data['color'] = color;
      if (limpiarImagen) {
        data['imagen_perfil'] = null;
      } else if (imagenPerfil != null) {
        data['imagen_perfil'] = imagenPerfil;
      }
      await database.update('usuarios', data, where: 'id = ?', whereArgs: [id]);
      return {'success': true, 'messageKey': ApiKeys.perfilActualizadoOk};
    } catch (_) {
      return {'success': false, 'messageKey': ApiKeys.nombreEnUso};
    }
  }

  /// Borra perfil, juegos, categorías, relaciones (cascade) e imágenes en disco.
  static Future<Map<String, dynamic>> eliminarUsuario(int id) async {
    final database = await db;
    final ids = (await database.query(
      'juegos',
      columns: ['id'],
      where: 'usuario_id = ?',
      whereArgs: [id],
    )).map((r) => r['id'] as int).toList();
    await database.transaction((txn) async {
      await txn.delete('juegos', where: 'usuario_id = ?', whereArgs: [id]);
      await txn.delete('categorias', where: 'usuario_id = ?', whereArgs: [id]);
      await txn.delete('usuarios', where: 'id = ?', whereArgs: [id]);
    });
    for (final jid in ids) {
      await ImageCacheService.eliminarCache(jid);
    }
    return {'success': true, 'messageKey': ApiKeys.perfilEliminado};
  }

  static Future<Usuario?> obtenerUsuarioPorId(int id) async {
    final database = await db;
    final r = await database.query(
      'usuarios',
      where: 'id = ?',
      whereArgs: [id],
    );
    return r.isNotEmpty ? Usuario.fromJson(r.first) : null;
  }

  static Usuario convertirUsuario(Map<String, dynamic> json) =>
      Usuario.fromJson(json);

  // ── Juegos ────────────────────────────────────────────────────────────────
  static Future<List<Juego>> obtenerJuegos(
    int usuarioId, {
    int catalogo = 0,
  }) async {
    final database = await db;
    final rows = await database.query(
      'juegos',
      where: 'usuario_id = ? AND catalogo = ?',
      whereArgs: [usuarioId, catalogo],
      orderBy: 'posicion ASC, id ASC',
    );
    if (rows.isEmpty) return [];

    // JOIN en vez de IN (...) con N placeholders: SQLite limita las variables.
    final catRows = await database.rawQuery(
      'SELECT jc.juego_id, jc.categoria_id FROM juego_categorias jc '
      'JOIN juegos j ON j.id = jc.juego_id WHERE j.usuario_id = ? AND j.catalogo = ?',
      [usuarioId, catalogo],
    );
    final mapa = <int, List<int>>{};
    for (final c in catRows) {
      mapa
          .putIfAbsent(c['juego_id'] as int, () => [])
          .add(c['categoria_id'] as int);
    }
    return rows
        .map((r) => Juego.fromJson(r, categorias: mapa[r['id'] as int] ?? []))
        .toList();
  }

  static Future<Juego?> obtenerJuegoPorId(int id) async {
    final database = await db;
    final rows = await database.query(
      'juegos',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Juego.fromJson(
      rows.first,
      categorias: await obtenerCategoriasDeJuego(id),
    );
  }

  static Future<Map<String, dynamic>> crearJuego({
    String nombreOrig = '',
    String? nombreOverride,
    String descripcionOrig = '',
    String? descripcionOverride,
    String generosOrig = '',
    String? generosOverride,
    String imagenOrig = '',
    String? imagenOrigLocal,
    String? imagenOverride,
    String? imagenOverrideLocal,
    double imagenCropX = 0,
    double imagenCropY = 0,
    double imagenCropW = 1,
    double imagenCropH = 1,
    String imagenGridOrig = '',
    String? imagenGridOrigLocal,
    String? imagenGridOverride,
    String? imagenGridOverrideLocal,
    double imagenGridCropX = 0,
    double imagenGridCropY = 0,
    double imagenGridCropW = 1,
    double imagenGridCropH = 1,
    required String version,
    required String calificacion,
    required String estado,
    required int usuarioId,
    String? rutaEjecutable,
    String? imagenesExtra,
    int catalogo = 0,
    String plataforma = 'PC',
    String? notas,
    int? steamAppId,
  }) async {
    final database = await db;
    final maxResult = await database.rawQuery(
      'SELECT MAX(posicion) as max FROM juegos WHERE usuario_id = ? AND catalogo = ?',
      [usuarioId, catalogo],
    );
    final maxPos = (maxResult.first['max'] as int?) ?? -1;

    final id = await database.insert('juegos', {
      'nombre_orig': nombreOrig,
      'nombre_override': nombreOverride,
      'descripcion_orig': descripcionOrig,
      'descripcion_override': descripcionOverride,
      'generos_orig': generosOrig,
      'generos_override': generosOverride,
      'imagen_orig': imagenOrig,
      'imagen_orig_local': imagenOrigLocal,
      'imagen_override': imagenOverride,
      'imagen_override_local': imagenOverrideLocal,
      'imagen_crop_x': imagenCropX,
      'imagen_crop_y': imagenCropY,
      'imagen_crop_w': imagenCropW,
      'imagen_crop_h': imagenCropH,
      'imagen_grid_orig': imagenGridOrig,
      'imagen_grid_orig_local': imagenGridOrigLocal,
      'imagen_grid_override': imagenGridOverride,
      'imagen_grid_override_local': imagenGridOverrideLocal,
      'imagen_grid_crop_x': imagenGridCropX,
      'imagen_grid_crop_y': imagenGridCropY,
      'imagen_grid_crop_w': imagenGridCropW,
      'imagen_grid_crop_h': imagenGridCropH,
      'version': version,
      'calificacion': (int.tryParse(calificacion) ?? 0).clamp(0, 10),
      'estado': estado,
      'ruta_ejecutable': rutaEjecutable,
      'imagenes_extra': imagenesExtra,
      'usuario_id': usuarioId,
      'catalogo': catalogo,
      'posicion': maxPos + 1,
      'fecha_agregado': DateTime.now().toIso8601String(),
      'plataforma': plataforma,
      'notas': notas,
      'steam_appid': steamAppId,
    });
    return {'success': true, 'messageKey': ApiKeys.juegoAgregadoOk, 'id': id};
  }

  static Future<Map<String, dynamic>> actualizarJuego({
    required int id,
    String? nombreOrig,
    String? nombreOverride,
    String? descripcionOrig,
    String? descripcionOverride,
    String? generosOrig,
    String? generosOverride,
    String? imagenOrig,
    String? imagenOrigLocal,
    String? imagenOverride,
    String? imagenOverrideLocal,
    double imagenCropX = 0,
    double imagenCropY = 0,
    double imagenCropW = 1,
    double imagenCropH = 1,
    String? imagenGridOrig,
    String? imagenGridOrigLocal,
    String? imagenGridOverride,
    String? imagenGridOverrideLocal,
    double imagenGridCropX = 0,
    double imagenGridCropY = 0,
    double imagenGridCropW = 1,
    double imagenGridCropH = 1,
    required String version,
    required String calificacion,
    required String estado,
    String? rutaEjecutable,
    String? imagenesExtra,
    int catalogo = 0,
    String? plataforma,
    String? notas,
    String? fechaInicio,
    String? fechaFin,
  }) async {
    final database = await db;
    final data = <String, dynamic>{
      'version': version,
      'calificacion': (int.tryParse(calificacion) ?? 0).clamp(0, 10),
      'estado': estado,
      'ruta_ejecutable': rutaEjecutable,
      'imagenes_extra': imagenesExtra ?? '',
      'catalogo': catalogo,
      'nombre_override': nombreOverride,
      'descripcion_override': descripcionOverride,
      'generos_override': generosOverride,
      'imagen_override': imagenOverride,
      'imagen_override_local': imagenOverrideLocal,
      'imagen_crop_x': imagenCropX,
      'imagen_crop_y': imagenCropY,
      'imagen_crop_w': imagenCropW,
      'imagen_crop_h': imagenCropH,
      'imagen_grid_override': imagenGridOverride,
      'imagen_grid_override_local': imagenGridOverrideLocal,
      'imagen_grid_crop_x': imagenGridCropX,
      'imagen_grid_crop_y': imagenGridCropY,
      'imagen_grid_crop_w': imagenGridCropW,
      'imagen_grid_crop_h': imagenGridCropH,
    };
    if (nombreOrig != null) data['nombre_orig'] = nombreOrig;
    if (descripcionOrig != null) data['descripcion_orig'] = descripcionOrig;
    if (generosOrig != null) data['generos_orig'] = generosOrig;
    if (imagenOrig != null) data['imagen_orig'] = imagenOrig;
    if (imagenOrigLocal != null) {
      data['imagen_orig_local'] = imagenOrigLocal;
    }
    if (imagenGridOrig != null) data['imagen_grid_orig'] = imagenGridOrig;
    if (imagenGridOrigLocal != null) {
      data['imagen_grid_orig_local'] = imagenGridOrigLocal;
    }
    if (plataforma != null) data['plataforma'] = plataforma;
    if (notas != null) data['notas'] = notas;
    if (fechaInicio != null) data['fecha_inicio'] = fechaInicio;
    if (fechaFin != null) data['fecha_fin'] = fechaFin;

    await database.update('juegos', data, where: 'id = ?', whereArgs: [id]);
    return {'success': true, 'messageKey': ApiKeys.juegoActualizadoOk};
  }

  /// Estado + calificación. Al marcar Completed se fija fecha_fin (una vez);
  /// al pasar a Playing se fija fecha_inicio (una vez).
  static Future<void> actualizarEstadoYCalificacion({
    required int id,
    required String estado,
    required int calificacion,
  }) async {
    final database = await db;
    final ahora = DateTime.now().toIso8601String();
    await database.rawUpdate(
      'UPDATE juegos SET estado = ?, calificacion = ?, '
      "fecha_fin = CASE WHEN ? = 'Completed' THEN COALESCE(fecha_fin, ?) ELSE fecha_fin END, "
      "fecha_inicio = CASE WHEN ? IN ('Playing','Completed') THEN COALESCE(fecha_inicio, ?) ELSE fecha_inicio END "
      'WHERE id = ?',
      [estado, calificacion.clamp(0, 10), estado, ahora, estado, ahora, id],
    );
  }

  /// Suma una sesión de juego (en segundos) y actualiza última sesión.
  /// Si el juego estaba Pending pasa a Playing.
  static Future<void> registrarSesion({
    required int id,
    required int segundos,
  }) async {
    final database = await db;
    final ahora = DateTime.now().toIso8601String();
    await database.rawUpdate(
      'UPDATE juegos SET tiempo_jugado = tiempo_jugado + ?, ultima_sesion = ?, '
      'fecha_inicio = COALESCE(fecha_inicio, ?), '
      "estado = CASE WHEN estado = 'Pending' THEN 'Playing' ELSE estado END "
      'WHERE id = ?',
      [segundos, ahora, ahora, id],
    );
  }

  static Future<void> actualizarRutasLocales({
    required int id,
    String? imagenGridLocal,
    bool imagenGridEsOverride = false,
    String? imagenDetalleLocal,
    bool imagenDetalleEsOverride = false,
  }) async {
    final database = await db;
    final data = <String, dynamic>{};
    if (imagenGridLocal != null) {
      data[imagenGridEsOverride
              ? 'imagen_grid_override_local'
              : 'imagen_grid_orig_local'] =
          imagenGridLocal;
    }
    if (imagenDetalleLocal != null) {
      data[imagenDetalleEsOverride
              ? 'imagen_override_local'
              : 'imagen_orig_local'] =
          imagenDetalleLocal;
    }
    if (data.isEmpty) return;
    await database.update('juegos', data, where: 'id = ?', whereArgs: [id]);
  }

  static Future<Map<String, dynamic>> eliminarJuego(int id) async {
    final database = await db;
    await database.delete(
      'juegos',
      where: 'id = ?',
      whereArgs: [id],
    ); // cascade
    await ImageCacheService.eliminarCache(id);
    return {'success': true, 'messageKey': ApiKeys.juegoEliminadoOk};
  }

  // ── Categorías ────────────────────────────────────────────────────────────
  static Future<List<Categoria>> obtenerCategorias(
    int usuarioId,
    int catalogo,
  ) async {
    final database = await db;
    final r = await database.query(
      'categorias',
      where: 'usuario_id = ? AND catalogo = ?',
      whereArgs: [usuarioId, catalogo],
      orderBy: 'nombre ASC',
    );
    return r.map(Categoria.fromJson).toList();
  }

  static Future<Map<String, dynamic>> crearCategoria({
    required String nombre,
    String? imagen,
    required int usuarioId,
    required int catalogo,
  }) async {
    final database = await db;
    await database.insert('categorias', {
      'nombre': nombre,
      'imagen': imagen,
      'usuario_id': usuarioId,
      'catalogo': catalogo,
    });
    return {'success': true, 'messageKey': ApiKeys.categoriaCreada};
  }

  static Future<Map<String, dynamic>> editarCategoria({
    required int id,
    required String nombre,
    String? imagen,
  }) async {
    final database = await db;
    await database.update(
      'categorias',
      {'nombre': nombre, 'imagen': imagen},
      where: 'id = ?',
      whereArgs: [id],
    );
    return {'success': true, 'messageKey': ApiKeys.categoriaActualizada};
  }

  static Future<void> eliminarCategoria(int id) async {
    final database = await db;
    await database.delete(
      'categorias',
      where: 'id = ?',
      whereArgs: [id],
    ); // cascade
  }

  static Future<List<int>> obtenerCategoriasDeJuego(int juegoId) async {
    final database = await db;
    final rows = await database.query(
      'juego_categorias',
      columns: ['categoria_id'],
      where: 'juego_id = ?',
      whereArgs: [juegoId],
    );
    return rows.map((r) => r['categoria_id'] as int).toList();
  }

  static Future<void> asignarCategoria(int juegoId, int categoriaId) async {
    final database = await db;
    await database.insert('juego_categorias', {
      'juego_id': juegoId,
      'categoria_id': categoriaId,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  static Future<void> quitarCategoria(int juegoId, int categoriaId) async {
    final database = await db;
    await database.delete(
      'juego_categorias',
      where: 'juego_id = ? AND categoria_id = ?',
      whereArgs: [juegoId, categoriaId],
    );
  }

  static Future<void> sincronizarCategorias(
    int juegoId,
    List<int> categoriaIds,
  ) async {
    final database = await db;
    final batch = database.batch();
    batch.delete(
      'juego_categorias',
      where: 'juego_id = ?',
      whereArgs: [juegoId],
    );
    for (final cid in categoriaIds) {
      batch.insert('juego_categorias', {
        'juego_id': juegoId,
        'categoria_id': cid,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await batch.commit(noResult: true);
  }

  // ── Orden ─────────────────────────────────────────────────────────────────
  static Future<void> guardarOrden(List<int> idsOrdenados) async {
    final database = await db;
    final batch = database.batch();
    for (var i = 0; i < idsOrdenados.length; i++) {
      batch.update(
        'juegos',
        {'posicion': i},
        where: 'id = ?',
        whereArgs: [idsOrdenados[i]],
      );
    }
    await batch.commit(noResult: true);
  }

  // ── Estadísticas ──────────────────────────────────────────────────────────
  /// Mantiene las claves antiguas (total, completados, jugando) y añade
  /// tiempoTotal (segundos), porEstado y tiempoPorEstado.
  static Future<Map<String, dynamic>> obtenerEstadisticas(int usuarioId) async {
    final database = await db;
    final rows = await database.rawQuery(
      'SELECT estado, COUNT(*) AS c, COALESCE(SUM(tiempo_jugado),0) AS t '
      'FROM juegos WHERE usuario_id = ? GROUP BY estado',
      [usuarioId],
    );
    final porEstado = <String, int>{};
    final tiempoPorEstado = <String, int>{};
    var total = 0, tiempo = 0;
    for (final r in rows) {
      final e = (r['estado'] as String?) ?? 'Pending';
      final c = r['c'] as int;
      final t = r['t'] as int;
      porEstado[e] = c;
      tiempoPorEstado[e] = t;
      total += c;
      tiempo += t;
    }
    return {
      'total': total,
      'completados': porEstado['Completed'] ?? 0,
      'jugando': porEstado['Playing'] ?? 0,
      'tiempoTotal': tiempo,
      'porEstado': porEstado,
      'tiempoPorEstado': tiempoPorEstado,
    };
  }
}

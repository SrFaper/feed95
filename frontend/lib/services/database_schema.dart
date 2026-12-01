import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const int kDbVersion = 14;

const String sqlUsuarios = '''
CREATE TABLE IF NOT EXISTS usuarios (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  nombre TEXT NOT NULL UNIQUE,
  password TEXT NOT NULL,
  color INTEGER NOT NULL DEFAULT 4280391411,
  imagen_perfil TEXT
)''';

const String sqlJuegos = '''
CREATE TABLE juegos (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  nombre_orig TEXT,
  nombre_override TEXT,
  descripcion_orig TEXT,
  descripcion_override TEXT,
  generos_orig TEXT,
  generos_override TEXT,
  imagen_orig TEXT,
  imagen_orig_local TEXT,
  imagen_override TEXT,
  imagen_override_local TEXT,
  imagen_crop_x REAL NOT NULL DEFAULT 0,
  imagen_crop_y REAL NOT NULL DEFAULT 0,
  imagen_crop_w REAL NOT NULL DEFAULT 1,
  imagen_crop_h REAL NOT NULL DEFAULT 1,
  imagen_grid_orig TEXT,
  imagen_grid_orig_local TEXT,
  imagen_grid_override TEXT,
  imagen_grid_override_local TEXT,
  imagen_grid_crop_x REAL NOT NULL DEFAULT 0,
  imagen_grid_crop_y REAL NOT NULL DEFAULT 0,
  imagen_grid_crop_w REAL NOT NULL DEFAULT 1,
  imagen_grid_crop_h REAL NOT NULL DEFAULT 1,
  version TEXT,
  calificacion INTEGER,
  estado TEXT,
  ruta_ejecutable TEXT,
  imagenes_extra TEXT,
  usuario_id INTEGER NOT NULL,
  catalogo INTEGER NOT NULL DEFAULT 0,
  posicion INTEGER NOT NULL DEFAULT 0,
  tiempo_jugado INTEGER NOT NULL DEFAULT 0,
  ultima_sesion TEXT,
  fecha_agregado TEXT,
  fecha_inicio TEXT,
  fecha_fin TEXT,
  plataforma TEXT NOT NULL DEFAULT 'PC',
  notas TEXT,
  steam_appid INTEGER,
  FOREIGN KEY (usuario_id) REFERENCES usuarios(id) ON DELETE CASCADE
)''';

const String sqlCategorias = '''
CREATE TABLE IF NOT EXISTS categorias (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  nombre TEXT NOT NULL,
  imagen TEXT,
  catalogo INTEGER NOT NULL DEFAULT 0,
  usuario_id INTEGER NOT NULL,
  FOREIGN KEY (usuario_id) REFERENCES usuarios(id) ON DELETE CASCADE
)''';

const String sqlJuegoCategorias = '''
CREATE TABLE IF NOT EXISTS juego_categorias (
  juego_id INTEGER NOT NULL,
  categoria_id INTEGER NOT NULL,
  PRIMARY KEY (juego_id, categoria_id),
  FOREIGN KEY (juego_id) REFERENCES juegos(id) ON DELETE CASCADE,
  FOREIGN KEY (categoria_id) REFERENCES categorias(id) ON DELETE CASCADE
)''';

Future<Database> abrirBaseDeDatos(String path) {
  return openDatabase(
    path,
    version: kDbVersion,
    // Sin esto SQLite IGNORA las foreign keys y ON DELETE CASCADE no funciona.
    onOpen: (db) async => db.execute('PRAGMA foreign_keys = ON'),
    onCreate: (db, _) async {
      await db.execute(sqlUsuarios);
      await db.execute(sqlJuegos.replaceFirst('CREATE TABLE', 'CREATE TABLE IF NOT EXISTS'));
      await db.execute(sqlCategorias);
      await db.execute(sqlJuegoCategorias);
      await _crearIndices(db);
    },
    onUpgrade: _migrar,
  );
}

Future<Set<String>> _columnas(Database db, String tabla) async {
  final rows = await db.rawQuery('PRAGMA table_info($tabla)');
  return rows.map((r) => r['name'] as String).toSet();
}

Future<void> _agregarColumna(
  Database db,
  String tabla,
  String columna,
  String definicion,
) async {
  if ((await _columnas(db, tabla)).contains(columna)) return;
  await db.execute('ALTER TABLE $tabla ADD COLUMN $columna $definicion');
}

Future<void> _crearIndices(Database db) async {
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_juegos_usuario ON juegos(usuario_id, catalogo)',
  );
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_jc_categoria ON juego_categorias(categoria_id)',
  );
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_juegos_steam ON juegos(usuario_id, steam_appid)',
  );
}

/// Reemplaza el antiguo "DROP TABLE juegos" (v10), que borraba todos los
/// datos. Ahora se renombra, se crea la tabla nueva, se copian las columnas
/// que coincidan (con alias para nombres antiguos) y recién entonces se borra.
Future<void> _reconstruirJuegos(Database db) async {
  final viejas = await _columnas(db, 'juegos');
  if (viejas.isEmpty) {
    await db.execute(sqlJuegos);
    return;
  }
  await db.execute('ALTER TABLE juegos RENAME TO juegos_old');
  await db.execute(sqlJuegos);
  await db.execute(sqlJuegoCategorias);

  final nuevas = await _columnas(db, 'juegos');
  const alias = {
    'nombre': 'nombre_orig',
    'descripcion': 'descripcion_orig',
    'generos': 'generos_orig',
    'imagen': 'imagen_orig',
    'imagen_local': 'imagen_orig_local',
    'imagen_grid': 'imagen_grid_orig',
    'imagen_grid_local': 'imagen_grid_orig_local',
  };
  final pares = <String, String>{}; // columna nueva -> columna vieja
  for (final c in nuevas) {
    if (viejas.contains(c)) pares[c] = c;
  }
  alias.forEach((vieja, nueva) {
    if (viejas.contains(vieja) && !pares.containsKey(nueva)) {
      pares[nueva] = vieja;
    }
  });

  if (pares.isNotEmpty) {
    await db.execute(
      'INSERT INTO juegos (${pares.keys.join(',')}) '
      'SELECT ${pares.values.join(',')} FROM juegos_old',
    );
  }
  if (viejas.contains('categoria_id')) {
    await db.execute(
      'INSERT OR IGNORE INTO juego_categorias (juego_id, categoria_id) '
      'SELECT id, categoria_id FROM juegos_old WHERE categoria_id IS NOT NULL',
    );
  }
  await db.execute('DROP TABLE juegos_old');
}

Future<void> _migrar(Database db, int oldVersion, int newVersion) async {
  if (oldVersion < 3) {
    await _agregarColumna(
      db, 'usuarios', 'color', 'INTEGER NOT NULL DEFAULT 4280391411');
  }
  if (oldVersion < 9) {
    await _agregarColumna(db, 'usuarios', 'imagen_perfil', 'TEXT');
  }
  if (oldVersion < 7) {
    await db.execute(sqlCategorias);
  }
  if (oldVersion < 10) {
    await _reconstruirJuegos(db);
  } else if (oldVersion < 12) {
    for (final c in ['x', 'y']) {
      await _agregarColumna(db, 'juegos', 'imagen_crop_$c', 'REAL NOT NULL DEFAULT 0');
      await _agregarColumna(db, 'juegos', 'imagen_grid_crop_$c', 'REAL NOT NULL DEFAULT 0');
    }
    for (final c in ['w', 'h']) {
      await _agregarColumna(db, 'juegos', 'imagen_crop_$c', 'REAL NOT NULL DEFAULT 1');
      await _agregarColumna(db, 'juegos', 'imagen_grid_crop_$c', 'REAL NOT NULL DEFAULT 1');
    }
  }

  await db.execute(sqlJuegoCategorias);
  if (oldVersion >= 10 && oldVersion < 13) {
    if ((await _columnas(db, 'juegos')).contains('categoria_id')) {
      await db.execute(
        'INSERT OR IGNORE INTO juego_categorias (juego_id, categoria_id) '
        'SELECT id, categoria_id FROM juegos WHERE categoria_id IS NOT NULL',
      );
    }
  }

  if (oldVersion < 14) {
    await _agregarColumna(db, 'juegos', 'tiempo_jugado', 'INTEGER NOT NULL DEFAULT 0');
    await _agregarColumna(db, 'juegos', 'ultima_sesion', 'TEXT');
    await _agregarColumna(db, 'juegos', 'fecha_agregado', 'TEXT');
    await _agregarColumna(db, 'juegos', 'fecha_inicio', 'TEXT');
    await _agregarColumna(db, 'juegos', 'fecha_fin', 'TEXT');
    await _agregarColumna(db, 'juegos', 'plataforma', "TEXT NOT NULL DEFAULT 'PC'");
    await _agregarColumna(db, 'juegos', 'notas', 'TEXT');
    await _agregarColumna(db, 'juegos', 'steam_appid', 'INTEGER');
    await db.execute(
      'UPDATE juegos SET fecha_agregado = ? WHERE fecha_agregado IS NULL',
      [DateTime.now().toIso8601String()],
    );
    // Limpiar huérfanos que dejó la falta de PRAGMA foreign_keys.
    await db.execute(
      'DELETE FROM juego_categorias WHERE juego_id NOT IN (SELECT id FROM juegos) '
      'OR categoria_id NOT IN (SELECT id FROM categorias)',
    );
  }
  await _crearIndices(db);
}
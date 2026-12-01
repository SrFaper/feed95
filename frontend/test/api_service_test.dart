import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/services/api_service.dart';
import 'package:frontend/services/backup_service.dart';
import 'package:frontend/services/password_hasher.dart';

Future<int> _crearUsuario(String nombre, {String pass = '1234'}) async {
  final r = await ApiService.registrarUsuario(
    nombre: nombre,
    password: pass,
    color: 0xFF0000FF,
  );
  return r['usuario']['id'] as int;
}

Future<int> _crearJuego(int uid, String nombre) async {
  final r = await ApiService.crearJuego(
    nombreOrig: nombre,
    version: '1',
    calificacion: '8',
    estado: 'Pending',
    usuarioId: uid,
  );
  return r['id'] as int;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async => ApiService.iniciarParaTests());
  tearDown(() async => ApiService.cerrar());

  group('Contraseñas', () {
    test('mismo password => hashes distintos (sal) y ambos verifican', () {
      final a = PasswordHasher.hash('abc');
      final b = PasswordHasher.hash('abc');
      expect(a, isNot(b));
      expect(PasswordHasher.verificar('abc', a), isTrue);
      expect(PasswordHasher.verificar('x', a), isFalse);
    });

    test('hash legacy SHA-256 funciona y se migra al hacer login', () async {
      final db = await ApiService.db;
      final legacy = sha256.convert(utf8.encode('vieja')).toString();
      await db.insert('usuarios', {
        'nombre': 'legacy',
        'password': legacy,
        'color': 1,
      });

      final r = await ApiService.login(nombre: 'legacy', password: 'vieja');
      expect(r['success'], true);
      final fila = (await db.query(
        'usuarios',
        where: 'nombre = ?',
        whereArgs: ['legacy'],
      )).first;
      expect(PasswordHasher.esLegacy(fila['password'] as String), isFalse);
      expect(
        (await ApiService.login(
          nombre: 'legacy',
          password: 'vieja',
        ))['success'],
        true,
      );
    });

    test('login incorrecto', () async {
      await _crearUsuario('u');
      expect(
        (await ApiService.login(nombre: 'u', password: 'mal'))['success'],
        false,
      );
    });
  });

  group('Integridad', () {
    test('usuarios duplicados rechazados', () async {
      await _crearUsuario('dup');
      final r = await ApiService.registrarUsuario(
        nombre: 'dup',
        password: '',
        color: 0xFF000000,
      );
      expect(r['success'], false);
    });

    test(
      'foreign keys activas: borrar juego limpia juego_categorias',
      () async {
        final uid = await _crearUsuario('fk');
        final jid = await _crearJuego(uid, 'Juego');
        await ApiService.crearCategoria(
          nombre: 'RPG',
          usuarioId: uid,
          catalogo: 0,
        );
        final cat = (await ApiService.obtenerCategorias(uid, 0)).first;
        await ApiService.asignarCategoria(jid, cat.id);

        await ApiService.eliminarJuego(jid);
        final db = await ApiService.db;
        expect(await db.query('juego_categorias'), isEmpty);
      },
    );

    test('eliminar usuario borra juegos y categorías', () async {
      final uid = await _crearUsuario('del');
      await _crearJuego(uid, 'A');
      await ApiService.crearCategoria(nombre: 'C', usuarioId: uid, catalogo: 0);
      await ApiService.eliminarUsuario(uid);
      final db = await ApiService.db;
      expect(await db.query('juegos'), isEmpty);
      expect(await db.query('categorias'), isEmpty);
    });
  });

  group('Tiempo de juego', () {
    test('registrarSesion suma tiempo y pasa Pending → Playing', () async {
      final uid = await _crearUsuario('t');
      final jid = await _crearJuego(uid, 'G');
      await ApiService.registrarSesion(id: jid, segundos: 600);
      await ApiService.registrarSesion(id: jid, segundos: 300);
      final j = (await ApiService.obtenerJuegoPorId(jid))!;
      expect(j.tiempoJugado, 900);
      expect(j.estado, 'Playing');
      expect(j.ultimaSesion, isNotNull);
      expect(j.fechaInicio, isNotNull);
    });

    test('Completed fija fecha_fin', () async {
      final uid = await _crearUsuario('c');
      final jid = await _crearJuego(uid, 'G');
      await ApiService.actualizarEstadoYCalificacion(
        id: jid,
        estado: 'Completed',
        calificacion: 9,
      );
      expect((await ApiService.obtenerJuegoPorId(jid))!.fechaFin, isNotNull);
    });
  });

  group('Backup', () {
    test('round-trip a una BD vacía conserva todo', () async {
      final uid = await _crearUsuario('bk', pass: 'secreta');
      final jid = await _crearJuego(uid, 'Zelda');
      await ApiService.crearCategoria(
        nombre: 'Aventura',
        usuarioId: uid,
        catalogo: 0,
      );
      final cat = (await ApiService.obtenerCategorias(uid, 0)).first;
      await ApiService.asignarCategoria(jid, cat.id);
      await ApiService.registrarSesion(id: jid, segundos: 120);
      final json = await BackupService.exportar();

      await ApiService.cerrar();
      await ApiService.iniciarParaTests(); // BD nueva y vacía

      final r = await BackupService.importar(json);
      expect(r['success'], true);
      expect(r['juegos'], 1);

      final u = (await ApiService.listarUsuarios()).first;
      expect(
        (await ApiService.login(nombre: 'bk', password: 'secreta'))['success'],
        true,
      );
      final juegos = await ApiService.obtenerJuegos(u.id);
      expect(juegos.single.nombre, 'Zelda');
      expect(juegos.single.tiempoJugado, 120);
      expect(juegos.single.categorias.length, 1);
    });

    test('importar dos veces no duplica', () async {
      final uid = await _crearUsuario('dupbk');
      await _crearJuego(uid, 'Uno');
      final json = await BackupService.exportar();

      final r = await BackupService.importar(json);
      expect(r['success'], true);
      expect(r['juegos'], 0);
      expect(r['omitidos'], 1);
      expect((await ApiService.obtenerJuegos(uid)).length, 1);
    });

    test('archivo inválido no modifica la BD', () async {
      final r = await BackupService.importar('{"no": "es backup"}');
      expect(r['success'], false);
    });
  });
}

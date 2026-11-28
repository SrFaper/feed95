import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_avif/flutter_avif.dart';
import 'package:http/http.dart' as http;

/// ¿Los bytes son un archivo AVIF? (cabecera "ftyp" + marca avif/avis)
bool esAvif(Uint8List b) {
  if (b.length < 12) return false;
  if (String.fromCharCodes(b.sublist(4, 8)) != 'ftyp') return false;
  final cabecera = String.fromCharCodes(b.sublist(0, math.min(32, b.length)));
  return cabecera.contains('avif') || cabecera.contains('avis');
}

/// Decodifica un AVIF y lo devuelve re-codificado como PNG, que Flutter sí
/// entiende. Solo usa el primer fotograma.
Future<Uint8List> avifAPng(Uint8List bytes) async {
  final frames = await decodeAvif(bytes);
  if (frames.isEmpty) throw Exception('AVIF sin fotogramas');
  final data = await frames.first.image.toByteData(
    format: ui.ImageByteFormat.png,
  );
  for (final f in frames) {
    f.image.dispose();
  }
  if (data == null) throw Exception('No se pudo convertir AVIF a PNG');
  return data.buffer.asUint8List();
}

/// Convierte bytes (AVIF o cualquier formato normal) en un Codec de Flutter.
Future<ui.Codec> _bytesACodec(
  Uint8List bytes,
  ImageDecoderCallback decode,
  String origen,
) async {
  final avif = esAvif(bytes);
  if (avif) bytes = await avifAPng(bytes);
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  return decode(buffer);
}

/// Reemplazo de NetworkImage que además entiende AVIF.
class ImagenRed extends ImageProvider<ImagenRed> {
  const ImagenRed(this.url);
  final String url;

  @override
  Future<ImagenRed> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<ImagenRed>(this);

  @override
  ImageStreamCompleter loadImage(ImagenRed key, ImageDecoderCallback decode) {
    return MultiFrameImageStreamCompleter(
      codec: _cargar(decode),
      scale: 1.0,
      debugLabel: url,
    );
  }

  Future<ui.Codec> _cargar(ImageDecoderCallback decode) async {
    try {
      final resp = await http
          .get(
            Uri.parse(url),
            headers: {
              'Accept': 'image/avif,image/webp,image/png,image/jpeg,*/*;q=0.8',
            },
          )
          .timeout(const Duration(seconds: 20));
      if (resp.statusCode != 200) {
        throw Exception('HTTP ${resp.statusCode}');
      }
      return await _bytesACodec(resp.bodyBytes, decode, url);
    } catch (e) {
      debugPrint('IMG ERROR $url: $e');
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) => other is ImagenRed && other.url == url;

  @override
  int get hashCode => url.hashCode;
}

/// Reemplazo de FileImage que además entiende AVIF (se detecta por el
/// contenido, no por la extensión del archivo).
class ImagenArchivo extends ImageProvider<ImagenArchivo> {
  const ImagenArchivo(this.ruta);
  final String ruta;

  @override
  Future<ImagenArchivo> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<ImagenArchivo>(this);

  @override
  ImageStreamCompleter loadImage(
    ImagenArchivo key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _cargar(decode),
      scale: 1.0,
      debugLabel: ruta,
    );
  }

  Future<ui.Codec> _cargar(ImageDecoderCallback decode) async {
    try {
      final bytes = await File(ruta).readAsBytes();
      return await _bytesACodec(bytes, decode, ruta);
    } catch (e) {
      debugPrint('IMG ERROR $ruta: $e');
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is ImagenArchivo && other.ruta == ruta;

  @override
  int get hashCode => ruta.hashCode;
}
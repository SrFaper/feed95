class Juego {
  final int id;

  final String nombreOrig;
  final String? nombreOverride;
  final String descripcionOrig;
  final String? descripcionOverride;
  final String generosOrig;
  final String? generosOverride;

  final String imagenOrig;
  final String? imagenOrigLocal;
  final String? imagenOverride;
  final String? imagenOverrideLocal;
  final double imagenCropX, imagenCropY, imagenCropW, imagenCropH;

  final String imagenGridOrig;
  final String? imagenGridOrigLocal;
  final String? imagenGridOverride;
  final String? imagenGridOverrideLocal;
  final double imagenGridCropX,
      imagenGridCropY,
      imagenGridCropW,
      imagenGridCropH;

  final String imagenesExtra;
  final String version;
  final int calificacion;
  final String estado;
  final int usuarioId;
  final String? rutaEjecutable;
  final int catalogo; // 0 = principal, 1 = secundario
  final int posicion;
  final List<int> categorias;

  // ── Nuevos (DB v14) ──
  final int tiempoJugado; // segundos
  final DateTime? ultimaSesion;
  final DateTime? fechaAgregado;
  final DateTime? fechaInicio;
  final DateTime? fechaFin;
  final String plataforma;
  final String notas;
  final int? steamAppId;

  Juego({
    required this.id,
    required this.nombreOrig,
    this.nombreOverride,
    required this.descripcionOrig,
    this.descripcionOverride,
    required this.generosOrig,
    this.generosOverride,
    required this.imagenOrig,
    this.imagenOrigLocal,
    this.imagenOverride,
    this.imagenOverrideLocal,
    this.imagenCropX = 0,
    this.imagenCropY = 0,
    this.imagenCropW = 1,
    this.imagenCropH = 1,
    required this.imagenGridOrig,
    this.imagenGridOrigLocal,
    this.imagenGridOverride,
    this.imagenGridOverrideLocal,
    this.imagenGridCropX = 0,
    this.imagenGridCropY = 0,
    this.imagenGridCropW = 1,
    this.imagenGridCropH = 1,
    required this.imagenesExtra,
    required this.version,
    required this.calificacion,
    required this.estado,
    required this.usuarioId,
    this.rutaEjecutable,
    this.catalogo = 0,
    this.posicion = 0,
    this.categorias = const [],
    this.tiempoJugado = 0,
    this.ultimaSesion,
    this.fechaAgregado,
    this.fechaInicio,
    this.fechaFin,
    this.plataforma = 'PC',
    this.notas = '',
    this.steamAppId,
  });

  static DateTime? _fecha(dynamic v) =>
      (v is String && v.isNotEmpty) ? DateTime.tryParse(v) : null;

  factory Juego.fromJson(Map<String, dynamic> json, {List<int>? categorias}) {
    double d(String k, double def) => (json[k] as num?)?.toDouble() ?? def;
    return Juego(
      id: int.parse(json['id'].toString()),
      nombreOrig: json['nombre_orig'] ?? '',
      nombreOverride: json['nombre_override'] as String?,
      descripcionOrig: json['descripcion_orig'] ?? '',
      descripcionOverride: json['descripcion_override'] as String?,
      generosOrig: json['generos_orig'] ?? '',
      generosOverride: json['generos_override'] as String?,
      imagenOrig: json['imagen_orig'] ?? '',
      imagenOrigLocal: json['imagen_orig_local'] as String?,
      imagenOverride: json['imagen_override'] as String?,
      imagenOverrideLocal: json['imagen_override_local'] as String?,
      imagenCropX: d('imagen_crop_x', 0),
      imagenCropY: d('imagen_crop_y', 0),
      imagenCropW: d('imagen_crop_w', 1),
      imagenCropH: d('imagen_crop_h', 1),
      imagenGridOrig: json['imagen_grid_orig'] ?? '',
      imagenGridOrigLocal: json['imagen_grid_orig_local'] as String?,
      imagenGridOverride: json['imagen_grid_override'] as String?,
      imagenGridOverrideLocal: json['imagen_grid_override_local'] as String?,
      imagenGridCropX: d('imagen_grid_crop_x', 0),
      imagenGridCropY: d('imagen_grid_crop_y', 0),
      imagenGridCropW: d('imagen_grid_crop_w', 1),
      imagenGridCropH: d('imagen_grid_crop_h', 1),
      imagenesExtra: json['imagenes_extra'] ?? '',
      version: json['version'] ?? '',
      calificacion: int.tryParse(json['calificacion'].toString()) ?? 0,
      estado: json['estado'] ?? '',
      usuarioId: int.parse(json['usuario_id'].toString()),
      rutaEjecutable: json['ruta_ejecutable'] as String?,
      catalogo: json['catalogo'] as int? ?? 0,
      posicion: json['posicion'] as int? ?? 0,
      categorias: categorias ?? const [],
      tiempoJugado: json['tiempo_jugado'] as int? ?? 0,
      ultimaSesion: _fecha(json['ultima_sesion']),
      fechaAgregado: _fecha(json['fecha_agregado']),
      fechaInicio: _fecha(json['fecha_inicio']),
      fechaFin: _fecha(json['fecha_fin']),
      plataforma: (json['plataforma'] as String?) ?? 'PC',
      notas: (json['notas'] as String?) ?? '',
      steamAppId: json['steam_appid'] as int?,
    );
  }

  // ── Getters resueltos ──
  bool get tieneNombreOverride =>
      nombreOverride != null && nombreOverride!.isNotEmpty;
  String get nombre => tieneNombreOverride ? nombreOverride! : nombreOrig;

  bool get tieneDescripcionOverride =>
      descripcionOverride != null && descripcionOverride!.isNotEmpty;
  String get descripcion =>
      tieneDescripcionOverride ? descripcionOverride! : descripcionOrig;

  bool get tieneGenerosOverride =>
      generosOverride != null && generosOverride!.isNotEmpty;
  String get generos => tieneGenerosOverride ? generosOverride! : generosOrig;

  bool get tieneImagenOverride =>
      (imagenOverrideLocal != null && imagenOverrideLocal!.isNotEmpty) ||
      (imagenOverride != null && imagenOverride!.isNotEmpty);
  String? get imagenLocal =>
      tieneImagenOverride ? imagenOverrideLocal : imagenOrigLocal;
  String get imagen =>
      tieneImagenOverride ? (imagenOverride ?? '') : imagenOrig;

  bool get tieneImagenGridOverride =>
      (imagenGridOverrideLocal != null &&
          imagenGridOverrideLocal!.isNotEmpty) ||
      (imagenGridOverride != null && imagenGridOverride!.isNotEmpty);
  String? get imagenGridLocal =>
      tieneImagenGridOverride ? imagenGridOverrideLocal : imagenGridOrigLocal;
  String get imagenGrid => tieneImagenGridOverride
      ? (imagenGridOverride ?? '')
      : (imagenGridOrig.isNotEmpty ? imagenGridOrig : imagenOrig);

  bool get tieneOriginal =>
      nombreOrig.isNotEmpty ||
      imagenOrig.isNotEmpty ||
      imagenGridOrig.isNotEmpty;

  List<String> get listaImagenesExtra => imagenesExtra
      .split(',')
      .map((u) => u.trim())
      .where((u) => u.isNotEmpty)
      .toList();

  /// "12 h 30 min", "45 min" o "" si no hay tiempo registrado.
  String get tiempoJugadoTexto {
    if (tiempoJugado < 60) return '';
    final h = tiempoJugado ~/ 3600;
    final m = (tiempoJugado % 3600) ~/ 60;
    return h > 0 ? '$h h $m min' : '$m min';
  }
}

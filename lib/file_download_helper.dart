import 'dart:typed_data';

import 'file_download_stub.dart'
    if (dart.library.js_interop) 'file_download_web.dart';

/// Descarga el archivo directamente en el navegador cuando se ejecuta en Web,
/// o abre la hoja de compartir nativa en plataformas móviles/escritorio.
Future<void> descargarOCompartirArchivoBytes({
  required Uint8List bytes,
  required String nombreArchivo,
  required String mimeType,
  required String texto,
  String? asunto,
}) {
  return descargarArchivoBytesImpl(
    bytes: bytes,
    nombreArchivo: nombreArchivo,
    mimeType: mimeType,
    texto: texto,
    asunto: asunto,
  );
}

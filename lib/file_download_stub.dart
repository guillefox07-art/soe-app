import 'dart:typed_data';
import 'package:share_plus/share_plus.dart';

Future<void> descargarArchivoBytesImpl({
  required Uint8List bytes,
  required String nombreArchivo,
  required String mimeType,
  required String texto,
  String? asunto,
}) async {
  final xFile = XFile.fromData(
    bytes,
    name: nombreArchivo,
    mimeType: mimeType,
  );
  await SharePlus.instance.share(
    ShareParams(
      files: [xFile],
      text: texto,
      subject: asunto,
    ),
  );
}

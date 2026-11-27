import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class NovedadesHelper {
  static const String _prefKeyVersion = 'novedades_version_vista';

  /// Consulta `configuracion_app/novedades` en Firestore.
  /// Si el campo `version` existe y es distinto al guardado en SharedPreferences,
  /// muestra un pop-up informativo con las novedades y guarda la versión al pulsar 'Entendido'.
  static Future<void> verificarYMostrarNovedades({
    required BuildContext context,
    required bool Function() isMounted,
  }) async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('configuracion_app')
          .doc('novedades')
          .get();

      if (!doc.exists || doc.data() == null) return;
      final data = doc.data()!;

      if (data['activo'] == false) return;

      final String versionRemota = (data['version'] ?? '').toString().trim();
      if (versionRemota.isEmpty) return;

      final prefs = await SharedPreferences.getInstance();
      final String? versionLocal = prefs.getString(_prefKeyVersion);

      if (versionLocal == versionRemota) return;
      if (!isMounted() || !context.mounted) return;

      final String titulo = (data['titulo'] ?? 'Novedades de la versión $versionRemota').toString();
      final dynamic contenidoRaw = data['novedades'] ?? data['mensaje'] ?? data['descripcion'] ?? '';

      List<String> listaNovedades = [];
      if (contenidoRaw is List) {
        listaNovedades = contenidoRaw.map((e) => e.toString()).toList();
      } else if (contenidoRaw.toString().trim().isNotEmpty) {
        listaNovedades = contenidoRaw
            .toString()
            .split('\n')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }

      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const CircleAvatar(
                backgroundColor: Color(0xFFFCE4EC),
                child: Icon(Icons.new_releases, color: Colors.pink),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.pink,
                      ),
                    ),
                    Text(
                      'Versión $versionRemota',
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: listaNovedades.isEmpty
                ? const Text(
                    '¡Hemos actualizado la aplicación con mejoras y nuevas funcionalidades!',
                    style: TextStyle(fontSize: 14),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: listaNovedades.map((item) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4.0),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('• ', style: TextStyle(color: Colors.pink, fontWeight: FontWeight.bold, fontSize: 16)),
                            Expanded(
                              child: Text(item, style: const TextStyle(fontSize: 13.5, height: 1.35)),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.pink,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () async {
                await prefs.setString(_prefKeyVersion, versionRemota);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Entendido', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
    } catch (e) {
      debugPrint('Error verificando novedades: $e');
    }
  }
}

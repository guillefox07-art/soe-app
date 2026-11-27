import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_theme.dart';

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
          backgroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: AppColors.border),
          ),
          titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.auto_awesome, color: AppColors.primary, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.secondarySoft,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'Versión $versionRemota',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.secondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Container(
              width: double.maxFinite,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: listaNovedades.isEmpty
                  ? const Text(
                      '¡Hemos actualizado la aplicación con mejoras y nuevas funcionalidades!',
                      style: TextStyle(fontSize: 13.5, color: AppColors.textPrimary, height: 1.4),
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
                              const Icon(Icons.check_circle_outline, color: AppColors.primary, size: 17),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  item,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    color: AppColors.textPrimary,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
            ),
          ),
          actions: [
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () async {
                  await prefs.setString(_prefKeyVersion, versionRemota);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Entendido', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      );
    } catch (e) {
      debugPrint('Error verificando novedades: $e');
    }
  }
}

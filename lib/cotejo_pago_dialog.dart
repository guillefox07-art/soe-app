import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'app_theme.dart';

/// Limpia prefijos `data:image/...;base64,`, saltos de línea y espacios
/// antes de decodificar con `base64Decode`.
String limpiarBase64(String raw) {
  final String limpio = raw.trim().split(',').last.replaceAll(RegExp(r'\s+'), '');
  return base64.normalize(limpio);
}

/// Obtiene el string Base64 limpio del comprobante desde el documento del pedido
/// o desde la subcolección vinculada `pedidos/{docId}/comprobantes/actual`.
Future<String?> cargarComprobanteBase64(
  String docId,
  Map<String, dynamic> data,
) async {
  final String? directo = data['comprobanteBase64'] as String?;
  if (directo != null && directo.trim().isNotEmpty) {
    return limpiarBase64(directo);
  }
  if (data['comprobanteEnSubcoleccion'] == true) {
    final subDoc = await FirebaseFirestore.instance
        .collection('pedidos')
        .doc(docId)
        .collection('comprobantes')
        .doc('actual')
        .get();
    if (subDoc.exists && subDoc.data() != null) {
      final String? subBase64 = subDoc.data()!['comprobanteBase64'] as String?;
      if (subBase64 != null && subBase64.trim().isNotEmpty) {
        return limpiarBase64(subBase64);
      }
    }
  }
  return null;
}

void mostrarImagenComprobanteAmpliada(
  BuildContext context, {
  Uint8List? bytes,
  String? imageUrl,
}) {
  Widget construirError(String msg) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.broken_image_outlined, color: AppColors.textSecondary, size: 48),
          const SizedBox(height: 10),
          Text(
            msg,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  showDialog(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: AppColors.surface,
      insetPadding: const EdgeInsets.all(14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Comprobante de Pago',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.textPrimary),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: AppColors.textSecondary),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: Container(
              width: double.infinity,
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.72,
              ),
              color: AppColors.background,
              padding: const EdgeInsets.all(12),
              child: InteractiveViewer(
                panEnabled: true,
                minScale: 0.5,
                maxScale: 4.0,
                child: Center(
                  child: bytes != null
                      ? (bytes.isEmpty
                          ? construirError('La imagen del comprobante está vacía')
                          : Image.memory(
                              bytes,
                              fit: BoxFit.contain,
                              frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                                if (wasSynchronouslyLoaded || frame != null) return child;
                                return const Center(
                                  child: CircularProgressIndicator(color: AppColors.primary),
                                );
                              },
                              errorBuilder: (context, error, stackTrace) =>
                                  construirError('No se pudo decodificar la imagen del comprobante'),
                            ))
                      : (imageUrl == null || imageUrl.trim().isEmpty
                          ? construirError('No hay URL de comprobante disponible')
                          : Image.network(
                              imageUrl,
                              fit: BoxFit.contain,
                              loadingBuilder: (context, child, loadingProgress) {
                                if (loadingProgress == null) return child;
                                return const Center(
                                  child: CircularProgressIndicator(color: AppColors.primary),
                                );
                              },
                              errorBuilder: (context, error, stackTrace) =>
                                  construirError('No se pudo cargar la imagen desde la URL'),
                            )),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class ComprobanteImagenPreview extends StatelessWidget {
  final String docId;
  final Map<String, dynamic> data;
  final double height;

  const ComprobanteImagenPreview({
    super.key,
    required this.docId,
    required this.data,
    this.height = 180,
  });

  Widget _buildErrorBox(String mensaje) {
    return Container(
      height: 110,
      width: double.infinity,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey.shade200,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.broken_image_outlined, color: Colors.grey.shade600, size: 28),
          const SizedBox(height: 6),
          Text(
            mensaje,
            style: TextStyle(color: Colors.grey.shade700, fontSize: 12),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool tieneBase64 =
        (data['comprobanteBase64'] is String && (data['comprobanteBase64'] as String).trim().isNotEmpty) ||
        data['comprobanteEnSubcoleccion'] == true;
    final String comprobanteUrl = (data['comprobanteUrl'] ?? '').toString().trim();

    if (!tieneBase64 && comprobanteUrl.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.grey.shade100,
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Text(
          'No se encontró imagen de comprobante.',
          style: TextStyle(color: Colors.grey),
        ),
      );
    }

    if (!tieneBase64 && comprobanteUrl.isNotEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => mostrarImagenComprobanteAmpliada(context, imageUrl: comprobanteUrl),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Container(
                color: Colors.grey.shade100,
                child: Image.network(
                  comprobanteUrl,
                  height: height,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  loadingBuilder: (context, child, loadingProgress) {
                    if (loadingProgress == null) return child;
                    return Container(
                      height: height,
                      alignment: Alignment.center,
                      child: const CircularProgressIndicator(color: Colors.pink),
                    );
                  },
                  errorBuilder: (context, error, stackTrace) =>
                      _buildErrorBox('No se pudo cargar la captura desde la URL'),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Toca la imagen para ampliar',
            style: TextStyle(fontSize: 11, color: Colors.grey, fontStyle: FontStyle.italic),
          ),
        ],
      );
    }

    return FutureBuilder<String?>(
      future: cargarComprobanteBase64(docId, data),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Container(
            height: height,
            alignment: Alignment.center,
            child: const CircularProgressIndicator(color: Colors.pink),
          );
        }

        final base64Str = snapshot.data;
        if (base64Str == null || base64Str.isEmpty) {
          if (comprobanteUrl.isNotEmpty) {
            return GestureDetector(
              onTap: () => mostrarImagenComprobanteAmpliada(context, imageUrl: comprobanteUrl),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.network(
                  comprobanteUrl,
                  height: height,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) =>
                      _buildErrorBox('No se pudo cargar la captura'),
                ),
              ),
            );
          }
          return _buildErrorBox('No se pudo cargar la captura');
        }

        Uint8List bytes;
        try {
          bytes = base64Decode(limpiarBase64(base64Str));
          if (bytes.isEmpty) {
            return _buildErrorBox('La imagen del comprobante está vacía');
          }
        } catch (_) {
          return _buildErrorBox('Formato de imagen Base64 inválido');
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: () => mostrarImagenComprobanteAmpliada(context, bytes: bytes),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  color: AppColors.background,
                  child: Image.memory(
                    bytes,
                    height: height,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                      if (wasSynchronouslyLoaded || frame != null) return child;
                      return Container(
                        height: height,
                        alignment: Alignment.center,
                        child: const CircularProgressIndicator(color: AppColors.primary),
                      );
                    },
                    errorBuilder: (context, error, stackTrace) =>
                        _buildErrorBox('Error al renderizar la imagen del comprobante'),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Toca la imagen para ampliar',
              style: TextStyle(fontSize: 11, color: Colors.grey, fontStyle: FontStyle.italic),
            ),
          ],
        );
      },
    );
  }
}

class CotejoPagoDialog {
  /// Muestra el AlertDialog de cotejo para un pedido con estadoPago == 'en_revision'.
  /// Retorna `true` si el administrador pulsó 'Revisar más tarde', `false` en otro caso.
  static Future<bool> mostrar({
    required BuildContext context,
    required DocumentSnapshot docPedido,
  }) async {
    final data = docPedido.data() as Map<String, dynamic>? ?? {};
    final String numPedido = data['numero_pedido']?.toString() ?? 'S/N';
    final String cliente = data['cliente']?.toString() ?? 'N/A';
    final String rif = data['cliente_rif']?.toString() ?? 'N/A';
    final String vendedor = data['vendedor']?.toString() ?? 'N/A';
    final double total = (data['total_pagar'] as num?)?.toDouble() ?? 0.0;

    final bool? pospuesto = await showDialog<bool>(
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
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.warningSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.receipt_long, color: AppColors.warning, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Cotejo de Pago $numPedido',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  const Text(
                    'Validación de comprobante adjunto',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cliente,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text('RIF: $rif • Vendedor: $vendedor', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Total del pedido:', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                        Text(
                          '\$${total.toStringAsFixed(2)}',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.success),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Comprobante adjunto:',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
              ),
              const SizedBox(height: 6),
              ComprobanteImagenPreview(
                docId: docPedido.id,
                data: data,
                height: 200,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.textSecondary),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Revisar más tarde'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            onPressed: () async {
              Navigator.pop(ctx, false);
              await _mostrarDialogoMotivoRechazo(context, docPedido.id, numPedido);
            },
            child: const Text('Rechazar', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.success,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () async {
              await FirebaseFirestore.instance
                  .collection('pedidos')
                  .doc(docPedido.id)
                  .update({
                'estatus': 'Pagado',
                'estadoPago': 'pagado',
                'fechaConfirmacionPago': FieldValue.serverTimestamp(),
              });
              if (ctx.mounted) Navigator.pop(ctx, false);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('✅ Pedido $numPedido confirmado como Pagado.'),
                    backgroundColor: AppColors.success,
                  ),
                );
              }
            },
            child: const Text('Confirmar Pagado', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );

    return pospuesto == true;
  }

  static Future<void> _mostrarDialogoMotivoRechazo(
    BuildContext context,
    String docId,
    String numPedido,
  ) async {
    final motivoCtrl = TextEditingController();
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text('Rechazar Comprobante $numPedido', style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 16)),
        content: TextField(
          controller: motivoCtrl,
          maxLines: 3,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Motivo del rechazo',
            hintText: 'Ej: Captura borrosa, monto no coincide...',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () async {
              final motivo = motivoCtrl.text.trim();
              if (motivo.isEmpty) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text('Ingresa un motivo de rechazo'), backgroundColor: Colors.orange),
                );
                return;
              }
              await FirebaseFirestore.instance
                  .collection('pedidos')
                  .doc(docId)
                  .update({
                'estadoPago': 'rechazado',
                'motivoRechazo': motivo,
                'fechaRechazo': FieldValue.serverTimestamp(),
              });
              if (ctx.mounted) Navigator.pop(ctx);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('❌ Comprobante de $numPedido rechazado.'),
                    backgroundColor: Colors.red,
                  ),
                );
              }
            },
            child: const Text('Confirmar Rechazo', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    motivoCtrl.dispose();
  }
}

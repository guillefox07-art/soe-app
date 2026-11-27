import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

/// Obtiene el string Base64 del comprobante desde el documento del pedido
/// o desde la subcolección vinculada `pedidos/{docId}/comprobantes/actual`.
Future<String?> cargarComprobanteBase64(
  String docId,
  Map<String, dynamic> data,
) async {
  final String? directo = data['comprobanteBase64'] as String?;
  if (directo != null && directo.isNotEmpty) {
    return directo;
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
      if (subBase64 != null && subBase64.isNotEmpty) {
        return subBase64;
      }
    }
  }
  return null;
}

void mostrarImagenComprobanteAmpliada(BuildContext context, Uint8List bytes) {
  showDialog(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.black,
      insetPadding: const EdgeInsets.all(10),
      child: Stack(
        children: [
          Center(
            child: InteractiveViewer(
              panEnabled: true,
              minScale: 0.5,
              maxScale: 4.0,
              child: Image.memory(
                bytes,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) => const Center(
                  child: Text(
                    'No se pudo cargar la imagen',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 10,
            right: 10,
            child: IconButton(
              icon: const Icon(Icons.close, color: Colors.white, size: 30),
              onPressed: () => Navigator.pop(ctx),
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

  @override
  Widget build(BuildContext context) {
    final bool tieneComprobante =
        (data['comprobanteBase64'] is String && (data['comprobanteBase64'] as String).isNotEmpty) ||
        data['comprobanteEnSubcoleccion'] == true;

    if (!tieneComprobante) {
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
          return Container(
            height: 100,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.grey.shade200,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text('No se pudo cargar la captura', style: TextStyle(color: Colors.grey)),
          );
        }

        Uint8List bytes;
        try {
          bytes = base64Decode(base64Str);
        } catch (_) {
          return Container(
            height: 100,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.grey.shade200,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text('Formato de imagen inválido', style: TextStyle(color: Colors.grey)),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: () => mostrarImagenComprobanteAmpliada(context, bytes),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.memory(
                  bytes,
                  height: height,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) => Container(
                    height: 100,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text('Error al mostrar imagen', style: TextStyle(color: Colors.grey)),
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
  static Future<void> mostrar({
    required BuildContext context,
    required DocumentSnapshot docPedido,
  }) async {
    final data = docPedido.data() as Map<String, dynamic>? ?? {};
    final String numPedido = data['numero_pedido']?.toString() ?? 'S/N';
    final String cliente = data['cliente']?.toString() ?? 'N/A';
    final String rif = data['cliente_rif']?.toString() ?? 'N/A';
    final String vendedor = data['vendedor']?.toString() ?? 'N/A';
    final double total = (data['total_pagar'] as num?)?.toDouble() ?? 0.0;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const CircleAvatar(
              backgroundColor: Color(0xFFFFF3E0),
              child: Icon(Icons.receipt_long, color: Colors.orange),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Cotejo de Pago $numPedido',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Colors.pink),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Cliente: $cliente', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 2),
              Text('RIF: $rif', style: const TextStyle(fontSize: 12, color: Colors.grey)),
              Text('Vendedor: $vendedor', style: const TextStyle(fontSize: 12, color: Colors.grey)),
              const SizedBox(height: 6),
              Text(
                'Total: \$${total.toStringAsFixed(2)}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.green),
              ),
              const SizedBox(height: 12),
              const Text('Comprobante adjunto:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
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
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            onPressed: () async {
              Navigator.pop(ctx);
              await _mostrarDialogoMotivoRechazo(context, docPedido.id, numPedido);
            },
            child: const Text('Rechazar', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green.shade700,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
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
              if (ctx.mounted) Navigator.pop(ctx);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('✅ Pedido $numPedido confirmado como Pagado.'),
                    backgroundColor: Colors.green,
                  ),
                );
              }
            },
            child: const Text('Confirmar Pagado', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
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

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

void mostrarImagenComprobanteAmpliada(BuildContext context, String url) {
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
              child: Image.network(
                url,
                fit: BoxFit.contain,
                loadingBuilder: (context, child, loadingProgress) {
                  if (loadingProgress == null) return child;
                  return const Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  );
                },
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
    final String comprobanteUrl = data['comprobanteUrl']?.toString() ?? '';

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
              if (comprobanteUrl.isNotEmpty) ...[
                const Text('Comprobante adjunto (toca para ampliar):', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                GestureDetector(
                  onTap: () => mostrarImagenComprobanteAmpliada(ctx, comprobanteUrl),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(
                      comprobanteUrl,
                      height: 200,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      loadingBuilder: (context, child, loadingProgress) {
                        if (loadingProgress == null) return child;
                        return Container(
                          height: 200,
                          alignment: Alignment.center,
                          child: const CircularProgressIndicator(color: Colors.pink),
                        );
                      },
                      errorBuilder: (context, error, stackTrace) => Container(
                        height: 120,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text('Error al cargar captura', style: TextStyle(color: Colors.grey)),
                      ),
                    ),
                  ),
                ),
              ] else
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text('No se encontró URL de comprobante.', style: TextStyle(color: Colors.grey)),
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

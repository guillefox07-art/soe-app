import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'productos.dart';

class EditarPedidoScreen extends StatefulWidget {
  final DocumentSnapshot docPedido;
  final Map<String, dynamic> dataPedido;
  final String nombreUsuario;
  final String codigoUsuario;

  const EditarPedidoScreen({
    Key? key,
    required this.docPedido,
    required this.dataPedido,
    required this.nombreUsuario,
    required this.codigoUsuario,
  }) : super(key: key);

  @override
  State<EditarPedidoScreen> createState() => _EditarPedidoScreenState();
}

class _EditarPedidoScreenState extends State<EditarPedidoScreen> {
  late List<Map<String, dynamic>> itemsEditables;

  @override
  void initState() {
    super.initState();
    itemsEditables = List<Map<String, dynamic>>.from(
      (widget.dataPedido['productos'] as List<dynamic>?)?.map((x) => Map<String, dynamic>.from(x)) ?? [],
    );
  }

  void _pedirCantidadYNuevoItem(Producto productoCatalogo) {
    final TextEditingController cantidadController = TextEditingController(text: '1');

    showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text('Cantidad para:\n${productoCatalogo.nombre}'),
          content: TextField(
            controller: cantidadController,
            keyboardType: TextInputType.number,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Cantidad de unidades',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar', style: TextStyle(color: Colors.grey)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.blue[800]),
              onPressed: () {
                int cantidad = int.tryParse(cantidadController.text) ?? 1;
                if (cantidad <= 0) cantidad = 1;

                double precio = productoCatalogo.precio;
                double subtotal = cantidad * precio;

                setState(() {
                  itemsEditables.add({
                    'nombre': productoCatalogo.nombre,
                    'nombre_despacho': productoCatalogo.nombreDespacho,
                    'marca': productoCatalogo.marca,
                    'cantidad': cantidad,
                    'precio': precio,
                    'subtotal': subtotal,
                  });
                });

                Navigator.pop(dialogContext);
              },
              child: const Text('Añadir al Pedido', style: TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    );
  }

  void _mostrarSelectorCatalogo() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (modalContext) {
        return Container(
          padding: const EdgeInsets.all(16.0),
          height: 450,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Agregar Producto del Catálogo',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.blueAccent),
              ),
              const Divider(),
              Expanded(
                child: ListView.builder(
                  itemCount: catalogoSoe.length,
                  itemBuilder: (context, index) {
                    final prod = catalogoSoe[index];
                    return Card(
                      elevation: 1,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      child: ListTile(
                        title: Text(prod.nombre, style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13)),
                        subtitle: Text('Línea: ${prod.marca} | Precio: \$${prod.precio} USD'),
                        trailing: IconButton(
                          icon: const Icon(Icons.add_circle, color: Colors.green, size: 28),
                          onPressed: () {
                            Navigator.pop(modalContext);
                            _pedirCantidadYNuevoItem(prod);
                          },
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _guardarModificaciones() async {
    double totalCalculado = 0;
    int totalUnds = 0;
    for (var it in itemsEditables) {
      int c = (it['cantidad'] as num).toInt();
      double p = (it['precio'] as num).toDouble();
      totalCalculado += (c * p);
      totalUnds += c;
    }

    if (itemsEditables.isEmpty) {
      await FirebaseFirestore.instance.collection('pedidos').doc(widget.docPedido.id).update({
        'estatus': 'Cancelado',
        'fecha_modificacion': FieldValue.serverTimestamp(),
        'modificado_por': '${widget.nombreUsuario} (${widget.codigoUsuario})',
      });
    } else {
      int totalCajasSoe = 0;
      int totalBultosKabellitos = 0;
      for (var it in itemsEditables) {
        int c = (it['cantidad'] as num).toInt();
        String m = it['marca'] ?? '';
        if (m == 'SOE') totalCajasSoe += c;
        if (m == 'Kabellitos') totalBultosKabellitos += c;
      }

      int cajasSoe = (totalCajasSoe / 36).ceil();
      int bultosKab = (totalBultosKabellitos / 12).ceil();

      await FirebaseFirestore.instance.collection('pedidos').doc(widget.docPedido.id).update({
        'productos': itemsEditables,
        'total_pagar': double.parse(totalCalculado.toStringAsFixed(2)),
        'total_unidades': totalUnds,
        'total_barras': totalUnds,
        'total_cajas_soe': cajasSoe,
        'total_bultos_kabellitos': bultosKab,
        'total_cajas': cajasSoe + bultosKab,
        'fecha_modificacion': FieldValue.serverTimestamp(),
        'modificado_por': '${widget.nombreUsuario} (${widget.codigoUsuario})',
      });
    }

    if (mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('¡Pedido actualizado con éxito!'), backgroundColor: Colors.green),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    double totalCalculado = 0;
    int totalUnds = 0;
    for (var it in itemsEditables) {
      int c = (it['cantidad'] as num).toInt();
      double p = (it['precio'] as num).toDouble();
      totalCalculado += (c * p);
      totalUnds += c;
    }

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
        left: 16,
        right: 16,
        top: 16,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Editar Pedido ${widget.dataPedido['numero_pedido']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.pink)),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
              ],
            ),
            const Divider(),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.blueAccent, padding: const EdgeInsets.symmetric(vertical: 10)),
                icon: const Icon(Icons.add_shopping_cart, color: Colors.white),
                label: const Text('➕ Agregar Nuevo Producto del Catálogo', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                onPressed: _mostrarSelectorCatalogo,
              ),
            ),
            const SizedBox(height: 10),
            const Text('Ajusta cantidades, elimina renglones o añade nuevos ítems:', style: TextStyle(fontSize: 12, color: Colors.grey)),
            const SizedBox(height: 10),
            Expanded(
              child: itemsEditables.isEmpty
                  ? const Center(child: Text('Todos los renglones han sido eliminados.', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)))
                  : ListView.builder(
                      itemCount: itemsEditables.length,
                      itemBuilder: (ctx, i) {
                        final item = itemsEditables[i];
                        int cant = (item['cantidad'] as num).toInt();
                        double precio = (item['precio'] as num).toDouble();

                        return Card(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          child: ListTile(
                            title: Text(item['nombre_despacho'] ?? item['nombre'] ?? 'Producto', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            subtitle: Text('Precio: \$${precio.toStringAsFixed(2)} | Subtotal: \$${(cant * precio).toStringAsFixed(2)}'),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.edit, color: Colors.blue),
                                  onPressed: () {
                                    TextEditingController cantCtrl = TextEditingController(text: '$cant');
                                    showDialog(
                                      context: context,
                                      builder: (dialogCtx) => AlertDialog(
                                        title: Text(item['nombre'] ?? 'Ajustar cantidad'),
                                        content: TextField(
                                          controller: cantCtrl,
                                          keyboardType: TextInputType.number,
                                          decoration: const InputDecoration(labelText: 'Nueva cantidad', border: OutlineInputBorder()),
                                        ),
                                        actions: [
                                          TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancelar')),
                                          ElevatedButton(
                                            onPressed: () {
                                              int nueva = int.tryParse(cantCtrl.text) ?? cant;
                                              if (nueva > 0) {
                                                setState(() {
                                                  item['cantidad'] = nueva;
                                                  item['subtotal'] = nueva * precio;
                                                });
                                              }
                                              Navigator.pop(dialogCtx);
                                            },
                                            child: const Text('Guardar'),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline, color: Colors.red),
                                  onPressed: () {
                                    setState(() => itemsEditables.removeAt(i));
                                  },
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(8)),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Unidades: $totalUnds', style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text('Total: \$${totalCalculado.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.green)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.pink, minimumSize: const Size(double.infinity, 48)),
              onPressed: _guardarModificaciones,
              child: const Text('GUARDAR MODIFICACIONES', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}
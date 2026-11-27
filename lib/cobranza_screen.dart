import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';
import 'buscador_clientes_widget.dart';
import 'app_theme.dart';

// ============================================================================
// MODELOS DE DATOS PARA COBRANZA
// ============================================================================

class ItemDeudaPedido {
  final String docId;
  final String numeroPedido;
  final DateTime fecha;
  final double monto;
  final String estatus;
  final int diasRetraso;

  ItemDeudaPedido({
    required this.docId,
    required this.numeroPedido,
    required this.fecha,
    required this.monto,
    required this.estatus,
    required this.diasRetraso,
  });

  factory ItemDeudaPedido.fromDoc(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    DateTime fechaPedido;
    if (data['fecha'] is Timestamp) {
      fechaPedido = (data['fecha'] as Timestamp).toDate();
    } else if (data['fecha_creacion'] is Timestamp) {
      fechaPedido = (data['fecha_creacion'] as Timestamp).toDate();
    } else {
      fechaPedido = DateTime.now();
    }

    final hoy = DateTime.now();
    // Calcular días de retraso exactos basados en la fecha del pedido
    int dias = hoy.difference(fechaPedido).inDays;
    if (dias < 0) dias = 0;

    return ItemDeudaPedido(
      docId: doc.id,
      numeroPedido: data['numero_pedido']?.toString() ?? 'S/N',
      fecha: fechaPedido,
      monto: (data['total_pagar'] as num?)?.toDouble() ?? 0.0,
      estatus: data['estatus']?.toString() ?? 'Procesado',
      diasRetraso: dias,
    );
  }
}

class ClienteDeudor {
  final String rif;
  final String nombre;
  final String codigoCliente;
  final String direccion;
  String telefono;
  final String vendedor;
  final String vendedorCodigo;
  String vendedorTelefono;
  final List<ItemDeudaPedido> pedidos;

  ClienteDeudor({
    required this.rif,
    required this.nombre,
    required this.codigoCliente,
    required this.direccion,
    this.telefono = '',
    required this.vendedor,
    required this.vendedorCodigo,
    this.vendedorTelefono = '',
    required this.pedidos,
  });

  double get totalDeuda {
    return pedidos.fold(0.0, (sum, item) => sum + item.monto);
  }

  /// Fecha de la deuda más antigua (mayor tiempo sin pagar)
  DateTime get fechaMasAntigua {
    if (pedidos.isEmpty) return DateTime.now();
    DateTime masAntigua = pedidos.first.fecha;
    for (var p in pedidos) {
      if (p.fecha.isBefore(masAntigua)) {
        masAntigua = p.fecha;
      }
    }
    return masAntigua;
  }

  /// Días de retraso acumulados basados en la deuda más antigua
  int get diasRetrasoMaximo {
    if (pedidos.isEmpty) return 0;
    int maxDias = pedidos.first.diasRetraso;
    for (var p in pedidos) {
      if (p.diasRetraso > maxDias) {
        maxDias = p.diasRetraso;
      }
    }
    return maxDias;
  }
}

// ============================================================================
// SERVICIO DE MENSAJES Y ALERTAS (WHATSAPP, SMS, COMPARTIR)
// ============================================================================

class ServicioAlertasCobranza {
  /// Limpia y normaliza el número de teléfono con código de país
  static String normalizarTelefono(String raw) {
    String soloDigitos = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (soloDigitos.isEmpty) return '';

    // Si empieza por 0 (ej. 0414, 0424, 0412 en Venezuela) y tiene 11 dígitos
    if (soloDigitos.startsWith('0') && soloDigitos.length == 11) {
      return '58${soloDigitos.substring(1)}';
    }
    // Si ya tiene código de país ej. 58414... (12 dígitos)
    if (soloDigitos.length >= 10) {
      return soloDigitos;
    }
    return soloDigitos;
  }

  /// Envía mensaje por WhatsApp utilizando la API oficial https://wa.me/
  static Future<bool> enviarWhatsApp({
    required BuildContext context,
    required String telefono,
    required String mensaje,
  }) async {
    final telLimpio = normalizarTelefono(telefono);
    if (telLimpio.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('⚠️ Por favor ingresa un número de teléfono válido.'),
          backgroundColor: Colors.orange,
        ),
      );
      return false;
    }

    final urlWa = 'https://wa.me/$telLimpio?text=${Uri.encodeComponent(mensaje)}';
    final uri = Uri.parse(urlWa);

    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        return true;
      } else {
        // Intento directo con esquema de protocolo whatsapp://
        final waScheme = Uri.parse('whatsapp://send?phone=$telLimpio&text=${Uri.encodeComponent(mensaje)}');
        if (await canLaunchUrl(waScheme)) {
          await launchUrl(waScheme, mode: LaunchMode.externalApplication);
          return true;
        }
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('No se pudo abrir WhatsApp automáticamente. Se abrirá la opción de compartir.'),
              backgroundColor: Colors.red,
            ),
          );
          await Share.share(mensaje, subject: 'Cobranza SOE Cosméticos');
        }
        return false;
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al abrir WhatsApp: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return false;
    }
  }

  /// Envía mensaje por SMS nativo del dispositivo
  static Future<bool> enviarSMS({
    required BuildContext context,
    required String telefono,
    required String mensaje,
  }) async {
    final telLimpio = normalizarTelefono(telefono);
    if (telLimpio.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('⚠️ Por favor ingresa un número de teléfono válido para SMS.'),
          backgroundColor: Colors.orange,
        ),
      );
      return false;
    }

    final Uri smsUri = Uri(
      scheme: 'sms',
      path: telLimpio,
      queryParameters: <String, String>{
        'body': mensaje,
      },
    );

    try {
      if (await canLaunchUrl(smsUri)) {
        await launchUrl(smsUri);
        return true;
      } else {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('No se pudo abrir la app de SMS en este dispositivo.'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return false;
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al abrir SMS: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return false;
    }
  }

  /// Formato legible de fecha: DD/MM/AAAA
  static String formatearFecha(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = dt.year.toString();
    return '$d/$m/$y';
  }

  /// Genera mensaje preformateado de cobro dirigido al CLIENTE
  static String generarMensajeCliente({
    required ClienteDeudor cliente,
  }) {
    final fechaHoy = formatearFecha(DateTime.now());
    final StringBuffer sb = StringBuffer();

    sb.writeln('🔔 *RECORDATORIO DE PAGO - SOE COSMÉTICOS*');
    sb.writeln('📅 *Fecha de emisión:* $fechaHoy');
    sb.writeln('');
    sb.writeln('Estimado(a) *${cliente.nombre}*,');
    sb.writeln('Le saludamos cordialmente del departamento de Cobranzas de *SOE Cosméticos*.');
    sb.writeln('');
    sb.writeln('Le recordamos que actualmente mantiene con nosotros las siguientes facturas/pedidos pendientes por liquidar:');
    sb.writeln('');
    sb.writeln('📋 *RESUMEN DE FACTURAS PENDIENTES:*');

    for (var p in cliente.pedidos) {
      final fStr = formatearFecha(p.fecha);
      final estadoMora = p.diasRetraso == 0
          ? 'Emitido hoy'
          : '${p.diasRetraso} día(s) de vencimiento';
      sb.writeln('• *Pedido ${p.numeroPedido}*: \$${p.monto.toStringAsFixed(2)} | Fecha: $fStr ($estadoMora)');
    }

    sb.writeln('');
    sb.writeln('💰 *TOTAL SALDO PENDIENTE:* \$${cliente.totalDeuda.toStringAsFixed(2)}');
    sb.writeln('⏳ *Mayor retraso acumulado:* ${cliente.diasRetrasoMaximo} día(s)');
    sb.writeln('');
    sb.writeln('👤 *Asesor Comercial Asignado:* ${cliente.vendedor} (${cliente.vendedorCodigo})');
    sb.writeln('');
    sb.writeln('Agradecemos realizar su pago a la brevedad y enviarnos su comprobante para actualizar su estado de cuenta. Si ya realizó el pago en las últimas horas, por favor desestime esta notificación.');
    sb.writeln('');
    sb.writeln('¡Muchas gracias por su preferencia!');

    return sb.toString();
  }

  /// Genera alerta diaria preformateada dirigida al VENDEDOR ASIGNADO
  static String generarMensajeVendedor({
    required ClienteDeudor cliente,
  }) {
    final fechaHoy = formatearFecha(DateTime.now());
    final StringBuffer sb = StringBuffer();

    sb.writeln('🚨 *ALERTA DIARIA DE COBRANZA - SOE COSMÉTICOS*');
    sb.writeln('📅 *Fecha:* $fechaHoy');
    sb.writeln('');
    sb.writeln('Hola *${cliente.vendedor}* (${cliente.vendedorCodigo}), tienes una gestión de cobro prioritaria asignada para hoy:');
    sb.writeln('');
    sb.writeln('🏢 *Cliente:* ${cliente.nombre}');
    sb.writeln('🪪 *RIF / Cédula:* ${cliente.rif}');
    sb.writeln('🏷️ *Código:* ${cliente.codigoCliente}');
    if (cliente.direccion.isNotEmpty) {
      sb.writeln('📍 *Dirección:* ${cliente.direccion}');
    }
    if (cliente.telefono.isNotEmpty) {
      sb.writeln('📞 *Teléfono Cliente:* ${cliente.telefono}');
    }
    sb.writeln('');
    sb.writeln('📋 *DETALLE DE DEUDAS PENDIENTES:*');

    for (var p in cliente.pedidos) {
      final fStr = formatearFecha(p.fecha);
      sb.writeln('• Pedido ${p.numeroPedido}: \$${p.monto.toStringAsFixed(2)} | Fecha: $fStr | ${p.diasRetraso} día(s) de retraso');
    }

    sb.writeln('');
    sb.writeln('💰 *TOTAL A COBRAR:* \$${cliente.totalDeuda.toStringAsFixed(2)}');
    sb.writeln('⚠️ *Retraso Máximo:* ${cliente.diasRetrasoMaximo} día(s)');
    sb.writeln('');
    sb.writeln('👉 *Acción requerida:* Contactar al cliente hoy, coordinar la recaudación y registrar el estatus en la aplicación.');

    return sb.toString();
  }

  /// Genera un resumen diario consolidado de toda la cartera para un Vendedor
  static String generarResumenConsolidadoVendedor({
    required String nombreVendedor,
    required String codigoVendedor,
    required List<ClienteDeudor> deudores,
  }) {
    final fechaHoy = formatearFecha(DateTime.now());
    final StringBuffer sb = StringBuffer();

    double totalGeneral = deudores.fold(0.0, (sum, c) => sum + c.totalDeuda);
    int totalPedidos = deudores.fold(0, (sum, c) => sum + c.pedidos.length);

    sb.writeln('📊 *PLAN DIARIO DE COBRANZAS - SOE COSMÉTICOS*');
    sb.writeln('📅 *Fecha:* $fechaHoy');
    sb.writeln('💼 *Vendedor:* $nombreVendedor ($codigoVendedor)');
    sb.writeln('');
    sb.writeln('Tienes *${deudores.length} cliente(s)* con pagos pendientes ($totalPedidos pedido(s) en total):');
    sb.writeln('');

    int indice = 1;
    for (var c in deudores) {
      sb.writeln('$indice️⃣ *${c.nombre}* (${c.rif})');
      sb.writeln('   • Saldo: *\$${c.totalDeuda.toStringAsFixed(2)}*');
      sb.writeln('   • Mayor retraso: *${c.diasRetrasoMaximo} día(s)*');
      if (c.telefono.isNotEmpty) {
        sb.writeln('   • Teléfono: ${c.telefono}');
      }
      sb.writeln('   • Facturas: ${c.pedidos.map((p) => '${p.numeroPedido} (\$${p.monto.toStringAsFixed(2)})').join(', ')}');
      sb.writeln('');
      indice++;
    }

    sb.writeln('💰 *TOTAL GENERAL A RECAUDAR:* \$${totalGeneral.toStringAsFixed(2)}');
    sb.writeln('');
    sb.writeln('¡Mucho éxito en la jornada de cobranza del día! 💪');

    return sb.toString();
  }
}

// ============================================================================
// WIDGET: BADGE CONTADOR VISUAL DE DÍAS DE RETRASO (VENCIMIENTO)
// ============================================================================

class BadgeContadorRetraso extends StatelessWidget {
  final int dias;
  final bool compacto;

  const BadgeContadorRetraso({
    super.key,
    required this.dias,
    this.compacto = false,
  });

  @override
  Widget build(BuildContext context) {
    Color colorFondo;
    Color colorTexto;
    IconData icono;
    String etiqueta;

    if (dias <= 7) {
      colorFondo = Colors.green.shade50;
      colorTexto = Colors.green.shade800;
      icono = Icons.check_circle_outline;
      etiqueta = dias == 0 ? 'Al día (Hoy)' : '$dias d vencido';
    } else if (dias <= 15) {
      colorFondo = Colors.amber.shade50;
      colorTexto = Colors.amber.shade900;
      icono = Icons.schedule;
      etiqueta = '$dias días retraso';
    } else if (dias <= 30) {
      colorFondo = Colors.orange.shade50;
      colorTexto = Colors.orange.shade900;
      icono = Icons.warning_amber_rounded;
      etiqueta = '$dias días retraso';
    } else {
      colorFondo = Colors.red.shade50;
      colorTexto = Colors.red.shade800;
      icono = Icons.error_outline;
      etiqueta = '🚨 $dias días (Crítico)';
    }

    if (compacto) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: colorFondo,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: colorTexto.withOpacity(0.3)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icono, size: 13, color: colorTexto),
            const SizedBox(width: 4),
            Text(
              etiqueta,
              style: TextStyle(
                color: colorTexto,
                fontWeight: FontWeight.bold,
                fontSize: 11,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: colorFondo,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colorTexto.withOpacity(0.35), width: 1.2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icono, size: 16, color: colorTexto),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$dias DÍAS',
                style: TextStyle(
                  color: colorTexto,
                  fontWeight: FontWeight.w900,
                  fontSize: 12,
                  letterSpacing: 0.5,
                ),
              ),
              Text(
                dias <= 7
                    ? 'Dentro de plazo'
                    : (dias <= 15
                        ? 'Alerta leve'
                        : (dias <= 30 ? 'Retraso moderado' : 'Mora crítica')),
                style: TextStyle(
                  color: colorTexto.withOpacity(0.85),
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// PANTALLA PRINCIPAL: MÓDULO DE COBRANZA DIARIA Y ALERTAS
// ============================================================================

class CobranzaScreen extends StatefulWidget {
  final String nombreUsuario;
  final String codigoUsuario;
  final String rolUsuario;

  const CobranzaScreen({
    super.key,
    required this.nombreUsuario,
    required this.codigoUsuario,
    required this.rolUsuario,
  });

  @override
  State<CobranzaScreen> createState() => _CobranzaScreenState();
}

class _CobranzaScreenState extends State<CobranzaScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _busqueda = '';
  String _filtroVendedor = 'TODOS';
  String _filtroMora = 'todos'; // 'todos', 'criticos', 'moderados', 'recientes'
  String _tipoOrden = 'antigua_primero'; // 'antigua_primero' (default cronológico), 'reciente_primero', 'monto_mayor'

  // Caché de teléfonos de clientes para vincular de Firestore
  Map<String, String> _telefonosClientes = {};
  Map<String, String> _telefonosVendedores = {};
  bool _cargandoTelefonos = false;

  @override
  void initState() {
    super.initState();
    _cargarTelefonosDesdeBD();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  /// Carga teléfonos guardados en 'clientes' y 'usuarios' para autocompletar WhatsApp/SMS
  Future<void> _cargarTelefonosDesdeBD() async {
    setState(() => _cargandoTelefonos = true);
    try {
      final snapClientes = await FirebaseFirestore.instance.collection('clientes').get();
      final mapCli = <String, String>{};
      for (var d in snapClientes.docs) {
        final data = d.data();
        final tel = data['telefono']?.toString() ?? data['celular']?.toString() ?? '';
        if (tel.isNotEmpty) {
          mapCli[d.id] = tel;
          // Si tiene RIF en data
          final rifData = data['rif']?.toString() ?? '';
          if (rifData.isNotEmpty) mapCli[rifData] = tel;
        }
      }

      final snapUsuarios = await FirebaseFirestore.instance.collection('usuarios').get();
      final mapVend = <String, String>{};
      for (var d in snapUsuarios.docs) {
        final data = d.data();
        final usuario = data['usuario']?.toString().toLowerCase() ?? '';
        final tel = data['telefono']?.toString() ?? data['celular']?.toString() ?? '';
        if (usuario.isNotEmpty && tel.isNotEmpty) {
          mapVend[usuario] = tel;
        }
      }

      if (mounted) {
        setState(() {
          _telefonosClientes = mapCli;
          _telefonosVendedores = mapVend;
          _cargandoTelefonos = false;
        });
      }
    } catch (e) {
      debugPrint('Error cargando teléfonos: $e');
      if (mounted) setState(() => _cargandoTelefonos = false);
    }
  }

  /// Guarda o actualiza el teléfono del cliente en Firestore
  Future<void> _guardarTelefonoCliente(String rif, String telefono) async {
    final telNormalizado = ServicioAlertasCobranza.normalizarTelefono(telefono);
    if (telNormalizado.isEmpty) return;

    try {
      await FirebaseFirestore.instance.collection('clientes').doc(rif).set({
        'telefono': telNormalizado,
      }, SetOptions(merge: true));

      setState(() {
        _telefonosClientes[rif] = telNormalizado;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✅ Teléfono del cliente guardado con éxito en Firestore'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      debugPrint('Error guardando teléfono: $e');
    }
  }

  /// Marca un pedido como 'Pagado' directamente desde el módulo de cobranza
  Future<void> _marcarPedidoComoPagado(String docId, String numPedido, double monto) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmar Cobro / Pago', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.green)),
        content: Text('¿Deseas marcar el pedido $numPedido por un monto de \$${monto.toStringAsFixed(2)} como PAGADO?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirmar Pagado', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirmar == true) {
      try {
        await FirebaseFirestore.instance.collection('pedidos').doc(docId).update({
          'estatus': 'Pagado',
          'fecha_pago': FieldValue.serverTimestamp(),
          'cobrado_por': '${widget.nombreUsuario} (${widget.codigoUsuario})',
        });

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('🎉 ¡Pedido $numPedido marcado como Pagado!'),
              backgroundColor: Colors.green.shade700,
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error al actualizar: $e'), backgroundColor: Colors.red),
          );
        }
      }
    }
  }

  /// Muestra el modal para enviar recordatorio de cobro por WhatsApp o SMS
  void _mostrarModalRecordatorio(ClienteDeudor cliente) {
    // Buscar teléfono guardado previamente
    String telActual = cliente.telefono.isNotEmpty
        ? cliente.telefono
        : (_telefonosClientes[cliente.rif] ?? '');

    String telVendedorActual = cliente.vendedorTelefono.isNotEmpty
        ? cliente.vendedorTelefono
        : (_telefonosVendedores[cliente.vendedorCodigo.toLowerCase()] ?? '');

    final telCtrl = TextEditingController(text: telActual);
    final telVendCtrl = TextEditingController(text: telVendedorActual);
    bool guardarTelefono = true;
    int tabSeleccionado = 0; // 0 = Cliente, 1 = Vendedor Asignado

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalContext, setModalState) {
            final mensajeCliente = ServicioAlertasCobranza.generarMensajeCliente(cliente: cliente);
            final mensajeVendedor = ServicioAlertasCobranza.generarMensajeVendedor(cliente: cliente);
            final mensajeActual = tabSeleccionado == 0 ? mensajeCliente : mensajeVendedor;
            final numActual = tabSeleccionado == 0 ? telCtrl.text.trim() : telVendCtrl.text.trim();

            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(modalContext).viewInsets.bottom + 16,
                top: 16,
                left: 16,
                right: 16,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Encabezado
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: Colors.green.shade100,
                              child: const Icon(Icons.send_rounded, color: Colors.green),
                            ),
                            const SizedBox(width: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Recordatorio de Cobro',
                                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  cliente.nombre,
                                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ],
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(modalContext),
                        ),
                      ],
                    ),
                    const Divider(height: 20),

                    // Selector de Destinatario (Cliente vs Vendedor)
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: () => setModalState(() => tabSeleccionado = 0),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                decoration: BoxDecoration(
                                  color: tabSeleccionado == 0 ? Colors.green.shade700 : Colors.transparent,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  '👤 Para el Cliente',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: tabSeleccionado == 0 ? Colors.white : Colors.black87,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: InkWell(
                              onTap: () => setModalState(() => tabSeleccionado = 1),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                decoration: BoxDecoration(
                                  color: tabSeleccionado == 1 ? Colors.pink.shade700 : Colors.transparent,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  '💼 Para el Vendedor',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: tabSeleccionado == 1 ? Colors.white : Colors.black87,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Campo de Teléfono
                    if (tabSeleccionado == 0) ...[
                      TextField(
                        controller: telCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: InputDecoration(
                          labelText: 'Teléfono del Cliente (WhatsApp / SMS)',
                          hintText: 'Ej: 04141234567 o 584141234567',
                          prefixIcon: const Icon(Icons.phone_android, color: Colors.green),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          helperText: 'Código Venezuela: 58 (se agrega automáticamente)',
                        ),
                        onChanged: (val) => setModalState(() {}),
                      ),
                      CheckboxListTile(
                        value: guardarTelefono,
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Guardar este teléfono en la ficha del cliente en Firestore', style: TextStyle(fontSize: 12)),
                        onChanged: (val) => setModalState(() => guardarTelefono = val ?? true),
                      ),
                    ] else ...[
                      TextField(
                        controller: telVendCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: InputDecoration(
                          labelText: 'Teléfono del Vendedor (${cliente.vendedor})',
                          hintText: 'Ej: 04121234567',
                          prefixIcon: const Icon(Icons.phone_forwarded, color: Colors.pink),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onChanged: (val) => setModalState(() {}),
                      ),
                      const SizedBox(height: 8),
                    ],

                    const SizedBox(height: 10),
                    const Text('Vista Previa del Mensaje Automatizado:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 6),

                    // Cuadro de Vista Previa del Mensaje
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: tabSeleccionado == 0 ? Colors.green.shade50 : Colors.pink.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: tabSeleccionado == 0 ? Colors.green.shade200 : Colors.pink.shade200,
                        ),
                      ),
                      constraints: const BoxConstraints(maxHeight: 180),
                      child: SingleChildScrollView(
                        child: Text(
                          mensajeActual,
                          style: const TextStyle(fontSize: 11.5, height: 1.4, fontFamily: 'monospace'),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Botones de Acción
                    Row(
                      children: [
                        // Botón WhatsApp
                        Expanded(
                          flex: 3,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF25D366),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            icon: const Icon(Icons.chat_bubble_outline, size: 20),
                            label: const Text('WhatsApp', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                            onPressed: () async {
                              final telDestino = tabSeleccionado == 0 ? telCtrl.text.trim() : telVendCtrl.text.trim();
                              if (tabSeleccionado == 0 && guardarTelefono && telDestino.isNotEmpty) {
                                await _guardarTelefonoCliente(cliente.rif, telDestino);
                              }
                              if (modalContext.mounted) {
                                Navigator.pop(modalContext);
                                await ServicioAlertasCobranza.enviarWhatsApp(
                                  context: context,
                                  telefono: telDestino,
                                  mensaje: mensajeActual,
                                );
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),

                        // Botón SMS
                        Expanded(
                          flex: 2,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.blue.shade700,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            icon: const Icon(Icons.sms, size: 18),
                            label: const Text('SMS', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            onPressed: () async {
                              final telDestino = tabSeleccionado == 0 ? telCtrl.text.trim() : telVendCtrl.text.trim();
                              if (tabSeleccionado == 0 && guardarTelefono && telDestino.isNotEmpty) {
                                await _guardarTelefonoCliente(cliente.rif, telDestino);
                              }
                              if (modalContext.mounted) {
                                Navigator.pop(modalContext);
                                await ServicioAlertasCobranza.enviarSMS(
                                  context: context,
                                  telefono: telDestino,
                                  mensaje: mensajeActual,
                                );
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),

                        // Botón Copiar
                        IconButton(
                          tooltip: 'Copiar Mensaje',
                          icon: const Icon(Icons.copy, color: Colors.grey),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: mensajeActual));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('📋 Mensaje copiado al portapapeles'),
                                duration: Duration(seconds: 2),
                              ),
                            );
                          },
                        ),

                        // Botón Compartir Más
                        IconButton(
                          tooltip: 'Más Opciones / Compartir',
                          icon: const Icon(Icons.share, color: Colors.grey),
                          onPressed: () {
                            Share.share(mensajeActual, subject: 'Cobranza SOE Cosméticos');
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  /// Muestra el modal de alerta diaria consolidada para un vendedor
  void _mostrarResumenDiarioVendedor(List<ClienteDeudor> todosDeudores, List<String> listaVendedores) {
    if (todosDeudores.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No hay deudas pendientes en este momento')),
      );
      return;
    }

    String vendedorSeleccionado = listaVendedores.isNotEmpty
        ? listaVendedores.first
        : (widget.codigoUsuario.isNotEmpty ? widget.codigoUsuario : 'Vendedor');
    // Si el usuario logueado es vendedor, fijar su código
    if (widget.rolUsuario == 'vendedor') {
      vendedorSeleccionado = widget.codigoUsuario;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            final deudoresDelVendedor = todosDeudores
                .where((c) => c.vendedorCodigo == vendedorSeleccionado || c.vendedor == vendedorSeleccionado)
                .toList();

            String nombreVend = deudoresDelVendedor.isNotEmpty
                ? deudoresDelVendedor.first.vendedor
                : vendedorSeleccionado;

            String resumenTexto = deudoresDelVendedor.isNotEmpty
                ? ServicioAlertasCobranza.generarResumenConsolidadoVendedor(
                    nombreVendedor: nombreVend,
                    codigoVendedor: vendedorSeleccionado,
                    deudores: deudoresDelVendedor,
                  )
                : 'Este vendedor no tiene clientes con deudas pendientes registradas.';

            String telVend = _telefonosVendedores[vendedorSeleccionado.toLowerCase()] ?? '';
            final telVendCtrl = TextEditingController(text: telVend);

            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(modalCtx).viewInsets.bottom + 16,
                top: 16,
                left: 16,
                right: 16,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: Colors.pink,
                              child: Icon(Icons.campaign, color: Colors.white),
                            ),
                            SizedBox(width: 10),
                            Text(
                              'Alerta Consolidada Vendedor',
                              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                        IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(modalCtx)),
                      ],
                    ),
                    const Divider(height: 20),

                    if (widget.rolUsuario != 'vendedor' && listaVendedores.isNotEmpty) ...[
                      DropdownButtonFormField<String>(
                        value: listaVendedores.contains(vendedorSeleccionado)
                            ? vendedorSeleccionado
                            : listaVendedores.first,
                        decoration: InputDecoration(
                          labelText: 'Seleccionar Vendedor',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          prefixIcon: const Icon(Icons.badge, color: Colors.pink),
                        ),
                        items: listaVendedores.map((v) {
                          return DropdownMenuItem(
                            value: v,
                            child: Text(v, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                          );
                        }).toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setModalState(() => vendedorSeleccionado = val);
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                    ],

                    TextField(
                      controller: telVendCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: InputDecoration(
                        labelText: 'Teléfono WhatsApp del Vendedor',
                        hintText: 'Ej: 04141234567',
                        prefixIcon: const Icon(Icons.phone, color: Colors.pink),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    const SizedBox(height: 12),

                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.pink.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.pink.shade200),
                      ),
                      constraints: const BoxConstraints(maxHeight: 200),
                      child: SingleChildScrollView(
                        child: Text(
                          resumenTexto,
                          style: const TextStyle(fontSize: 11.5, height: 1.4, fontFamily: 'monospace'),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF25D366),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            icon: const Icon(Icons.send_rounded),
                            label: const Text('Enviar WhatsApp al Vendedor', style: TextStyle(fontWeight: FontWeight.bold)),
                            onPressed: deudoresDelVendedor.isEmpty
                                ? null
                                : () async {
                                    Navigator.pop(modalCtx);
                                    await ServicioAlertasCobranza.enviarWhatsApp(
                                      context: context,
                                      telefono: telVendCtrl.text.trim(),
                                      mensaje: resumenTexto,
                                    );
                                  },
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Copiar',
                          icon: const Icon(Icons.copy),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: resumenTexto));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Resumen copiado al portapapeles')),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _mostrarModalSolicitudesAutorizacion(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.75,
          minChildSize: 0.4,
          maxChildSize: 0.95,
          expand: false,
          builder: (_, scrollCtrl) {
            return StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('solicitudes_autorizacion')
                  .orderBy('fecha_solicitud', descending: true)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                final docs = snapshot.hasData ? snapshot.data!.docs : [];
                final pendientes = docs.where((d) => (d.data() as Map<String, dynamic>)['estatus'] == 'PENDIENTE').toList();
                final resueltas = docs.where((d) => (d.data() as Map<String, dynamic>)['estatus'] != 'PENDIENTE').toList();

                return Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: ListView(
                    controller: scrollCtrl,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: Colors.purple,
                                child: Icon(Icons.verified_user, color: Colors.white, size: 20),
                              ),
                              SizedBox(width: 10),
                              Text(
                                'Autorizaciones de Crédito',
                                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                              ),
                            ],
                          ),
                          IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                        ],
                      ),
                      const Divider(height: 20),

                      if (pendientes.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.green.shade50,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.green.shade200),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.check_circle_outline, color: Colors.green),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'No hay solicitudes de crédito pendientes de aprobación.',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.green),
                                ),
                              ),
                            ],
                          ),
                        )
                      else ...[
                        Text(
                          'SOLICITUDES PENDIENTES (${pendientes.length})',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.amber.shade900),
                        ),
                        const SizedBox(height: 8),
                        ...pendientes.map((doc) {
                          final data = doc.data() as Map<String, dynamic>;
                          final token = data['token']?.toString() ?? doc.id;
                          final cliente = data['cliente_nombre']?.toString() ?? 'Cliente';
                          final rif = data['cliente_rif']?.toString() ?? '';
                          final vendedor = data['vendedor_nombre']?.toString() ?? 'Vendedor';
                          final vendCod = data['vendedor_codigo']?.toString() ?? '';
                          final deuda = (data['monto_deuda'] as num?)?.toDouble() ?? 0.0;
                          final retraso = data['mayor_retraso_dias']?.toString() ?? '0';

                          return Card(
                            margin: const EdgeInsets.symmetric(vertical: 6),
                            elevation: 2,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                              side: BorderSide(color: Colors.amber.shade400, width: 1.2),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: Colors.purple.shade50,
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          '🔑 $token',
                                          style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.purple, fontSize: 13),
                                        ),
                                      ),
                                      Text(
                                        'Deuda: \$${deuda.toStringAsFixed(2)}',
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.red),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(cliente, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                  Text('RIF: $rif | Retraso: $retraso días', style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                                  Text('Solicita vendedor: $vendedor ($vendCod)', style: const TextStyle(fontSize: 12, color: Colors.black87)),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: Colors.green,
                                            foregroundColor: Colors.white,
                                          ),
                                          icon: const Icon(Icons.check, size: 18),
                                          label: const Text('Aprobar Venta', style: TextStyle(fontWeight: FontWeight.bold)),
                                          onPressed: () async {
                                            await FirebaseFirestore.instance
                                                .collection('solicitudes_autorizacion')
                                                .doc(doc.id)
                                                .update({
                                              'estatus': 'APROBADO',
                                              'fecha_resolucion': FieldValue.serverTimestamp(),
                                              'resuelto_por': '${widget.nombreUsuario} (App)',
                                            });
                                            if (context.mounted) {
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                SnackBar(content: Text('✅ Solicitud $token Aprobada')),
                                              );
                                            }
                                          },
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      OutlinedButton(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: Colors.red,
                                          side: const BorderSide(color: Colors.red),
                                        ),
                                        onPressed: () async {
                                          await FirebaseFirestore.instance
                                              .collection('solicitudes_autorizacion')
                                              .doc(doc.id)
                                              .update({
                                            'estatus': 'RECHAZADO',
                                            'fecha_resolucion': FieldValue.serverTimestamp(),
                                            'resuelto_por': '${widget.nombreUsuario} (App)',
                                          });
                                          if (context.mounted) {
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              SnackBar(content: Text('❌ Solicitud $token Rechazada')),
                                            );
                                          }
                                        },
                                        child: const Text('Rechazar'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ],

                      if (resueltas.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        const Text(
                          'HISTORIAL RECIENTE',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey),
                        ),
                        const SizedBox(height: 6),
                        ...resueltas.take(5).map((doc) {
                          final data = doc.data() as Map<String, dynamic>;
                          final token = data['token']?.toString() ?? doc.id;
                          final estatus = data['estatus']?.toString() ?? '';
                          final cliente = data['cliente_nombre']?.toString() ?? 'Cliente';
                          final esAprobado = estatus == 'APROBADO';

                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              esAprobado ? Icons.check_circle : Icons.cancel,
                              color: esAprobado ? Colors.green : Colors.red,
                            ),
                            title: Text('$token - $cliente', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            subtitle: Text('Estado: $estatus | Por: ${data['resuelto_por'] ?? 'N/A'}'),
                          );
                        }).toList(),
                      ],
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    bool esVendedor = widget.rolUsuario == 'vendedor';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Cobranza Diaria y Alertas'),
        actions: [
          if (!esVendedor)
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('solicitudes_autorizacion')
                  .where('estatus', isEqualTo: 'PENDIENTE')
                  .snapshots(),
              builder: (context, snap) {
                int pendientes = snap.hasData ? snap.data!.docs.length : 0;
                return Badge(
                  isLabelVisible: pendientes > 0,
                  label: Text('$pendientes'),
                  child: IconButton(
                    tooltip: 'Autorizaciones de Crédito',
                    icon: const Icon(Icons.verified_user_outlined, color: AppColors.primary),
                    onPressed: () => _mostrarModalSolicitudesAutorizacion(context),
                  ),
                );
              },
            ),
          IconButton(
            tooltip: 'Recargar Datos',
            icon: const Icon(Icons.refresh, color: AppColors.secondary),
            onPressed: () => _cargarTelefonosDesdeBD(),
          ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('pedidos').snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
            return _buildEstadoVacio('No hay pedidos registrados en el sistema');
          }

          // 1. Filtrar solo pedidos pendientes de cobro (estatus != 'Pagado' && estatus != 'Cancelado')
          final pedidosPendientes = snapshot.data!.docs.where((doc) {
            final data = doc.data() as Map<String, dynamic>;
            final estatus = data['estatus']?.toString() ?? 'Procesado';
            if (estatus == 'Pagado' || estatus == 'Cancelado') return false;

            // Si es vendedor, restringir a sus propios pedidos
            if (esVendedor && widget.codigoUsuario.isNotEmpty) {
              final codVend = data['vendedor_codigo']?.toString() ?? '';
              if (codVend != widget.codigoUsuario) return false;
            }
            return true;
          }).toList();

          if (pedidosPendientes.isEmpty) {
            return _buildEstadoAlDia();
          }

          // 2. Agrupar por Cliente (identificado por RIF o nombre)
          final Map<String, List<DocumentSnapshot>> agrupadosPorCliente = {};
          final Set<String> vendedoresDisponibles = {};

          for (var doc in pedidosPendientes) {
            final data = doc.data() as Map<String, dynamic>;
            final rif = data['cliente_rif']?.toString().trim().toUpperCase() ?? 'S/R';
            final key = rif.isNotEmpty && rif != 'S/R' ? rif : (data['cliente']?.toString().trim() ?? doc.id);

            final codVend = data['vendedor_codigo']?.toString() ?? data['vendedor']?.toString() ?? 'N/A';
            if (codVend.isNotEmpty) {
              vendedoresDisponibles.add(codVend);
            }

            agrupadosPorCliente.putIfAbsent(key, () => []).add(doc);
          }

          // 3. Crear lista de ClienteDeudor
          List<ClienteDeudor> listaDeudores = [];
          for (var entry in agrupadosPorCliente.entries) {
            final docsCliente = entry.value;
            final primerData = docsCliente.first.data() as Map<String, dynamic>;

            final rif = primerData['cliente_rif']?.toString() ?? entry.key;
            final nombre = primerData['cliente']?.toString() ?? 'Cliente Sin Nombre';
            final codigoCliente = primerData['codigo_cliente']?.toString() ?? 'S/C';
            final direccion = primerData['direccion']?.toString() ?? '';
            final vendedor = primerData['vendedor']?.toString() ?? 'N/A';
            final vendedorCodigo = primerData['vendedor_codigo']?.toString() ?? 'N/A';

            // Teléfono asociado
            final telefono = _telefonosClientes[rif] ?? _telefonosClientes[entry.key] ?? '';
            final telVendedor = _telefonosVendedores[vendedorCodigo.toLowerCase()] ?? '';

            final itemsPedidos = docsCliente.map((d) => ItemDeudaPedido.fromDoc(d)).toList();

            listaDeudores.add(ClienteDeudor(
              rif: rif,
              nombre: nombre,
              codigoCliente: codigoCliente,
              direccion: direccion,
              telefono: telefono,
              vendedor: vendedor,
              vendedorCodigo: vendedorCodigo,
              vendedorTelefono: telVendedor,
              pedidos: itemsPedidos,
            ));
          }

          // 4. ORDENAMIENTO AUTOMÁTICO CRONOLÓGICO:
          // "Ordena automáticamente la lista de forma cronológica desde la deuda más antigua hasta la más nueva."
          if (_tipoOrden == 'antigua_primero') {
            listaDeudores.sort((a, b) => a.fechaMasAntigua.compareTo(b.fechaMasAntigua));
          } else if (_tipoOrden == 'reciente_primero') {
            listaDeudores.sort((a, b) => b.fechaMasAntigua.compareTo(a.fechaMasAntigua));
          } else if (_tipoOrden == 'monto_mayor') {
            listaDeudores.sort((a, b) => b.totalDeuda.compareTo(a.totalDeuda));
          }

          // 5. Aplicar Filtro de Vendedor (para admin/dev)
          if (!esVendedor && _filtroVendedor != 'TODOS') {
            listaDeudores = listaDeudores.where((c) {
              return c.vendedorCodigo == _filtroVendedor || c.vendedor == _filtroVendedor;
            }).toList();
          }

          // 6. Aplicar Filtro de Severidad de Mora
          if (_filtroMora == 'criticos') {
            listaDeudores = listaDeudores.where((c) => c.diasRetrasoMaximo > 30).toList();
          } else if (_filtroMora == 'moderados') {
            listaDeudores = listaDeudores.where((c) => c.diasRetrasoMaximo >= 16 && c.diasRetrasoMaximo <= 30).toList();
          } else if (_filtroMora == 'recientes') {
            listaDeudores = listaDeudores.where((c) => c.diasRetrasoMaximo <= 15).toList();
          }

          // 7. Aplicar Búsqueda de Texto (ignora mayúsculas, minúsculas y tildes/acentos)
          if (_busqueda.isNotEmpty) {
            listaDeudores = listaDeudores.where((c) {
              return NormalizadorTexto.coincide(c.nombre, _busqueda) ||
                  NormalizadorTexto.coincide(c.rif, _busqueda) ||
                  NormalizadorTexto.coincide(c.codigoCliente, _busqueda) ||
                  NormalizadorTexto.coincide(c.vendedor, _busqueda) ||
                  c.pedidos.any((p) => NormalizadorTexto.coincide(p.numeroPedido, _busqueda));
            }).toList();
          }

          // Métricas globales calculadas
          final totalDeudaGlobal = listaDeudores.fold(0.0, (sum, c) => sum + c.totalDeuda);
          final deudoresCriticos = listaDeudores.where((c) => c.diasRetrasoMaximo > 30).length;
          final maxDiasRetraso = listaDeudores.isEmpty
              ? 0
              : listaDeudores.map((c) => c.diasRetrasoMaximo).reduce((a, b) => a > b ? a : b);

          return Column(
            children: [
              // Barra de Resumen Métrico Superior
              _buildResumenMetrico(
                totalDeuda: totalDeudaGlobal,
                totalClientes: listaDeudores.length,
                maxDiasRetraso: maxDiasRetraso,
                criticos: deudoresCriticos,
              ),

              // Botón de Alerta Consolidada Diaria
              Padding(
                padding: const EdgeInsets.fromLTRB(14.0, 10.0, 14.0, 4.0),
                child: Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.campaign_outlined, size: 20),
                        label: Text(
                          esVendedor ? 'MI AGENDA DE COBRANZA DEL DÍA' : 'ALERTA DIARIA PARA VENDEDOR',
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                        ),
                        onPressed: () {
                          _mostrarResumenDiarioVendedor(
                            listaDeudores,
                            vendedoresDisponibles.toList(),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),

              // Filtros y Búsqueda
              _buildBarraFiltros(
                esVendedor: esVendedor,
                vendedoresDisponibles: vendedoresDisponibles.toList(),
              ),

              // Indicador de Orden Cronológico
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  border: Border(
                    top: BorderSide(color: AppColors.border),
                    bottom: BorderSide(color: AppColors.border),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.history_toggle_off, size: 16, color: AppColors.secondary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _tipoOrden == 'antigua_primero'
                            ? 'Orden cronológico: Deuda más antigua primero'
                            : (_tipoOrden == 'monto_mayor'
                                ? 'Ordenado por mayor monto adeudado'
                                : 'Ordenado por deuda más reciente'),
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Cambiar orden',
                      icon: const Icon(Icons.sort, size: 18, color: AppColors.secondary),
                      onSelected: (val) => setState(() => _tipoOrden = val),
                      itemBuilder: (ctx) => const [
                        PopupMenuItem(
                          value: 'antigua_primero',
                          child: Text('⏱️ Cronológico: Más antigua primero (Recomendado)'),
                        ),
                        PopupMenuItem(
                          value: 'reciente_primero',
                          child: Text('🆕 Más reciente primero'),
                        ),
                        PopupMenuItem(
                          value: 'monto_mayor',
                          child: Text('💰 Mayor monto adeudado'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Lista de Clientes Deudores
              Expanded(
                child: listaDeudores.isEmpty
                    ? _buildEstadoVacio('No hay clientes deudores con los filtros seleccionados')
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: listaDeudores.length,
                        itemBuilder: (context, index) {
                          final cliente = listaDeudores[index];
                          return _buildCardClienteDeudor(cliente, index);
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  // ============================================================================
  // COMPONENTES DE UI
  // ============================================================================

  Widget _buildResumenMetrico({
    required double totalDeuda,
    required int totalClientes,
    required int maxDiasRetraso,
    required int criticos,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _buildTarjetaMetrica(
              titulo: 'TOTAL DEUDA',
              valor: '\$${totalDeuda.toStringAsFixed(2)}',
              icono: Icons.payments_outlined,
              color: AppColors.success,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _buildTarjetaMetrica(
              titulo: 'CLIENTES',
              valor: '$totalClientes',
              icono: Icons.people_alt_outlined,
              color: AppColors.secondary,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _buildTarjetaMetrica(
              titulo: 'MÁX. RETRASO',
              valor: '$maxDiasRetraso d',
              icono: Icons.timer_outlined,
              color: AppColors.warning,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _buildTarjetaMetrica(
              titulo: 'CRÍTICOS +30d',
              valor: '$criticos',
              icono: Icons.warning_amber_rounded,
              color: AppColors.danger,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTarjetaMetrica({
    required String titulo,
    required String valor,
    required IconData icono,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Column(
        children: [
          Icon(icono, size: 18, color: color),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              valor,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 14,
                color: color,
              ),
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              titulo,
              style: const TextStyle(
                fontSize: 9.5,
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w700,
              ),
              maxLines: 1,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBarraFiltros({
    required bool esVendedor,
    required List<String> vendedoresDisponibles,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: Colors.white,
      child: Column(
        children: [
          // Búsqueda
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: 'Buscar por cliente, RIF, pedido o vendedor...',
                    hintStyle: const TextStyle(fontSize: 12),
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _busqueda.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _busqueda = '');
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onChanged: (val) => setState(() => _busqueda = val.trim()),
                ),
              ),
              if (!esVendedor && vendedoresDisponibles.isNotEmpty) ...[
                const SizedBox(width: 8),
                DropdownButtonHideUnderline(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey.shade300),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: DropdownButton<String>(
                      value: (_filtroVendedor == 'TODOS' || vendedoresDisponibles.contains(_filtroVendedor))
                          ? _filtroVendedor
                          : 'TODOS',
                      isDense: true,
                      style: const TextStyle(fontSize: 12, color: Colors.black87, fontWeight: FontWeight.bold),
                      items: [
                        const DropdownMenuItem(value: 'TODOS', child: Text('Todos Vendedores')),
                        ...vendedoresDisponibles.map((v) => DropdownMenuItem(value: v, child: Text(v))),
                      ],
                      onChanged: (val) {
                        if (val != null) setState(() => _filtroVendedor = val);
                      },
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),

          // Chips de filtro por gravedad de mora
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildChipMora('Todos', 'todos'),
                const SizedBox(width: 6),
                _buildChipMora('🚨 Críticos (>30 días)', 'criticos', color: Colors.red),
                const SizedBox(width: 6),
                _buildChipMora('⚠️ Moderados (16-30 días)', 'moderados', color: Colors.orange),
                const SizedBox(width: 6),
                _buildChipMora('🟢 Recientes (≤15 días)', 'recientes', color: Colors.green),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChipMora(String label, String valor, {Color? color}) {
    bool activo = _filtroMora == valor;
    Color colorBase = color ?? Colors.pink;

    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: activo ? FontWeight.bold : FontWeight.normal,
          color: activo ? Colors.white : Colors.black87,
        ),
      ),
      selected: activo,
      selectedColor: colorBase,
      backgroundColor: Colors.grey.shade100,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => setState(() => _filtroMora = valor),
    );
  }

  Widget _buildCardClienteDeudor(ClienteDeudor cliente, int index) {
    final fechaAntiguaStr = ServicioAlertasCobranza.formatearFecha(cliente.fechaMasAntigua);
    final esCritico = cliente.diasRetrasoMaximo > 30;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: esCritico
            ? BorderSide(color: Colors.red.shade300, width: 1.5)
            : BorderSide.none,
      ),
      elevation: esCritico ? 3 : 1.5,
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Cabecera: Posición + Nombre + Total Deuda
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: esCritico ? Colors.red.shade100 : Colors.pink.shade50,
                  child: Text(
                    '${index + 1}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: esCritico ? Colors.red.shade800 : Colors.pink,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cliente.nombre,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                      Text(
                        'RIF: ${cliente.rif} | Cód: ${cliente.codigoCliente}',
                        style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
                      ),
                      Text(
                        '💼 Vendedor: ${cliente.vendedor} (${cliente.vendedorCodigo})',
                        style: const TextStyle(fontSize: 11.5, color: Colors.black87),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '\$${cliente.totalDeuda.toStringAsFixed(2)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 18,
                        color: esCritico ? Colors.red.shade800 : Colors.green.shade800,
                      ),
                    ),
                    Text(
                      '${cliente.pedidos.length} factura(s)',
                      style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),

            // CONTADOR VISUAL DE DÍAS DE RETRASO
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                BadgeContadorRetraso(dias: cliente.diasRetrasoMaximo),
                Text(
                  'Deuda más antigua: $fechaAntiguaStr',
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade700, fontStyle: FontStyle.italic),
                ),
              ],
            ),
            const Divider(height: 18),

            // Detalle expandible de pedidos que componen la deuda
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              dense: true,
              title: Text(
                'Ver detalle de ${cliente.pedidos.length} pedido(s) pendientes',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.pink),
              ),
              children: cliente.pedidos.map((pedido) {
                final fechaPStr = ServicioAlertasCobranza.formatearFecha(pedido.fecha);
                return Container(
                  margin: const EdgeInsets.symmetric(vertical: 3),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.pink.shade50,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          pedido.numeroPedido,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: Colors.pink),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Fecha: $fechaPStr (${pedido.estatus})',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            Text(
                              '${pedido.diasRetraso} día(s) de vencimiento',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: pedido.diasRetraso > 30 ? Colors.red : Colors.orange.shade800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '\$${pedido.monto.toStringAsFixed(2)}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'Marcar este pedido como Pagado',
                        icon: const Icon(Icons.check_circle_outline, color: Colors.green, size: 20),
                        onPressed: () => _marcarPedidoComoPagado(pedido.docId, pedido.numeroPedido, pedido.monto),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 6),

            // BOTONES DE ACCIÓN: WHATSAPP, SMS Y RECORDATORIO
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF25D366),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      padding: const EdgeInsets.symmetric(vertical: 9),
                    ),
                    icon: const Icon(Icons.send_rounded, size: 16),
                    label: const Text('ENVIAR RECORDATORIO', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                    onPressed: () => _mostrarModalRecordatorio(cliente),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.blue.shade800,
                    side: BorderSide(color: Colors.blue.shade800),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 12),
                  ),
                  icon: const Icon(Icons.sms_outlined, size: 16),
                  label: const Text('SMS', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  onPressed: () => _mostrarModalRecordatorio(cliente),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEstadoAlDia() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircleAvatar(
              radius: 40,
              backgroundColor: Colors.green.shade50,
              child: const Icon(Icons.check_circle, size: 50, color: Colors.green),
            ),
            const SizedBox(height: 16),
            const Text(
              '¡Cartera 100% al Día!',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.green),
            ),
            const SizedBox(height: 8),
            Text(
              'No hay clientes con saldos pendientes por cobrar en esta categoría.',
              style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEstadoVacio(String mensaje) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.search_off, size: 50, color: Colors.grey.shade400),
            const SizedBox(height: 12),
            Text(
              mensaje,
              style: TextStyle(fontSize: 14, color: Colors.grey.shade600, fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

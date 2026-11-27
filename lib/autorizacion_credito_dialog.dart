import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';

// ============================================================================
// SERVICIO DE AUTORIZACIÓN DE CRÉDITO POR EXCEPCIÓN
// ============================================================================

class ServicioAutorizacionCredito {
  /// URL base del panel web ligero de aprobación alojado en Firebase Hosting
  static const String urlBaseAprobacion = 'https://soe-cosmeticos.web.app/aprobar.html';

  /// UIDs o Códigos de desarrollador y administración verificados con permisos de escritura
  static const List<String> desarrolladoresAutorizados = [
    'guillefox',
    'gfox',
    'admin',
    'desarrollador',
  ];

  /// Genera un token único y seguro de autorización (Ej: EXP-583921)
  static String generarTokenUnico() {
    final random = Random();
    final numero = random.nextInt(900000) + 100000;
    return 'EXP-$numero';
  }

  /// Verifica si el usuario actual tiene permisos administrativos o de desarrollador
  static bool tienePermisoGerencial({
    required String rolUsuario,
    required String codigoUsuario,
  }) {
    final rol = rolUsuario.trim().toLowerCase();
    final cod = codigoUsuario.trim().toLowerCase();
    return rol == 'admin' || rol == 'desarrollador' || desarrolladoresAutorizados.contains(cod);
  }

  /// Obtiene el teléfono preconfigurado del jefe/gerencia desde Firestore
  /// Leyendo exactamente el documento 'app' dentro de la colección 'configuracion'
  /// usando estrictamente el campo 'telefono_jefe'.
  static Future<String> obtenerTelefonoJefe() async {
    try {
      final configDoc = await FirebaseFirestore.instance.collection('configuracion').doc('app').get();
      if (configDoc.exists && configDoc.data() != null) {
        final data = configDoc.data()!;
        final tel = data['telefono_jefe'];
        if (tel != null && tel.toString().trim().isNotEmpty) {
          return tel.toString().trim();
        }
      }
    } catch (e) {
      debugPrint('Error obteniendo teléfono de gerencia desde configuracion/app: $e');
    }
    return '';
  }

  /// Guarda el teléfono del jefe en Firestore con validación estricta de permisos
  static Future<bool> guardarTelefonoJefe({
    required String telefono,
    required String rolUsuario,
    required String codigoUsuario,
  }) async {
    // 🛡️ RESTRICCIÓN DE SEGURIDAD: Solo Admin o UID de Desarrollador autorizado
    if (!tienePermisoGerencial(rolUsuario: rolUsuario, codigoUsuario: codigoUsuario)) {
      debugPrint('⛔ BLOQUEO DE SEGURIDAD: Usuario "$codigoUsuario" con rol "$rolUsuario" intentó modificar el número gerencial sin permisos.');
      return false;
    }

    try {
      await FirebaseFirestore.instance.collection('configuracion').doc('app').set({
        'telefono_jefe': telefono.trim(),
        'telefono_jefe_modificado_por': '$codigoUsuario ($rolUsuario)',
        'telefono_jefe_fecha_modificacion': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return true;
    } catch (e) {
      debugPrint('Error guardando teléfono de gerencia en Firestore: $e');
      return false;
    }
  }

  /// Genera el texto del mensaje preformateado para WhatsApp
  static String generarMensajeWhatsApp({
    required String token,
    required String clienteNombre,
    required String clienteRif,
    required String clienteCodigo,
    required String vendedorNombre,
    required String vendedorCodigo,
    required double montoDeuda,
    required int mayorRetrasoDias,
    required int cantidadPedidosPendientes,
  }) {
    final urlAprobacion = '$urlBaseAprobacion?token=$token';
    final StringBuffer sb = StringBuffer();

    sb.writeln('🚨 *SOLICITUD DE AUTORIZACIÓN DE CRÉDITO POR EXCEPCIÓN*');
    sb.writeln('🏢 *SOE Cosméticos*');
    sb.writeln('');
    sb.writeln('El vendedor *${vendedorNombre.trim()}* (*$vendedorCodigo*) solicita autorización para procesar un nuevo pedido a un cliente con saldo pendiente.');
    sb.writeln('');
    sb.writeln('👤 *DATOS DEL CLIENTE:*');
    sb.writeln('• *Nombre / Razón Social:* $clienteNombre');
    sb.writeln('• *RIF / Cédula:* $clienteRif');
    sb.writeln('• *Código Cliente:* $clienteCodigo');
    sb.writeln('');
    sb.writeln('⚠️ *ESTADO DE LA DEUDA PENDIENTE:*');
    sb.writeln('• *Total Adeudado:* \$${montoDeuda.toStringAsFixed(2)}');
    sb.writeln('• *Facturas Pendientes:* $cantidadPedidosPendientes pedido(s)');
    sb.writeln('• *Mayor tiempo de mora:* $mayorRetrasoDias día(s) de vencimiento');
    sb.writeln('');
    sb.writeln('🔑 *TOKEN DE AUTORIZACIÓN:* *$token*');
    sb.writeln('');
    sb.writeln('📲 *PANEL WEB DE APROBACIÓN INMEDIATA (1 CLIC):*');
    sb.writeln('Pulse el siguiente enlace para ver el caso y aprobar o rechazar desde su navegador:');
    sb.writeln('👉 $urlAprobacion');
    sb.writeln('');
    sb.writeln('_(Al pulsar "Aprobar", el pedido se desbloqueará de inmediato en la SOE App del vendedor en tiempo real)_.');

    return sb.toString();
  }

  /// Envía la alerta de WhatsApp al jefe
  static Future<bool> enviarAlertaJefeWhatsApp({
    required BuildContext context,
    required String telefonoJefe,
    required String mensaje,
  }) async {
    String soloDigitos = telefonoJefe.replaceAll(RegExp(r'[^0-9]'), '');
    if (soloDigitos.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('⚠️ El número de WhatsApp de gerencia no está configurado. Solicite a un Administrador que lo configure.'),
          backgroundColor: Colors.red,
        ),
      );
      return false;
    }

    if (soloDigitos.startsWith('0') && soloDigitos.length == 11) {
      soloDigitos = '58${soloDigitos.substring(1)}';
    }

    final urlWa = 'https://wa.me/$soloDigitos?text=${Uri.encodeComponent(mensaje)}';
    final uri = Uri.parse(urlWa);

    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        return true;
      } else {
        final waScheme = Uri.parse('whatsapp://send?phone=$soloDigitos&text=${Uri.encodeComponent(mensaje)}');
        if (await canLaunchUrl(waScheme)) {
          await launchUrl(waScheme, mode: LaunchMode.externalApplication);
          return true;
        }
        if (context.mounted) {
          await Share.share(mensaje, subject: 'Autorización de Crédito SOE');
        }
        return false;
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al abrir WhatsApp: $e'), backgroundColor: Colors.red),
        );
      }
      return false;
    }
  }
}

// ============================================================================
// MODAL / PANTALLA: BLOQUEO POR DEUDA Y AUTORIZACIÓN GERENCIAL
// ============================================================================

class AutorizacionCreditoDialog extends StatefulWidget {
  final String clienteNombre;
  final String clienteRif;
  final String clienteCodigo;
  final String vendedorNombre;
  final String vendedorCodigo;
  final String rolUsuario;
  final double montoDeuda;
  final List<DocumentSnapshot> pedidosSinPagar;

  const AutorizacionCreditoDialog({
    super.key,
    required this.clienteNombre,
    required this.clienteRif,
    required this.clienteCodigo,
    required this.vendedorNombre,
    required this.vendedorCodigo,
    required this.rolUsuario,
    required this.montoDeuda,
    required this.pedidosSinPagar,
  });

  /// Método estático conveniente para mostrar el diálogo y esperar respuesta
  static Future<Map<String, dynamic>?> mostrar({
    required BuildContext context,
    required String clienteNombre,
    required String clienteRif,
    required String clienteCodigo,
    required String vendedorNombre,
    required String vendedorCodigo,
    required String rolUsuario,
    required double montoDeuda,
    required List<DocumentSnapshot> pedidosSinPagar,
  }) {
    return showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => AutorizacionCreditoDialog(
        clienteNombre: clienteNombre,
        clienteRif: clienteRif,
        clienteCodigo: clienteCodigo,
        vendedorNombre: vendedorNombre,
        vendedorCodigo: vendedorCodigo,
        rolUsuario: rolUsuario,
        montoDeuda: montoDeuda,
        pedidosSinPagar: pedidosSinPagar,
      ),
    );
  }

  @override
  State<AutorizacionCreditoDialog> createState() => _AutorizacionCreditoDialogState();
}

class _AutorizacionCreditoDialogState extends State<AutorizacionCreditoDialog> with SingleTickerProviderStateMixin {
  late String _token;
  late int _mayorRetrasoDias;
  String _telefonoJefeCargado = '';
  late TextEditingController _telefonoJefeCtrl;
  final TextEditingController _codigoManualCtrl = TextEditingController();

  StreamSubscription<DocumentSnapshot>? _solicitudSub;
  bool _creandoSolicitud = true;
  bool _solicitudRegistrada = false;
  String _estatusActual = 'PENDIENTE'; // PENDIENTE, APROBADO, RECHAZADO
  String? _mensajeResolucion;
  bool _guardarTelefono = true;
  bool _enviandoAlerta = false;

  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  /// Verifica si el usuario actual es Administrador o Desarrollador autorizado
  bool get esAdminODesarrollador =>
      ServicioAutorizacionCredito.tienePermisoGerencial(
        rolUsuario: widget.rolUsuario,
        codigoUsuario: widget.vendedorCodigo,
      );

  @override
  void initState() {
    super.initState();
    _token = ServicioAutorizacionCredito.generarTokenUnico();
    _telefonoJefeCtrl = TextEditingController();

    _calcularMayorRetraso();

    // Animación de pulso para el estado pendiente
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.95, end: 1.05).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _inicializarRegistroYEscucha();
  }

  @override
  void dispose() {
    _solicitudSub?.cancel();
    _pulseController.dispose();
    _telefonoJefeCtrl.dispose();
    _codigoManualCtrl.dispose();
    super.dispose();
  }

  void _calcularMayorRetraso() {
    int maxDias = 0;
    final hoy = DateTime.now();
    for (var doc in widget.pedidosSinPagar) {
      final data = doc.data() as Map<String, dynamic>;
      DateTime fecha = hoy;
      if (data['fecha'] is Timestamp) {
        fecha = (data['fecha'] as Timestamp).toDate();
      }
      final diff = hoy.difference(fecha).inDays;
      if (diff > maxDias) maxDias = diff;
    }
    _mayorRetrasoDias = maxDias;
  }

  Future<void> _inicializarRegistroYEscucha() async {
    // 1. Cargar teléfono guardado del jefe en Firestore
    final telGuardado = await ServicioAutorizacionCredito.obtenerTelefonoJefe();
    if (mounted) {
      setState(() {
        _telefonoJefeCargado = telGuardado;
        if (esAdminODesarrollador) {
          _telefonoJefeCtrl.text = telGuardado;
        }
      });
    }

    // 1.5 Verificar si ya existe una autorización aprobada y sin usar para este cliente
    try {
      final aprobadasPrevias = await FirebaseFirestore.instance
          .collection('solicitudes_autorizacion')
          .where('cliente_rif', isEqualTo: widget.clienteRif)
          .where('estatus', isEqualTo: 'APROBADO')
          .where('usado', isEqualTo: false)
          .limit(1)
          .get();

      if (aprobadasPrevias.docs.isNotEmpty && mounted) {
        final docAprobado = aprobadasPrevias.docs.first;
        final dataAprobado = docAprobado.data();
        setState(() {
          _token = docAprobado.id;
          _estatusActual = 'APROBADO';
          _mensajeResolucion = dataAprobado['nota_gerencial']?.toString();
          _creandoSolicitud = false;
          _solicitudRegistrada = true;
        });
        Future.delayed(const Duration(milliseconds: 900), () {
          if (mounted) {
            Navigator.pop(context, {
              'aprobado': true,
              'token': docAprobado.id,
              'nota': dataAprobado['nota_gerencial'],
            });
          }
        });
        return;
      }
    } catch (e) {
      debugPrint('Verificación previa de autorización omitida: $e');
    }

    // 2. Preparar resumen de pedidos pendientes
    final listaPedidosMap = widget.pedidosSinPagar.map((p) {
      final data = p.data() as Map<String, dynamic>;
      DateTime fecha = DateTime.now();
      if (data['fecha'] is Timestamp) fecha = (data['fecha'] as Timestamp).toDate();
      final dias = DateTime.now().difference(fecha).inDays;

      return {
        'id': p.id,
        'numero': data['numero_pedido']?.toString() ?? 'S/N',
        'monto': (data['total_pagar'] as num?)?.toDouble() ?? 0.0,
        'dias': dias < 0 ? 0 : dias,
        'fecha': Timestamp.fromDate(fecha),
      };
    }).toList();

    // 3. Registrar la solicitud en Firestore (colección 'solicitudes_autorizacion')
    try {
      await FirebaseFirestore.instance.collection('solicitudes_autorizacion').doc(_token).set({
        'token': _token,
        'cliente_nombre': widget.clienteNombre,
        'cliente_rif': widget.clienteRif,
        'cliente_codigo': widget.clienteCodigo,
        'vendedor_nombre': widget.vendedorNombre,
        'vendedor_codigo': widget.vendedorCodigo,
        'monto_deuda': widget.montoDeuda,
        'mayor_retraso_dias': _mayorRetrasoDias,
        'pedidos_pendientes': listaPedidosMap,
        'estatus': 'PENDIENTE',
        'fecha_solicitud': FieldValue.serverTimestamp(),
        'usado': false,
        'resuelto_por': null,
        'fecha_resolucion': null,
        'nota_gerencial': null,
      });

      if (mounted) {
        setState(() {
          _creandoSolicitud = false;
          _solicitudRegistrada = true;
        });
      }

      // 4. Iniciar escucha en tiempo real de la respuesta del jefe
      _solicitudSub = FirebaseFirestore.instance
          .collection('solicitudes_autorizacion')
          .doc(_token)
          .snapshots()
          .listen((snap) {
        if (!snap.exists || !mounted) return;

        final data = snap.data() as Map<String, dynamic>;
        final estatus = data['estatus']?.toString() ?? 'PENDIENTE';

        if (estatus != _estatusActual) {
          setState(() {
            _estatusActual = estatus;
            _mensajeResolucion = data['nota_gerencial']?.toString();
          });

          if (estatus == 'APROBADO') {
            HapticFeedback.heavyImpact();

            Future.delayed(const Duration(milliseconds: 1400), () {
              if (mounted) {
                Navigator.pop(context, {
                  'aprobado': true,
                  'token': _token,
                  'nota': data['nota_gerencial'],
                });
              }
            });
          } else if (estatus == 'RECHAZADO') {
            HapticFeedback.vibrate();
          }
        }
      });
    } catch (e) {
      debugPrint('Error registrando solicitud de autorización: $e');
      if (mounted) {
        setState(() => _creandoSolicitud = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al conectar solicitud: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _enviarAlertaWhatsApp() async {
    setState(() => _enviandoAlerta = true);

    String telJefe = _telefonoJefeCargado.trim();

    // Si es Administrador o Desarrollador y editó el campo, validar y guardar
    if (esAdminODesarrollador && _telefonoJefeCtrl.text.trim().isNotEmpty) {
      telJefe = _telefonoJefeCtrl.text.trim();
      if (_guardarTelefono) {
        await ServicioAutorizacionCredito.guardarTelefonoJefe(
          telefono: telJefe,
          rolUsuario: widget.rolUsuario,
          codigoUsuario: widget.vendedorCodigo,
        );
      }
    }

    if (telJefe.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('⚠️ El número de contacto de gerencia no está configurado. Contacte a un Administrador.'),
            backgroundColor: Colors.red,
            duration: Duration(seconds: 4),
          ),
        );
      }
      setState(() => _enviandoAlerta = false);
      return;
    }

    final mensaje = ServicioAutorizacionCredito.generarMensajeWhatsApp(
      token: _token,
      clienteNombre: widget.clienteNombre,
      clienteRif: widget.clienteRif,
      clienteCodigo: widget.clienteCodigo,
      vendedorNombre: widget.vendedorNombre,
      vendedorCodigo: widget.vendedorCodigo,
      montoDeuda: widget.montoDeuda,
      mayorRetrasoDias: _mayorRetrasoDias,
      cantidadPedidosPendientes: widget.pedidosSinPagar.length,
    );

    await ServicioAutorizacionCredito.enviarAlertaJefeWhatsApp(
      context: context,
      telefonoJefe: telJefe,
      mensaje: mensaje,
    );

    if (mounted) setState(() => _enviandoAlerta = false);
  }

  Future<void> _aprobarDirectamenteDesdeApp() async {
    try {
      await FirebaseFirestore.instance
          .collection('solicitudes_autorizacion')
          .doc(_token)
          .set({
        'estatus': 'APROBADO',
        'fecha_resolucion': FieldValue.serverTimestamp(),
        'resuelto_por': '${widget.vendedorNombre} (${widget.rolUsuario})',
      }, SetOptions(merge: true));

      if (!mounted) return;
      Navigator.pop(context, {
        'aprobado': true,
        'token': _token,
        'nota': 'Aprobación directa en App',
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al aprobar directamente: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _verificarAprobacionSinCodigo() async {
    try {
      final docActual = await FirebaseFirestore.instance
          .collection('solicitudes_autorizacion')
          .doc(_token)
          .get();

      if (docActual.exists && docActual.data()?['estatus'] == 'APROBADO') {
        if (!mounted) return;
        Navigator.pop(context, {
          'aprobado': true,
          'token': _token,
          'nota': docActual.data()?['nota_gerencial'],
        });
        return;
      }

      final aprobadasCliente = await FirebaseFirestore.instance
          .collection('solicitudes_autorizacion')
          .where('cliente_rif', isEqualTo: widget.clienteRif)
          .where('estatus', isEqualTo: 'APROBADO')
          .where('usado', isEqualTo: false)
          .limit(1)
          .get();

      if (aprobadasCliente.docs.isNotEmpty && mounted) {
        final doc = aprobadasCliente.docs.first;
        Navigator.pop(context, {
          'aprobado': true,
          'token': doc.id,
          'nota': doc.data()['nota_gerencial'],
        });
        return;
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Aún no aparece aprobada por gerencia. Se liberará automáticamente en cuanto la apruebe.'),
            backgroundColor: Colors.orange,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al verificar aprobación: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _validarTokenManual() async {
    final tokenIngresado = _codigoManualCtrl.text.trim().toUpperCase();
    if (tokenIngresado.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Por favor ingresa el código de autorización')),
      );
      return;
    }

    try {
      final docSnap = await FirebaseFirestore.instance
          .collection('solicitudes_autorizacion')
          .doc(tokenIngresado)
          .get();

      if (!mounted) return;

      if (!docSnap.exists) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('❌ Código no válido o no encontrado'), backgroundColor: Colors.red),
        );
        return;
      }

      final data = docSnap.data()!;
      if (data['usado'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('⚠️ Este token ya fue utilizado en otro pedido'), backgroundColor: Colors.red),
        );
        return;
      }

      if (data['estatus'] == 'APROBADO') {
        Navigator.pop(context, {
          'aprobado': true,
          'token': tokenIngresado,
          'nota': data['nota_gerencial'],
        });
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('El token $tokenIngresado aún se encuentra en estatus: ${data['estatus']}'),
            backgroundColor: Colors.orange,
          ),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error validando token: $e'), backgroundColor: Colors.red),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        top: 20,
        left: 20,
        right: 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Cabecera de Alerta
            Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: Colors.red.shade100,
                  child: const Icon(Icons.lock_clock, color: Colors.red, size: 28),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Cliente con Saldo Pendiente',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: Colors.red,
                        ),
                      ),
                      Text(
                        'Requiere autorización gerencial para despachar',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context, {'aprobado': false}),
                ),
              ],
            ),
            const Divider(height: 24),

            // Tarjeta de Resumen del Caso y Deuda
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.red.shade200),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          widget.clienteNombre,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                      ),
                      Text(
                        '\$${widget.montoDeuda.toStringAsFixed(2)}',
                        style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: Colors.red.shade900),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'RIF: ${widget.clienteRif} | Código: ${widget.clienteCodigo}',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: Colors.red.shade300),
                        ),
                        child: Text(
                          '⚠️ Mayor retraso: $_mayorRetrasoDias días',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.red.shade800),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${widget.pedidosSinPagar.length} factura(s) por liquidar',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Token Generado y Estatus en Tiempo Real
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _estatusActual == 'APROBADO'
                    ? Colors.green.shade50
                    : (_estatusActual == 'RECHAZADO' ? Colors.red.shade50 : Colors.amber.shade50),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _estatusActual == 'APROBADO'
                      ? Colors.green.shade400
                      : (_estatusActual == 'RECHAZADO' ? Colors.red.shade400 : Colors.amber.shade400),
                ),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'TOKEN TEMPORAL:',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey),
                      ),
                      InkWell(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: _token));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Token copiado al portapapeles'), duration: Duration(seconds: 1)),
                          );
                        },
                        child: Row(
                          children: [
                            Text(
                              _token,
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, letterSpacing: 1),
                            ),
                            const SizedBox(width: 6),
                            const Icon(Icons.copy, size: 16, color: Colors.pink),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 16),

                  // Indicador de Estado en Vivo
                  if (_estatusActual == 'PENDIENTE') ...[
                    ScaleTransition(
                      scale: _pulseAnimation,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.amber.shade900),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'ESPERANDO RESPUESTA DE GERENCIA EN VIVO...',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Colors.amber.shade900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else if (_estatusActual == 'APROBADO') ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.check_circle, color: Colors.green, size: 22),
                        const SizedBox(width: 8),
                        const Text(
                          '¡VENTA AUTORIZADA POR GERENCIA!',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.green),
                        ),
                      ],
                    ),
                    if (_mensajeResolucion != null && _mensajeResolucion!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4.0),
                        child: Text(
                          'Nota: $_mensajeResolucion',
                          style: const TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: Colors.black87),
                        ),
                      ),
                  ] else if (_estatusActual == 'RECHAZADO') ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.cancel, color: Colors.red, size: 22),
                        const SizedBox(width: 8),
                        const Text(
                          'SOLICITUD RECHAZADA POR GERENCIA',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.red),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),

            // SECCIÓN DE CONFIGURACIÓN DEL NÚMERO GERENCIAL
            // 🛡️ REGLA: Oculta por completo para usuarios con rol de vendedor o cliente
            if (_estatusActual == 'PENDIENTE') ...[
              if (esAdminODesarrollador) ...[
                // Interfaz exclusiva para Administradores y Desarrollador
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.purple.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.purple.shade200),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.admin_panel_settings, color: Colors.purple.shade800, size: 18),
                          const SizedBox(width: 6),
                          Text(
                            'Configuración Gerencial (${widget.vendedorCodigo})',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.purple.shade900),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _telefonoJefeCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: InputDecoration(
                          labelText: 'Número de WhatsApp de Gerencia',
                          hintText: 'Ej: 04141234567 o 584141234567',
                          prefixIcon: const Icon(Icons.phone_android, color: Colors.green),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                          isDense: true,
                        ),
                      ),
                      CheckboxListTile(
                        value: _guardarTelefono,
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Actualizar este número gerencial en Firestore', style: TextStyle(fontSize: 11)),
                        onChanged: (val) => setState(() => _guardarTelefono = val ?? true),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ] else ...[
                // Interfaz Segura para Vendedores y Clientes:
                // El campo de edición y guardado está completamente oculto
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.green.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.green.shade200),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.shield, color: Colors.green, size: 20),
                      SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Canal Gerencial Oficial Verificado',
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Colors.green),
                            ),
                            Text(
                              'La solicitud será remitida directamente al canal de autorización oficial',
                              style: TextStyle(fontSize: 11, color: Colors.black87),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // Botón Principal: Enviar Alerta WhatsApp
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF25D366),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 50),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  elevation: 2,
                ),
                icon: _enviandoAlerta
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : const Icon(Icons.chat_bubble_outline),
                label: const Text(
                  'ENVIAR SOLICITUD AL JEFE POR WHATSAPP',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                onPressed: _enviandoAlerta ? null : _enviarAlertaWhatsApp,
              ),
              const SizedBox(height: 10),

              if (esAdminODesarrollador)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green.shade700,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.verified_user),
                  label: const Text(
                    'APROBAR Y LIBERAR PEDIDO AHORA',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  onPressed: _aprobarDirectamenteDesdeApp,
                )
              else
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.green.shade800,
                    side: BorderSide(color: Colors.green.shade700, width: 1.3),
                    minimumSize: const Size(double.infinity, 46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.refresh),
                  label: const Text(
                    'YA FUE APROBADO (LIBERAR PEDIDO)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                  ),
                  onPressed: _verificarAprobacionSinCodigo,
                ),
              const SizedBox(height: 12),

              // Opción Alternativa: Ingresar Token Dictado Manualmente
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text(
                  '¿El jefe le dictó un código por llamada o mensaje?',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.blueGrey),
                ),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10.0),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _codigoManualCtrl,
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(
                              labelText: 'Código / Token',
                              hintText: 'EXP-XXXXXX',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(backgroundColor: Colors.blue.shade800),
                          onPressed: _validarTokenManual,
                          child: const Text('Validar', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],

            const SizedBox(height: 12),
            // Botón Cancelar Flujo
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 42),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () => Navigator.pop(context, {'aprobado': false}),
              child: const Text('CANCELAR Y REGRESAR', style: TextStyle(color: Colors.grey, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }
}

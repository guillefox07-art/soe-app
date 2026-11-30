import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'file_download_helper.dart';
import 'productos.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'cotejo_pago_dialog.dart';
import 'novedades_helper.dart';
import 'cobranza_screen.dart';
import 'autorizacion_credito_dialog.dart';
import 'app_theme.dart';
import 'splash_video_screen.dart';
import 'estadisticas_pedidos_screen.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:ota_update/ota_update.dart';

// Versión local de la aplicación
const String kAppVersion = "1.5.8";

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: const FirebaseOptions(
      apiKey: "AIzaSyCzUZ7YBAUMgG-iuMhXqzoqyfKEJi-iC9M",
      appId: "1:822787207011:android:403933ab204bb6c5bcad56",
      messagingSenderId: "822787207011",
      projectId: "soe-cosmeticos",
    ),
  );
  runApp(const SoeApp());
}

// ==========================================
// ALMACENAMIENTO SEGURO (ANDROID KEYSTORE AES-256)
// ==========================================
const _storage = FlutterSecureStorage();

Future<void> guardarCredencialesSeguras({
  required String usuario,
  required String clave,
  required String nombre,
  required String rol,
  required bool recordar,
}) async {
  if (recordar) {
    await _storage.write(key: 'soe_usuario', value: usuario);
    await _storage.write(key: 'soe_clave', value: clave);
    await _storage.write(key: 'soe_nombre', value: nombre);
    await _storage.write(key: 'soe_rol', value: rol);
    await _storage.write(key: 'soe_recordar', value: 'true');
  } else {
    await _storage.deleteAll();
  }
}

Future<Map<String, String?>> leerCredencialesSeguras() async {
  final usuario = await _storage.read(key: 'soe_usuario');
  final clave = await _storage.read(key: 'soe_clave');
  final nombre = await _storage.read(key: 'soe_nombre');
  final rol = await _storage.read(key: 'soe_rol');
  final recordar = await _storage.read(key: 'soe_recordar');
  return {
    'usuario': usuario,
    'clave': clave,
    'nombre': nombre,
    'rol': rol,
    'recordar': recordar,
  };
}

void confirmarSalidaApp(BuildContext context) {
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Salir de la app'),
      content: const Text('¿Estás seguro de que deseas cerrar la aplicación?'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: Colors.pink),
          onPressed: () {
            Navigator.pop(ctx);
            SystemNavigator.pop();
          },
          child: const Text('Salir', style: TextStyle(color: Colors.white)),
        ),
      ],
    ),
  );
}

// Comparador semántico de versiones
bool esVersionMenor(String versionActual, String versionRequerida) {
  try {
    List<int> parseV(String v) => v.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    List<int> act = parseV(versionActual);
    List<int> req = parseV(versionRequerida);
    int maxLen = act.length > req.length ? act.length : req.length;
    for (int i = 0; i < maxLen; i++) {
      int a = i < act.length ? act[i] : 0;
      int r = i < req.length ? req[i] : 0;
      if (a < r) return true;
      if (a > r) return false;
    }
    return false;
  } catch (_) {
    return false;
  }
}

// Formateador estándar de fecha y hora
String formatearFechaHora(dynamic timestamp) {
  if (timestamp == null) return "Sin fecha";
  DateTime fecha;
  if (timestamp is Timestamp) {
    fecha = timestamp.toDate();
  } else if (timestamp is DateTime) {
    fecha = timestamp;
  } else {
    return "Sin fecha";
  }
  int hora = fecha.hour;
  String periodo = hora >= 12 ? 'PM' : 'AM';
  int hora12 = hora > 12 ? hora - 12 : (hora == 0 ? 12 : hora);
  String d = fecha.day.toString().padLeft(2, '0');
  String m = fecha.month.toString().padLeft(2, '0');
  String y = fecha.year.toString();
  String min = fecha.minute.toString().padLeft(2, '0');
  return "$d/$m/$y ${hora12.toString().padLeft(2, '0')}:$min $periodo";
}

// Correlativos atómicos en Firestore
Future<int> _obtenerSiguienteNumeroPedido() async {
  final docRef = FirebaseFirestore.instance.collection('contadores').doc('pedidos');
  return await FirebaseFirestore.instance.runTransaction((transaction) async {
    final snapshot = await transaction.get(docRef);
    int siguiente = 1;
    if (snapshot.exists && snapshot.data() != null && snapshot.data()!['correlativo'] != null) {
      siguiente = (snapshot.data()!['correlativo'] as num).toInt() + 1;
    }
    transaction.set(docRef, {'correlativo': siguiente}, SetOptions(merge: true));
    return siguiente;
  });
}

Future<String> _generarCodigoCliente() async {
  final docRef = FirebaseFirestore.instance.collection('contadores').doc('clientes');
  int siguiente = await FirebaseFirestore.instance.runTransaction((transaction) async {
    final snapshot = await transaction.get(docRef);
    int valor = 1;
    if (snapshot.exists && snapshot.data() != null && snapshot.data()!['correlativo'] != null) {
      valor = (snapshot.data()!['correlativo'] as num).toInt() + 1;
    }
    transaction.set(docRef, {'correlativo': valor}, SetOptions(merge: true));
    return valor;
  });
  return "CLSOE-${siguiente.toString().padLeft(3, '0')}";
}

bool esUsuarioAdministracionCotejo({
  required String rolUsuario,
  required String codigoUsuario,
  required String nombreUsuario,
}) {
  final rol = rolUsuario.trim().toLowerCase();
  final cod = codigoUsuario.trim().toLowerCase();
  final nom = nombreUsuario.trim().toLowerCase();
  return cod == 'administracion' ||
      cod == 'administración' ||
      nom == 'administracion' ||
      nom == 'administración' ||
      rol == 'admin' ||
      rol == 'administrador' ||
      rol == 'administracion' ||
      rol == 'administración';
}

bool esPedidoCancelado(dynamic estatus) {
  final st = estatus?.toString().trim().toLowerCase() ?? '';
  return st == 'cancelado' || st == 'anulado';
}

Future<void> _compartirArchivoBytes({
  required Uint8List bytes,
  required String nombreArchivo,
  required String mimeType,
  required String texto,
  String? asunto,
}) async {
  await descargarOCompartirArchivoBytes(
    bytes: bytes,
    nombreArchivo: nombreArchivo,
    mimeType: mimeType,
    texto: texto,
    asunto: asunto,
  );
}

// ==========================================
// REPORTES EXCEL
// ==========================================
Future<void> exportarReporteExcel({
  required BuildContext context,
  String? filtroVendedorCodigo,
  String? filtroClienteRif,
  String tituloReporte = "Ventas_Globales",
}) async {
  try {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Generando reporte Excel completo...')),
    );

    Query query = FirebaseFirestore.instance.collection('pedidos');
    if (filtroVendedorCodigo != null && filtroVendedorCodigo.isNotEmpty) {
      query = query.where('vendedor_codigo', isEqualTo: filtroVendedorCodigo);
    }
    if (filtroClienteRif != null && filtroClienteRif.isNotEmpty) {
      query = query.where('cliente_rif', isEqualTo: filtroClienteRif);
    }

    QuerySnapshot snapshot = await query.get();

    if (snapshot.docs.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No hay ventas registradas con este criterio')),
        );
      }
      return;
    }

    List<QueryDocumentSnapshot> docs = snapshot.docs.toList();
    docs.sort((a, b) {
      final dataA = a.data() as Map<String, dynamic>;
      final dataB = b.data() as Map<String, dynamic>;
      Timestamp? tA = dataA['fecha'] as Timestamp?;
      Timestamp? tB = dataB['fecha'] as Timestamp?;
      if (tA == null && tB == null) return 0;
      if (tA == null) return 1;
      if (tB == null) return -1;
      return tB.compareTo(tA);
    });

    var excel = Excel.createExcel();
    Sheet sheet = excel['Ventas'];
    excel.setDefaultSheet('Ventas');

    sheet.appendRow([
      TextCellValue('N° PEDIDO'),
      TextCellValue('FECHA'),
      TextCellValue('ESTATUS'),
      TextCellValue('CÓD. CLIENTE'),
      TextCellValue('RIF / CÉDULA'),
      TextCellValue('CLIENTE'),
      TextCellValue('DIRECCIÓN'),
      TextCellValue('OBSERVACIONES'),
      TextCellValue('CÓD. VENDEDOR'),
      TextCellValue('VENDEDOR'),
      TextCellValue('PRODUCTOS'),
      TextCellValue('TOTAL UNIDADES'),
      TextCellValue('CAJAS SOE'),
      TextCellValue('BULTOS KABELLITOS'),
      TextCellValue('TOTAL (\$)'),
    ]);

    for (var doc in docs) {
      Map<String, dynamic> data = doc.data() as Map<String, dynamic>;
      String fechaVenta = formatearFechaHora(data['fecha']);

      List<dynamic> productosLista = (data['productos'] as List<dynamic>?) ?? [];
      String productosTexto = productosLista
          .map((p) => "${p['nombre_despacho'] ?? p['nombre']} (x${p['cantidad']})")
          .join(" | ");

      sheet.appendRow([
        TextCellValue(data['numero_pedido']?.toString() ?? '#0000'),
        TextCellValue(fechaVenta),
        TextCellValue(data['estatus']?.toString() ?? 'Procesado'),
        TextCellValue(data['codigo_cliente']?.toString() ?? 'S/C'),
        TextCellValue(data['cliente_rif']?.toString() ?? 'N/A'),
        TextCellValue(data['cliente']?.toString() ?? 'N/A'),
        TextCellValue(data['direccion']?.toString() ?? 'N/A'),
        TextCellValue(data['observaciones']?.toString() ?? ''),
        TextCellValue(data['vendedor_codigo']?.toString() ?? 'N/A'),
        TextCellValue(data['vendedor']?.toString() ?? 'N/A'),
        TextCellValue(productosTexto),
        TextCellValue(data['total_unidades']?.toString() ?? data['total_barras']?.toString() ?? '0'),
        TextCellValue(data['total_cajas_soe']?.toString() ?? data['total_cajas']?.toString() ?? '0'),
        TextCellValue(data['total_bultos_kabellitos']?.toString() ?? '0'),
        TextCellValue(data['total_pagar']?.toString() ?? '0'),
      ]);
    }

    var fileBytes = excel.save();
    if (fileBytes != null) {
      await _compartirArchivoBytes(
        bytes: Uint8List.fromList(fileBytes),
        nombreArchivo: 'Reporte_$tituloReporte.xlsx',
        mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        texto: 'Reporte de ventas SOE: $tituloReporte',
        asunto: 'Reporte de ventas SOE: $tituloReporte',
      );
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error al generar Excel: $e'), backgroundColor: Colors.red),
      );
    }
  }
}

Future<void> exportarRankingProductos(BuildContext context) async {
  try {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Analizando top de productos...')),
    );

    final snapshot = await FirebaseFirestore.instance.collection('pedidos').get();
    if (snapshot.docs.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No hay pedidos registrados')),
        );
      }
      return;
    }

    Map<String, int> unidadesPorProducto = {};
    Map<String, double> facturacionPorProducto = {};

    for (var doc in snapshot.docs) {
      final data = doc.data();
      if (esPedidoCancelado(data['estatus'])) continue;
      final productos = (data['productos'] as List<dynamic>?) ?? [];
      for (var p in productos) {
        String nombre = p['nombre_despacho']?.toString() ?? p['nombre']?.toString() ?? 'Desconocido';
        int cantidad = (p['cantidad'] as num?)?.toInt() ?? 0;
        double subtotal = (p['subtotal'] as num?)?.toDouble() ?? 0.0;

        unidadesPorProducto[nombre] = (unidadesPorProducto[nombre] ?? 0) + cantidad;
        facturacionPorProducto[nombre] = (facturacionPorProducto[nombre] ?? 0.0) + subtotal;
      }
    }

    var ranking = unidadesPorProducto.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    var excel = Excel.createExcel();
    Sheet sheet = excel['Top_Productos'];
    excel.setDefaultSheet('Top_Productos');

    sheet.appendRow([
      TextCellValue('POSICIÓN'),
      TextCellValue('PRODUCTO'),
      TextCellValue('UNIDADES VENDIDAS'),
      TextCellValue('TOTAL FACTURADO (\$)'),
    ]);

    int pos = 1;
    for (var item in ranking) {
      double total$ = facturacionPorProducto[item.key] ?? 0.0;
      sheet.appendRow([
        TextCellValue('#$pos'),
        TextCellValue(item.key),
        TextCellValue(item.value.toString()),
        TextCellValue(total$.toStringAsFixed(2)),
      ]);
      pos++;
    }

    var fileBytes = excel.save();
    if (fileBytes != null) {
      await _compartirArchivoBytes(
        bytes: Uint8List.fromList(fileBytes),
        nombreArchivo: 'Top_Productos_SOE.xlsx',
        mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        texto: 'Top de Productos - SOE Cosméticos',
        asunto: 'Top de Productos - SOE Cosméticos',
      );
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error al generar Top: $e'), backgroundColor: Colors.red),
      );
    }
  }
}

Future<void> exportarRankingVendedores(BuildContext context) async {
  try {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Consolidando ventas por vendedor...')),
    );

    final snapshot = await FirebaseFirestore.instance.collection('pedidos').get();
    if (snapshot.docs.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No hay pedidos registrados')),
        );
      }
      return;
    }

    Map<String, Map<String, dynamic>> metricasVendedor = {};

    for (var doc in snapshot.docs) {
      final data = doc.data();
      if (esPedidoCancelado(data['estatus'])) continue;
      String codigo = data['vendedor_codigo']?.toString() ?? 'Sin_codigo';
      String nombre = data['vendedor']?.toString() ?? 'Sin_nombre';
      double totalPagar = (data['total_pagar'] as num?)?.toDouble() ?? 0.0;
      int unidades = (data['total_unidades'] ?? data['total_barras'] as num?)?.toInt() ?? 0;
      int cajas = (data['total_cajas'] as num?)?.toInt() ?? 0;

      if (!metricasVendedor.containsKey(codigo)) {
        metricasVendedor[codigo] = {
          'nombre': nombre,
          'total_dinero': 0.0,
          'total_pedidos': 0,
          'total_unidades': 0,
          'total_cajas': 0,
        };
      }

      metricasVendedor[codigo]!['total_dinero'] += totalPagar;
      metricasVendedor[codigo]!['total_pedidos'] += 1;
      metricasVendedor[codigo]!['total_unidades'] += unidades;
      metricasVendedor[codigo]!['total_cajas'] += cajas;
    }

    var ranking = metricasVendedor.entries.toList()
      ..sort((a, b) => (b.value['total_dinero'] as double).compareTo(a.value['total_dinero'] as double));

    var excel = Excel.createExcel();
    Sheet sheet = excel['Top_Vendedores'];
    excel.setDefaultSheet('Top_Vendedores');

    sheet.appendRow([
      TextCellValue('POSICIÓN'),
      TextCellValue('VENDEDOR'),
      TextCellValue('CÓDIGO'),
      TextCellValue('TOTAL FACTURADO (\$)'),
      TextCellValue('N° PEDIDOS'),
      TextCellValue('TOTAL CAJAS / BULTOS'),
      TextCellValue('TOTAL UNIDADES'),
    ]);

    int pos = 1;
    for (var item in ranking) {
      final v = item.value;
      sheet.appendRow([
        TextCellValue('#$pos'),
        TextCellValue(v['nombre'].toString()),
        TextCellValue(item.key),
        TextCellValue((v['total_dinero'] as double).toStringAsFixed(2)),
        TextCellValue(v['total_pedidos'].toString()),
        TextCellValue(v['total_cajas'].toString()),
        TextCellValue(v['total_unidades'].toString()),
      ]);
      pos++;
    }

    var fileBytes = excel.save();
    if (fileBytes != null) {
      await _compartirArchivoBytes(
        bytes: Uint8List.fromList(fileBytes),
        nombreArchivo: 'Top_Vendedores_SOE.xlsx',
        mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        texto: 'Top de Vendedores - SOE Cosméticos',
        asunto: 'Top de Vendedores - SOE Cosméticos',
      );
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error al generar Top: $e'), backgroundColor: Colors.red),
      );
    }
  }
}

class SoeApp extends StatelessWidget {
  const SoeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SOE Cosméticos',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: const SplashVideoScreen(nextScreen: LoginScreen()),
    );
  }
}

// ==========================================
// PANTALLA 0: LOGIN CON CONTROL DE ACTUALIZACIÓN OTA
// ==========================================
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _usuarioCtrl = TextEditingController();
  final _claveCtrl = TextEditingController();
  bool _ocultarClave = true;
  bool _recordarSesion = true;
  bool _cargando = false;
  bool _iniciando = true;
  bool _bloqueadoRemoto = false;
  String _mensajeBloqueo = "";
  String _urlDescarga = "";
  bool _descargandoActualizacion = false;
  String _progresoDescarga = "0";

  @override
  void initState() {
    super.initState();
    _verificarControlRemotoYCredenciales();
  }

  Future<void> _verificarControlRemotoYCredenciales() async {
    try {
      final configDoc = await FirebaseFirestore.instance.collection('configuracion').doc('app').get();
      if (configDoc.exists && configDoc.data() != null) {
        final data = configDoc.data()!;
        String versionMinima = (data['version_minima'] ?? data['version minima'] ?? '1.5.3').toString();
        dynamic bloqueoVal = data['bloqueo_general'] ?? data['bloqueo general'];
        bool bloqueoGeneral = bloqueoVal == true;
        String urlDescarga = (data['url_descarga'] ?? data['url descarga'] ?? '').toString();

        String mensaje = (data['mensaje_bloqueo'] ?? data['mensaje bloqueo'] ?? (bloqueoVal is String ? bloqueoVal : null) ??
            'Actualización obligatoria disponible. Por favor instala la nueva versión para continuar.').toString();

        if (bloqueoGeneral || esVersionMenor(kAppVersion, versionMinima)) {
          if (mounted) {
            setState(() {
              _bloqueadoRemoto = true;
              _mensajeBloqueo = mensaje;
              _urlDescarga = urlDescarga;
              _iniciando = false;
            });
            return;
          }
        }
      }
    } catch (e) {
      debugPrint("Verificación remota omitida: $e");
    }

    try {
      final credenciales = await leerCredencialesSeguras();
      if (mounted) {
        setState(() {
          if (credenciales['recordar'] == 'true') {
            _usuarioCtrl.text = credenciales['usuario'] ?? '';
            _claveCtrl.text = credenciales['clave'] ?? '';
            _recordarSesion = true;
          }
          _iniciando = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _iniciando = false);
    }
  }

  Future<void> _iniciarActualizacionOta() async {
    if (_urlDescarga.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No hay enlace de descarga configurado en el servidor.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() {
      _descargandoActualizacion = true;
      _progresoDescarga = "0";
    });

    try {
      OtaUpdate()
          .execute(_urlDescarga, destinationFilename: 'soe_app_update.apk')
          .listen(
        (OtaEvent event) {
          if (!mounted) return;
          setState(() {
            switch (event.status) {
              case OtaStatus.DOWNLOADING:
                _progresoDescarga = event.value ?? "0";
                break;
              case OtaStatus.INSTALLING:
                _descargandoActualizacion = false;
                break;
              case OtaStatus.ALREADY_RUNNING_ERROR:
                _descargandoActualizacion = false;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Descarga ya en progreso')),
                );
                break;
              case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
                _descargandoActualizacion = false;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Permiso denegado para instalar aplicaciones')),
                );
                break;
              default:
                _descargandoActualizacion = false;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Error al descargar actualización (${event.status})')),
                );
                break;
            }
          });
        },
        onError: (error) {
          if (mounted) {
            setState(() => _descargandoActualizacion = false);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Error en la descarga: $error')),
            );
          }
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() => _descargandoActualizacion = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Fallo al iniciar descarga: $e')),
        );
      }
    }
  }

  Future<void> _iniciarSesion() async {
    String usuarioInput = _usuarioCtrl.text.trim();
    String claveInput = _claveCtrl.text.trim();

    if (usuarioInput.isEmpty || claveInput.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ingresa usuario y contraseña')),
      );
      return;
    }

    setState(() => _cargando = true);

    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('usuarios')
          .where('usuario', isEqualTo: usuarioInput)
          .where('clave', isEqualTo: claveInput)
          .limit(1)
          .get();

      if (!mounted) return;

      if (snapshot.docs.isNotEmpty) {
        final userData = snapshot.docs.first.data();
        String nombreVendedor = userData['nombre']?.toString() ?? usuarioInput;
        String codigoVendedor = userData['usuario']?.toString() ?? usuarioInput;
        String rol = userData['rol']?.toString().toLowerCase() ?? 'vendedor';

        await guardarCredencialesSeguras(
          usuario: codigoVendedor,
          clave: claveInput,
          nombre: nombreVendedor,
          rol: rol,
          recordar: _recordarSesion,
        );

        if (!mounted) return;

        bool terminosAceptados = userData['terminos_aceptados'] == true;

        if (!terminosAceptados) {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (context) => TerminosCondicionesScreen(
                docIdUsuario: snapshot.docs.first.id,
                nombreUsuario: nombreVendedor,
                codigoUsuario: codigoVendedor,
                rolUsuario: rol,
              ),
            ),
          );
          return;
        }

        if (rol == 'desarrollador' ||
            esUsuarioAdministracionCotejo(
              rolUsuario: rol,
              codigoUsuario: codigoVendedor,
              nombreUsuario: nombreVendedor,
            )) {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (context) => AdminDashboardScreen(
                nombreUsuario: nombreVendedor,
                codigoUsuario: codigoVendedor,
                rolUsuario: rol,
              ),
            ),
          );
        } else {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (context) => FormularioScreen(
                nombreUsuario: nombreVendedor,
                codigoUsuario: codigoVendedor,
                rolUsuario: rol,
              ),
            ),
          );
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Usuario o contraseña incorrectos'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error de conexión: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_iniciando) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: Colors.pink)),
      );
    }

    if (_bloqueadoRemoto) {
      double progresoNum = (double.tryParse(_progresoDescarga) ?? 0) / 100.0;

      return Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(32.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.system_security_update_rounded, size: 85, color: Colors.pink),
                const SizedBox(height: 20),
                const Text(
                  'ACTUALIZACIÓN DISPONIBLE',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.black87),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 15),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.pink.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.pink.shade200),
                  ),
                  child: Text(
                    _mensajeBloqueo,
                    style: const TextStyle(fontSize: 14, color: Colors.black87, height: 1.4),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 25),
                Text(
                  'Versión instalada: v$kAppVersion',
                  style: const TextStyle(fontSize: 12, color: Colors.grey, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 30),

                if (_descargandoActualizacion) ...[
                  LinearProgressIndicator(
                    value: progresoNum > 0 ? progresoNum : null,
                    color: Colors.pink,
                    backgroundColor: Colors.pink.shade100,
                    minHeight: 8,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Descargando: $_progresoDescarga%',
                    style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.pink),
                  ),
                ] else if (_urlDescarga.isNotEmpty) ...[
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green.shade700,
                      minimumSize: const Size(double.infinity, 52),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.download, color: Colors.white),
                    label: const Text(
                      'ACTUALIZAR AHORA',
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    onPressed: _iniciarActualizacionOta,
                  ),
                ],

                const SizedBox(height: 15),
                OutlinedButton.icon(
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 45),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(Icons.power_settings_new, color: Colors.grey),
                  label: const Text('SALIR', style: TextStyle(color: Colors.grey, fontWeight: FontWeight.bold)),
                  onPressed: () => SystemNavigator.pop(),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Salir de la app',
            icon: const Icon(Icons.power_settings_new, color: Colors.pink),
            onPressed: () => confirmarSalidaApp(context),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: IntrinsicHeight(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28.0, vertical: 10.0),
                    child: Column(
                      children: [
                        const Spacer(),
                        Image.asset(
                          'assets/images/logo_completo.jpg',
                          height: 100,
                          fit: BoxFit.contain,
                          errorBuilder: (context, error, stackTrace) => const Icon(
                            Icons.spa,
                            size: 80,
                            color: Colors.pink,
                          ),
                        ),
                        const SizedBox(height: 30),

                        TextField(
                          controller: _usuarioCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Código / Usuario',
                            prefixIcon: Icon(Icons.person_outline, color: Colors.pink),
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _claveCtrl,
                          obscureText: _ocultarClave,
                          decoration: InputDecoration(
                            labelText: 'Contraseña',
                            prefixIcon: const Icon(Icons.lock_outline, color: Colors.pink),
                            suffixIcon: IconButton(
                              icon: Icon(_ocultarClave ? Icons.visibility_off : Icons.visibility),
                              onPressed: () => setState(() => _ocultarClave = !_ocultarClave),
                            ),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 8),

                        Row(
                          children: [
                            Checkbox(
                              value: _recordarSesion,
                              activeColor: Colors.pink,
                              onChanged: (val) {
                                setState(() => _recordarSesion = val ?? true);
                              },
                            ),
                            const Text(
                              'Recordar en este teléfono',
                              style: TextStyle(fontSize: 14, color: Colors.black87),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.pink,
                            minimumSize: const Size(double.infinity, 50),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          onPressed: _cargando ? null : _iniciarSesion,
                          child: _cargando
                              ? const CircularProgressIndicator(color: Colors.white)
                              : const Text(
                                  'INGRESAR',
                                  style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                                ),
                        ),

                        const Spacer(),
                        const Text(
                          'Desarrollado por Guillefox',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'v$kAppVersion',
                          style: const TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 10),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

// ==========================================
// PANTALLA: TÉRMINOS LEGALES Y CONFIDENCIALIDAD
// ==========================================
class TerminosCondicionesScreen extends StatefulWidget {
  final String docIdUsuario, nombreUsuario, codigoUsuario, rolUsuario;

  const TerminosCondicionesScreen({
    super.key,
    required this.docIdUsuario,
    required this.nombreUsuario,
    required this.codigoUsuario,
    required this.rolUsuario,
  });

  @override
  State<TerminosCondicionesScreen> createState() => _TerminosCondicionesScreenState();
}

class _TerminosCondicionesScreenState extends State<TerminosCondicionesScreen> {
  bool _aceptoTerminos = false;
  bool _procesando = false;

  Future<void> _confirmarAceptacion() async {
    if (!_aceptoTerminos) return;

    setState(() => _procesando = true);

    try {
      await FirebaseFirestore.instance.collection('usuarios').doc(widget.docIdUsuario).update({
        'terminos_aceptados': true,
        'version_terminos': 'v1.0',
        'fecha_aceptacion_terminos': FieldValue.serverTimestamp(),
      });

      await FirebaseFirestore.instance.collection('auditoria_legal').add({
        'evento': 'ACEPTACION_CONTRATO_CONFIDENCIALIDAD',
        'usuario_codigo': widget.codigoUsuario,
        'usuario_nombre': widget.nombreUsuario,
        'rol': widget.rolUsuario,
        'version_contrato': 'v1.0',
        'fecha': FieldValue.serverTimestamp(),
      });

      if (!mounted) return;

      if (widget.rolUsuario == 'desarrollador' ||
          esUsuarioAdministracionCotejo(
            rolUsuario: widget.rolUsuario,
            codigoUsuario: widget.codigoUsuario,
            nombreUsuario: widget.nombreUsuario,
          )) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => AdminDashboardScreen(
              nombreUsuario: widget.nombreUsuario,
              codigoUsuario: widget.codigoUsuario,
              rolUsuario: widget.rolUsuario,
            ),
          ),
        );
      } else {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => FormularioScreen(
              nombreUsuario: widget.nombreUsuario,
              codigoUsuario: widget.codigoUsuario,
              rolUsuario: widget.rolUsuario,
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error registrando aceptación: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _procesando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Acuerdo Legal y Confidencialidad', style: TextStyle(fontSize: 17)),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            tooltip: 'Salir',
            icon: const Icon(Icons.power_settings_new, color: Colors.pink),
            onPressed: () => confirmarSalidaApp(context),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18.0),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.amber.shade400),
                ),
                child: Row(
                  children: [
                    Icon(Icons.gavel, color: Colors.amber.shade900),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Lectura y aceptación obligatoria para el uso de las herramientas comerciales de SOE Cosméticos.',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.amber.shade900),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey.shade300),
                  ),
                  child: const SingleChildScrollView(
                    child: Text(
                      'TÉRMINOS DE USO, POLÍTICA DE PRIVACIDAD Y ACUERDO DE CONFIDENCIALIDAD COMERCIAL\n'
                      'SOE COSMÉTICOS — VERSIÓN 1.0\n\n'
                      '1. PROPIEDAD Y OBJETO DEL SISTEMA\n'
                      'Esta aplicación móvil y sus bases de datos son propiedad exclusiva de SOE Cosméticos. Su uso está estrictamente reservado para fines de gestión comercial autorizada. Queda terminantemente prohibido su uso personal, derivado o ajeno a las actividades comerciales encomendadas.\n\n'
                      '2. SECRETO COMERCIAL Y PROTECCIÓN DE DATOS\n'
                      'El usuario reconoce expresamente que toda la información accesible a través de esta aplicación constituye Secreto Comercial e Información Confidencial de SOE Cosméticos.\n\n'
                      '3. CUSTODIA Y RESPONSABILIDAD DE CREDENCIALES\n'
                      'El código de usuario y la contraseña asignados son de uso personal e intransferible.\n\n'
                      '4. NATURALEZA PROVISIONAL DE LOS PEDIDOS\n'
                      'Los pedidos generados corresponden a órdenes de preventa sujetas a validación de crédito.\n\n'
                      '5. REGISTRO Y AUDITORÍA DE ACTIVIDADES\n'
                      'Las operaciones quedan almacenadas en registros de auditoría inmutables.',
                      style: TextStyle(fontSize: 12.5, height: 1.45, color: Colors.black87),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Checkbox(
                    value: _aceptoTerminos,
                    activeColor: Colors.pink,
                    onChanged: (val) {
                      setState(() => _aceptoTerminos = val ?? false);
                    },
                  ),
                  const Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(top: 8.0),
                      child: Text(
                        'He leído íntegramente, comprendo y acepto sin reservas los Términos de Uso y el Acuerdo de Confidencialidad de SOE Cosméticos.',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.black87),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _aceptoTerminos ? Colors.pink : Colors.grey.shade400,
                  minimumSize: const Size(double.infinity, 50),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: (_aceptoTerminos && !_procesando) ? _confirmarAceptacion : null,
                child: _procesando
                    ? const CircularProgressIndicator(color: Colors.white)
                    : const Text(
                        'CONFIRMAR Y CONTINUAR',
                        style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ==========================================
// PANTALLA: PANEL ADMINISTRATIVO / DESARROLLADOR (CON NOTIFICACIONES EN VIVO)
// ==========================================
class AdminDashboardScreen extends StatefulWidget {
  final String nombreUsuario, codigoUsuario, rolUsuario;

  const AdminDashboardScreen({
    super.key,
    required this.nombreUsuario,
    required this.codigoUsuario,
    required this.rolUsuario,
  });

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  StreamSubscription? _pedidosSub;
  StreamSubscription? _cotejoPagosSub;
  bool _dialogoCotejoAbierto = false;
  final Set<String> _pedidosPospuestos = {};
  List<QueryDocumentSnapshot> _docsEnRevision = [];

  @override
  void initState() {
    super.initState();
    _iniciarListenerNotificacionesAdmin();
    _iniciarListenerCotejoPagosAdmin();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      NovedadesHelper.verificarYMostrarNovedades(
        context: context,
        isMounted: () => mounted,
      );
    });
  }

  @override
  void dispose() {
    _pedidosSub?.cancel();
    _cotejoPagosSub?.cancel();
    super.dispose();
  }

  void _iniciarListenerCotejoPagosAdmin() {
    if (!esUsuarioAdministracionCotejo(
      rolUsuario: widget.rolUsuario,
      codigoUsuario: widget.codigoUsuario,
      nombreUsuario: widget.nombreUsuario,
    )) {
      return;
    }

    _cotejoPagosSub = FirebaseFirestore.instance
        .collection('pedidos')
        .where('estadoPago', isEqualTo: 'en_revision')
        .snapshots()
        .listen((snapshot) {
      if (!mounted) return;
      _docsEnRevision = snapshot.docs;
      _mostrarSiguienteCotejoPendiente();
    });
  }

  Future<void> _mostrarSiguienteCotejoPendiente() async {
    if (!mounted || _dialogoCotejoAbierto) return;

    QueryDocumentSnapshot? siguiente;
    for (final doc in _docsEnRevision) {
      if (!_pedidosPospuestos.contains(doc.id)) {
        siguiente = doc;
        break;
      }
    }
    if (siguiente == null) return;

    _dialogoCotejoAbierto = true;
    try {
      final bool pospuesto = await CotejoPagoDialog.mostrar(
        context: context,
        docPedido: siguiente,
      );
      if (pospuesto) {
        _pedidosPospuestos.add(siguiente.id);
      }
    } finally {
      _dialogoCotejoAbierto = false;
      if (mounted) {
        Future.microtask(_mostrarSiguienteCotejoPendiente);
      }
    }
  }

  void _iniciarListenerNotificacionesAdmin() {
    // REGLA: Notificar exclusivamente al rol 'admin'. OMITIR siempre al creador/desarrollador.
    if (widget.rolUsuario.toLowerCase() == 'admin' && widget.codigoUsuario.toLowerCase() != 'guillefox') {
      DateTime inicio = DateTime.now();
      _pedidosSub = FirebaseFirestore.instance.collection('pedidos').snapshots().listen((snapshot) {
        for (var change in snapshot.docChanges) {
          if (change.type == DocumentChangeType.added) {
            final data = change.doc.data();
            if (data != null && mounted) {
              Timestamp? t = data['fecha'] as Timestamp?;
              if (t != null && t.toDate().isAfter(inicio.subtract(const Duration(seconds: 4)))) {
                String numPed = data['numero_pedido'] ?? 'Nuevo Pedido';
                String cli = data['cliente'] ?? 'Cliente';
                double total = (data['total_pagar'] as num?)?.toDouble() ?? 0.0;

                HapticFeedback.heavyImpact();
                SystemSound.play(SystemSoundType.alert);

                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    behavior: SnackBarBehavior.floating,
                    backgroundColor: Colors.purple.shade900,
                    duration: const Duration(seconds: 7),
                    content: Row(
                      children: [
                        const Icon(Icons.notifications_active, color: Colors.amber, size: 28),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('🔔 ¡NUEVO PEDIDO $numPed!', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                              Text('$cli • Total: \$${total.toStringAsFixed(2)}', style: const TextStyle(fontSize: 12, color: Colors.white70)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    action: SnackBarAction(
                      label: 'VER',
                      textColor: Colors.amber,
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => GestionPedidosScreen(
                              codigoUsuario: widget.codigoUsuario,
                              nombreUsuario: widget.nombreUsuario,
                              rolUsuario: widget.rolUsuario,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                );
              }
            }
          }
        }
      });
    }
  }

  void _cerrarSesion(BuildContext context) {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (context) => const LoginScreen()),
    );
  }

  void _mostrarFiltroVendedor(BuildContext context) async {
    final snapshot = await FirebaseFirestore.instance.collection('usuarios').get();
    if (!context.mounted) return;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Seleccionar Vendedor'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: snapshot.docs.map((doc) {
              final data = doc.data();
              return ListTile(
                title: Text(data['nombre'] ?? 'Sin nombre'),
                subtitle: Text("Código: ${data['usuario']}"),
                trailing: const Icon(Icons.arrow_forward_ios, size: 14),
                onTap: () {
                  Navigator.pop(ctx);
                  exportarReporteExcel(
                    context: context,
                    filtroVendedorCodigo: data['usuario'],
                    tituloReporte: "Vendedor_${data['usuario']}",
                  );
                },
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  void _mostrarFiltroCliente(BuildContext context) {
    final rifFiltroCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reporte por Cliente'),
        content: TextField(
          controller: rifFiltroCtrl,
          decoration: const InputDecoration(
            labelText: 'RIF / Cédula del Cliente',
            hintText: 'Ej: J-12345678',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.pink),
            onPressed: () {
              String rif = rifFiltroCtrl.text.trim().toUpperCase();
              if (rif.isNotEmpty) {
                Navigator.pop(ctx);
                exportarReporteExcel(
                  context: context,
                  filtroClienteRif: rif,
                  tituloReporte: "Cliente_$rif",
                );
              }
            },
            child: const Text('Descargar', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Future<void> _mostrarConfiguracionTelefonoJefe(BuildContext context) async {
    final bool esDesarrollador = widget.rolUsuario.trim().toLowerCase() == 'desarrollador' ||
        widget.codigoUsuario.trim().toLowerCase() == 'guillefox' ||
        widget.codigoUsuario.trim().toLowerCase() == 'gfox';

    if (!esDesarrollador) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('⛔ Acceso denegado: Solo el desarrollador puede modificar este número.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final String telActual = await ServicioAutorizacionCredito.obtenerTelefonoJefe();
    if (!context.mounted) return;

    final telCtrl = TextEditingController(text: telActual);
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            CircleAvatar(
              backgroundColor: Color(0xFFE8F5E9),
              child: Icon(Icons.security, color: Color(0xFF2E7D32)),
            ),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'WhatsApp Gerencia (Aprobador)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
          ],
        ),
        content: TextField(
          controller: telCtrl,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(
            labelText: 'Teléfono WhatsApp del Jefe',
            hintText: 'Ej: 04141234567 o 584141234567',
            prefixIcon: const Icon(Icons.phone_android, color: Colors.green),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            helperText: 'Recibe las solicitudes de autorización por excepción',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2E7D32)),
            onPressed: () async {
              final nuevoTel = telCtrl.text.trim();
              if (nuevoTel.isEmpty) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text('Ingresa un número válido'), backgroundColor: Colors.orange),
                );
                return;
              }
              final exito = await ServicioAutorizacionCredito.guardarTelefonoJefe(
                telefono: nuevoTel,
                rolUsuario: widget.rolUsuario,
                codigoUsuario: widget.codigoUsuario,
              );
              if (ctx.mounted) Navigator.pop(ctx);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(exito
                        ? '✅ Número de WhatsApp del aprobador actualizado en Firestore'
                        : '⛔ Sin permisos para modificar este parámetro'),
                    backgroundColor: exito ? Colors.green : Colors.red,
                  ),
                );
              }
            },
            child: const Text('Guardar', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    telCtrl.dispose();
  }

  Widget _buildModuloGridCard({
    required String titulo,
    required String subtitulo,
    required IconData icono,
    required Color color,
    required Color bgColor,
    required VoidCallback onTap,
  }) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: bgColor,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icono, color: color, size: 24),
              ),
              const Spacer(),
              Text(
                titulo,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitulo,
                style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    bool esDev = widget.rolUsuario == 'desarrollador';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(esDev ? 'Panel Desarrollador' : 'Panel de Administración'),
        actions: [
          IconButton(
            tooltip: 'Cerrar Sesión',
            icon: const Icon(Icons.logout, color: AppColors.textSecondary),
            onPressed: () => _cerrarSesion(context),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: esDev ? AppColors.secondarySoft : AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      esDev ? Icons.terminal : Icons.admin_panel_settings,
                      size: 28,
                      color: esDev ? AppColors.secondary : AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.nombreUsuario,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Código: ${widget.codigoUsuario}',
                          style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: esDev ? AppColors.secondarySoft : AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      esDev ? 'DESARROLLADOR' : 'ADMIN',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: esDev ? AppColors.secondary : AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          if (esDev) ...[
            Card(
              child: ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: AppColors.secondarySoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.settings_phone, color: AppColors.secondary),
                ),
                title: const Text(
                  'WhatsApp del Jefe Aprobador',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.textPrimary),
                ),
                subtitle: const Text(
                  'Cambiar número que recibe autorizaciones de crédito',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                trailing: const Icon(Icons.edit_outlined, color: AppColors.secondary),
                onTap: () => _mostrarConfiguracionTelefonoJefe(context),
              ),
            ),
            const SizedBox(height: 18),
          ],

          const Text(
            'CONTROL Y DESPACHO',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary, letterSpacing: 0.6),
          ),
          const SizedBox(height: 10),

          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: 1.28,
            children: [
              _buildModuloGridCard(
                titulo: 'Pedidos y Pagos',
                subtitulo: 'Estatus y cotejos',
                icono: Icons.assignment_turned_in_outlined,
                color: AppColors.primary,
                bgColor: AppColors.primarySoft,
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => GestionPedidosScreen(
                        codigoUsuario: widget.codigoUsuario,
                        nombreUsuario: widget.nombreUsuario,
                        rolUsuario: widget.rolUsuario,
                      ),
                    ),
                  );
                },
              ),
              _buildModuloGridCard(
                titulo: 'Cobranza Diaria',
                subtitulo: 'Deudores y alertas',
                icono: Icons.payments_outlined,
                color: AppColors.secondary,
                bgColor: AppColors.secondarySoft,
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => CobranzaScreen(
                        codigoUsuario: widget.codigoUsuario,
                        nombreUsuario: widget.nombreUsuario,
                        rolUsuario: widget.rolUsuario,
                      ),
                    ),
                  );
                },
              ),
              _buildModuloGridCard(
                titulo: 'Usuarios',
                subtitulo: 'Agentes y roles',
                icono: Icons.manage_accounts_outlined,
                color: AppColors.primary,
                bgColor: AppColors.primarySoft,
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (context) => const GestionUsuariosScreen()),
                  );
                },
              ),
              _buildModuloGridCard(
                titulo: 'Clientes',
                subtitulo: 'Cartera comercial',
                icono: Icons.groups_outlined,
                color: AppColors.secondary,
                bgColor: AppColors.secondarySoft,
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (context) => const GestionClientesScreen()),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 22),

          const Text(
            'RANKINGS Y REPORTES',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary, letterSpacing: 0.6),
          ),
          const SizedBox(height: 10),

          Card(
            child: Column(
              children: [
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(8)),
                    child: const Icon(Icons.emoji_events_outlined, color: AppColors.primary),
                  ),
                  title: const Text('Rankings Interactivos (Top 10)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.textPrimary)),
                  subtitle: const Text('SOE, Kabellitos y Hotelería por período', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                  trailing: const Icon(Icons.chevron_right, color: AppColors.textSecondary),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => const RankingInteractivosScreen()),
                    );
                  },
                ),
                const Divider(),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: AppColors.secondarySoft, borderRadius: BorderRadius.circular(8)),
                    child: const Icon(Icons.bar_chart_outlined, color: AppColors.secondary),
                  ),
                  title: const Text('Estadísticas de Pedidos', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.textPrimary)),
                  subtitle: const Text('Efectividad, porcentajes y filtro por vendedor', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                  trailing: const Icon(Icons.chevron_right, color: AppColors.textSecondary),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => const EstadisticasPedidosScreen()),
                    );
                  },
                ),
                const Divider(),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: AppColors.secondarySoft, borderRadius: BorderRadius.circular(8)),
                    child: const Icon(Icons.leaderboard_outlined, color: AppColors.secondary),
                  ),
                  title: const Text('Top Productos (Excel)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.textPrimary)),
                  subtitle: const Text('Exportar ranking de unidades y facturación', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                  trailing: const Icon(Icons.download_outlined, color: AppColors.secondary),
                  onTap: () => exportarRankingProductos(context),
                ),
                const Divider(),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(8)),
                    child: const Icon(Icons.badge_outlined, color: AppColors.primary),
                  ),
                  title: const Text('Top Vendedores (Excel)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.textPrimary)),
                  subtitle: const Text('Consolidado de rendimiento comercial', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                  trailing: const Icon(Icons.download_outlined, color: AppColors.primary),
                  onTap: () => exportarRankingVendedores(context),
                ),
                const Divider(),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: AppColors.secondarySoft, borderRadius: BorderRadius.circular(8)),
                    child: const Icon(Icons.table_chart_outlined, color: AppColors.secondary),
                  ),
                  title: const Text('Reporte Ventas Global (Excel)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.textPrimary)),
                  subtitle: const Text('Histórico completo de pedidos', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                  trailing: const Icon(Icons.download_outlined, color: AppColors.secondary),
                  onTap: () => exportarReporteExcel(context: context, tituloReporte: "Global"),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: AppColors.surface,
                    foregroundColor: AppColors.secondary,
                  ),
                  icon: const Icon(Icons.badge_outlined, size: 18),
                  label: const Text('Por Vendedor', style: TextStyle(fontSize: 12.5)),
                  onPressed: () => _mostrarFiltroVendedor(context),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: AppColors.surface,
                    foregroundColor: AppColors.primary,
                  ),
                  icon: const Icon(Icons.person_outline, size: 18),
                  label: const Text('Por Cliente', style: TextStyle(fontSize: 12.5)),
                  onPressed: () => _mostrarFiltroCliente(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),

          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 52),
            ),
            icon: const Icon(Icons.add_shopping_cart),
            label: const Text('CREAR NUEVO PEDIDO'),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => FormularioScreen(
                    nombreUsuario: widget.nombreUsuario,
                    codigoUsuario: widget.codigoUsuario,
                    rolUsuario: widget.rolUsuario,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

// ==========================================
// PANTALLA: RANKINGS INTERACTIVOS (TOP 10 CON MEDALLAS)
// ==========================================
class RankingInteractivosScreen extends StatefulWidget {
  const RankingInteractivosScreen({super.key});

  @override
  State<RankingInteractivosScreen> createState() => _RankingInteractivosScreenState();
}

class _RankingInteractivosScreenState extends State<RankingInteractivosScreen> {
  String _segmento = 'Retail'; // Retail (SOE + Kabellitos) o Hotelería
  String _periodo = 'Mes'; // Mes, Trimestre, Año, Global

  bool _perteneceAlPeriodo(DateTime fecha) {
    final now = DateTime.now();
    if (_periodo == 'Mes') {
      return fecha.year == now.year && fecha.month == now.month;
    } else if (_periodo == 'Trimestre') {
      int trimestreActual = ((now.month - 1) / 3).floor();
      int trimestreFecha = ((fecha.month - 1) / 3).floor();
      return fecha.year == now.year && trimestreActual == trimestreFecha;
    } else if (_periodo == 'Año') {
      return fecha.year == now.year;
    }
    return true; // Global
  }

  String _obtenerMedalla(int pos) {
    if (pos == 1) return '🥇';
    if (pos == 2) return '🥈';
    if (pos == 3) return '🥉';
    return '#$pos';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Top 10 Rankings'),
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: const BoxDecoration(
              color: AppColors.surface,
              border: Border(bottom: BorderSide(color: AppColors.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'LÍNEA COMERCIAL',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textSecondary, letterSpacing: 0.5),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(9),
                          onTap: () => setState(() => _segmento = 'Retail'),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _segmento == 'Retail' ? AppColors.primary : Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Text(
                              'Retail (SOE+Kab)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: _segmento == 'Retail' ? Colors.white : AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(9),
                          onTap: () => setState(() => _segmento = 'Hotelería'),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _segmento == 'Hotelería' ? AppColors.secondary : Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Text(
                              'Hotelería',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: _segmento == 'Hotelería' ? Colors.white : AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Período:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: AppColors.textPrimary)),
                    DropdownButton<String>(
                      value: _periodo,
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(value: 'Mes', child: Text('Mes actual')),
                        DropdownMenuItem(value: 'Trimestre', child: Text('Trimestre actual')),
                        DropdownMenuItem(value: 'Año', child: Text('Año actual')),
                        DropdownMenuItem(value: 'Global', child: Text('Histórico Global')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _periodo = v);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('pedidos').snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                  return const Center(child: Text('No hay datos registrados'));
                }

                Map<String, double> vendedorMonto = {};
                Map<String, int> vendedorUnidades = {};

                for (var doc in snapshot.data!.docs) {
                  final data = doc.data() as Map<String, dynamic>;
                  Timestamp? t = data['fecha'] as Timestamp?;
                  if (t == null) continue;
                  if (!_perteneceAlPeriodo(t.toDate())) continue;

                  String vendedor = data['vendedor'] ?? 'Vendedor';
                  List<dynamic> prods = (data['productos'] as List<dynamic>?) ?? [];

                  for (var p in prods) {
                    String marca = p['marca'] ?? '';
                    bool califica = false;
                    if (_segmento == 'Retail' && (marca == 'SOE' || marca == 'Kabellitos')) {
                      califica = true;
                    } else if (_segmento == 'Hotelería' && marca == 'Hotelería') {
                      califica = true;
                    }

                    if (califica) {
                      double sub = (p['subtotal'] as num?)?.toDouble() ?? 0.0;
                      int cant = (p['cantidad'] as num?)?.toInt() ?? 0;
                      vendedorMonto[vendedor] = (vendedorMonto[vendedor] ?? 0.0) + sub;
                      vendedorUnidades[vendedor] = (vendedorUnidades[vendedor] ?? 0) + cant;
                    }
                  }
                }

                var lista = vendedorMonto.entries.toList()
                  ..sort((a, b) => b.value.compareTo(a.value));

                if (lista.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(20.0),
                      child: Text('No hay pedidos registrados en este período y categoría.', textAlign: TextAlign.center),
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: lista.length > 10 ? 10 : lista.length,
                  itemBuilder: (ctx, i) {
                    final item = lista[i];
                    int unds = vendedorUnidades[item.key] ?? 0;
                    return Card(
                      elevation: i < 3 ? 3 : 1,
                      margin: const EdgeInsets.symmetric(vertical: 5),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: i == 0
                              ? Colors.amber.shade100
                              : (i == 1 ? Colors.grey.shade300 : (i == 2 ? Colors.orange.shade100 : Colors.grey.shade100)),
                          child: Text(_obtenerMedalla(i + 1), style: const TextStyle(fontSize: 18)),
                        ),
                        title: Text(item.key, style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text('Unidades vendidas: $unds und.'),
                        trailing: Text(
                          '\$${item.value.toStringAsFixed(2)}',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.green),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ==========================================
// PANTALLA: CONTROL DE PEDIDOS Y PAGOS (CON EDICIÓN Y RECÁLCULO)
// ==========================================
class GestionPedidosScreen extends StatefulWidget {
  final String? codigoUsuario;
  final String? nombreUsuario;
  final String? rolUsuario;

  const GestionPedidosScreen({
    super.key,
    this.codigoUsuario,
    this.nombreUsuario,
    this.rolUsuario,
  });

  @override
  State<GestionPedidosScreen> createState() => _GestionPedidosScreenState();
}

class _GestionPedidosScreenState extends State<GestionPedidosScreen> {
  String _filtroEstatus = 'pendientes';

  Color _colorEstatus(String estatus) {
    switch (estatus) {
      case 'Preparado':
        return AppColors.secondary;
      case 'Despachado':
        return Colors.blue.shade700;
      case 'Pagado':
        return Colors.green.shade700;
      case 'Cancelado':
      case 'Anulado':
        return Colors.red.shade700;
      default:
        return Colors.orange.shade700;
    }
  }

  void _mostrarModalEditarPedido(DocumentSnapshot docPedido, Map<String, dynamic> dataPedido) {
    List<Map<String, dynamic>> itemsEditables = List<Map<String, dynamic>>.from(
      (dataPedido['productos'] as List<dynamic>?)?.map((x) => Map<String, dynamic>.from(x)) ?? [],
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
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
                bottom: MediaQuery.of(ctx).viewInsets.bottom,
                left: 16,
                right: 16,
                top: 16,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Editar Pedido ${dataPedido['numero_pedido']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.pink)),
                        IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                      ],
                    ),
                    const Divider(),
                    const Text('Ajusta cantidades o elimina renglones agotados:', style: TextStyle(fontSize: 12, color: Colors.grey)),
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
                                                        setModalState(() {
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
                                            setModalState(() => itemsEditables.removeAt(i));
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
                      onPressed: () async {
                        if (itemsEditables.isEmpty) {
                          await FirebaseFirestore.instance.collection('pedidos').doc(docPedido.id).update({
                            'estatus': 'Cancelado',
                            'fecha_modificacion': FieldValue.serverTimestamp(),
                            'modificado_por': '${widget.nombreUsuario ?? "Usuario"} (${widget.codigoUsuario ?? ""})',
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

                          await FirebaseFirestore.instance.collection('pedidos').doc(docPedido.id).update({
                            'productos': itemsEditables,
                            'total_pagar': double.parse(totalCalculado.toStringAsFixed(2)),
                            'total_unidades': totalUnds,
                            'total_barras': totalUnds,
                            'total_cajas_soe': cajasSoe,
                            'total_bultos_kabellitos': bultosKab,
                            'total_cajas': cajasSoe + bultosKab,
                            'fecha_modificacion': FieldValue.serverTimestamp(),
                            'modificado_por': '${widget.nombreUsuario ?? "Usuario"} (${widget.codigoUsuario ?? ""})',
                          });
                        }

                        if (context.mounted) {
                          Navigator.pop(ctx);
                          Navigator.pop(context); // Cierra modal de detalle
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('¡Pedido actualizado con éxito!'), backgroundColor: Colors.green),
                          );
                        }
                      },
                      child: const Text('GUARDAR MODIFICACIONES', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _mostrarDetallePedido(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    List<dynamic> productos = (data['productos'] as List<dynamic>?) ?? [];
    String numPedido = data['numero_pedido']?.toString() ?? 'S/N';
    String cliente = data['cliente']?.toString() ?? 'N/A';
    String rif = data['cliente_rif']?.toString() ?? 'N/A';
    String codCliente = data['codigo_cliente']?.toString() ?? 'S/C';
    String direccion = data['direccion']?.toString() ?? 'N/A';
    String observaciones = data['observaciones']?.toString() ?? '';
    String vendedor = data['vendedor']?.toString() ?? 'N/A';
    String vendedorCod = data['vendedor_codigo']?.toString() ?? 'N/A';
    String fechaStr = formatearFechaHora(data['fecha']);
    String estatus = data['estatus']?.toString() ?? 'Procesado';
    double total = (data['total_pagar'] as num?)?.toDouble() ?? 0.0;
    int unidades = (data['total_unidades'] ?? data['total_barras'] as num?)?.toInt() ?? 0;
    int cajasSoe = (data['total_cajas_soe'] as num?)?.toInt() ?? 0;
    int bultosKabellitos = (data['total_bultos_kabellitos'] as num?)?.toInt() ?? 0;

    bool esAdminODev = widget.rolUsuario == 'desarrollador' ||
        esUsuarioAdministracionCotejo(
          rolUsuario: widget.rolUsuario ?? '',
          codigoUsuario: widget.codigoUsuario ?? '',
          nombreUsuario: widget.nombreUsuario ?? '',
        );
    bool esPropio = widget.codigoUsuario == vendedorCod;
    bool puedeEditar = (esAdminODev && estatus != 'Pagado') || (widget.rolUsuario == 'vendedor' && esPropio && (estatus == 'Procesado' || estatus == 'Pendiente'));

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.8,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (_, scrollController) => Padding(
          padding: const EdgeInsets.all(18.0),
          child: ListView(
            controller: scrollController,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Detalle $numPedido', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.pink)),
                  IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                ],
              ),
              const Divider(),
              Text(cliente, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 2),
              Text('RIF: $rif | Código: $codCliente', style: const TextStyle(fontSize: 13, color: Colors.grey)),
              Text('Dirección: $direccion', style: const TextStyle(fontSize: 13)),
              if (observaciones.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4.0),
                  child: Text('Obs: $observaciones', style: const TextStyle(fontSize: 13, color: Colors.black87, fontStyle: FontStyle.italic)),
                ),
              const SizedBox(height: 6),
              Text('Vendedor: $vendedor ($vendedorCod)', style: const TextStyle(fontSize: 12, color: Colors.grey)),
              Text('Fecha: $fechaStr | Estatus: $estatus', style: const TextStyle(fontSize: 12, color: Colors.grey)),
              if (data['modificado_por'] != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4.0),
                  child: Text('Modificado por: ${data['modificado_por']}', style: const TextStyle(fontSize: 11, color: Colors.purple, fontWeight: FontWeight.bold)),
                ),
              const Divider(height: 24),
              const Text('PRODUCTOS EN EL PEDIDO:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 8),
              ...productos.map((p) {
                String nom = p['nombre_despacho'] ?? p['nombre'] ?? 'Producto';
                int cant = (p['cantidad'] as num?)?.toInt() ?? 0;
                double sub = (p['subtotal'] as num?)?.toDouble() ?? 0.0;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4.0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: Colors.pink.shade50, borderRadius: BorderRadius.circular(4)),
                        child: Text('${cant}x', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.pink)),
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(nom, style: const TextStyle(fontSize: 13))),
                      Text('\$${sub.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    ],
                  ),
                );
              }).toList(),
              const Divider(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('TOTAL FACTURADO:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  Text('\$${total.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.green)),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(8)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('• Total Unidades: $unidades', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    if (cajasSoe > 0)
                      Text('• Cajas SOE (36u): $cajasSoe', style: const TextStyle(fontSize: 12, color: Colors.pink, fontWeight: FontWeight.w600)),
                    if (bultosKabellitos > 0)
                      Text('• Bultos Kabellitos (12u): $bultosKabellitos', style: const TextStyle(fontSize: 12, color: Colors.purple, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              _buildSeccionComprobantePago(doc, data, ctx),
              const SizedBox(height: 8),

              if (puedeEditar) ...[
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.orange.shade800, minimumSize: const Size(double.infinity, 45)),
                  icon: const Icon(Icons.edit, color: Colors.white),
                  label: const Text('EDITAR PRODUCTOS / CANTIDADES', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  onPressed: () => _mostrarModalEditarPedido(doc, data),
                ),
                const SizedBox(height: 8),
              ],

              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.pink, minimumSize: const Size(double.infinity, 45)),
                onPressed: () => Navigator.pop(ctx),
                child: const Text('CERRAR', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSeccionComprobantePago(DocumentSnapshot doc, Map<String, dynamic> data, BuildContext ctx) {
    final bool tieneComprobante =
        (data['comprobanteBase64'] is String && (data['comprobanteBase64'] as String).trim().isNotEmpty) ||
        data['comprobanteEnSubcoleccion'] == true ||
        (data['comprobanteUrl'] is String && (data['comprobanteUrl'] as String).trim().isNotEmpty);
    final String estadoPago = data['estadoPago']?.toString() ?? '';
    final String motivoRechazo = data['motivoRechazo']?.toString() ?? '';

    Color colorEstadoPago = Colors.grey;
    String textoEstadoPago = 'Sin comprobante';
    IconData iconoEstadoPago = Icons.upload_file;

    if (estadoPago == 'en_revision') {
      colorEstadoPago = AppColors.warning;
      textoEstadoPago = '⏳ En revisión';
      iconoEstadoPago = Icons.hourglass_top;
    } else if (estadoPago == 'pagado') {
      colorEstadoPago = AppColors.success;
      textoEstadoPago = '✅ Pago confirmado';
      iconoEstadoPago = Icons.check_circle;
    } else if (estadoPago == 'rechazado') {
      colorEstadoPago = AppColors.danger;
      textoEstadoPago = '❌ Rechazado';
      iconoEstadoPago = Icons.cancel;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('COMPROBANTE DE PAGO:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        const SizedBox(height: 8),
        if (estadoPago.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: colorEstadoPago.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: colorEstadoPago),
            ),
            child: Row(
              children: [
                Icon(iconoEstadoPago, size: 18, color: colorEstadoPago),
                const SizedBox(width: 8),
                Text(textoEstadoPago, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: colorEstadoPago)),
              ],
            ),
          ),
        if (estadoPago == 'rechazado' && motivoRechazo.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(10),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: Colors.red.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.red.shade200),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.info_outline, size: 16, color: Colors.red),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Motivo: $motivoRechazo', style: const TextStyle(fontSize: 12, color: Colors.red)),
                ),
              ],
            ),
          ),
        if (tieneComprobante) ...[
          ComprobanteImagenPreview(
            docId: doc.id,
            data: data,
            height: 180,
          ),
          const SizedBox(height: 8),
        ],
        if (estadoPago != 'pagado')
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.secondary,
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 44),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            icon: const Icon(Icons.camera_alt, color: Colors.white, size: 20),
            label: Text(
              tieneComprobante ? 'Reenviar capture de pago' : 'Subir capture de pago',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
            ),
            onPressed: () => _subirComprobantePago(doc.id, ctx),
          ),
      ],
    );
  }

  Future<void> _subirComprobantePago(String docId, BuildContext ctx) async {
    try {
      final picker = ImagePicker();
      final XFile? imagen = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 800,
        imageQuality: 65,
      );

      if (imagen == null) return;
      if (!ctx.mounted) return;

      ScaffoldMessenger.of(ctx).showSnackBar(
        const SnackBar(content: Text('Procesando y guardando comprobante...'), backgroundColor: Colors.indigo),
      );

      final Uint8List rawBytes = await imagen.readAsBytes();
      Uint8List compressedBytes = rawBytes;

      final img.Image? decoded = img.decodeImage(rawBytes);
      if (decoded != null) {
        final img.Image resized = decoded.width > 800
            ? img.copyResize(decoded, width: 800)
            : decoded;
        img.Image rgbImage = resized;
        if (resized.numChannels == 4) {
          final fondoBlanco = img.Image(width: resized.width, height: resized.height);
          img.fill(fondoBlanco, color: img.ColorRgb8(255, 255, 255));
          rgbImage = img.compositeImage(fondoBlanco, resized);
        }
        compressedBytes = Uint8List.fromList(img.encodeJpg(rgbImage, quality: 65));

        if (compressedBytes.length > 520 * 1024) {
          final img.Image smaller = rgbImage.width > 600
              ? img.copyResize(rgbImage, width: 600)
              : rgbImage;
          compressedBytes = Uint8List.fromList(img.encodeJpg(smaller, quality: 45));
        }
      }

      final String base64Str = limpiarBase64(base64Encode(compressedBytes));
      const int maxDirectBytes = 500 * 1024; // 500 KB

      if (base64Str.length <= maxDirectBytes) {
        await FirebaseFirestore.instance.collection('pedidos').doc(docId).update({
          'comprobanteBase64': base64Str,
          'comprobanteEnSubcoleccion': false,
          'comprobanteUrl': FieldValue.delete(),
          'estadoPago': 'en_revision',
          'fechaComprobante': FieldValue.serverTimestamp(),
        });
      } else {
        await FirebaseFirestore.instance
            .collection('pedidos')
            .doc(docId)
            .collection('comprobantes')
            .doc('actual')
            .set({
          'comprobanteBase64': base64Str,
          'fechaComprobante': FieldValue.serverTimestamp(),
        });

        await FirebaseFirestore.instance.collection('pedidos').doc(docId).update({
          'comprobanteBase64': FieldValue.delete(),
          'comprobanteEnSubcoleccion': true,
          'comprobanteUrl': FieldValue.delete(),
          'estadoPago': 'en_revision',
          'fechaComprobante': FieldValue.serverTimestamp(),
        });
      }

      if (ctx.mounted) {
        Navigator.pop(ctx);
        ScaffoldMessenger.of(ctx).showSnackBar(
          const SnackBar(
            content: Text('✅ Comprobante enviado. Administración lo revisará en breve.'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      if (ctx.mounted) {
        ScaffoldMessenger.of(ctx).showSnackBar(
          SnackBar(content: Text('Error al guardar comprobante: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    bool esAdminODev = widget.rolUsuario == 'desarrollador' ||
        esUsuarioAdministracionCotejo(
          rolUsuario: widget.rolUsuario ?? '',
          codigoUsuario: widget.codigoUsuario ?? '',
          nombreUsuario: widget.nombreUsuario ?? '',
        );

    return Scaffold(
      appBar: AppBar(
        title: Text(esAdminODev ? 'Pedidos y Pagos' : 'Mis Pedidos'),
        actions: [
          IconButton(
            tooltip: 'Módulo de Cobranza Diaria',
            icon: const Icon(Icons.payments_outlined, color: AppColors.secondary),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => CobranzaScreen(
                    codigoUsuario: widget.codigoUsuario ?? '',
                    nombreUsuario: widget.nombreUsuario ?? '',
                    rolUsuario: widget.rolUsuario ?? 'vendedor',
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            color: Colors.grey.shade100,
            child: Row(
              children: [
                Expanded(
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                        value: 'pendientes',
                        label: Text('Pendientes', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                        icon: Icon(Icons.pending_actions, size: 16),
                      ),
                      ButtonSegment(
                        value: 'todos',
                        label: Text('Todos', style: TextStyle(fontSize: 12)),
                        icon: Icon(Icons.list_alt, size: 16),
                      ),
                      ButtonSegment(
                        value: 'pagados',
                        label: Text('Pagados', style: TextStyle(fontSize: 12)),
                        icon: Icon(Icons.check_circle_outline, size: 16),
                      ),
                    ],
                    selected: {_filtroEstatus},
                    onSelectionChanged: (Set<String> newSelection) {
                      setState(() => _filtroEstatus = newSelection.first);
                    },
                    style: SegmentedButton.styleFrom(
                      selectedBackgroundColor: Colors.pink.shade100,
                      selectedForegroundColor: Colors.pink.shade900,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('pedidos').snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                  return const Center(child: Text('No hay pedidos registrados'));
                }

                List<QueryDocumentSnapshot> docs = snapshot.data!.docs.toList();

                // Si es vendedor, solo ve sus propios pedidos
                if (widget.rolUsuario == 'vendedor' && widget.codigoUsuario != null) {
                  docs = docs.where((d) {
                    final dat = d.data() as Map<String, dynamic>;
                    return dat['vendedor_codigo'] == widget.codigoUsuario;
                  }).toList();
                }

                if (_filtroEstatus == 'pendientes') {
                  docs = docs.where((d) {
                    final st = (d.data() as Map<String, dynamic>)['estatus']?.toString() ?? 'Procesado';
                    return st != 'Pagado' && !esPedidoCancelado(st);
                  }).toList();
                } else if (_filtroEstatus == 'pagados') {
                  docs = docs.where((d) {
                    final st = (d.data() as Map<String, dynamic>)['estatus']?.toString() ?? 'Procesado';
                    return st == 'Pagado';
                  }).toList();
                }

                if (docs.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20.0),
                      child: Text(
                        _filtroEstatus == 'pendientes'
                            ? '🎉 ¡No hay pedidos pendientes por cobrar!'
                            : 'No hay pedidos en esta categoría',
                        style: const TextStyle(fontSize: 15, color: Colors.grey, fontWeight: FontWeight.bold),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }

                docs.sort((a, b) {
                  final dataA = a.data() as Map<String, dynamic>;
                  final dataB = b.data() as Map<String, dynamic>;
                  Timestamp? tA = dataA['fecha'] as Timestamp?;
                  Timestamp? tB = dataB['fecha'] as Timestamp?;
                  if (tA == null && tB == null) return 0;
                  if (tA == null) return 1;
                  if (tB == null) return -1;
                  return tB.compareTo(tA);
                });

                return ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: docs.length,
                  itemBuilder: (context, index) {
                    final doc = docs[index];
                    final data = doc.data() as Map<String, dynamic>;
                    String estatusActual = data['estatus']?.toString() ?? 'Procesado';
                    String cliente = data['cliente']?.toString() ?? 'N/A';
                    String rif = data['cliente_rif']?.toString() ?? 'N/A';
                    String codCliente = data['codigo_cliente']?.toString() ?? 'S/C';
                    String vendedor = data['vendedor']?.toString() ?? 'N/A';
                    String numPedido = data['numero_pedido']?.toString() ?? '#${(index + 1).toString().padLeft(4, '0')}';
                    double total = (data['total_pagar'] as num?)?.toDouble() ?? 0.0;

                    return Card(
                      margin: const EdgeInsets.symmetric(vertical: 6),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      elevation: 2,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _mostrarDetallePedido(doc),
                        child: Padding(
                          padding: const EdgeInsets.all(12.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: Colors.pink.shade50,
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: Text(numPedido, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.pink)),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            cliente,
                                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    '\$${total.toStringAsFixed(2)}',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.green),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text('RIF: $rif | Cód: $codCliente | Vendedor: $vendedor', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                              const SizedBox(height: 2),
                              const Text('👉 Toca para inspeccionar o editar', style: TextStyle(fontSize: 11, color: Colors.pink, fontStyle: FontStyle.italic)),
                              const Divider(),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text('Estatus:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                  if (esAdminODev)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10),
                                      decoration: BoxDecoration(
                                        color: _colorEstatus(estatusActual).withOpacity(0.1),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: _colorEstatus(estatusActual)),
                                      ),
                                      child: DropdownButtonHideUnderline(
                                        child: DropdownButton<String>(
                                          value: [
                                            'Procesado',
                                            'Preparado',
                                            'Despachado',
                                            'Pagado',
                                            'Cancelado',
                                          ].contains(estatusActual)
                                              ? estatusActual
                                              : (esPedidoCancelado(estatusActual) ? 'Cancelado' : 'Procesado'),
                                          icon: Icon(Icons.arrow_drop_down, color: _colorEstatus(estatusActual)),
                                          style: TextStyle(color: _colorEstatus(estatusActual), fontWeight: FontWeight.bold),
                                          items: const [
                                            DropdownMenuItem(value: 'Procesado', child: Text('🟡 Procesado')),
                                            DropdownMenuItem(value: 'Preparado', child: Text('🟣 Preparado')),
                                            DropdownMenuItem(value: 'Despachado', child: Text('🔵 Despachado')),
                                            DropdownMenuItem(value: 'Pagado', child: Text('🟢 Pagado')),
                                            DropdownMenuItem(value: 'Cancelado', child: Text('🔴 Anular / Cancelar')),
                                          ],
                                          onChanged: (nuevo) async {
                                            if (nuevo != null && nuevo != estatusActual) {
                                              await FirebaseFirestore.instance.collection('pedidos').doc(doc.id).update({
                                                'estatus': nuevo,
                                              });
                                            }
                                          },
                                        ),
                                      ),
                                    )
                                  else
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: _colorEstatus(estatusActual).withOpacity(0.1),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: _colorEstatus(estatusActual)),
                                      ),
                                      child: Text(
                                        estatusActual,
                                        style: TextStyle(color: _colorEstatus(estatusActual), fontWeight: FontWeight.bold, fontSize: 12),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ==========================================
// PANTALLA: GESTIÓN DE CLIENTES
// ==========================================
class GestionClientesScreen extends StatelessWidget {
  const GestionClientesScreen({super.key});

  void _mostrarEditarCliente(BuildContext context, DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    final codigoCtrl = TextEditingController(text: data['codigo_cliente'] ?? '');
    final nombreCtrl = TextEditingController(text: data['nombre'] ?? '');
    final direccionCtrl = TextEditingController(text: data['direccion'] ?? '');
    final vendedorCodCtrl = TextEditingController(text: data['vendedor_codigo'] ?? '');
    final vendedorNomCtrl = TextEditingController(text: data['vendedor_nombre'] ?? '');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Editar Cliente (${data['rif']})'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: codigoCtrl,
                decoration: const InputDecoration(labelText: 'Código Único Cliente (Ej: CLSOE-001)', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: nombreCtrl,
                decoration: const InputDecoration(labelText: 'Nombre / Razón Social', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: direccionCtrl,
                decoration: const InputDecoration(labelText: 'Dirección de Despacho', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: vendedorCodCtrl,
                decoration: const InputDecoration(labelText: 'Código Vendedor Asignado', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: vendedorNomCtrl,
                decoration: const InputDecoration(labelText: 'Nombre Vendedor Asignado', border: OutlineInputBorder()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.pink),
            onPressed: () async {
              await FirebaseFirestore.instance.collection('clientes').doc(doc.id).update({
                'codigo_cliente': codigoCtrl.text.trim(),
                'nombre': nombreCtrl.text.trim(),
                'direccion': direccionCtrl.text.trim(),
                'vendedor_codigo': vendedorCodCtrl.text.trim(),
                'vendedor_nombre': vendedorNomCtrl.text.trim(),
              });
              if (context.mounted) {
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Cliente actualizado exitosamente')),
                );
              }
            },
            child: const Text('Guardar', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Gestión de Clientes'),
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('clientes').snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
            return const Center(child: Text('No hay clientes registrados'));
          }

          final docs = snapshot.data!.docs;

          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: docs.length,
            separatorBuilder: (_, __) => const Divider(),
            itemBuilder: (context, index) {
              final doc = docs[index];
              final data = doc.data() as Map<String, dynamic>;

              return ListTile(
                leading: CircleAvatar(
                  backgroundColor: Colors.blue.shade100,
                  child: const Icon(Icons.store, color: Colors.blue),
                ),
                title: Text(data['nombre'] ?? 'Sin nombre', style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('Cód: ${data['codigo_cliente'] ?? 'S/C'} | RIF: ${data['rif']}\nVendedor: ${data['vendedor_nombre'] ?? 'N/A'}'),
                isThreeLine: true,
                trailing: IconButton(
                  icon: const Icon(Icons.edit, color: Colors.blue),
                  tooltip: 'Modificar Cliente',
                  onPressed: () => _mostrarEditarCliente(context, doc),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

// ==========================================
// PANTALLA: GESTIÓN DE USUARIOS
// ==========================================
class GestionUsuariosScreen extends StatefulWidget {
  const GestionUsuariosScreen({super.key});

  @override
  State<GestionUsuariosScreen> createState() => _GestionUsuariosScreenState();
}

class _GestionUsuariosScreenState extends State<GestionUsuariosScreen> {
  void _mostrarEdicionUsuario(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    final nombreCtrl = TextEditingController(text: data['nombre'] ?? '');
    final usuarioCtrl = TextEditingController(text: data['usuario'] ?? '');
    final claveCtrl = TextEditingController(text: data['clave'] ?? '');
    String rolSeleccionado = data['rol'] ?? 'vendedor';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: Text('Editar: ${data['nombre']}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nombreCtrl,
                    decoration: const InputDecoration(labelText: 'Nombre y Apellido', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: usuarioCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Usuario / Código',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: claveCtrl,
                    decoration: const InputDecoration(labelText: 'Contraseña', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: ['vendedor', 'admin', 'desarrollador'].contains(rolSeleccionado) ? rolSeleccionado : 'vendedor',
                    decoration: const InputDecoration(labelText: 'Rol del Usuario', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'vendedor', child: Text('Vendedor')),
                      DropdownMenuItem(value: 'admin', child: Text('Administrador')),
                      DropdownMenuItem(value: 'desarrollador', child: Text('Desarrollador')),
                    ],
                    onChanged: (val) {
                      if (val != null) setDialogState(() => rolSeleccionado = val);
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  Navigator.pop(ctx);
                  await FirebaseFirestore.instance.collection('usuarios').doc(doc.id).delete();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Usuario eliminado')));
                  }
                },
                child: const Text('Eliminar', style: TextStyle(color: Colors.red)),
              ),
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.pink),
                onPressed: () async {
                  await FirebaseFirestore.instance.collection('usuarios').doc(doc.id).update({
                    'nombre': nombreCtrl.text.trim(),
                    'usuario': usuarioCtrl.text.trim().toLowerCase(),
                    'clave': claveCtrl.text.trim(),
                    'rol': rolSeleccionado,
                  });
                  if (mounted) {
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Usuario actualizado')));
                  }
                },
                child: const Text('Guardar', style: TextStyle(color: Colors.white)),
              ),
            ],
          );
        },
      ),
    );
  }

  void _mostrarCrearUsuario() {
    final nombreCtrl = TextEditingController();
    final usuarioCtrl = TextEditingController();
    final claveCtrl = TextEditingController();
    String rolSeleccionado = 'vendedor';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('Nuevo Usuario'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nombreCtrl,
                    decoration: const InputDecoration(labelText: 'Nombre y Apellido', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: usuarioCtrl,
                    decoration: const InputDecoration(labelText: 'Código / Usuario (Único)', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: claveCtrl,
                    decoration: const InputDecoration(labelText: 'Contraseña Inicial', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: rolSeleccionado,
                    decoration: const InputDecoration(labelText: 'Rol Asignado', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'vendedor', child: Text('Vendedor')),
                      DropdownMenuItem(value: 'admin', child: Text('Administrador')),
                      DropdownMenuItem(value: 'desarrollador', child: Text('Desarrollador')),
                    ],
                    onChanged: (val) {
                      if (val != null) setDialogState(() => rolSeleccionado = val);
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.pink),
                onPressed: () async {
                  String nombre = nombreCtrl.text.trim();
                  String usuario = usuarioCtrl.text.trim().toLowerCase();
                  String clave = claveCtrl.text.trim();

                  if (nombre.isEmpty || usuario.isEmpty || clave.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Todos los campos son requeridos')));
                    return;
                  }

                  final existe = await FirebaseFirestore.instance.collection('usuarios').where('usuario', isEqualTo: usuario).get();
                  if (existe.docs.isNotEmpty) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('El usuario/código ya existe')));
                    }
                    return;
                  }

                  await FirebaseFirestore.instance.collection('usuarios').add({
                    'nombre': nombre,
                    'usuario': usuario,
                    'clave': clave,
                    'rol': rolSeleccionado,
                  });

                  if (mounted) {
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Usuario $nombre creado')));
                  }
                },
                child: const Text('Crear', style: TextStyle(color: Colors.white)),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Gestión de Usuarios'),
        actions: [
          IconButton(
            tooltip: 'Crear Usuario',
            icon: const Icon(Icons.person_add, color: Colors.pink),
            onPressed: _mostrarCrearUsuario,
          ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('usuarios').snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
            return const Center(child: Text('No hay usuarios registrados'));
          }

          var docs = snapshot.data!.docs;

          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: docs.length,
            separatorBuilder: (_, __) => const Divider(),
            itemBuilder: (context, index) {
              final doc = docs[index];
              final data = doc.data() as Map<String, dynamic>;
              String rol = data['rol'] ?? 'vendedor';

              IconData iconRol = Icons.person;
              Color colorRol = Colors.grey.shade700;
              if (rol == 'desarrollador') {
                iconRol = Icons.terminal;
                colorRol = Colors.purple;
              } else if (rol == 'admin') {
                iconRol = Icons.admin_panel_settings;
                colorRol = Colors.pink;
              }

              return ListTile(
                leading: CircleAvatar(
                  backgroundColor: colorRol.withOpacity(0.15),
                  child: Icon(iconRol, color: colorRol),
                ),
                title: Text(data['nombre'] ?? 'Sin nombre', style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('Código: ${data['usuario']} | Rol: $rol'),
                trailing: IconButton(
                  icon: const Icon(Icons.edit, color: AppColors.primary),
                  tooltip: 'Editar Datos',
                  onPressed: () => _mostrarEdicionUsuario(doc),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

// ==========================================
// PANTALLA 1: FORMULARIO DEL CLIENTE (CON REGISTRO SIN PEDIDO)
// ==========================================
class FormularioScreen extends StatefulWidget {
  final String nombreUsuario, codigoUsuario, rolUsuario;

  const FormularioScreen({
    super.key,
    required this.nombreUsuario,
    required this.codigoUsuario,
    required this.rolUsuario,
  });

  @override
  State<FormularioScreen> createState() => _FormularioScreenState();
}

class _FormularioScreenState extends State<FormularioScreen> {
  final _formKey = GlobalKey<FormState>();

  final nombreCtrl = TextEditingController();
  final rifCtrl = TextEditingController();
  final direccionCtrl = TextEditingController();
  final observacionesCtrl = TextEditingController();

  List<Map<String, dynamic>> _clientesExistentes = [];
  bool _validandoCliente = false;

  @override
  void initState() {
    super.initState();
    _cargarClientesParaAutocompletado();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      NovedadesHelper.verificarYMostrarNovedades(
        context: context,
        isMounted: () => mounted,
      );
    });
  }

  @override
  void dispose() {
    nombreCtrl.dispose();
    rifCtrl.dispose();
    direccionCtrl.dispose();
    observacionesCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargarClientesParaAutocompletado() async {
    try {
      Query query = FirebaseFirestore.instance.collection('clientes');
      if (widget.rolUsuario == 'vendedor') {
        query = query.where('vendedor_codigo', isEqualTo: widget.codigoUsuario);
      }
      final snap = await query.get();
      if (mounted) {
        setState(() {
          _clientesExistentes = snap.docs.map((d) => d.data() as Map<String, dynamic>).toList();
        });
      }
    } catch (e) {
      debugPrint("Error cargando clientes: $e");
    }
  }

  void _mostrarSelectorClientesModal() {
    final searchFilterCtrl = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final query = searchFilterCtrl.text.trim().toLowerCase();
            final filtrados = _clientesExistentes.where((cli) {
              final nom = (cli['nombre'] ?? '').toString().toLowerCase();
              final r = (cli['rif'] ?? '').toString().toLowerCase();
              return nom.contains(query) || r.contains(query);
            }).toList();

            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom,
                left: 16,
                right: 16,
                top: 16,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.75,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Seleccionar Cliente',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.pink),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    Card(
                      color: Colors.pink.shade50,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: const BorderSide(color: Colors.pink, width: 1.5),
                      ),
                      child: ListTile(
                        leading: const CircleAvatar(
                          backgroundColor: Colors.pink,
                          child: Icon(Icons.person_add, color: Colors.white),
                        ),
                        title: const Text(
                          '➕ REGISTRAR CLIENTE NUEVO',
                          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.pink),
                        ),
                        subtitle: const Text('Limpiar campos para escribir un cliente nuevo desde cero'),
                        onTap: () {
                          Navigator.pop(ctx);
                          setState(() {
                            nombreCtrl.clear();
                            rifCtrl.clear();
                            direccionCtrl.clear();
                            observacionesCtrl.clear();
                          });
                        },
                      ),
                    ),
                    const SizedBox(height: 10),

                    TextField(
                      controller: searchFilterCtrl,
                      decoration: const InputDecoration(
                        hintText: 'Buscar en mis clientes...',
                        prefixIcon: Icon(Icons.search, color: Colors.pink),
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (val) => setModalState(() {}),
                    ),
                    const SizedBox(height: 10),

                    Expanded(
                      child: filtrados.isEmpty
                          ? const Center(
                              child: Text('No hay clientes registrados con este nombre', style: TextStyle(color: Colors.grey)),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              itemCount: filtrados.length,
                              separatorBuilder: (_, __) => const Divider(height: 1),
                              itemBuilder: (context, index) {
                                final cli = filtrados[index];
                                final nom = cli['nombre']?.toString() ?? 'Sin nombre';
                                final r = cli['rif']?.toString() ?? 'N/A';
                                final cod = cli['codigo_cliente']?.toString() ?? 'S/C';

                                return ListTile(
                                  leading: CircleAvatar(
                                    backgroundColor: Colors.blue.shade50,
                                    child: const Icon(Icons.store, color: Colors.blue),
                                  ),
                                  title: Text(nom, style: const TextStyle(fontWeight: FontWeight.bold)),
                                  subtitle: Text('RIF: $r | Cód: $cod'),
                                  trailing: const Icon(Icons.check_circle_outline, color: Colors.pink),
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    setState(() {
                                      nombreCtrl.text = nom;
                                      rifCtrl.text = r;
                                      direccionCtrl.text = cli['direccion']?.toString() ?? '';
                                    });
                                  },
                                );
                              },
                            ),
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

  void _cerrarSesionVendedor() {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (context) => const LoginScreen()),
    );
  }

  void _limpiarFormulario() {
    nombreCtrl.clear();
    rifCtrl.clear();
    direccionCtrl.clear();
    observacionesCtrl.clear();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Formulario reiniciado')),
    );
  }

  // REGISTRO DE CLIENTES INDEPENDIENTE (SIN PEDIDO)
  Future<void> _guardarClienteSinPedido() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _validandoCliente = true);
    String nombreCliente = nombreCtrl.text.trim();
    String rifNormalizado = rifCtrl.text.trim().toUpperCase().replaceAll(' ', '');

    try {
      final docCliente = await FirebaseFirestore.instance.collection('clientes').doc(rifNormalizado).get();

      if (!mounted) return;

      if (docCliente.exists) {
        final data = docCliente.data()!;
        String vendedorOriginal = data['vendedor_codigo'] ?? '';
        String nombreVendedorOriginal = data['vendedor_nombre'] ?? 'Otro vendedor';

        if (vendedorOriginal != widget.codigoUsuario && widget.rolUsuario == 'vendedor') {
          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Cliente Asignado', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
              content: Text(
                'Este cliente ya pertenece a la cartera de:\n\n'
                '• Vendedor: $nombreVendedorOriginal\n'
                '• Código: $vendedorOriginal\n\n'
                'No puedes registrar clientes asignados a otro vendedor.',
              ),
              actions: [
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.pink),
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Entendido', style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          );
          return;
        } else {
          await FirebaseFirestore.instance.collection('clientes').doc(rifNormalizado).update({
            'nombre': nombreCliente,
            'direccion': direccionCtrl.text.trim(),
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Datos del cliente $nombreCliente actualizados en tu cartera'), backgroundColor: Colors.blue.shade700),
          );
          _limpiarFormulario();
          await _cargarClientesParaAutocompletado();
          return;
        }
      }

      String nuevoCodigo = await _generarCodigoCliente();
      await FirebaseFirestore.instance.collection('clientes').doc(rifNormalizado).set({
        'codigo_cliente': nuevoCodigo,
        'rif': rifNormalizado,
        'nombre': nombreCliente,
        'direccion': direccionCtrl.text.trim(),
        'vendedor_codigo': widget.codigoUsuario,
        'vendedor_nombre': widget.nombreUsuario,
        'fecha_creacion': FieldValue.serverTimestamp(),
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('¡Cliente $nombreCliente registrado con éxito (Cód: $nuevoCodigo)!'),
            backgroundColor: Colors.green.shade700,
            duration: const Duration(seconds: 4),
          ),
        );
        _limpiarFormulario();
        await _cargarClientesParaAutocompletado();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al guardar cliente: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _validandoCliente = false);
    }
  }

  Future<void> _procesarYContinuar() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _validandoCliente = true);
    String nombreCliente = nombreCtrl.text.trim();
    String rifNormalizado = rifCtrl.text.trim().toUpperCase().replaceAll(' ', '');
    String codigoClienteAsignado = '';

    try {
      final docCliente = await FirebaseFirestore.instance.collection('clientes').doc(rifNormalizado).get();

      if (!mounted) return;

      if (docCliente.exists) {
        final data = docCliente.data()!;
        String vendedorOriginal = data['vendedor_codigo'] ?? '';
        String nombreVendedorOriginal = data['vendedor_nombre'] ?? 'Otro vendedor';
        codigoClienteAsignado = data['codigo_cliente'] ?? 'S/C';

        if (vendedorOriginal != widget.codigoUsuario && widget.rolUsuario == 'vendedor') {
          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Cliente Asignado', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
              content: Text(
                'Este cliente ya pertenece a la cartera de:\n\n'
                '• Vendedor: $nombreVendedorOriginal\n'
                '• Código: $vendedorOriginal\n\n'
                'No puedes registrar pedidos a clientes asignados a otro vendedor.',
              ),
              actions: [
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.pink),
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Entendido', style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          );
          return;
        }
      } else {
        codigoClienteAsignado = await _generarCodigoCliente();
        await FirebaseFirestore.instance.collection('clientes').doc(rifNormalizado).set({
          'codigo_cliente': codigoClienteAsignado,
          'rif': rifNormalizado,
          'nombre': nombreCliente,
          'direccion': direccionCtrl.text.trim(),
          'vendedor_codigo': widget.codigoUsuario,
          'vendedor_nombre': widget.nombreUsuario,
          'fecha_creacion': FieldValue.serverTimestamp(),
        });
      }

      final pedidosCliente = await FirebaseFirestore.instance
          .collection('pedidos')
          .where('cliente_rif', isEqualTo: rifNormalizado)
          .get();

      final pedidosSinPagar = pedidosCliente.docs.where((doc) {
        final estatus = doc.data()['estatus']?.toString() ?? 'Procesado';
        return estatus != 'Pagado' && estatus != 'Cancelado';
      }).toList();

      bool fueAutorizadoPorExcepcion = false;
      String? tokenExcepcion;

      if (pedidosSinPagar.isNotEmpty && widget.rolUsuario == 'vendedor') {
        double montoPendiente = 0;
        for (var p in pedidosSinPagar) {
          montoPendiente += (p.data()['total_pagar'] as num?)?.toDouble() ?? 0.0;
        }

        if (!mounted) return;

        final resultado = await AutorizacionCreditoDialog.mostrar(
          context: context,
          clienteNombre: nombreCliente,
          clienteRif: rifNormalizado,
          clienteCodigo: codigoClienteAsignado,
          vendedorNombre: widget.nombreUsuario,
          vendedorCodigo: widget.codigoUsuario,
          rolUsuario: widget.rolUsuario,
          montoDeuda: montoPendiente,
          pedidosSinPagar: pedidosSinPagar,
        );

        if (resultado == null || resultado['aprobado'] != true) {
          return;
        }

        fueAutorizadoPorExcepcion = true;
        tokenExcepcion = resultado['token']?.toString();
      }

      if (!mounted) return;

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => CatalogoScreen(
            codigoCliente: codigoClienteAsignado,
            cliente: nombreCliente,
            rif: rifNormalizado,
            direccion: direccionCtrl.text.trim(),
            observaciones: observacionesCtrl.text.trim(),
            vendedor: widget.nombreUsuario,
            vendedorCodigo: widget.codigoUsuario,
            rolUsuario: widget.rolUsuario,
            autorizacionExcepcion: fueAutorizadoPorExcepcion,
            autorizacionToken: tokenExcepcion,
          ),
        ),
      );

    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error al validar cliente: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _validandoCliente = false);
    }
  }

  Widget _buildAccionVendedorCard({
    required String titulo,
    required IconData icono,
    required Color color,
    required Color bgColor,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: bgColor,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icono, color: color, size: 20),
                ),
                const SizedBox(height: 6),
                Text(
                  titulo,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    bool esAdminODev = widget.rolUsuario != 'vendedor';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(esAdminODev ? 'Pedido (${widget.rolUsuario})' : 'Datos del Pedido'),
        actions: [
          IconButton(
            tooltip: 'Cerrar Sesión',
            icon: const Icon(Icons.logout, color: AppColors.textSecondary),
            onPressed: _cerrarSesionVendedor,
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Form(
          key: _formKey,
          child: ListView(
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14.0),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.primarySoft,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.badge_outlined, color: AppColors.primary),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.nombreUsuario.toUpperCase(),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'CÓDIGO: ${widget.codigoUsuario}',
                              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              Row(
                children: [
                  _buildAccionVendedorCard(
                    titulo: 'Mis Pedidos',
                    icono: Icons.receipt_long_outlined,
                    color: AppColors.primary,
                    bgColor: AppColors.primarySoft,
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => GestionPedidosScreen(
                            codigoUsuario: widget.codigoUsuario,
                            nombreUsuario: widget.nombreUsuario,
                            rolUsuario: widget.rolUsuario,
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 10),
                  _buildAccionVendedorCard(
                    titulo: 'Cobranza',
                    icono: Icons.payments_outlined,
                    color: AppColors.secondary,
                    bgColor: AppColors.secondarySoft,
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => CobranzaScreen(
                            codigoUsuario: widget.codigoUsuario,
                            nombreUsuario: widget.nombreUsuario,
                            rolUsuario: widget.rolUsuario,
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 10),
                  _buildAccionVendedorCard(
                    titulo: 'Limpiar',
                    icono: Icons.cleaning_services_outlined,
                    color: AppColors.textSecondary,
                    bgColor: AppColors.background,
                    onTap: _limpiarFormulario,
                  ),
                ],
              ),
              const SizedBox(height: 18),

              const Text(
                'INFORMACIÓN DEL CLIENTE',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(height: 10),

              TextFormField(
                controller: nombreCtrl,
                decoration: InputDecoration(
                  labelText: 'Nombre del Cliente / Empresa',
                  hintText: 'Toca el botón o escribe aquí...',
                  prefixIcon: const Icon(Icons.person_search, color: AppColors.primary),
                  suffixIcon: IconButton(
                    tooltip: 'Desplegable de Clientes',
                    icon: const Icon(Icons.arrow_drop_down_circle, color: AppColors.primary, size: 28),
                    onPressed: _mostrarSelectorClientesModal,
                  ),
                  border: const OutlineInputBorder(),
                ),
                onTap: () {
                  if (nombreCtrl.text.isEmpty) {
                    _mostrarSelectorClientesModal();
                  }
                },
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Requerido' : null,
              ),
              const SizedBox(height: 12),

              TextFormField(
                controller: rifCtrl,
                decoration: const InputDecoration(
                  labelText: 'RIF / Cédula del Cliente',
                  hintText: 'Ej: J-12345678 o V-12345678',
                  prefixIcon: Icon(Icons.credit_card, color: AppColors.primary),
                  border: OutlineInputBorder(),
                ),
                validator: (v) => v!.isEmpty ? 'El RIF o cédula es obligatorio' : null,
              ),
              const SizedBox(height: 12),

              TextFormField(
                controller: direccionCtrl,
                decoration: const InputDecoration(
                  labelText: 'Dirección de Despacho',
                  prefixIcon: Icon(Icons.location_on_outlined, color: AppColors.primary),
                  border: OutlineInputBorder(),
                ),
                maxLines: 2,
                validator: (v) => v!.isEmpty ? 'Requerido' : null,
              ),
              const SizedBox(height: 12),

              TextFormField(
                controller: observacionesCtrl,
                decoration: const InputDecoration(
                  labelText: 'Observaciones de Despacho',
                  prefixIcon: Icon(Icons.note_alt_outlined, color: AppColors.primary),
                  border: OutlineInputBorder(),
                ),
              ),

              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        backgroundColor: AppColors.surface,
                        foregroundColor: AppColors.secondary,
                        side: const BorderSide(color: AppColors.secondary, width: 1.4),
                        minimumSize: const Size(double.infinity, 50),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                      ),
                      icon: const Icon(Icons.person_add_alt_1_outlined, size: 19),
                      label: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'Agregar sin pedido',
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                        ),
                      ),
                      onPressed: _validandoCliente ? null : _guardarClienteSinPedido,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(double.infinity, 50),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                      ),
                      icon: _validandoCliente
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.shopping_bag_outlined, size: 19),
                      label: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'Ir a catálogo',
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                        ),
                      ),
                      onPressed: _validandoCliente ? null : _procesarYContinuar,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ==========================================
// PANTALLA 2: CATÁLOGO Y GUARDADO DE PEDIDOS (HOTELERÍA NUMÉRICA + BOTÓN TODOS AL FINAL)
// ==========================================
class CatalogoScreen extends StatefulWidget {
  final String codigoCliente, cliente, rif, direccion, observaciones, vendedor, vendedorCodigo, rolUsuario;
  final bool autorizacionExcepcion;
  final String? autorizacionToken;

  const CatalogoScreen({
    super.key,
    required this.codigoCliente,
    required this.cliente,
    required this.rif,
    required this.direccion,
    required this.observaciones,
    required this.vendedor,
    required this.vendedorCodigo,
    required this.rolUsuario,
    this.autorizacionExcepcion = false,
    this.autorizacionToken,
  });

  @override
  State<CatalogoScreen> createState() => _CatalogoScreenState();
}

class _CatalogoScreenState extends State<CatalogoScreen> {
  Map<Producto, int> carrito = {};
  bool generandoPDF = false;
  String _marcaFiltro = 'Todos';

  List<Producto> get productosFiltrados {
    if (_marcaFiltro == 'Todos') return catalogoSoe;
    return catalogoSoe.where((p) => p.marca == _marcaFiltro).toList();
  }

  int get totalUnidades {
    int total = 0;
    for (var cantidad in carrito.values) {
      total += cantidad;
    }
    return total;
  }

  int get totalCajasSoe {
    int u = 0;
    carrito.forEach((p, cant) {
      if (p.marca == 'SOE') u += cant;
    });
    return (u / 36).ceil();
  }

  int get totalBultosKabellitos {
    int u = 0;
    carrito.forEach((p, cant) {
      if (p.marca == 'Kabellitos') u += cant;
    });
    return (u / 12).ceil();
  }

  double get totalPagar {
    double total = 0;
    carrito.forEach((producto, cantidad) {
      total += producto.precio * cantidad;
    });
    return total;
  }

  // REGLA COMERCIAL ACTUALIZADA:
  // Kabellitos y Hotelería no tienen mínimo de compra (venta libre desde 1 unidad).
  // Solo la marca SOE requiere un mínimo de 12 unidades si está presente en el pedido.
  bool get cumpleMinimo {
    if (totalUnidades == 0) return false;
    int unidadesSoe = 0;
    carrito.forEach((p, cant) {
      if (p.marca == 'SOE') unidadesSoe += cant;
    });
    if (unidadesSoe > 0 && unidadesSoe < 12) return false;
    return true;
  }

  int get unidadesSoeEnCarrito {
    int u = 0;
    carrito.forEach((p, cant) {
      if (p.marca == 'SOE') u += cant;
    });
    return u;
  }

  Future<void> _generarYCompartirPDF() async {
    if (generandoPDF) return;

    setState(() => generandoPDF = true);

    try {
      int numCorrelativo = await _obtenerSiguienteNumeroPedido();
      String numeroPedido = "#${numCorrelativo.toString().padLeft(4, '0')}";
      String fechaActual = formatearFechaHora(DateTime.now());

      final pdf = pw.Document();

      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          build: (pw.Context context) {
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('PEDIDO SOE COSMÉTICOS', style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold, color: PdfColors.pink700)),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text(numeroPedido, style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, color: PdfColors.black)),
                        pw.SizedBox(height: 3),
                        pw.Text('Fecha: $fechaActual', style: pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
                      ],
                    ),
                  ],
                ),
                pw.SizedBox(height: 15),

                pw.Text('CLIENTE: ${widget.cliente}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                pw.Text('CÓDIGO CLIENTE: ${widget.codigoCliente} | RIF: ${widget.rif}'),
                pw.Text('DIRECCIÓN: ${widget.direccion}'),
                if (widget.observaciones.isNotEmpty) pw.Text('OBSERVACIONES: ${widget.observaciones}'),
                pw.SizedBox(height: 10),
                pw.Text('VENDEDOR: ${widget.vendedor} (CÓD: ${widget.vendedorCodigo})'),
                pw.Divider(),
                pw.SizedBox(height: 10),

                pw.TableHelper.fromTextArray(
                  headers: ['Producto (Especificación)', 'Línea', 'Cant.', 'Precio U.', 'Subtotal'],
                  headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                  headerDecoration: const pw.BoxDecoration(color: PdfColors.pink),
                  data: carrito.entries.map((e) => [
                    e.key.nombreDespacho,
                    e.key.marca,
                    e.value.toString(),
                    '\$${e.key.precio.toStringAsFixed(2)}',
                    '\$${(e.key.precio * e.value).toStringAsFixed(2)}'
                  ]).toList(),
                ),

                pw.SizedBox(height: 18),
                pw.Align(
                  alignment: pw.Alignment.centerRight,
                  child: pw.Text('TOTAL A PAGAR: \$${totalPagar.toStringAsFixed(2)}', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
                ),
                pw.SizedBox(height: 15),
                pw.Text('DESGLOSE LOGÍSTICO DESPACHO:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12)),
                pw.SizedBox(height: 4),
                pw.Text('• Total Unidades Netas: $totalUnidades', style: const pw.TextStyle(fontSize: 11)),
                if (totalCajasSoe > 0)
                  pw.Text('• Cajas SOE (36 und): $totalCajasSoe', style: const pw.TextStyle(fontSize: 11)),
                if (totalBultosKabellitos > 0)
                  pw.Text('• Bultos Kabellitos (12 und / docena): $totalBultosKabellitos', style: const pw.TextStyle(fontSize: 11)),
              ],
            );
          },
        ),
      );

      final pdfBytes = Uint8List.fromList(await pdf.save());

      List<Map<String, dynamic>> listaProductos = [];
      carrito.forEach((producto, cantidad) {
        listaProductos.add({
          'nombre': producto.nombre,
          'nombre_despacho': producto.nombreDespacho,
          'marca': producto.marca,
          'cantidad': cantidad,
          'precio': producto.precio,
          'subtotal': cantidad * producto.precio,
        });
      });

      await FirebaseFirestore.instance.collection('pedidos').add({
        'numero_pedido': numeroPedido,
        'correlativo': numCorrelativo,
        'codigo_cliente': widget.codigoCliente,
        'cliente': widget.cliente,
        'cliente_rif': widget.rif,
        'direccion': widget.direccion,
        'observaciones': widget.observaciones,
        'vendedor': widget.vendedor,
        'vendedor_codigo': widget.vendedorCodigo,
        'total_pagar': totalPagar,
        'total_barras': totalUnidades,
        'total_unidades': totalUnidades,
        'total_cajas_soe': totalCajasSoe,
        'total_bultos_kabellitos': totalBultosKabellitos,
        'total_cajas': totalCajasSoe + totalBultosKabellitos,
        'estatus': 'Procesado',
        'fecha': FieldValue.serverTimestamp(),
        'productos': listaProductos,
        if (widget.autorizacionExcepcion) ...{
          'autorizacion_excepcion': true,
          'token_autorizacion': widget.autorizacionToken,
          'autorizado_por': 'Gerencia',
          'fecha_autorizacion': FieldValue.serverTimestamp(),
        },
      });

      if (widget.autorizacionExcepcion && widget.autorizacionToken != null) {
        try {
          await FirebaseFirestore.instance
              .collection('solicitudes_autorizacion')
              .doc(widget.autorizacionToken)
              .update({
            'usado': true,
            'pedido_numero': numeroPedido,
            'fecha_uso': FieldValue.serverTimestamp(),
          });
        } catch (e) {
          debugPrint('Error actualizando token de autorización: $e');
        }
      }

      await _compartirArchivoBytes(
        bytes: pdfBytes,
        nombreArchivo: 'Pedido_${numeroPedido.replaceAll('#', '')}_${widget.cliente.replaceAll(" ", "_")}.pdf',
        mimeType: 'application/pdf',
        texto: 'Adjunto pedido $numeroPedido de ${widget.cliente}',
        asunto: 'Pedido $numeroPedido - SOE Cosméticos',
      );

      if (mounted) {
        setState(() {
          carrito.clear();
          generandoPDF = false;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('¡Pedido $numeroPedido registrado con éxito!'),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 3),
          ),
        );

        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        setState(() => generandoPDF = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al procesar el pedido: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Widget _buildBotonMarca({
    required String titulo,
    required String valor,
    required Color colorActivo,
    required Color colorInactivo,
    required Color colorTextoActivo,
    required Color colorTextoInactivo,
  }) {
    bool seleccionado = _marcaFiltro == valor;
    return Padding(
      padding: const EdgeInsets.only(right: 8.0),
      child: Material(
        color: seleccionado ? colorActivo : colorInactivo,
        borderRadius: BorderRadius.circular(20),
        elevation: seleccionado ? 2 : 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () {
            setState(() => _marcaFiltro = valor);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: seleccionado ? colorActivo : Colors.grey.shade300,
                width: 1.2,
              ),
            ),
            child: Text(
              titulo,
              style: TextStyle(
                color: seleccionado ? colorTextoActivo : colorTextoInactivo,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final listaActual = productosFiltrados;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Inventario'),
        actions: [
          IconButton(
            tooltip: 'Mis Ventas (Excel)',
            icon: const Icon(Icons.download_for_offline, color: Colors.pink),
            onPressed: () => exportarReporteExcel(
              context: context,
              filtroVendedorCodigo: widget.rolUsuario == 'vendedor' ? widget.vendedorCodigo : null,
              tituloReporte: widget.vendedorCodigo,
            ),
          ),
          IconButton(
            tooltip: 'Salir de la app',
            icon: const Icon(Icons.power_settings_new, color: Colors.pink),
            onPressed: () => confirmarSalidaApp(context),
          ),
        ],
      ),
      body: Column(
        children: [
          // BARRA SUPERIOR: EL BOTÓN "TODOS" AHORA ESTÁ AL FINAL
          Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildBotonMarca(
                    titulo: 'SOE Cosméticos',
                    valor: 'SOE',
                    colorActivo: Colors.pink,
                    colorInactivo: Colors.pink.shade50,
                    colorTextoActivo: Colors.white,
                    colorTextoInactivo: Colors.pink.shade900,
                  ),
                  _buildBotonMarca(
                    titulo: 'Kabellitos',
                    valor: 'Kabellitos',
                    colorActivo: const Color(0xFF66BB6A),
                    colorInactivo: const Color(0xFFE8F5E9),
                    colorTextoActivo: Colors.white,
                    colorTextoInactivo: const Color(0xFF1B5E20),
                  ),
                  _buildBotonMarca(
                    titulo: '🏨 Hotelería',
                    valor: 'Hotelería',
                    colorActivo: const Color(0xFF1565C0),
                    colorInactivo: const Color(0xFFE3F2FD),
                    colorTextoActivo: Colors.white,
                    colorTextoInactivo: const Color(0xFF0D47A1),
                  ),
                  // BOTÓN NEGRO DE TODOS MOVIDO AL FINAL
                  _buildBotonMarca(
                    titulo: 'Todos',
                    valor: 'Todos',
                    colorActivo: Colors.black,
                    colorInactivo: Colors.grey.shade100,
                    colorTextoActivo: Colors.white,
                    colorTextoInactivo: Colors.black87,
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),

          // LISTA DE PRODUCTOS DEL CATÁLOGO
          Expanded(
            child: listaActual.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24.0),
                      child: Text(
                        'No hay productos registrados en esta sección',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.grey),
                      ),
                    ),
                  )
                : ListView.builder(
                    itemCount: listaActual.length,
                    itemBuilder: (context, index) {
                      final producto = listaActual[index];
                      final cantidad = carrito[producto] ?? 0;

                      Color colorBadge = Colors.pink;
                      Color bgBadge = Colors.pink.shade50;
                      if (producto.marca == 'Kabellitos') {
                        colorBadge = const Color(0xFF2E7D32);
                        bgBadge = const Color(0xFFE8F5E9);
                      } else if (producto.marca == 'Hotelería') {
                        colorBadge = const Color(0xFF1565C0);
                        bgBadge = const Color(0xFFE3F2FD);
                      }

                      return Card(
                        margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        child: Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: bgBadge,
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            producto.marca,
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                              color: colorBadge,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          producto.categoria,
                                          style: TextStyle(color: Colors.grey.shade600, fontSize: 11),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      producto.nombre,
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                    ),
                                    Text(
                                      producto.marca == 'Hotelería'
                                          ? '\$${producto.precio.toStringAsFixed(2)} / und'
                                          : '\$${producto.precio.toStringAsFixed(2)} / und (Bulto: ${producto.unidadesPorBulto}u)',
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.green),
                                    ),
                                  ],
                                ),
                              ),

                              // EN HOTELERÍA SE ELIMINAN LOS BOTONES + Y -
                              if (producto.marca == 'Hotelería')
                                GestureDetector(
                                  onTap: () {
                                    TextEditingController controller = TextEditingController(
                                      text: cantidad > 0 ? cantidad.toString() : '',
                                    );
                                    showDialog(
                                      context: context,
                                      builder: (context) {
                                        return AlertDialog(
                                          title: Text(producto.nombre),
                                          content: TextField(
                                            controller: controller,
                                            keyboardType: TextInputType.number,
                                            autofocus: true,
                                            decoration: const InputDecoration(
                                              labelText: 'Cantidad de unidades (Mín. 100)',
                                              hintText: 'Ej: 100, 200, 500...',
                                              helperText: 'En hotelería se pide por volumen',
                                              border: OutlineInputBorder(),
                                            ),
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () => Navigator.pop(context),
                                              child: const Text('Cancelar'),
                                            ),
                                            ElevatedButton(
                                              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1565C0)),
                                              onPressed: () {
                                                int nuevaCantidad = int.tryParse(controller.text) ?? 0;
                                                setState(() {
                                                  if (nuevaCantidad > 0) {
                                                    carrito[producto] = nuevaCantidad;
                                                  } else {
                                                    carrito.remove(producto);
                                                  }
                                                });
                                                Navigator.pop(context);
                                              },
                                              child: const Text('Aceptar', style: TextStyle(color: Colors.white)),
                                            ),
                                          ],
                                        );
                                      },
                                    );
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                    decoration: BoxDecoration(
                                      color: cantidad > 0 ? const Color(0xFFE3F2FD) : Colors.grey.shade100,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: cantidad > 0 ? const Color(0xFF1565C0) : Colors.grey.shade400,
                                        width: 1.5,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.edit_note, size: 20, color: cantidad > 0 ? const Color(0xFF1565C0) : Colors.grey.shade700),
                                        const SizedBox(width: 6),
                                        Text(
                                          cantidad > 0 ? '$cantidad' : '0',
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold,
                                            color: cantidad > 0 ? const Color(0xFF1565C0) : Colors.black87,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              else
                                Row(
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.remove_circle_outline, color: Colors.red),
                                      onPressed: cantidad > 0
                                          ? () {
                                              setState(() {
                                                carrito[producto] = cantidad - 1;
                                                if (carrito[producto] == 0) carrito.remove(producto);
                                              });
                                            }
                                          : null,
                                    ),
                                    GestureDetector(
                                      onTap: () {
                                        TextEditingController controller = TextEditingController(
                                          text: cantidad > 0 ? cantidad.toString() : '',
                                        );
                                        showDialog(
                                          context: context,
                                          builder: (context) {
                                            return AlertDialog(
                                              title: Text(producto.nombre),
                                              content: TextField(
                                                controller: controller,
                                                keyboardType: TextInputType.number,
                                                autofocus: true,
                                                decoration: InputDecoration(
                                                  labelText: 'Cantidad de unidades',
                                                  hintText: 'Ej: ${producto.unidadesPorBulto > 1 ? producto.unidadesPorBulto : 12}',
                                                  helperText: producto.unidadesPorBulto > 1 ? '1 bulto = ${producto.unidadesPorBulto} unidades' : null,
                                                  border: const OutlineInputBorder(),
                                                ),
                                              ),
                                              actions: [
                                                TextButton(
                                                  onPressed: () => Navigator.pop(context),
                                                  child: const Text('Cancelar'),
                                                ),
                                                ElevatedButton(
                                                  onPressed: () {
                                                    int nuevaCantidad = int.tryParse(controller.text) ?? 0;
                                                    setState(() {
                                                      if (nuevaCantidad > 0) {
                                                        carrito[producto] = nuevaCantidad;
                                                      } else {
                                                        carrito.remove(producto);
                                                      }
                                                    });
                                                    Navigator.pop(context);
                                                  },
                                                  child: const Text('Aceptar'),
                                                ),
                                              ],
                                            );
                                          },
                                        );
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                        decoration: BoxDecoration(
                                          color: Colors.grey.shade200,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          '$cantidad',
                                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.add_circle_outline, color: Colors.green),
                                      onPressed: () => setState(() => carrito[producto] = cantidad + 1),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      bottomNavigationBar: totalUnidades > 0
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black12,
                        blurRadius: 10,
                        offset: Offset(0, -3),
                      )
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Unidades: $totalUnidades', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                          Text('Total: \$${totalPagar.toStringAsFixed(2)}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Colors.green)),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            totalCajasSoe > 0 ? 'SOE: $totalCajasSoe caja(s)' : '',
                            style: const TextStyle(fontSize: 12, color: Colors.pink, fontWeight: FontWeight.w600),
                          ),
                          Text(
                            totalBultosKabellitos > 0 ? 'Kabellitos: $totalBultosKabellitos bulto(s)' : '',
                            style: const TextStyle(fontSize: 12, color: Color(0xFF2E7D32), fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: cumpleMinimo ? Colors.green : Colors.grey,
                          minimumSize: const Size(double.infinity, 50),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: cumpleMinimo && !generandoPDF ? _generarYCompartirPDF : null,
                        child: generandoPDF
                            ? const CircularProgressIndicator(color: Colors.white)
                            : Text(
                                cumpleMinimo
                                    ? 'GENERAR PEDIDO Y PDF'
                                    : 'Faltan ${12 - unidadesSoeEnCarrito} und. de SOE (Mín. 12)',
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          : null,
    );
  }
}

import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:flutter/material.dart';
import 'app_theme.dart';
import 'file_download_helper.dart';

class EstadisticasPedidosScreen extends StatefulWidget {
  const EstadisticasPedidosScreen({super.key});

  @override
  State<EstadisticasPedidosScreen> createState() => _EstadisticasPedidosScreenState();
}

class _EstadisticasPedidosScreenState extends State<EstadisticasPedidosScreen> {
  static const List<String> _mesesNombres = [
    'Enero',
    'Febrero',
    'Marzo',
    'Abril',
    'Mayo',
    'Junio',
    'Julio',
    'Agosto',
    'Septiembre',
    'Octubre',
    'Noviembre',
    'Diciembre',
  ];

  String _periodoFiltro = 'Este Mes';
  late DateTime _mesAnteriorSeleccionado;
  String _vendedorFiltro = 'TODOS';

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _mesAnteriorSeleccionado = DateTime(now.year, now.month - 1, 1);
  }

  List<DateTime> _obtenerMesesAnteriores(List<QueryDocumentSnapshot> docs) {
    final now = DateTime.now();
    final currentMonthStart = DateTime(now.year, now.month, 1);
    final Set<DateTime> meses = {};

    for (int i = 1; i <= 12; i++) {
      meses.add(DateTime(now.year, now.month - i, 1));
    }

    for (final doc in docs) {
      final data = doc.data() as Map<String, dynamic>;
      final t = data['fecha'] as Timestamp?;
      if (t == null) continue;
      final d = t.toDate();
      final m = DateTime(d.year, d.month, 1);
      if (m.isBefore(currentMonthStart)) {
        meses.add(m);
      }
    }

    final lista = meses.toList()..sort((a, b) => b.compareTo(a));
    return lista;
  }

  String _formatearMes(DateTime m) {
    return '${_mesesNombres[m.month - 1]} ${m.year}';
  }

  bool _esCancelado(dynamic estatus) {
    final st = estatus?.toString().trim().toLowerCase() ?? '';
    return st == 'cancelado' || st == 'anulado';
  }

  String _limpiarNombreArchivo(String texto) {
    return texto
        .trim()
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '');
  }

  String _formatearFechaCorta(Timestamp? t) {
    if (t == null) return 'Sin fecha';
    final d = t.toDate();
    final dd = d.day.toString().padLeft(2, '0');
    final mm = d.month.toString().padLeft(2, '0');
    final hh = d.hour.toString().padLeft(2, '0');
    final min = d.minute.toString().padLeft(2, '0');
    return '$dd/$mm/${d.year} $hh:$min';
  }

  Future<void> _exportarExcelEstadisticas({
    required String tipo,
    required List<QueryDocumentSnapshot> allDocs,
  }) async {
    try {
      final String etiquetaPeriodo = _periodoFiltro == 'Mes Anterior'
          ? _formatearMes(_mesAnteriorSeleccionado)
          : _periodoFiltro;
      final String sufijoPeriodo = _limpiarNombreArchivo(etiquetaPeriodo);

      final List<QueryDocumentSnapshot> docsPeriodo = [];
      final Map<String, _ResumenVendedor> resumenVendedores = {};

      int totalValidos = 0;
      int procesados = 0;
      int preparados = 0;
      int despachados = 0;
      int pagados = 0;
      double totalFacturado = 0.0;
      double totalCobrado = 0.0;

      for (final doc in allDocs) {
        final data = doc.data() as Map<String, dynamic>;
        if (_esCancelado(data['estatus'])) continue;

        final Timestamp? t = data['fecha'] as Timestamp?;
        if (t == null || !_perteneceAlPeriodo(t.toDate())) continue;

        final String codVend = (data['vendedor_codigo'] ?? 'S/C').toString().trim();
        final String nomVend = (data['vendedor'] ?? 'Vendedor').toString().trim();
        final String estatus = (data['estatus'] ?? 'Procesado').toString().trim();
        final double monto = (data['total_pagar'] as num?)?.toDouble() ?? 0.0;

        final rv = resumenVendedores.putIfAbsent(
          codVend,
          () => _ResumenVendedor(codigo: codVend, nombre: nomVend),
        );
        rv.total++;
        rv.facturado += monto;
        if (estatus == 'Procesado') rv.procesados++;
        if (estatus == 'Preparado') rv.preparados++;
        if (estatus == 'Despachado' || estatus == 'Despachados') rv.despachados++;
        if (estatus == 'Pagado') {
          rv.pagados++;
          rv.cobrado += monto;
        }

        if (_vendedorFiltro != 'TODOS' && codVend != _vendedorFiltro) {
          continue;
        }

        docsPeriodo.add(doc);
        totalValidos++;
        totalFacturado += monto;
        if (estatus == 'Procesado') procesados++;
        if (estatus == 'Preparado') preparados++;
        if (estatus == 'Despachado' || estatus == 'Despachados') despachados++;
        if (estatus == 'Pagado') {
          pagados++;
          totalCobrado += monto;
        }
      }

      final excel = Excel.createExcel();
      late String nombreArchivo;
      late String tituloTexto;

      if (tipo == 'cierre') {
        final Sheet sheet = excel['Cierre_Periodo'];
        excel.setDefaultSheet('Cierre_Periodo');
        final double efectividad = totalValidos > 0 ? (pagados / totalValidos) * 100 : 0.0;

        sheet.appendRow([
          TextCellValue('CIERRE DE ESTADÍSTICAS - SOE COSMÉTICOS'),
        ]);
        sheet.appendRow([
          TextCellValue('Período'),
          TextCellValue(etiquetaPeriodo),
        ]);
        sheet.appendRow([
          TextCellValue('Filtro Vendedor'),
          TextCellValue(_vendedorFiltro == 'TODOS' ? 'Todos los vendedores' : _vendedorFiltro),
        ]);
        sheet.appendRow([TextCellValue('')]);
        sheet.appendRow([
          TextCellValue('CONCEPTO'),
          TextCellValue('CANTIDAD'),
          TextCellValue('PORCENTAJE'),
          TextCellValue('MONTO (\$)'),
        ]);
        sheet.appendRow([
          TextCellValue('Pedidos Válidos (sin cancelados)'),
          TextCellValue('$totalValidos'),
          TextCellValue('100.0%'),
          TextCellValue(totalFacturado.toStringAsFixed(2)),
        ]);
        sheet.appendRow([
          TextCellValue('Procesados'),
          TextCellValue('$procesados'),
          TextCellValue('${(totalValidos > 0 ? (procesados / totalValidos) * 100 : 0.0).toStringAsFixed(1)}%'),
          TextCellValue(''),
        ]);
        sheet.appendRow([
          TextCellValue('Preparados'),
          TextCellValue('$preparados'),
          TextCellValue('${(totalValidos > 0 ? (preparados / totalValidos) * 100 : 0.0).toStringAsFixed(1)}%'),
          TextCellValue(''),
        ]);
        sheet.appendRow([
          TextCellValue('Despachados'),
          TextCellValue('$despachados'),
          TextCellValue('${(totalValidos > 0 ? (despachados / totalValidos) * 100 : 0.0).toStringAsFixed(1)}%'),
          TextCellValue(''),
        ]);
        sheet.appendRow([
          TextCellValue('Pagados (Cobrados)'),
          TextCellValue('$pagados'),
          TextCellValue('${efectividad.toStringAsFixed(1)}%'),
          TextCellValue(totalCobrado.toStringAsFixed(2)),
        ]);

        nombreArchivo = 'Cierre_Estadisticas_$sufijoPeriodo.xlsx';
        tituloTexto = 'Cierre de Estadísticas ($etiquetaPeriodo)';
      } else if (tipo == 'vendedores') {
        final Sheet sheet = excel['Detalle_Vendedores'];
        excel.setDefaultSheet('Detalle_Vendedores');

        sheet.appendRow([
          TextCellValue('CÓDIGO'),
          TextCellValue('VENDEDOR'),
          TextCellValue('PEDIDOS VÁLIDOS'),
          TextCellValue('PROCESADOS'),
          TextCellValue('PREPARADOS'),
          TextCellValue('DESPACHADOS'),
          TextCellValue('PAGADOS'),
          TextCellValue('% EFECTIVIDAD COBRO'),
          TextCellValue('FACTURADO (\$)'),
          TextCellValue('COBRADO (\$)'),
        ]);

        final lista = resumenVendedores.values.toList()
          ..sort((a, b) => b.facturado.compareTo(a.facturado));
        for (final rv in lista) {
          final double pct = rv.total > 0 ? (rv.pagados / rv.total) * 100 : 0.0;
          sheet.appendRow([
            TextCellValue(rv.codigo),
            TextCellValue(rv.nombre),
            TextCellValue('${rv.total}'),
            TextCellValue('${rv.procesados}'),
            TextCellValue('${rv.preparados}'),
            TextCellValue('${rv.despachados}'),
            TextCellValue('${rv.pagados}'),
            TextCellValue('${pct.toStringAsFixed(1)}%'),
            TextCellValue(rv.facturado.toStringAsFixed(2)),
            TextCellValue(rv.cobrado.toStringAsFixed(2)),
          ]);
        }

        nombreArchivo = 'Detalle_Vendedores_$sufijoPeriodo.xlsx';
        tituloTexto = 'Detalle por Vendedor ($etiquetaPeriodo)';
      } else {
        final Sheet sheet = excel['Datos_Filtrados'];
        excel.setDefaultSheet('Datos_Filtrados');

        sheet.appendRow([
          TextCellValue('N° PEDIDO'),
          TextCellValue('FECHA'),
          TextCellValue('ESTATUS'),
          TextCellValue('CÓD. CLIENTE'),
          TextCellValue('CLIENTE'),
          TextCellValue('CÓD. VENDEDOR'),
          TextCellValue('VENDEDOR'),
          TextCellValue('TOTAL (\$)'),
        ]);

        docsPeriodo.sort((a, b) {
          final tA = (a.data() as Map<String, dynamic>)['fecha'] as Timestamp?;
          final tB = (b.data() as Map<String, dynamic>)['fecha'] as Timestamp?;
          if (tA == null && tB == null) return 0;
          if (tA == null) return 1;
          if (tB == null) return -1;
          return tB.compareTo(tA);
        });

        for (final doc in docsPeriodo) {
          final data = doc.data() as Map<String, dynamic>;
          sheet.appendRow([
            TextCellValue(data['numero_pedido']?.toString() ?? '#0000'),
            TextCellValue(_formatearFechaCorta(data['fecha'] as Timestamp?)),
            TextCellValue(data['estatus']?.toString() ?? 'Procesado'),
            TextCellValue(data['codigo_cliente']?.toString() ?? 'S/C'),
            TextCellValue(data['cliente']?.toString() ?? 'N/A'),
            TextCellValue(data['vendedor_codigo']?.toString() ?? 'S/C'),
            TextCellValue(data['vendedor']?.toString() ?? 'N/A'),
            TextCellValue(((data['total_pagar'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2)),
          ]);
        }

        final String sufijoVend = _vendedorFiltro == 'TODOS'
            ? 'Todos'
            : _limpiarNombreArchivo(_vendedorFiltro);
        nombreArchivo = 'Datos_Filtrados_${sufijoPeriodo}_$sufijoVend.xlsx';
        tituloTexto = 'Datos Filtrados ($etiquetaPeriodo)';
      }

      final fileBytes = excel.save();
      if (fileBytes != null) {
        await descargarOCompartirArchivoBytes(
          bytes: Uint8List.fromList(fileBytes),
          nombreArchivo: nombreArchivo,
          mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          texto: tituloTexto,
          asunto: tituloTexto,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Excel generado: $nombreArchivo'),
              backgroundColor: AppColors.success,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al exportar Excel: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  bool _perteneceAlPeriodo(DateTime fecha) {
    final now = DateTime.now();
    switch (_periodoFiltro) {
      case 'Semana':
        final inicioSemana = now.subtract(const Duration(days: 7));
        return fecha.isAfter(inicioSemana) &&
            fecha.isBefore(now.add(const Duration(days: 1)));
      case 'Este Mes':
        return fecha.year == now.year && fecha.month == now.month;
      case 'Mes Anterior':
        return fecha.year == _mesAnteriorSeleccionado.year &&
            fecha.month == _mesAnteriorSeleccionado.month;
      case 'Trimestre':
        final int trimestreActual = ((now.month - 1) / 3).floor();
        final int trimestreFecha = ((fecha.month - 1) / 3).floor();
        return fecha.year == now.year && trimestreActual == trimestreFecha;
      case 'Año':
        return fecha.year == now.year;
      default:
        return true;
    }
  }

  List<QueryDocumentSnapshot> _ultimoSnapshotDocs = [];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Estadísticas de Pedidos'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Exportar Excel',
            icon: const Icon(Icons.download_outlined, color: AppColors.primary),
            onSelected: (opcion) {
              if (_ultimoSnapshotDocs.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('No hay datos cargados para exportar')),
                );
                return;
              }
              _exportarExcelEstadisticas(
                tipo: opcion,
                allDocs: _ultimoSnapshotDocs,
              );
            },
            itemBuilder: (context) => const [
              PopupMenuItem<String>(
                value: 'cierre',
                child: Row(
                  children: [
                    Icon(Icons.summarize_outlined, color: AppColors.primary, size: 20),
                    SizedBox(width: 10),
                    Text('Cierre del Período (Excel)'),
                  ],
                ),
              ),
              PopupMenuItem<String>(
                value: 'vendedores',
                child: Row(
                  children: [
                    Icon(Icons.badge_outlined, color: AppColors.secondary, size: 20),
                    SizedBox(width: 10),
                    Text('Detalle por Vendedor (Excel)'),
                  ],
                ),
              ),
              PopupMenuItem<String>(
                value: 'filtrados',
                child: Row(
                  children: [
                    Icon(Icons.filter_alt_outlined, color: AppColors.success, size: 20),
                    SizedBox(width: 10),
                    Text('Datos Filtrados (Excel)'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('pedidos').snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            );
          }
          if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
            return const Center(
              child: Text(
                'No hay pedidos registrados',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            );
          }

          final allDocs = snapshot.data!.docs;
          _ultimoSnapshotDocs = allDocs;
          final mesesDisponibles = _obtenerMesesAnteriores(allDocs);
          if (!mesesDisponibles.contains(_mesAnteriorSeleccionado) &&
              mesesDisponibles.isNotEmpty) {
            _mesAnteriorSeleccionado = mesesDisponibles.first;
          }

          // Mapa de vendedores disponibles (codigo -> nombre legible)
          final Map<String, String> vendedoresMap = {};
          for (final doc in allDocs) {
            final data = doc.data() as Map<String, dynamic>;
            if (_esCancelado(data['estatus'])) continue;
            final cod = (data['vendedor_codigo'] ?? '').toString().trim();
            final nom = (data['vendedor'] ?? cod).toString().trim();
            if (cod.isNotEmpty) {
              vendedoresMap[cod] = nom.isNotEmpty ? nom : cod;
            }
          }

          final vendedoresOrdenados = vendedoresMap.entries.toList()
            ..sort((a, b) => a.value.compareTo(b.value));

          if (_vendedorFiltro != 'TODOS' &&
              !vendedoresMap.containsKey(_vendedorFiltro)) {
            _vendedorFiltro = 'TODOS';
          }

          int totalCreados = 0;
          int totalProcesados = 0;
          int totalPreparados = 0;
          int totalDespachados = 0;
          int totalPagados = 0;
          double totalFacturado = 0.0;
          double totalCobrado = 0.0;

          // Métricas por vendedor en el período seleccionado (sin filtro individual)
          final Map<String, _ResumenVendedor> resumenPorVendedor = {};

          for (final doc in allDocs) {
            final data = doc.data() as Map<String, dynamic>;
            if (_esCancelado(data['estatus'])) continue;

            final Timestamp? t = data['fecha'] as Timestamp?;
            if (t == null) continue;
            if (!_perteneceAlPeriodo(t.toDate())) continue;

            final String codVend = (data['vendedor_codigo'] ?? 'S/C').toString().trim();
            final String nomVend = (data['vendedor'] ?? 'Vendedor').toString().trim();
            final String estatus = (data['estatus'] ?? 'Procesado').toString();
            final double monto = (data['total_pagar'] as num?)?.toDouble() ?? 0.0;

            final rv = resumenPorVendedor.putIfAbsent(
              codVend,
              () => _ResumenVendedor(codigo: codVend, nombre: nomVend),
            );
            rv.total++;
            rv.facturado += monto;
            if (estatus == 'Procesado') rv.procesados++;
            if (estatus == 'Preparado') rv.preparados++;
            if (estatus == 'Despachado') rv.despachados++;
            if (estatus == 'Pagado') {
              rv.pagados++;
              rv.cobrado += monto;
            }

            if (_vendedorFiltro != 'TODOS' && codVend != _vendedorFiltro) {
              continue;
            }

            totalCreados++;
            totalFacturado += monto;
            if (estatus == 'Procesado') totalProcesados++;
            if (estatus == 'Preparado') totalPreparados++;
            if (estatus == 'Despachados' || estatus == 'Despachado') totalDespachados++;
            if (estatus == 'Pagado') {
              totalPagados++;
              totalCobrado += monto;
            }
          }

          final double efectividadCobro =
              totalCreados > 0 ? (totalPagados / totalCreados) * 100 : 0.0;

          final listaVendedores = resumenPorVendedor.values.toList()
            ..sort((a, b) => b.total.compareTo(a.total));

          final String etiquetaPeriodo = _periodoFiltro == 'Mes Anterior'
              ? _formatearMes(_mesAnteriorSeleccionado)
              : _periodoFiltro;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Tarjeta de Filtros: Período + Mes Anterior + Vendedor
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'PERÍODO DE ANÁLISIS',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: ['Semana', 'Este Mes', 'Mes Anterior', 'Trimestre', 'Año']
                            .map((periodo) {
                          final bool activo = _periodoFiltro == periodo;
                          return ChoiceChip(
                            label: Text(
                              periodo,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: activo ? Colors.white : AppColors.textPrimary,
                              ),
                            ),
                            selected: activo,
                            selectedColor: AppColors.primary,
                            backgroundColor: AppColors.background,
                            side: BorderSide(
                              color: activo ? AppColors.primary : AppColors.border,
                            ),
                            showCheckmark: false,
                            onSelected: (_) => setState(() => _periodoFiltro = periodo),
                          );
                        }).toList(),
                      ),
                      if (_periodoFiltro == 'Mes Anterior') ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<DateTime>(
                          initialValue: _mesAnteriorSeleccionado,
                          decoration: const InputDecoration(
                            labelText: 'Seleccionar mes anterior',
                            prefixIcon: Icon(Icons.calendar_month_outlined, color: AppColors.secondary),
                            isDense: true,
                          ),
                          items: mesesDisponibles.map((m) {
                            return DropdownMenuItem<DateTime>(
                              value: m,
                              child: Text(_formatearMes(m)),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setState(() => _mesAnteriorSeleccionado = val);
                            }
                          },
                        ),
                      ],
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: _vendedorFiltro,
                        decoration: const InputDecoration(
                          labelText: 'Filtrar por vendedor',
                          prefixIcon: Icon(Icons.badge_outlined, color: AppColors.secondary),
                          isDense: true,
                        ),
                        items: [
                          const DropdownMenuItem<String>(
                            value: 'TODOS',
                            child: Text('Todos los vendedores'),
                          ),
                          ...vendedoresOrdenados.map((e) {
                            return DropdownMenuItem<String>(
                              value: e.key,
                              child: Text('${e.value} (${e.key})'),
                            );
                          }),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setState(() => _vendedorFiltro = val);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Métricas resumen principales
              Row(
                children: [
                  Expanded(
                    child: _buildResumenCard(
                      titulo: 'PEDIDOS VÁLIDOS',
                      valor: '$totalCreados',
                      subtitulo: etiquetaPeriodo,
                      color: AppColors.primary,
                      bgColor: AppColors.primarySoft,
                      icono: Icons.receipt_long_outlined,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildResumenCard(
                      titulo: 'EFECTIVIDAD COBRO',
                      valor: '${efectividadCobro.toStringAsFixed(1)}%',
                      subtitulo: '\$${totalCobrado.toStringAsFixed(2)} cobrado',
                      color: AppColors.success,
                      bgColor: AppColors.successSoft,
                      icono: Icons.verified_outlined,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.attach_money, color: AppColors.secondary, size: 20),
                          SizedBox(width: 6),
                          Text(
                            'Facturación Total (sin cancelados)',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        '\$${totalFacturado.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),

              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'RENDIMIENTO POR ESTATUS',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                      letterSpacing: 0.5,
                    ),
                  ),
                  if (_vendedorFiltro != 'TODOS')
                    TextButton(
                      onPressed: () => setState(() => _vendedorFiltro = 'TODOS'),
                      child: const Text('Ver todos', style: TextStyle(fontSize: 12)),
                    ),
                ],
              ),
              const SizedBox(height: 8),

              _buildBarraEfectividad(
                titulo: 'Procesados',
                cantidad: totalProcesados,
                total: totalCreados,
                color: AppColors.warning,
                icono: Icons.pending_actions_outlined,
              ),
              _buildBarraEfectividad(
                titulo: 'Preparados',
                cantidad: totalPreparados,
                total: totalCreados,
                color: AppColors.secondary,
                icono: Icons.inventory_2_outlined,
              ),
              _buildBarraEfectividad(
                titulo: 'Despachados',
                cantidad: totalDespachados,
                total: totalCreados,
                color: AppColors.primary,
                icono: Icons.local_shipping_outlined,
              ),
              _buildBarraEfectividad(
                titulo: 'Pagados (Cobrados)',
                cantidad: totalPagados,
                total: totalCreados,
                color: AppColors.success,
                icono: Icons.check_circle_outline,
              ),

              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14.0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.secondarySoft,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.insights_outlined, color: AppColors.secondary, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Resumen de Efectividad',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              totalCreados > 0
                                  ? 'El ${efectividadCobro.toStringAsFixed(1)}% de los pedidos ($totalPagados de $totalCreados) en $etiquetaPeriodo ya se encuentran pagados.'
                                  : 'No hay pedidos válidos registrados en $etiquetaPeriodo para este criterio.',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textSecondary,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              if (listaVendedores.isNotEmpty) ...[
                const SizedBox(height: 20),
                const Text(
                  'DESGLOSE POR VENDEDOR',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      for (int i = 0; i < listaVendedores.length; i++) ...[
                        if (i > 0) const Divider(),
                        _buildVendedorTile(listaVendedores[i]),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildResumenCard({
    required String titulo,
    required String valor,
    required String subtitulo,
    required Color color,
    required Color bgColor,
    required IconData icono,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: bgColor,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icono, size: 16, color: color),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    titulo,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                valor,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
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
    );
  }

  Widget _buildBarraEfectividad({
    required String titulo,
    required int cantidad,
    required int total,
    required Color color,
    required IconData icono,
  }) {
    final double porcentaje = total > 0 ? (cantidad / total) : 0.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(13.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icono, size: 17, color: color),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      titulo,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    '$cantidad (${(porcentaje * 100).toStringAsFixed(1)}%)',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: color,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: porcentaje,
                  color: color,
                  backgroundColor: color.withValues(alpha: 0.14),
                  minHeight: 8,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVendedorTile(_ResumenVendedor rv) {
    final bool seleccionado = _vendedorFiltro == rv.codigo;
    final double pctCobro = rv.total > 0 ? (rv.pagados / rv.total) * 100 : 0.0;

    return ListTile(
      selected: seleccionado,
      selectedTileColor: AppColors.primarySoft,
      onTap: () {
        setState(() {
          _vendedorFiltro = seleccionado ? 'TODOS' : rv.codigo;
        });
      },
      leading: CircleAvatar(
        backgroundColor: seleccionado ? AppColors.primary : AppColors.secondarySoft,
        child: Text(
          rv.nombre.isNotEmpty ? rv.nombre[0].toUpperCase() : 'V',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: seleccionado ? Colors.white : AppColors.secondary,
          ),
        ),
      ),
      title: Text(
        rv.nombre,
        style: const TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 14,
          color: AppColors.textPrimary,
        ),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${rv.total} pedido(s) • Cobrados: ${rv.pagados} (${pctCobro.toStringAsFixed(0)}%)',
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 2),
          Text(
            'Proc: ${rv.procesados} • Prep: ${rv.preparados} • Desp: ${rv.despachados} • Pag: ${rv.pagados}',
            style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: rv.total > 0 ? rv.pagados / rv.total : 0.0,
              color: AppColors.success,
              backgroundColor: AppColors.border,
              minHeight: 5,
            ),
          ),
        ],
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '\$${rv.facturado.toStringAsFixed(2)}',
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13.5,
              color: AppColors.textPrimary,
            ),
          ),
          Text(
            rv.codigo,
            style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _ResumenVendedor {
  final String codigo;
  final String nombre;
  int total = 0;
  int procesados = 0;
  int preparados = 0;
  int despachados = 0;
  int pagados = 0;
  double facturado = 0.0;
  double cobrado = 0.0;

  _ResumenVendedor({required this.codigo, required this.nombre});
}

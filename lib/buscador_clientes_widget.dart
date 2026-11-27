import 'package:flutter/material.dart';

// ============================================================================
// NORMALIZADOR DE TEXTO PARA BÚSQUEDAS (IGNORA MAYÚSCULAS Y TILDES/ACENTOS)
// ============================================================================
class NormalizadorTexto {
  /// Convierte a minúsculas y elimina tildes/acentos diacríticos
  static String normalizar(String texto) {
    if (texto.isEmpty) return '';
    var str = texto.toLowerCase();
    str = str
        .replaceAll(RegExp(r'[áàäâã]'), 'a')
        .replaceAll(RegExp(r'[éèëê]'), 'e')
        .replaceAll(RegExp(r'[íìïî]'), 'i')
        .replaceAll(RegExp(r'[óòöôõ]'), 'o')
        .replaceAll(RegExp(r'[úùüû]'), 'u');
    return str.trim();
  }

  /// Retorna true si [fuente] contiene a [consulta] ignorando mayúsculas, minúsculas y acentos
  static bool coincide(String? fuente, String consulta) {
    if (fuente == null || fuente.isEmpty) return false;
    final f = normalizar(fuente);
    final c = normalizar(consulta);
    if (c.isEmpty) return true;
    return f.contains(c);
  }
}

// ============================================================================
// WIDGET 1: BUSCADOR AUTOCOMPLETE DE CLIENTES (PARA FORMULARIOS DE PEDIDOS)
// ============================================================================
class BuscadorClientesAutocomplete extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final List<Map<String, dynamic>> clientes;
  final bool cargando;
  final ValueChanged<Map<String, dynamic>> onClienteSeleccionado;
  final VoidCallback? onLimpiar;
  final VoidCallback? onAbrirModal;
  final String labelText;
  final String hintText;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;

  const BuscadorClientesAutocomplete({
    super.key,
    required this.controller,
    this.focusNode,
    required this.clientes,
    this.cargando = false,
    required this.onClienteSeleccionado,
    this.onLimpiar,
    this.onAbrirModal,
    this.labelText = 'Nombre del Cliente / Empresa',
    this.hintText = 'Escribe para buscar con autocompletado...',
    this.validator,
    this.onChanged,
  });

  @override
  State<BuscadorClientesAutocomplete> createState() => _BuscadorClientesAutocompleteState();
}

class _BuscadorClientesAutocompleteState extends State<BuscadorClientesAutocomplete> {
  late FocusNode _internalFocusNode;

  FocusNode get _effectiveFocusNode => widget.focusNode ?? _internalFocusNode;

  @override
  void initState() {
    super.initState();
    if (widget.focusNode == null) {
      _internalFocusNode = FocusNode();
    }
  }

  @override
  void dispose() {
    if (widget.focusNode == null) {
      _internalFocusNode.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final double maxWidth = constraints.maxWidth;

        return RawAutocomplete<Map<String, dynamic>>(
          textEditingController: widget.controller,
          focusNode: _effectiveFocusNode,
          displayStringForOption: (option) => (option['nombre'] ?? '').toString(),
          optionsBuilder: (TextEditingValue textEditingValue) {
            final query = textEditingValue.text.trim();
            if (query.isEmpty) {
              return const Iterable<Map<String, dynamic>>.empty();
            }

            final filtrados = widget.clientes.where((cli) {
              final nom = (cli['nombre'] ?? '').toString();
              final rif = (cli['rif'] ?? '').toString();
              final cod = (cli['codigo_cliente'] ?? '').toString();
              return NormalizadorTexto.coincide(nom, query) ||
                  NormalizadorTexto.coincide(rif, query) ||
                  NormalizadorTexto.coincide(cod, query);
            }).toList();

            if (filtrados.isEmpty) {
              return [
                {'_es_vacio': true, '_query': query}
              ];
            }

            return filtrados;
          },
          onSelected: (option) {
            if (option['_es_vacio'] == true) return;
            widget.onClienteSeleccionado(option);
          },
          optionsViewBuilder: (context, onSelected, options) {
            return Align(
              alignment: Alignment.topLeft,
              child: Material(
                elevation: 6,
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                shadowColor: Colors.black26,
                child: Container(
                  width: maxWidth,
                  constraints: const BoxConstraints(maxHeight: 280),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.pink.shade100, width: 1.5),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      shrinkWrap: true,
                      itemCount: options.length,
                      separatorBuilder: (context, index) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final option = options.elementAt(index);

                        // Si es el indicador de que no hay coincidencias
                        if (option['_es_vacio'] == true) {
                          final q = option['_query'] ?? '';
                          return Container(
                            padding: const EdgeInsets.all(14),
                            color: Colors.grey.shade50,
                            child: Row(
                              children: [
                                Icon(Icons.person_search, color: Colors.grey.shade400, size: 24),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Sin coincidencias para "$q"',
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.black87),
                                      ),
                                      const SizedBox(height: 2),
                                      const Text(
                                        'Puedes continuar escribiendo para registrar un cliente nuevo.',
                                        style: TextStyle(fontSize: 11, color: Colors.grey),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        }

                        final nom = (option['nombre'] ?? 'Sin nombre').toString();
                        final rif = (option['rif'] ?? 'S/R').toString();
                        final cod = (option['codigo_cliente'] ?? 'S/C').toString();
                        final dir = (option['direccion'] ?? '').toString();

                        return ListTile(
                          dense: true,
                          leading: CircleAvatar(
                            radius: 16,
                            backgroundColor: Colors.pink.shade50,
                            child: const Icon(Icons.store, color: Colors.pink, size: 18),
                          ),
                          title: Text(
                            nom,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            'RIF: $rif | Cód: $cod${dir.isNotEmpty ? "\n$dir" : ""}',
                            style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(Icons.check_circle_outline, color: Colors.pink, size: 18),
                          onTap: () => onSelected(option),
                        );
                      },
                    ),
                  ),
                ),
              ),
            );
          },
          fieldViewBuilder: (context, textEditingController, focusNode, onFieldSubmitted) {
            return ValueListenableBuilder<TextEditingValue>(
              valueListenable: textEditingController,
              builder: (context, value, child) {
                final tieneTexto = value.text.isNotEmpty;

                return TextFormField(
                  controller: textEditingController,
                  focusNode: focusNode,
                  decoration: InputDecoration(
                    labelText: widget.labelText,
                    hintText: widget.hintText,
                    prefixIcon: const Icon(Icons.person_search, color: Colors.pink),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.cargando)
                          const Padding(
                            padding: EdgeInsets.all(12.0),
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.pink),
                            ),
                          )
                        else if (tieneTexto)
                          IconButton(
                            tooltip: 'Limpiar búsqueda',
                            icon: const Icon(Icons.clear, color: Colors.grey, size: 20),
                            onPressed: () {
                              textEditingController.clear();
                              widget.onLimpiar?.call();
                            },
                          ),
                        if (widget.onAbrirModal != null)
                          IconButton(
                            tooltip: 'Ver lista completa de clientes',
                            icon: const Icon(Icons.arrow_drop_down_circle, color: Colors.pink, size: 26),
                            onPressed: widget.onAbrirModal,
                          ),
                      ],
                    ),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Colors.pink, width: 2),
                    ),
                    filled: true,
                    fillColor: Colors.pink.shade50.withOpacity(0.15),
                  ),
                  onChanged: widget.onChanged,
                  validator: widget.validator,
                );
              },
            );
          },
        );
      },
    );
  }
}

// ============================================================================
// WIDGET 2: BARRA DE BÚSQUEDA RESPONSIVA DE CLIENTES (PARA LISTADOS)
// ============================================================================
class BarraBusquedaClientes extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback? onLimpiar;
  final String hintText;
  final bool cargando;

  const BarraBusquedaClientes({
    super.key,
    required this.controller,
    required this.onChanged,
    this.onLimpiar,
    this.hintText = 'Buscar por nombre, RIF o código (ignora acentos)...',
    this.cargando = false,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, child) {
        final tieneTexto = value.text.isNotEmpty;

        return TextField(
          controller: controller,
          decoration: InputDecoration(
            hintText: hintText,
            prefixIcon: const Icon(Icons.person_search, color: Colors.pink),
            suffixIcon: cargando
                ? const Padding(
                    padding: EdgeInsets.all(12.0),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.pink),
                    ),
                  )
                : (tieneTexto
                    ? IconButton(
                        tooltip: 'Limpiar búsqueda',
                        icon: const Icon(Icons.clear, color: Colors.grey),
                        onPressed: () {
                          controller.clear();
                          onChanged('');
                          onLimpiar?.call();
                        },
                      )
                    : null),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Colors.pink, width: 2),
            ),
            filled: true,
            fillColor: Colors.white,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          ),
          onChanged: onChanged,
        );
      },
    );
  }
}

import 'dart:math';

import 'package:flutter/material.dart';

import '../datos.dart';
import '../foto.dart';
import '../iconos_especie.dart';
import '../theme.dart';
import 'animales_page.dart';
import 'movimientos_page.dart';

/// "2 años 9 m", "1 año", "6 meses" a partir de la fecha de nacimiento.
String edadDesde(DateTime nac, DateTime hoy) {
  var meses = (hoy.year - nac.year) * 12 + hoy.month - nac.month;
  if (hoy.day < nac.day) meses--;
  meses = max(meses, 0);
  final a = meses ~/ 12, m = meses % 12;
  if (a == 0) return m == 1 ? '1 mes' : '$m meses';
  final anios = a == 1 ? '1 año' : '$a años';
  return m == 0 ? anios : '$anios $m m';
}

// Formulario de alta: se abre desde "Agregar animal" en Inicio y en Animales.
// Con [editar] se reutiliza para modificar un animal existente (desde "Editar" en su ficha).
// Con [soloDevolver] no guarda nada: devuelve el animal al cerrarse (alta por compra o nacimiento,
// que se guarda junto con su movimiento).
class NuevoAnimalPage extends StatefulWidget {
  const NuevoAnimalPage({super.key, this.editar, this.borrador, this.soloDevolver = false, this.nacimiento});

  final Animal? editar;
  final Animal? borrador; // datos a medias (p. ej. una fila de Excel incompleta): se llenan, pero se da de alta
  final bool soloDevolver;
  final DateTime? nacimiento; // fecha de nacimiento ya conocida (cría)

  @override
  State<NuevoAnimalPage> createState() => _NuevoAnimalPageState();
}

class _NuevoAnimalPageState extends State<NuevoAnimalPage> {
  late final Animal? _e = widget.editar ?? widget.borrador;
  late final _nombre = TextEditingController(text: _e?.nombre);
  late final _color = TextEditingController(text: _e == null || _e.color == "—" ? "" : _e.color);
  late final _arete = TextEditingController(text: _e?.arete);
  late final _ubicacion = TextEditingController(text: _e == null || _e.ubicacion == 'Sin asignar' ? '' : _e.ubicacion);
  late final _nota = TextEditingController(text: _e?.nota);
  // Fierro, arete de la madre, folio REEMO…: los mismos datos que el Excel del productor.
  late final _extras = {
    for (final (campo, _, _) in camposExtra)
      campo: TextEditingController(text: _e?.extra[campo] ?? (campo == 'Fierro' ? rancho.value.nombre : null)),
  };
  late String _sexo = _e?.sexo ?? "Hembra";
  late String _especie = _e?.especie ?? 'Bovino';
  late String _raza = _e == null ? _opcionesRaza.first : _opcionesRaza.firstWhere((r) => r.startsWith(_e.raza));

  /// Razas de la especie elegida; al editar, una raza que no está en la lista se agrega para no perderla.
  List<String> get _opcionesRaza {
    final razas = especies[_especie]!.$3;
    final propia = _e?.especie == _especie && !razas.any((r) => r.startsWith(_e!.raza)) ? _e!.raza : null;
    return [...razas, ?propia];
  }

  void _cambiarEspecie(String e) => setState(() {
        _especie = e;
        _raza = _opcionesRaza.first;
      });
  late DateTime? _nacimiento = widget.nacimiento ?? _deFecha(_e?.extra['Fecha de nacimiento']);

  /// "10/05/2026" -> fecha; null si no tiene ese formato.
  static DateTime? _deFecha(String? t) => switch (t?.split('/').map(int.tryParse).toList()) {
        [final d?, final m?, final a?] => DateTime(a, m, d),
        _ => null,
      };
  late String? _foto = _e?.foto;
  late String? _documento = _e?.documento;

  late final String _codigo = widget.editar?.codigo ?? () {
    final propio = widget.borrador?.codigo ?? ''; // el del Excel, si no lo usa ya otro animal
    if (propio.isNotEmpty && !animales.value.any((a) => a.codigo == propio)) return propio;
    final ultimo = animales.value.map((a) => int.tryParse(a.codigo.substring(3)) ?? 0).fold(0, max);
    return 'GV-${(ultimo + 1).toString().padLeft(3, '0')}';
  }();

  @override
  void dispose() {
    for (final c in [_nombre, _color, _arete, _ubicacion, _nota, ..._extras.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _elegirFecha() async {
    final hoy = DateTime.now();
    final f = await showDatePicker(
      context: context,
      initialDate: _nacimiento ?? hoy,
      firstDate: DateTime(hoy.year - 30),
      lastDate: hoy,
    );
    if (f != null) setState(() => _nacimiento = f);
  }

  void _guardar() {
    if (_sexo != 'Hembra' && _sexo != 'Macho') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Elige el sexo del animal')));
      return;
    }
    if (_nacimiento == null && (_e == null || _e.edad.isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Indica la fecha de nacimiento o edad aproximada')),
      );
      return;
    }
    final arete = _arete.text.trim();
    final ubicacion = _ubicacion.text.trim();
    final nota = _nota.text.trim();
    final e = _e;
    final n = _nacimiento;
    final extra = {
      ...?e?.extra,
      if (n != null) 'Fecha de nacimiento': fechaCorta(n),
      for (final MapEntry(key: campo, value: c) in _extras.entries) campo: c.text.trim(),
    }..removeWhere((campo, v) => v.isEmpty || (campo == 'Fierro' && v == rancho.value.nombre)); // vacío = sin dato
    final animal = Animal(
      _codigo,
      _nombre.text.trim(),
      _sexo,
      _nacimiento == null ? e!.edad : edadDesde(_nacimiento!, DateTime.now()),
      _raza.split(' (').first,
      arete.isEmpty ? null : arete,
      ubicacion.isEmpty ? 'Sin asignar' : ubicacion,
      color: _color.text.trim().isEmpty ? '—' : _color.text.trim(),
      nota: nota.isEmpty ? null : nota,
      enTratamiento: e?.enTratamiento ?? false,
      foto: _foto,
      especie: _especie,
      documento: _documento,
      extra: extra,
    );
    if (widget.soloDevolver) return Navigator.of(context).pop(animal);
    if (widget.editar == null) {
      animales.value = [...animales.value, animal];
    } else {
      actualizarAnimal(animal);
    }
    Navigator.of(context).pop(animal);
  }

  @override
  Widget build(BuildContext context) {
    final n = _nacimiento;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        title: Text(widget.soloDevolver ? 'Datos del animal' : (widget.editar == null ? "Nuevo Registro" : "Editar Registro"),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        actions: [
          Padding(
            padding: EdgeInsets.only(right: 16),
            child: CircleAvatar(
              radius: 17,
              backgroundColor: AppColors.primarySoft,
              child: Icon(Icons.person, size: 20, color: AppColors.primary),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          SizedBox(
            height: 170,
            child: Stack(
              children: [
                Positioned.fill(child: FotoAnimal(_foto, size: double.infinity, radius: 16, iconSize: 56)),
                Positioned(
                  left: 10,
                  bottom: 12,
                  child: Row(
                    children: [
                      Icon(Icons.photo_camera, size: 14, color: AppColors.text),
                      SizedBox(width: 4),
                      Text('Foto frontal o perfil', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
                Positioned(
                  right: 10,
                  bottom: 10,
                  child: Material(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () async {
                        final ruta = await elegirImagen(context);
                        if (ruta != null) setState(() => _foto = ruta);
                      },
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        child: Row(
                          children: [
                            Icon(Icons.add_a_photo_outlined, size: 16, color: AppColors.text),
                            SizedBox(width: 6),
                            Text('Cambiar foto', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.primary.withValues(alpha: 0.15)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
                  child: const Icon(Icons.fingerprint, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text('Código interno (Automático)',
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.text)),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(20)),
                            child: const Text('Invariable',
                                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(10)),
                        child: Text(_codigo,
                            style: TextStyle(
                                fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 1, color: AppColors.primary)),
                      ),
                      const SizedBox(height: 8),
                      Text('Identificador único del rancho. Se conserva aunque el animal pierda su arete.',
                          style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _Seccion(
            label: Text.rich(TextSpan(text: 'Especie ', children: [
              TextSpan(text: '*', style: TextStyle(color: AppColors.danger)),
            ])),
            child: GridView.count(
              crossAxisCount: 3, // 6 especies: dos filas parejas
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.3,
              children: [
                for (final MapEntry(key: clave, value: (nombre, _, _)) in especies.entries)
                  Material(
                    color: _especie == clave ? AppColors.primary : AppColors.background,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _cambiarEspecie(clave),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconoEspecie(clave, size: 34, color: _especie == clave ? Colors.white : AppColors.primary),
                          const SizedBox(height: 4),
                          Text(
                            nombre,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _especie == clave ? Colors.white : AppColors.text,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          _Seccion(
            label: Text.rich(TextSpan(text: 'Nombre o apodo ', children: [
              TextSpan(text: '(opcional)', style: TextStyle(fontWeight: FontWeight.w400, color: AppColors.textMuted)),
            ])),
            child: _Campo(controller: _nombre, icon: Icons.edit_note, hint: 'Ej. Sol, La Pinta, Trueno'),
          ),
          _Seccion(
            label: Text.rich(TextSpan(text: 'Sexo ', children: [
              TextSpan(text: '*', style: TextStyle(color: AppColors.danger)),
            ])),
            child: Row(
              children: [
                for (final (s, icon) in [('Hembra', Icons.female), ('Macho', Icons.male)]) ...[
                  if (s == 'Macho') const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: FilledButton.icon(
                        onPressed: () => setState(() => _sexo = s),
                        style: FilledButton.styleFrom(
                          backgroundColor: _sexo == s ? AppColors.primary : AppColors.background,
                          foregroundColor: _sexo == s ? Colors.white : AppColors.text,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: Icon(icon, size: 18),
                        label: Text(s, style: const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          _Seccion(
            label: const Text('Fecha de nacimiento o edad aprox.'),
            trailing: n == null ? null : edadDesde(n, DateTime.now()),
            child: _Caja(
              onTap: _elegirFecha,
              icon: Icons.calendar_today_outlined,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      n == null
                          ? 'dd/mm/aaaa'
                          : '${n.day.toString().padLeft(2, '0')}/${n.month.toString().padLeft(2, '0')}/${n.year}',
                      style: TextStyle(fontSize: 14, color: n == null ? AppColors.textMuted : AppColors.text),
                    ),
                  ),
                  Icon(Icons.event, size: 18, color: AppColors.text),
                ],
              ),
            ),
          ),
          _Seccion(
            label: const Text('Raza predominante'),
            child: _Caja(
              icon: Icons.pets,
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: _raza,
                  isExpanded: true,
                  isDense: true,
                  icon: Icon(Icons.keyboard_arrow_down, color: AppColors.text),
                  style: TextStyle(fontSize: 14, color: AppColors.text),
                  items: [for (final r in _opcionesRaza) DropdownMenuItem(value: r, child: Text(r))],
                  onChanged: (r) => setState(() => _raza = r!),
                ),
              ),
            ),
          ),
          _Seccion(
            label: const Text('Color y señas particulares'),
            child: _Campo(
                controller: _color, icon: Icons.palette_outlined, hint: 'Ej. Blanco con manchas negras, cuerno mocho'),
          ),
          _Seccion(
            label: const Text('Ubicación'),
            child: _Campo(controller: _ubicacion, icon: Icons.place_outlined, hint: 'Ej. Potrero 3, Ordeña, 2a manga'),
          ),
          _Seccion(
            label: Text.rich(TextSpan(text: 'Nota ', children: [
              TextSpan(text: '(opcional)', style: TextStyle(fontWeight: FontWeight.w400, color: AppColors.textMuted)),
            ])),
            child: _Campo(controller: _nota, icon: Icons.sticky_note_2_outlined, hint: 'Ej. Primer parto'),
          ),
          _Seccion(
            label: Text.rich(TextSpan(text: 'Documento ', children: [
              TextSpan(text: '(opcional)', style: TextStyle(fontWeight: FontWeight.w400, color: AppColors.textMuted)),
            ])),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(10)),
              child: Row(
                children: [
                  Icon(Icons.description_outlined, color: AppColors.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _documento == null ? 'Certificado, factura o guía (PDF, imagen o Word)' : nombreDocumento(_documento!),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: _documento == null ? FontWeight.w400 : FontWeight.w600,
                        color: _documento == null ? AppColors.textMuted : AppColors.text,
                      ),
                    ),
                  ),
                  if (_documento != null)
                    IconButton(
                      tooltip: 'Quitar documento',
                      icon: Icon(Icons.delete_outline, color: AppColors.danger),
                      onPressed: () => setState(() => _documento = null),
                    ),
                  FilledButton(
                    onPressed: () async {
                      final ruta = await elegirDocumento(context);
                      if (ruta != null) setState(() => _documento = ruta);
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primarySoft,
                      foregroundColor: AppColors.primary,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    child: Text(_documento == null ? 'Adjuntar' : 'Cambiar',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.verified_outlined, color: AppColors.primary, size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text('Identificación oficial y rancho',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.text)),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text('Datos para seguimiento sanitario y movilización ganadera.',
              style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
          const SizedBox(height: 12),
          _Seccion(
            label: const Text('Número de arete (SINIGA / Arete oficial o interno)'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Campo(controller: _arete, icon: Icons.label_outline, hint: 'Ej. Arete: 2592'),
                for (final (campo, icono, ejemplo) in camposExtra) ...[
                  const SizedBox(height: 14),
                  Text(campo == 'Fierro' ? 'Fierro o marca' : campo,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.text)),
                  const SizedBox(height: 8),
                  _Campo(controller: _extras[campo]!, icon: icono, hint: ejemplo),
                ],
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: [
                Icon(Icons.info_outline, color: AppColors.textMuted),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'La aplicación no sustituye la identificación oficial obligatoria correspondiente a los organismos ganaderos locales.',
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 52,
            child: FilledButton.icon(
              onPressed: _guardar,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.check_circle_outline),
              label: Text(widget.soloDevolver ? 'Usar estos datos' : 'Guardar animal',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }
}

class _Seccion extends StatelessWidget {
  const _Seccion({required this.label, this.trailing, required this.child});

  final Widget label;
  final String? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(16), boxShadow: cardShadow),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: DefaultTextStyle.merge(
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.text),
                  child: label,
                ),
              ),
              if (trailing != null)
                Text(trailing!, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.text)),
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

// Caja gris con ícono a la izquierda, igual que los campos del diseño.
class _Caja extends StatelessWidget {
  const _Caja({required this.icon, required this.child, this.onTap});

  final IconData icon;
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.background,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
          child: Row(
            children: [
              Icon(icon, size: 18, color: AppColors.textMuted),
              const SizedBox(width: 10),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

class _Campo extends StatelessWidget {
  const _Campo({required this.controller, required this.icon, required this.hint});

  final TextEditingController controller;
  final IconData icon;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      style: TextStyle(fontSize: 14, color: AppColors.text),
      decoration: InputDecoration(
        filled: true,
        fillColor: AppColors.background,
        hintText: hint,
        hintStyle: TextStyle(fontSize: 14, color: AppColors.textMuted),
        prefixIcon: Icon(icon, size: 18, color: AppColors.textMuted),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
      ),
    );
  }
}

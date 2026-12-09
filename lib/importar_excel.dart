import 'dart:math';

import 'package:excel/excel.dart' as xl;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'notificaciones_sistema.dart';
import 'pages/animales_page.dart';
import 'pages/movimientos_page.dart';
import 'pages/nuevo_animal_page.dart';
import 'theme.dart';

/// "Ubicación " -> "ubicacion": para reconocer encabezados escritos con o sin acentos ni mayúsculas.
String _normal(String s) {
  const de = 'áéíóúüñ', a = 'aeiouun';
  return [for (final c in s.trim().toLowerCase().split('')) de.contains(c) ? a[de.indexOf(c)] : c].join();
}

/// Encabezados aceptados para cada dato de la ficha: los del padrón que exporta la app y los de la base
/// de datos de bovinos del productor (SINIIGA). Las demás columnas se ignoran.
const _encabezados = {
  'codigo': ['codigo'],
  'arete': ['arete', 'no. identificador'],
  'nombre': ['nombre'],
  'especie': ['especie'],
  'sexo': ['sexo'],
  'edad': ['edad'],
  'nacimiento': ['fecha nacimiento', 'fecha de nacimiento'],
  'meses': ['meses'],
  'raza': ['raza'],
  'color': ['color'],
  'ubicacion': ['ubicacion'],
  'nota': ['nota'],
  'estado': ['estado', 'estatus'],
};

/// Columnas de la base de bovinos sin campo propio en la ficha: se guardan en [Animal.extra] con este nombre.
/// El encabezado se compara por el inicio ("Folio Reemo (Registro Electrónico…)" -> Folio REEMO).
const _extras = {
  'fecha nacimiento': 'Fecha de nacimiento',
  'fecha aretado': 'Fecha de aretado',
  'arete anterior': 'Arete anterior',
  'arete de la madre': 'Arete de la madre',
  'fierro': 'Fierro',
  'clasificacion': 'Clasificación',
  'tipo': 'Origen',
  'folio reemo': 'Folio REEMO',
  'productor': 'Productor',
  'upp': 'UPP',
};

/// Estados que significan que el animal ya no está en el rancho: esas filas no se importan.
const _estadosBaja = {'fallecido', 'muerto', 'vendido', 'trasladado', 'extraviado', 'baja'};

/// Fila que no se pudo dar de alta: [borrador] lleva lo que sí traía, para terminar el registro a mano.
typedef Pendiente = ({int fila, String motivo, Animal borrador});

typedef Importacion = ({List<Animal> nuevos, List<Pendiente> pendientes, int repetidos, int bajas, List<String> errores});

/// Lee los animales de la primera hoja de un Excel. El encabezado puede estar en cualquiera de las primeras
/// 5 filas y las columnas en cualquier orden (ver [_encabezados]); solo Sexo es obligatorio.
/// - Se saltan los que ya existen (mismo código o mismo arete) y los dados de baja (Estatus FALLECIDO…).
/// - Sin código, reciben el siguiente GV-###. Sin especie, son bovinos.
/// - La edad se calcula de la fecha de nacimiento (o de los meses) a [hoy].
/// - Sin sexo válido, con especie desconocida o sin edad, la fila queda en [Importacion.pendientes].
Importacion animalesDeExcel(List<int> bytes, List<Animal> existentes, {DateTime? hoy}) {
  hoy ??= DateTime.now();
  final filas = xl.Excel.decodeBytes(bytes).tables.values.firstOrNull?.rows ?? [];
  String texto(xl.Data? c) => switch (c?.value) {
        null => '',
        xl.DoubleCellValue(:final value) when value == value.roundToDouble() => '${value.toInt()}',
        final v => v.toString().trim(),
      };
  final inicio = filas.take(5).toList().indexWhere((f) => f.any((c) => _normal(texto(c)) == 'sexo'));
  if (inicio < 0) {
    return (
      nuevos: <Animal>[],
      pendientes: <Pendiente>[],
      repetidos: 0,
      bajas: 0,
      errores: ['No se encontró la columna "Sexo".'],
    );
  }
  final titulos = [for (final c in filas[inicio]) _normal(texto(c))];
  final columnasExtra = {
    for (final (i, t) in titulos.indexed)
      if (_extras.entries.where((e) => t.startsWith(e.key)).firstOrNull case final e?) e.value: i,
  };
  // Excel guarda las fechas como número de días desde el 30/12/1899 si la celda no tiene formato de fecha.
  DateTime? fecha(xl.Data? c) => switch (c?.value) {
        xl.DateCellValue v => v.asDateTimeLocal(),
        xl.DateTimeCellValue v => v.asDateTimeLocal(),
        xl.IntCellValue(:final value) => DateTime(1899, 12, 30 + value),
        xl.DoubleCellValue(:final value) => DateTime(1899, 12, 30 + value.floor()),
        _ => null,
      };
  final columnas = {
    for (final MapEntry(key: campo, value: nombres) in _encabezados.entries)
      if (titulos.indexWhere(nombres.contains) case final i when i >= 0) campo: i,
  };

  final codigos = {for (final a in existentes) a.codigo};
  final aretes = {for (final a in existentes) ?a.arete};
  var ultimo = existentes.map((a) => int.tryParse(a.codigo.substring(min(3, a.codigo.length))) ?? 0).fold(0, max);
  final nuevos = <Animal>[];
  final pendientes = <Pendiente>[];
  var repetidos = 0, bajas = 0;

  for (final (n, fila) in filas.skip(inicio + 1).indexed) {
    xl.Data? celda(String campo) {
      final i = columnas[campo];
      return i != null && i < fila.length ? fila[i] : null;
    }

    String campo(String nombre) => texto(celda(nombre));
    if (fila.every((c) => texto(c).isEmpty)) continue;
    final numFila = inicio + n + 2; // como la ve el usuario en Excel
    if (_estadosBaja.contains(_normal(campo('estado')))) {
      bajas++;
      continue;
    }
    final sexo = switch (_normal(campo('sexo'))) { 'hembra' => 'Hembra', 'macho' => 'Macho', _ => null };
    final especieTxt = _normal(campo('especie'));
    final especie = especieTxt.isEmpty
        ? 'Bovino'
        : especies.entries
            .where((e) => {e.key, e.value.$1, e.value.$2}.map(_normal).contains(especieTxt))
            .firstOrNull
            ?.key;
    final areteTxt = campo('arete');
    final arete = areteTxt.isEmpty || _normal(areteTxt) == 'en tramite' ? null : areteTxt;
    var codigo = campo('codigo').toUpperCase();
    if (codigos.contains(codigo) || (arete != null && aretes.contains(arete))) {
      repetidos++;
      continue;
    }
    if (arete != null) aretes.add(arete); // también los pendientes: una fila repetida no se ofrece dos veces

    final nacimiento = fecha(celda('nacimiento'));
    final meses = double.tryParse(campo('meses'));
    final edad = nacimiento != null
        ? edadDesde(nacimiento, hoy)
        : meses != null
            ? edadDesde(DateTime(hoy.year, hoy.month - meses.floor(), hoy.day), hoy)
            : campo('edad');
    final motivos = [
      if (sexo == null) campo('sexo').isEmpty ? 'falta el sexo' : 'sexo "${campo('sexo')}" no válido',
      if (especie == null) 'especie "${campo('especie')}" no reconocida',
      if (edad.isEmpty) 'falta la fecha de nacimiento',
    ];
    if (motivos.isEmpty && codigo.isEmpty) {
      do {
        codigo = 'GV-${(++ultimo).toString().padLeft(3, '0')}';
      } while (codigos.contains(codigo));
    }
    if (codigo.isNotEmpty) codigos.add(codigo);
    final raza = campo('raza');
    final nota = campo('nota');
    final animal = Animal(
      codigo,
      campo('nombre'),
      sexo ?? '',
      edad,
      raza.isEmpty ? especies[especie ?? 'Bovino']!.$3.first : raza,
      arete,
      campo('ubicacion'),
      color: campo('color'),
      nota: nota.isEmpty ? null : nota,
      especie: especie ?? 'Bovino',
      extra: {
        for (final MapEntry(key: nombre, value: i) in columnasExtra.entries)
          if (i < fila.length && texto(fila[i]).isNotEmpty)
            nombre: nombre.startsWith('Fecha') && fecha(fila[i]) != null ? fechaCorta(fecha(fila[i])!) : texto(fila[i]),
      },
    );
    if (motivos.isEmpty) {
      nuevos.add(animal);
    } else {
      pendientes.add((fila: numFila, motivo: motivos.join(', '), borrador: animal));
    }
  }
  return (nuevos: nuevos, pendientes: pendientes, repetidos: repetidos, bajas: bajas, errores: <String>[]);
}

/// Elige un Excel, agrega sus animales al ganado (sin notificar sus avisos al teléfono) y avisa cuántos
/// entraron. Si hubo filas incompletas, abre la lista para terminar su registro.
Future<void> importarAnimales(BuildContext context) async {
  String mensaje;
  try {
    final archivo = await FilePicker.pickFile(
      dialogTitle: 'Importar animales desde Excel',
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
    );
    if (archivo == null) return; // canceló
    final r = animalesDeExcel(await archivo.readAsBytes(), animales.value);
    if (r.nuevos.isNotEmpty) sinNotificar(() => animales.value = [...animales.value, ...r.nuevos]);
    if (r.pendientes.isNotEmpty && context.mounted) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => CompletarRegistroPage(r.pendientes)));
    }
    mensaje = [
      '${r.nuevos.length} ${r.nuevos.length == 1 ? 'animal importado' : 'animales importados'}',
      if (r.repetidos > 0) '${r.repetidos} ya existían',
      if (r.bajas > 0) '${r.bajas} dados de baja (no se importaron)',
      if (r.pendientes.isNotEmpty) '${r.pendientes.length} por completar',
      ...r.errores,
    ].join('\n');
  } catch (e) {
    mensaje = 'No se pudo leer el Excel: $e';
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(mensaje)));
  }
}

/// Animales del Excel que faltó dar de alta. Cada uno abre el formulario de registro con lo que traía la fila;
/// al guardarlo entra al ganado y sale de la lista.
/// shortcut: la lista no se guarda; si se cierra, al volver a importar el mismo Excel se vuelve a mostrar.
class CompletarRegistroPage extends StatefulWidget {
  const CompletarRegistroPage(this.pendientes, {super.key});

  final List<Pendiente> pendientes;

  @override
  State<CompletarRegistroPage> createState() => _CompletarRegistroPageState();
}

class _CompletarRegistroPageState extends State<CompletarRegistroPage> {
  late final _pendientes = [...widget.pendientes];

  Future<void> _completar(Pendiente p) async {
    final guardado = await Navigator.of(context)
        .push<Animal>(MaterialPageRoute(builder: (_) => NuevoAnimalPage(borrador: p.borrador)));
    if (guardado != null) setState(() => _pendientes.remove(p));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        title: const Text('Completar registro', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
            child: Text(
              _pendientes.isEmpty
                  ? 'Todos los animales del Excel quedaron registrados.'
                  : 'Estas filas del Excel no se dieron de alta. Toca cada una para terminar su registro.',
              style: TextStyle(fontSize: 13, color: AppColors.textMuted),
            ),
          ),
          for (final p in _pendientes)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                  color: AppColors.surface, borderRadius: BorderRadius.circular(14), boxShadow: cardShadow),
              child: Material(
                color: Colors.transparent,
                child: ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  onTap: () => _completar(p),
                  leading: Icon(Icons.edit_note, color: AppColors.warning),
                  title: Text(
                    [
                      'Fila ${p.fila}',
                      if (p.borrador.arete != null) p.borrador.arete!,
                      if (p.borrador.nombre.isNotEmpty) p.borrador.nombre,
                    ].join(' • '),
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.text),
                  ),
                  subtitle: Text(p.motivo, style: TextStyle(fontSize: 12, color: AppColors.danger)),
                  trailing: Icon(Icons.chevron_right, color: AppColors.textMuted),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

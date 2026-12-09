// Elige el SQLite de cada plataforma. Va en archivos separados porque la versión de escritorio usa
// dart:ffi, que no compila para web.
export 'bd_fabrica_io.dart' if (dart.library.js_interop) 'bd_fabrica_web.dart';

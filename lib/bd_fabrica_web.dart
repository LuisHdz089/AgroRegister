import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

/// En el navegador la base vive en IndexedDB (SQLite en WebAssembly: web/sqlite3.wasm y web/sqflite_sw.js).
void prepararBaseDeDatos() => databaseFactory = databaseFactoryFfiWeb;

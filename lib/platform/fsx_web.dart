import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'package:flutter/painting.dart';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm, Database, databaseFactory, deleteDatabase, openDatabase;
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart' show databaseFactoryFfiWebNoWebWorker;
import 'package:web/web.dart' as web;

// Web app: "files" live in memory and, under /docs, are also saved in the browser database
// (IndexedDB) so photos survive a restart. /tmp files are never saved.

const _docs = '/docs';
final Map<String, Uint8List> _mem = {};
Database? _filesDb;
bool _inited = false;

/// Must run once before runApp: selects the web SQLite and loads the saved photos.
Future<void> fsInit() async {
  if (_inited) return;
  _inited = true;
  databaseFactory = databaseFactoryFfiWebNoWebWorker;
  try {
    final d = _filesDb = await openDatabase(
      'elb_files.db',
      version: 1,
      onCreate: (db, v) => db.execute('CREATE TABLE files(path TEXT PRIMARY KEY, data BLOB)'),
    );
    for (final r in await d.query('files')) {
      final data = r['data'];
      if (data is Uint8List) _mem[r['path'] as String] = data;
    }
  } catch (_) {
    // the app still works, photos are just not kept after a restart
  }
}

String fsTempDir() => '/tmp';
Future<String> fsDocsDir() async => _docs;

bool fsExistsSync(String? path) => path != null && _mem.containsKey(path);
Future<bool> fsExists(String path) async => _mem.containsKey(path);

Future<Uint8List> fsRead(String path) async {
  final b = _mem[path];
  if (b == null) throw StateError('File not found: $path');
  return b;
}

Future<void> fsWrite(String path, List<int> bytes) async {
  final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  _mem[path] = data;
  if (path.startsWith('$_docs/')) {
    try {
      await _filesDb?.insert('files', {'path': path, 'data': data}, conflictAlgorithm: ConflictAlgorithm.replace);
    } catch (_) {}
  }
}

Future<void> fsDelete(String path) async {
  _mem.remove(path);
  if (path.startsWith('$_docs/')) {
    try {
      await _filesDb?.delete('files', where: 'path = ?', whereArgs: [path]);
    } catch (_) {}
  }
}

ImageProvider? fsImage(String? path) {
  final b = path == null ? null : _mem[path];
  return b == null ? null : MemoryImage(b);
}

/// Saves a stored file to the device through the browser (download).
Future<void> fsDownload(String path, String mime) async {
  final bytes = _mem[path];
  if (bytes == null) return;
  final name = path.split('/').last;
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mime));
  final url = web.URL.createObjectURL(blob);
  final a = web.document.createElement('a') as web.HTMLAnchorElement;
  a.href = url;
  a.download = name;
  web.document.body!.append(a);
  a.click();
  a.remove();
  Timer(const Duration(minutes: 1), () => web.URL.revokeObjectURL(url));
}

/// Shows a real HTML button, so that the download starts directly from a tap.
Future<void> fsSaveFromTap(String path, String mime) {
  final bytes = _mem[path];
  if (bytes == null) return Future.value();
  final done = Completer<void>();
  final box = web.document.createElement('div') as web.HTMLDivElement;
  box.setAttribute('style', 'position:fixed;inset:0;z-index:2147483647;background:rgba(0,0,0,.8);display:flex;flex-direction:column;align-items:center;justify-content:center;gap:16px;padding:24px');
  void close() {
    box.remove();
    if (!done.isCompleted) done.complete();
  }

  void button(String label, void Function() onTap) {
    final b = web.document.createElement('button') as web.HTMLButtonElement;
    b.textContent = label;
    b.setAttribute('style', 'font-size:18px;padding:14px 24px;border-radius:12px;border:0;width:260px;background:#fff;color:#000');
    b.addEventListener('click', ((web.Event e) => onTap()).toJS);
    box.append(b);
  }

  button('Download', () {
    fsDownload(path, mime);
    close();
  });
  button('Close', close);
  web.document.body!.append(box);
  return done.future;
}

/// Lets the pilot choose files with a plain HTML file box, which stays on screen until the files are read.
Future<List<(String, Uint8List)>> fsPickFromTap() {
  final done = Completer<List<(String, Uint8List)>>();
  final box = web.document.createElement('div') as web.HTMLDivElement;
  box.setAttribute('style', 'position:fixed;inset:0;z-index:2147483647;background:rgba(0,0,0,.9);color:#fff;font:18px sans-serif;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:20px;padding:24px;text-align:center');
  final label = web.document.createElement('div') as web.HTMLDivElement;
  label.textContent = 'Choose your backup file (.elbk or .db)';
  final input = web.document.createElement('input') as web.HTMLInputElement;
  input.type = 'file';
  input.multiple = true;
  final cancel = web.document.createElement('button') as web.HTMLButtonElement;
  cancel.textContent = 'Cancel';
  cancel.setAttribute('style', 'font-size:18px;padding:14px 24px;border-radius:12px;border:0;width:260px;background:#fff;color:#000');

  void finish(List<(String, Uint8List)> files) {
    box.remove();
    if (!done.isCompleted) done.complete(files);
  }

  Future<void> read() async {
    final list = input.files;
    if (list == null || list.length == 0) return;
    label.textContent = 'Reading file...';
    try {
      final out = <(String, Uint8List)>[];
      for (var i = 0; i < list.length; i++) {
        final f = list.item(i)!;
        final buf = await f.arrayBuffer().toDart;
        out.add((f.name, buf.toDart.asUint8List()));
      }
      finish(out);
    } catch (e) {
      label.textContent = 'Could not read the file: $e';
    }
  }

  input.addEventListener('change', ((web.Event e) {
    read();
  }).toJS);
  cancel.addEventListener('click', ((web.Event e) => finish([])).toJS);
  box.append(label);
  box.append(input);
  box.append(cancel);
  web.document.body!.append(box);
  return done.future;
}

// Whole database files (needed for backup and restore). These use the database factory's
// byte functions; they are called dynamically so a missing function fails only at run time.
Future<Uint8List> fsReadDb(String path) async => await (databaseFactory as dynamic).readDatabaseBytes(path) as Uint8List;
Future<void> fsWriteDb(String path, Uint8List bytes) async {
  final data = Uint8List.fromList(bytes);
  // Phone backups may be marked WAL, which browser SQLite cannot open: mark as normal journal.
  if (data.length > 20 && String.fromCharCodes(data.sublist(0, 15)) == 'SQLite format 3') {
    data[18] = 1;
    data[19] = 1;
  }
  await (databaseFactory as dynamic).writeDatabaseBytes(path, data);
}

Future<void> fsDeleteDb(String path) => deleteDatabase(path);

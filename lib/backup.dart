import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;
import 'db.dart';
import 'platform/fsx.dart';

/// A backup is one file (.elbk) that holds the database AND the pilot and aircraft photos.
/// Layout: "ELBK1", then entries of [uint32 name length][uint64 data length][name][data].
/// Entries: "db", "photo/profile<ext>", "photo/aircraft/<aircraft id><ext>".
/// Older backups (a plain .db file) can still be restored.
const _magic = 'ELBK1';

bool _exists(String? path) => fsExistsSync(path);

/// Writes the backup file (database + photos) and returns its path. [baseName] has no extension.
Future<String> createBackupFile(String baseName) async {
  final dbCopy = await Db.i.backupCopy('$baseName.db');
  final out = BytesBuilder(copy: false);
  out.add(utf8.encode(_magic));
  void put(String name, List<int> data) {
    final n = utf8.encode(name);
    final h = ByteData(12)
      ..setUint32(0, n.length)
      ..setUint32(4, 0) // web has no 64-bit access: high word, then low word
      ..setUint32(8, data.length);
    out.add(h.buffer.asUint8List());
    out.add(n);
    out.add(data);
  }

  put('db', await fsRead(dbCopy));
  try {
    await fsDelete(dbCopy);
  } catch (_) {}
  final pr = await Db.i.profile();
  final pp = pr['photo'] as String?;
  if (_exists(pp)) put('photo/profile${p.extension(pp!).toLowerCase()}', await fsRead(pp));
  for (final a in await Db.i.aircraft()) {
    if (_exists(a.photo)) put('photo/aircraft/${a.id}${p.extension(a.photo!).toLowerCase()}', await fsRead(a.photo!));
  }
  final path = p.join(fsTempDir(), '$baseName.elbk');
  await fsWrite(path, out.takeBytes());
  return path;
}

/// Lets the pilot choose one or more backup files; returns their paths.
/// (In the browser the chosen files are first placed in browser storage.)
Future<List<String>> pickDbFiles() async {
  if (kIsWeb) {
    final picked = <String>[];
    var n = 0;
    for (final (name, bytes) in await fsPickFromTap()) {
      final path = p.join(fsTempDir(), 'pick_${n++}_$name');
      await fsWrite(path, bytes);
      picked.add(path);
    }
    return picked;
  }
  final r = await FilePicker.platform.pickFiles(allowMultiple: true, type: FileType.any);
  if (r == null) return [];
  final out = <String>[];
  for (final f in r.files) {
    if (f.path != null) out.add(f.path!);
  }
  return out;
}

Future<String> _writePhoto(Uint8List data, String ext, int n) async {
  final dir = await fsDocsDir();
  final dest = p.join(dir, 'photo_${DateTime.now().millisecondsSinceEpoch}_$n$ext');
  await fsWrite(dest, data);
  return dest;
}

/// Merges one database image into the open database.
Future<int> _mergeDbBytes(Uint8List dbData) async {
  final tmp = p.join(fsTempDir(), 'restore_${DateTime.now().millisecondsSinceEpoch}.db');
  await fsWriteDb(tmp, dbData);
  try {
    return await Db.i.mergeFrom(tmp);
  } finally {
    try {
      await fsDeleteDb(tmp);
    } catch (_) {}
  }
}

/// Merges one backup (new .elbk or old .db). Photos are restored only where the pilot / aircraft has none yet.
Future<int> _mergeOne(String path) async {
  final bytes = await fsRead(path);
  final isBundle = bytes.length >= _magic.length && utf8.decode(bytes.sublist(0, _magic.length), allowMalformed: true) == _magic;
  if (!isBundle) return kIsWeb ? _mergeDbBytes(bytes) : Db.i.mergeFrom(path);
  final bd = ByteData.sublistView(bytes);
  final entries = <String, Uint8List>{};
  var pos = _magic.length;
  while (pos + 12 <= bytes.length) {
    final nl = bd.getUint32(pos), dl = bd.getUint32(pos + 4) * 4294967296 + bd.getUint32(pos + 8);
    pos += 12;
    if (pos + nl + dl > bytes.length) break;
    final name = utf8.decode(bytes.sublist(pos, pos + nl));
    pos += nl;
    entries[name] = Uint8List.sublistView(bytes, pos, pos + dl);
    pos += dl;
  }
  final dbData = entries['db'];
  if (dbData == null) return 0;
  var added = await _mergeDbBytes(dbData);

  var n = 0;
  // pilot photo
  final pr = await Db.i.profile();
  if (!_exists(pr['photo'] as String?)) {
    for (final e in entries.entries) {
      if (e.key.startsWith('photo/profile')) {
        await Db.i.saveProfile({'photo': await _writePhoto(e.value, p.extension(e.key), n++)});
        added++;
        break;
      }
    }
  }
  // aircraft photos
  for (final a in await Db.i.aircraft()) {
    if (_exists(a.photo)) continue;
    for (final e in entries.entries) {
      if (e.key.startsWith('photo/aircraft/${a.id}.')) {
        a.photo = await _writePhoto(e.value, p.extension(e.key), n++);
        await Db.i.saveAircraft(a);
        added++;
        break;
      }
    }
  }
  return added;
}

/// Why the last restore failed, or null if every file was read.
String? lastRestoreError;

/// Merges every file into the open database (nothing is overwritten). Returns the records added.
Future<int> mergeFiles(List<String> paths) async {
  var total = 0;
  lastRestoreError = null;
  for (final f in paths) {
    try {
      total += await _mergeOne(f);
    } catch (e) {
      lastRestoreError = '$e'; // this file is skipped
    }
  }
  return total;
}

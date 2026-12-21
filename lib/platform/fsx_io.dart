import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

/// Phone apps: nothing to prepare.
Future<void> fsInit() async {}

/// Folder for temporary files.
String fsTempDir() => Directory.systemTemp.path;

/// Folder for files that must stay (photos).
Future<String> fsDocsDir() async => (await getApplicationDocumentsDirectory()).path;

bool fsExistsSync(String? path) => path != null && path.isNotEmpty && File(path).existsSync();
Future<bool> fsExists(String path) => File(path).exists();
Future<Uint8List> fsRead(String path) => File(path).readAsBytes();

Future<void> fsWrite(String path, List<int> bytes) async {
  await File(path).writeAsBytes(bytes, flush: true);
}

Future<void> fsDelete(String path) async {
  final f = File(path);
  if (await f.exists()) await f.delete();
}

/// An image for a stored photo, or null when the file is gone.
ImageProvider? fsImage(String? path) => fsExistsSync(path) ? FileImage(File(path!)) : null;

/// Web only (browser download). Does nothing on the phone.
Future<void> fsDownload(String path, String mime) async {}

/// Database files (same as normal files on the phone).
Future<Uint8List> fsReadDb(String path) => fsRead(path);
Future<void> fsWriteDb(String path, Uint8List bytes) => fsWrite(path, bytes);
Future<void> fsDeleteDb(String path) => fsDelete(path);

/// Web only; phone apps use the normal share sheet.
Future<void> fsSaveFromTap(String path, String mime) async {}

/// Web only; phone apps use FilePicker.
Future<List<(String, Uint8List)>> fsPickFromTap() async => [];

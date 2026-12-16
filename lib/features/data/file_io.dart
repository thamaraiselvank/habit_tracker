import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the Android share sheet with a file (Drive, WhatsApp, Gmail…).
Future<void> shareBytes(Uint8List bytes, String fileName, {required String mimeType, String? text}) async {
  final dir = await getTemporaryDirectory();
  final file = File(p.join(dir.path, fileName));
  await file.writeAsBytes(bytes, flush: true);
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: mimeType)],
      text: text,
      subject: fileName,
    ),
  );
}

/// Lets the user choose where to save the file (e.g. Downloads).
/// Returns false when cancelled.
Future<bool> saveBytes(Uint8List bytes, String fileName, {required String mimeType}) async {
  final uri = await FilePicker.saveFile(fileName: fileName, bytes: bytes, mimeType: mimeType);
  return uri != null;
}

/// Lets the user pick a file; returns its name and bytes, or null when cancelled.
Future<(String, Uint8List)?> pickFile({List<String>? extensions}) async {
  final files = await FilePicker.pickFiles(
    type: extensions == null ? FileType.any : FileType.custom,
    allowedExtensions: extensions,
  );
  if (files.isEmpty) return null;
  final f = files.first;
  return (f.name, await f.readAsBytes());
}

const mimeJson = 'application/json';
const mimeCsv = 'text/csv';
const mimeXlsx = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

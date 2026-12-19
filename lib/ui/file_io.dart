import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';

/// Cross-platform file access (Windows, macOS, Linux, Android) via native dialogs.
class FileIO {
  /// Pick a file and return (name, bytes), or null if cancelled.
  static Future<(String, Uint8List)?> open({List<String>? extensions, bool images = false}) async {
    final f = await FilePicker.pickFile(
      type: images ? FileType.image : (extensions == null || Platform.isAndroid ? FileType.any : FileType.custom),
      allowedExtensions: images || Platform.isAndroid ? null : extensions,
    );
    if (f == null) return null;
    return (f.name, await f.readAsBytes());
  }

  /// Save one file. Returns a human-readable location, or null if cancelled.
  static Future<String?> save(String fileName, Uint8List bytes, {String mime = 'application/octet-stream'}) async {
    final ext = fileName.contains('.') ? fileName.split('.').last : null;
    final uri = await FilePicker.saveFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: mime,
      darwinOptions: DarwinOptions(saveExtensions: ext == null ? null : [ext]),
      windowsOptions: WindowsOptions(saveExtensions: ext == null ? null : [ext]),
      linuxOptions: LinuxOptions(saveExtensions: ext == null ? null : [ext]),
    );
    if (uri == null) return null;
    return uri.scheme == 'file' ? uri.toFilePath() : fileName;
  }

  /// Write directly to a known path (desktop "Save" after a first "Save as").
  static Future<void> writePath(String path, Uint8List bytes) => File(path).writeAsBytes(bytes, flush: true);

  /// Save several files: a folder on desktop, a .zip on Android (or if no folder access).
  static Future<String?> saveMany(String zipName, Map<String, Uint8List> files) async {
    if (!Platform.isAndroid) {
      final dir = await FilePicker.pickDirectory(dialogTitle: 'Choose a folder for the exported files');
      if (dir == null) return null;
      if (dir.scheme == 'file') {
        final base = dir.toFilePath();
        for (final e in files.entries) {
          await File('$base${Platform.pathSeparator}${e.key}').writeAsBytes(e.value, flush: true);
        }
        return base;
      }
    }
    final archive = Archive();
    for (final e in files.entries) {
      archive.addFile(ArchiveFile(e.key, e.value.length, e.value));
    }
    final zip = ZipEncoder().encode(archive);
    return save(zipName, Uint8List.fromList(zip), mime: 'application/zip');
  }
}

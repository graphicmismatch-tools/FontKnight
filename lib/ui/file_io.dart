import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

/// Cross-platform file access (Windows, macOS, Linux, Android) via native dialogs.
class FileIO {
  /// Pick a file and return (name, bytes), or null if cancelled.
  static Future<(String, Uint8List)?> open({List<String>? extensions, bool images = false}) async {
    final f = await openWithPath(extensions: extensions, images: images);
    return f == null ? null : (f.$1, f.$2);
  }

  /// Like [open], plus the file's real path where it has one (desktop). On Android the
  /// picker hands out a temporary copy, so no path is returned there.
  static Future<(String, Uint8List, String?)?> openWithPath({List<String>? extensions, bool images = false}) async {
    final f = await FilePicker.pickFile(
      type: images ? FileType.image : (extensions == null || Platform.isAndroid ? FileType.any : FileType.custom),
      allowedExtensions: images || Platform.isAndroid ? null : extensions,
    );
    if (f == null) return null;
    String? path;
    try {
      path = Platform.isAndroid ? null : f.path;
    } catch (_) {}
    return (f.name, await f.readAsBytes(), path);
  }

  /// True where "Save" can't write back to a file chosen in the system picker, so
  /// projects are kept in the app's own storage instead (Android).
  static bool get projectsLiveInApp => Platform.isAndroid;

  /// Folder for projects kept inside the app (Android "Save").
  static Future<Directory> projectsDir() async {
    final d = Directory('${(await getApplicationDocumentsDirectory()).path}${Platform.pathSeparator}projects');
    await d.create(recursive: true);
    return d;
  }

  /// Projects saved inside the app, newest first.
  static Future<List<File>> listAppProjects() async {
    final d = await projectsDir();
    final files = d.listSync().whereType<File>().where((f) => f.path.endsWith('.fontknight')).toList();
    files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    return files;
  }

  static Future<File> _recoveryFile() async {
    final d = await getApplicationSupportDirectory();
    await d.create(recursive: true);
    return File('${d.path}${Platform.pathSeparator}recovery.json');
  }

  /// Crash / close recovery copy of unsaved work.
  static Future<void> writeRecovery(String json) async => (await _recoveryFile()).writeAsString(json, flush: true);
  static Future<String?> readRecovery() async {
    final f = await _recoveryFile();
    return await f.exists() ? f.readAsString() : null;
  }

  static Future<void> clearRecovery() async {
    final f = await _recoveryFile();
    if (await f.exists()) await f.delete();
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

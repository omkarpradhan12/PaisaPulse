import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class ReceiptStorageService {
  static const String receiptsDirName = 'trip_receipts';
  static final ImagePicker _picker = ImagePicker();

  static Future<Directory> getReceiptsDirectory() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, receiptsDirName));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  /// Picks an image from camera/gallery, copies a compressed copy into app docs,
  /// and returns the relative filename for portable storage across backups.
  static Future<String?> pickAndSaveReceipt(ImageSource source) async {
    final picked = await _picker.pickImage(
      source: source,
      imageQuality: 70,
      maxWidth: 1200,
    );
    if (picked == null) return null;

    final dir = await getReceiptsDirectory();
    final rawExt = p.extension(picked.path).toLowerCase();
    final ext = (rawExt == '.png' || rawExt == '.webp' || rawExt == '.jpeg')
        ? rawExt
        : '.jpg';
    final fileName = 'receipt_${DateTime.now().microsecondsSinceEpoch}$ext';
    final destPath = p.join(dir.path, fileName);
    await File(picked.path).copy(destPath);
    return fileName;
  }

  static Future<File?> resolveReceiptFile(String? storedPath) async {
    if (storedPath == null || storedPath.trim().isEmpty) return null;
    final trimmed = storedPath.trim();
    if (p.isAbsolute(trimmed)) {
      final f = File(trimmed);
      if (f.existsSync()) return f;
    }
    final dir = await getReceiptsDirectory();
    final file = File(p.join(dir.path, p.basename(trimmed)));
    return file.existsSync() ? file : null;
  }

  static Future<void> deleteReceiptFile(String? storedPath) async {
    try {
      final file = await resolveReceiptFile(storedPath);
      if (file != null && file.existsSync()) {
        file.deleteSync();
      }
    } catch (_) {}
  }
}

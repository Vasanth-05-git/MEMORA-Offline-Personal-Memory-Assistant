import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/memory.dart';
import 'database_service.dart';

/// Encrypted Offline Backup & Restoration Service (Section IV-E).
///
/// Exports all MEMORA memories into a password-protected `.memora` archive
/// using iterated HMAC-SHA256 key stretching, authenticated CTR-HMAC-SHA256
/// stream encryption, and integrity verification before restore.
class BackupService {
  BackupService._();

  static const String _magicHeader = 'MEMORA_ENC_V1';
  static const int _kdfIterations = 10000;

  /// Derive 32-byte encryption key + 32-byte MAC key from [password] and [salt].
  static ({Uint8List encKey, Uint8List macKey}) _deriveKeys(
    String password,
    Uint8List salt,
  ) {
    var block = Uint8List.fromList(utf8.encode(password) + salt);
    for (int i = 0; i < _kdfIterations; i++) {
      final digest = Hmac(sha256, salt).convert(block);
      block = Uint8List.fromList(digest.bytes);
    }
    final encKey = Uint8List.fromList(sha256.convert([...block, 0x01]).bytes);
    final macKey = Uint8List.fromList(sha256.convert([...block, 0x02]).bytes);
    return (encKey: encKey, macKey: macKey);
  }

  static Uint8List _keystreamTransform(
    Uint8List input,
    Uint8List encKey,
    Uint8List nonce,
  ) {
    final output = Uint8List(input.length);
    final hmac = Hmac(sha256, encKey);
    int offset = 0;
    int counter = 0;

    while (offset < input.length) {
      final ctrBytes = Uint8List(4)
        ..buffer.asByteData().setUint32(0, counter, Endian.big);
      final block = hmac.convert([...nonce, ...ctrBytes]).bytes;
      final take = min(block.length, input.length - offset);
      for (int i = 0; i < take; i++) {
        output[offset + i] = input[offset + i] ^ block[i];
      }
      offset += take;
      counter++;
    }
    return output;
  }

  /// Directory where backups are saved (prefers public Download folder on Android so
  /// users can move `.memora` files to external storage before a factory reset).
  static Future<Directory> getBackupDirectory() async {
    if (Platform.isAndroid) {
      final downloads = Directory('/storage/emulated/0/Download');
      try {
        if (await downloads.exists()) {
          return downloads;
        }
      } catch (_) {}
      final ext = await getExternalStorageDirectory();
      if (ext != null) return ext;
    }
    return await getApplicationDocumentsDirectory();
  }

  /// Export all memories into a password-protected `.memora` file.
  static Future<({File file, int count})> exportEncryptedBackup({
    required String password,
    required DatabaseService dbService,
  }) async {
    if (password.trim().isEmpty) {
      throw ArgumentError('Backup password cannot be empty.');
    }

    final memories = dbService.getAllMemories();
    final payloadJson = jsonEncode({
      'format': _magicHeader,
      'exportedAt': DateTime.now().toIso8601String(),
      'count': memories.length,
      'memories': memories.map((m) => m.toJson()).toList(),
    });
    final plainBytes = Uint8List.fromList(utf8.encode(payloadJson));

    final rng = Random.secure();
    final salt = Uint8List.fromList(List.generate(16, (_) => rng.nextInt(256)));
    final nonce = Uint8List.fromList(List.generate(16, (_) => rng.nextInt(256)));

    final keys = _deriveKeys(password, salt);
    final cipherBytes = _keystreamTransform(plainBytes, keys.encKey, nonce);

    final macData = [...salt, ...nonce, ...cipherBytes];
    final macTag = Hmac(sha256, keys.macKey).convert(macData).bytes;

    final envelope = jsonEncode({
      'magic': _magicHeader,
      'salt': base64Encode(salt),
      'nonce': base64Encode(nonce),
      'ciphertext': base64Encode(cipherBytes),
      'mac': base64Encode(macTag),
    });

    final dir = await getBackupDirectory();
    final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    final outPath = p.join(dir.path, 'memora_backup_$stamp.memora');
    final file = File(outPath);
    try {
      await file.writeAsString(envelope, flush: true);
      return (file: file, count: memories.length);
    } catch (_) {
      // Fallback to app documents directory if scoped storage restricts /Download
      final docs = await getApplicationDocumentsDirectory();
      final fallbackFile = File(p.join(docs.path, 'memora_backup_$stamp.memora'));
      await fallbackFile.writeAsString(envelope, flush: true);
      return (file: fallbackFile, count: memories.length);
    }
  }

  /// List available `.memora` backup files on device storage.
  static Future<List<File>> listAvailableBackups() async {
    final dirs = <Directory>[];
    try {
      dirs.add(await getBackupDirectory());
    } catch (_) {}
    try {
      final docs = await getApplicationDocumentsDirectory();
      if (!dirs.any((d) => d.path == docs.path)) {
        dirs.add(docs);
      }
    } catch (_) {}

    final files = <File>[];
    for (final dir in dirs) {
      try {
        if (await dir.exists()) {
          await for (final entity in dir.list()) {
            if (entity is File && entity.path.toLowerCase().endsWith('.memora')) {
              files.add(entity);
            }
          }
        }
      } catch (_) {}
    }

    files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    return files;
  }

  /// Decrypt and restore a password-protected `.memora` backup file into [dbService].
  static Future<int> restoreEncryptedBackup({
    required File backupFile,
    required String password,
    required DatabaseService dbService,
  }) async {
    if (!await backupFile.exists()) {
      throw ArgumentError('Backup file does not exist.');
    }

    final raw = await backupFile.readAsString();
    final Map<String, dynamic> envelope = jsonDecode(raw);
    if (envelope['magic'] != _magicHeader) {
      throw const FormatException('Invalid .memora backup format.');
    }

    final salt = base64Decode(envelope['salt'] as String);
    final nonce = base64Decode(envelope['nonce'] as String);
    final cipherBytes = base64Decode(envelope['ciphertext'] as String);
    final expectedMac = base64Decode(envelope['mac'] as String);

    final keys = _deriveKeys(password, salt);
    final computedMac =
        Hmac(sha256, keys.macKey).convert([...salt, ...nonce, ...cipherBytes]).bytes;

    // Constant-time MAC verification
    if (computedMac.length != expectedMac.length) {
      throw const FormatException('Incorrect password or corrupted backup.');
    }
    int diff = 0;
    for (int i = 0; i < computedMac.length; i++) {
      diff |= computedMac[i] ^ expectedMac[i];
    }
    if (diff != 0) {
      throw const FormatException('Incorrect password or corrupted backup.');
    }

    final plainBytes = _keystreamTransform(cipherBytes, keys.encKey, nonce);
    final Map<String, dynamic> payload = jsonDecode(utf8.decode(plainBytes));
    final List<dynamic> list = payload['memories'] as List<dynamic>? ?? [];

    int restored = 0;
    for (final item in list) {
      final mem = Memory.fromJson(Map<String, dynamic>.from(item as Map));
      await dbService.saveMemory(mem);
      restored++;
    }
    return restored;
  }
}


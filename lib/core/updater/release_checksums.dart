import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// `checksums.txt` 解析结果（包含可选构建号元数据与文件名 -> SHA-256 映射）
class ReleaseChecksumsManifest {
  final int? buildNumber;
  final String? pubspecVersion;
  final Map<String, String> sha256ByFile;

  const ReleaseChecksumsManifest({
    this.buildNumber,
    this.pubspecVersion,
    this.sha256ByFile = const {},
  });

  /// 解析标准 `sha256sum` 与头部 `# key=value` 注释行
  static ReleaseChecksumsManifest parse(String raw) {
    int? buildNumber;
    String? pubspecVersion;
    final map = <String, String>{};
    final hashLineRe = RegExp(r'^([a-fA-F0-9]{64})\s+\*?(.+)$');

    for (final line in raw.split(RegExp(r'\r?\n'))) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      if (trimmed.startsWith('#')) {
        final comment = trimmed.substring(1).trim();
        if (comment.startsWith('build_number=')) {
          buildNumber = int.tryParse(comment.substring('build_number='.length).trim());
        } else if (comment.startsWith('pubspec_version=')) {
          pubspecVersion = comment.substring('pubspec_version='.length).trim();
        }
        continue;
      }
      final match = hashLineRe.firstMatch(trimmed);
      if (match == null) continue;
      final digest = match.group(1)!.toLowerCase();
      final fileName = p.basename(match.group(2)!.trim());
      if (fileName.isNotEmpty) {
        map[fileName] = digest;
      }
    }
    return ReleaseChecksumsManifest(
      buildNumber: buildNumber,
      pubspecVersion: pubspecVersion,
      sha256ByFile: Map.unmodifiable(map),
    );
  }
}

/// 下载文件的流式 SHA-256 计算与历史安装包缓存清理工具
class ReleaseChecksums {
  ReleaseChecksums._();

  /// 流式计算文件小写 hex SHA-256 摘要，避免大包一次性读入内存
  static Future<String> computeFileSha256(File file) async {
    final collector = _DigestCollector();
    final input = sha256.startChunkedConversion(collector);
    await for (final chunk in file.openRead()) {
      input.add(chunk);
    }
    input.close();
    return collector.value?.toString().toLowerCase() ?? '';
  }

  /// 校验本地文件是否匹配期望的 SHA-256 摘要（大小写不敏感）
  static Future<bool> verifyFileSha256(File file, String expectedHex) async {
    final normalized = expectedHex.trim().toLowerCase();
    if (normalized.isEmpty || !await file.exists()) return false;
    final actual = await computeFileSha256(file);
    return actual == normalized;
  }

  /// 校验下载安装包的内容类型、体积合理性、二进制魔数与可选 SHA-256
  static Future<void> validateInstallerFile(
    File file, {
    required String fileName,
    int expectedSizeBytes = 0,
    String? expectedSha256,
    String? contentType,
  }) async {
    final ct = contentType?.trim().toLowerCase() ?? '';
    if (ct.contains('text/html') ||
        ct.contains('application/xhtml') ||
        ct.contains('application/json') ||
        ct.contains('text/plain')) {
      throw Exception('下载镜像返回了非安装包内容 ($ct)，已拦截并切换节点');
    }
    if (!await file.exists()) {
      throw Exception('安装包文件不存在');
    }
    final size = await file.length();
    if (size < 64) {
      throw Exception('安装包文件异常过小 ($size B)');
    }
    if (expectedSizeBytes > 0 &&
        (size < (expectedSizeBytes * 0.90).floor() || size > (expectedSizeBytes * 1.10).ceil())) {
      throw Exception('安装包体积异常（实际 $size B，预期约 $expectedSizeBytes B）');
    }
    final lower = fileName.trim().toLowerCase();
    final header = await _readMagicHeader(file, 4);
    final needZipMagic = lower.endsWith('.apk') ||
        lower.endsWith('.zip') ||
        lower.endsWith('.ipa') ||
        lower.endsWith('.hap') ||
        lower.endsWith('.msix');
    if (needZipMagic &&
        (header.length < 4 ||
            header[0] != 0x50 ||
            header[1] != 0x4B ||
            header[2] != 0x03 ||
            header[3] != 0x04)) {
      throw Exception('安装包头部校验失败（非有效 APK/ZIP 文件），可能被镜像劫持');
    }
    if (lower.endsWith('.exe') && (header.length < 2 || header[0] != 0x4D || header[1] != 0x5A)) {
      throw Exception('Windows 安装包头部校验失败（非有效 EXE 文件），可能被镜像劫持');
    }
    final expected = expectedSha256?.trim() ?? '';
    if (expected.isNotEmpty) {
      final valid = await verifyFileSha256(file, expected);
      if (!valid) {
        throw Exception('安装包 SHA-256 校验失败，请切换镜像节点或重新下载');
      }
    }
  }

  static Future<List<int>> _readMagicHeader(File file, int count) async {
    final raf = await file.open();
    try {
      return await raf.read(count);
    } finally {
      await raf.close();
    }
  }

  /// 清理更新缓存目录中的过期安装包与半成品 `.part` 文件
  static Future<int> cleanupStaleUpdates(
    Directory updateDir, {
    String? keepFileName,
  }) async {
    if (!await updateDir.exists()) return 0;
    var removed = 0;
    await for (final entity in updateDir.list(followLinks: false)) {
      if (entity is! File) continue;
      final base = p.basename(entity.path);
      if (keepFileName != null && base == keepFileName) continue;
      try {
        await entity.delete();
        removed++;
      } catch (_) {}
    }
    return removed;
  }
}

class _DigestCollector implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}

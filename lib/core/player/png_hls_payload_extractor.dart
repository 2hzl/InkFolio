import 'dart:typed_data';

/// 伪装图片/自定义前缀 HLS 与 MPEG-TS 载荷提取及 188B 同步对齐器
class PngHlsPayloadExtractor {
  PngHlsPayloadExtractor._();

  static final Uint8List _pngSignature =
      Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);

  static bool isPngHeader(Uint8List bytes) {
    if (bytes.length < _pngSignature.length) return false;
    for (var i = 0; i < _pngSignature.length; i++) {
      if (bytes[i] != _pngSignature[i]) return false;
    }
    return true;
  }

  static bool isDisguisedImageHeader(Uint8List bytes) {
    if (bytes.length < 4) return false;
    if (isPngHeader(bytes)) return true;
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) return true; // JPEG
    if (bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x38) return true; // GIF
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x46 &&
        bytes[8] == 0x57 && bytes[9] == 0x45 && bytes[10] == 0x42 && bytes[11] == 0x50) {
      return true; // WebP
    }
    return false;
  }

  /// 在任意伪装头字节中定位连续 2~3 个 188B 步长的 MPEG-TS 同步字 `0x47`
  static int findMpegTsSyncOffset(Uint8List bytes, {int maxScanBytes = 65536}) {
    if (bytes.length < 188 * 2) return -1;
    final limit = (bytes.length - 188 * 2) < maxScanBytes ? (bytes.length - 188 * 2) : maxScanBytes;
    for (var i = 0; i <= limit; i++) {
      if (bytes[i] != 0x47 || bytes[i + 188] != 0x47) continue;
      if (i + 376 < bytes.length && bytes[i + 376] != 0x47) continue;
      return i;
    }
    return -1;
  }

  /// 从 PNG（`roUd`/块扫描）、JPEG、GIF、WebP 或任意前缀伪装容器中取出真实 HLS/TS 载荷
  static Uint8List? extractPayload(Uint8List bytes) {
    if (bytes.length < 16) return null;
    if (isPngHeader(bytes)) {
      var offset = _pngSignature.length;
      while (offset + 8 <= bytes.length) {
        final length = (bytes[offset] << 24) | (bytes[offset + 1] << 16) | (bytes[offset + 2] << 8) | bytes[offset + 3];
        if (length < 0) break;
        final typeStart = offset + 4;
        final dataStart = offset + 8;
        final dataEnd = dataStart + length;
        if (dataStart > bytes.length) break;
        final safeEnd = dataEnd > bytes.length ? bytes.length : dataEnd;
        final type = String.fromCharCodes(bytes.sublist(typeStart, typeStart + 4));
        final chunk = Uint8List.sublistView(bytes, dataStart, safeEnd);
        if ((type == 'roUd' || type == 'roud' || type == 'ROUD') && chunk.isNotEmpty) return chunk;
        if (chunk.length > 3) {
          if (chunk[0] == 0x23 && chunk[1] == 0x45 && chunk[2] == 0x58 && chunk[3] == 0x54) return chunk;
          if (chunk[0] == 0x47) return chunk;
        }
        offset = dataEnd + 4;
        if (length == 0) break;
      }
    }
    if (isDisguisedImageHeader(bytes) || bytes[0] != 0x47) {
      final tsOff = findMpegTsSyncOffset(bytes);
      if (tsOff >= 0) return Uint8List.sublistView(bytes, tsOff);
      final scanLen = bytes.length < 65536 ? bytes.length : 65536;
      for (var i = 0; i + 7 <= scanLen; i++) {
        if (bytes[i] == 0x23 &&
            bytes[i + 1] == 0x45 &&
            bytes[i + 2] == 0x58 &&
            bytes[i + 3] == 0x54 &&
            bytes[i + 4] == 0x4D &&
            bytes[i + 5] == 0x33 &&
            bytes[i + 6] == 0x55) {
          return Uint8List.sublistView(bytes, i);
        }
      }
    }
    return null;
  }

  /// 将伪装载荷对齐成合法 188 字节 TS 包边界（支持 0~4096 字节任意前缀跳过）
  static Uint8List normalizeTsPayload(Uint8List payload) {
    if (payload.isEmpty || payload[0] == 0x23) return payload;
    final syncOff = findMpegTsSyncOffset(payload, maxScanBytes: 4096);
    if (syncOff >= 0) {
      return syncOff == 0 ? payload : Uint8List.sublistView(payload, syncOff);
    }
    for (var i = 0; i < 4 && i < payload.length; i++) {
      if (payload[i] == 0x47 && (payload.length - i) % 188 == 0) {
        return Uint8List.sublistView(payload, i);
      }
    }
    return payload;
  }
}

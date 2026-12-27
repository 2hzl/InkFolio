import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

class _BoundedLimitExceeded implements Exception {
  const _BoundedLimitExceeded();
}

class _BoundedBytesSink implements Sink<List<int>> {
  final int maxBytes;
  final BytesBuilder _builder = BytesBuilder(copy: false);
  int _total = 0;

  _BoundedBytesSink(this.maxBytes);

  @override
  void add(List<int> chunk) {
    _total += chunk.length;
    if (_total > maxBytes) {
      throw const _BoundedLimitExceeded();
    }
    _builder.add(chunk);
  }

  @override
  void close() {}

  List<int> takeBytes() => _builder.takeBytes();
}

/// WorkspaceKit 统一安全护卫：
/// 1. 有界流式 ZLib 解压（防 Zip-Bomb OOM）；
/// 2. 外网公开 URL SSRF 严格拦截（禁环回/私网/CGNAT/链路本地/IPv6-mapped/18100 端口）；
/// 3. SHA-256 摘要完整性校验；
/// 4. 值级内嵌凭据识别（防 Bearer/Basic/敏感查询参数外泄）。
class WorkspaceKitSecurity {
  WorkspaceKitSecurity._();

  static final RegExp sensitiveKeyRe = RegExp(
    r'(cookie|token|authorization|apikey|api_key|secret|password|passwd|stoken|session|credential|private_key)',
    caseSensitive: false,
  );

  static final RegExp _inlineSecretValueRe = RegExp(
    r'(^|\s)(bearer|basic)\s+[a-zA-Z0-9._~+/=-]{8,}',
    caseSensitive: false,
  );

  /// 流式有界 RFC 1950 zlib 解压：累加字节一旦突破 [maxBytes] 立即中止并抛出 [FormatException]
  static List<int> inflateBounded(List<int> compressed, {required int maxBytes}) {
    final sink = _BoundedBytesSink(maxBytes);
    final conv = ZLibDecoder().startChunkedConversion(sink);
    try {
      const chunkSize = 4096;
      for (var i = 0; i < compressed.length; i += chunkSize) {
        final end = (i + chunkSize < compressed.length) ? i + chunkSize : compressed.length;
        conv.add(compressed.sublist(i, end));
      }
      conv.close();
      return sink.takeBytes();
    } on _BoundedLimitExceeded {
      throw FormatException('解压体积超过安全上限 ($maxBytes bytes)');
    }
  }

  /// 校验 URL 是否为安全的公开 HTTP(S) 外网地址（全面拦截 SSRF 与含敏感参数 URL）
  static bool isSafePublicUrl(String raw, {bool rejectSensitiveQuery = true}) {
    final clean = raw.trim();
    if (!(clean.startsWith('http://') || clean.startsWith('https://'))) {
      return false;
    }
    final uri = Uri.tryParse(clean);
    if (uri == null || uri.host.isEmpty) return false;
    if (uri.userInfo.isNotEmpty) return false;
    if (uri.port == 18100) return false;
    if (rejectSensitiveQuery &&
        uri.queryParameters.keys.any(sensitiveKeyRe.hasMatch)) {
      return false;
    }
    return !_isPrivateOrLocalHost(uri.host);
  }

  static bool _isPrivateOrLocalHost(String rawHost) {
    var host = rawHost.trim().toLowerCase();
    if (host.startsWith('[') && host.endsWith(']')) {
      host = host.substring(1, host.length - 1);
    }
    if (host.isEmpty ||
        host == 'localhost' ||
        host.endsWith('.localhost') ||
        host.endsWith('.local') ||
        host.endsWith('.internal')) {
      return true;
    }
    final addr = InternetAddress.tryParse(host);
    if (addr == null) return false;
    if (addr.type == InternetAddressType.IPv4) {
      return _isPrivateIpv4(addr.rawAddress);
    }
    final bytes = addr.rawAddress;
    if (bytes.length != 16) return true;
    // :: / ::1
    var allZeroPrefix = true;
    for (var i = 0; i < 15; i++) {
      if (bytes[i] != 0) {
        allZeroPrefix = false;
        break;
      }
    }
    if (allZeroPrefix && (bytes[15] == 0 || bytes[15] == 1)) return true;
    // fe80::/10 link-local, fc00::/7 unique local
    if (bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80) return true;
    if ((bytes[0] & 0xfe) == 0xfc) return true;
    // ::ffff:0:0/96 IPv4-mapped IPv6
    var isV4Mapped = true;
    for (var i = 0; i < 10; i++) {
      if (bytes[i] != 0) {
        isV4Mapped = false;
        break;
      }
    }
    if (isV4Mapped && bytes[10] == 0xff && bytes[11] == 0xff) {
      return _isPrivateIpv4(bytes.sublist(12, 16));
    }
    return false;
  }

  static bool _isPrivateIpv4(List<int> b) {
    if (b.length != 4) return true;
    final a = b[0], c = b[1];
    if (a == 0 || a == 10 || a == 127) return true;
    if (a == 169 && c == 254) return true;
    if (a == 172 && c >= 16 && c <= 31) return true;
    if (a == 192 && c == 168) return true;
    if (a == 100 && c >= 64 && c <= 127) return true; // CGNAT 100.64.0.0/10
    return false;
  }

  /// 检测字符串值本身是否包含内嵌 Bearer/Basic 凭据或敏感查询参数 URL
  static bool containsInlineSecret(String value) {
    final t = value.trim();
    if (t.isEmpty) return false;
    if (_inlineSecretValueRe.hasMatch(t)) return true;
    if (t.startsWith('http://') || t.startsWith('https://')) {
      final uri = Uri.tryParse(t);
      if (uri != null &&
          (uri.userInfo.isNotEmpty ||
              uri.queryParameters.keys.any(sensitiveKeyRe.hasMatch))) {
        return true;
      }
    }
    return false;
  }

  /// 若声明了非空 SHA-256，校验字节流摘要完全一致
  static bool verifyOptionalSha256(List<int> bytes, String expectedHex) {
    final clean = expectedHex.trim().toLowerCase();
    if (clean.isEmpty) return true;
    final actual = sha256.convert(bytes).toString().toLowerCase();
    return actual == clean;
  }
}

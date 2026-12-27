import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_js/flutter_js.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pointycastle/export.dart' as pc;

import 'package:deepcloud_mobile/core/download/download_hls_merger.dart';
import 'package:deepcloud_mobile/core/engine/sandbox/hiker_crypto_bridge.dart';
import 'package:deepcloud_mobile/core/player/mp4_cenc_decryptor.dart';
import 'package:deepcloud_mobile/core/player/png_hls_unwrapper.dart';
import 'package:deepcloud_mobile/core/player/streaming/mp4_cenc_box_parser.dart';
import 'package:deepcloud_mobile/core/player/streaming/range_byte_source.dart';
import 'package:deepcloud_mobile/presentation/pages/reader/comic_image_decryptor.dart';

List<int> _u32(int v) => [(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF];
List<int> _box(String type, List<int> body) => [..._u32(8 + body.length), ...type.codeUnits, ...body];

class _MemoryByteSource extends RangeByteSource {
  final Uint8List data;
  _MemoryByteSource(this.data);
  @override
  int get totalLength => data.length;
  @override
  Future<Uint8List> readRange(int start, int endInclusive) async {
    final s = start < 0 ? 0 : start;
    final e = endInclusive >= data.length ? data.length - 1 : endInclusive;
    if (s > e) return Uint8List(0);
    return Uint8List.fromList(data.sublist(s, e + 1));
  }
}

JavascriptRuntime _bootCryptoRuntime() {
  final rt = getJavascriptRuntime();
  rt.evaluate('var global = globalThis; var window = globalThis;');
  for (final path in ['assets/shims/crypto-js.js', '../deepcloud-client/assets/shims/crypto-js.js']) {
    final f = File(path);
    if (f.existsSync()) {
      rt.evaluate(f.readAsStringSync());
      break;
    }
  }
  HikerCryptoBridge.registerChannels(rt);
  rt.evaluate(HikerCryptoBridge.getJsCryptoShim());
  return rt;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('MessageDigest 多算法路由与 update+digest 拼接匹配 RFC 标准值', () {
    final rt = _bootCryptoRuntime();
    addTearDown(rt.dispose);

    final res = rt.evaluate('''
      (function() {
        function bytesOf(s) { var a = []; for (var i = 0; i < s.length; i++) a.push(s.charCodeAt(i)); return a; }
        function hexOf(arr) { var s = ''; for (var i = 0; i < arr.length; i++) s += ('0' + (arr[i] & 0xff).toString(16)).slice(-2); return s; }
        var md5 = java.security.MessageDigest.getInstance('MD5');
        md5.update(bytesOf('hel'));
        var md5Hex = hexOf(md5.digest(bytesOf('lo')));
        var sha1 = java.security.MessageDigest.getInstance('SHA-1');
        sha1.update(bytesOf('he'));
        sha1.update(bytesOf('llo'));
        var sha1Hex = hexOf(sha1.digest());
        var sha512 = java.security.MessageDigest.getInstance('SHA-512');
        var sha512Hex = hexOf(sha512.digest(bytesOf('hello')));
        var hmac1 = javax.crypto.Mac.getInstance('HmacSHA1');
        hmac1.init(new javax.crypto.spec.SecretKeySpec(bytesOf('key'), 'HmacSHA1'));
        hmac1.update(bytesOf('hel'));
        var hmac1Hex = hexOf(hmac1.doFinal(bytesOf('lo')));
        var hmacMd5 = javax.crypto.Mac.getInstance('HmacMD5');
        hmacMd5.init(new javax.crypto.spec.SecretKeySpec(bytesOf('key'), 'HmacMD5'));
        var hmacMd5Hex = hexOf(hmacMd5.doFinal(bytesOf('hello')));
        return JSON.stringify({ md5Hex, sha1Hex, sha512Hex, hmac1Hex, hmacMd5Hex });
      })()
    ''');
    expect(res.isError, isFalse, reason: res.stringResult);
    final data = jsonDecode(res.stringResult) as Map<String, dynamic>;
    final hello = utf8.encode('hello');
    final key = utf8.encode('key');
    expect(data['md5Hex'], crypto.md5.convert(hello).toString());
    expect(data['sha1Hex'], crypto.sha1.convert(hello).toString());
    expect(data['sha512Hex'], crypto.sha512.convert(hello).toString());
    expect(data['hmac1Hex'], crypto.Hmac(crypto.sha1, key).convert(hello).toString());
    expect(data['hmacMd5Hex'], crypto.Hmac(crypto.md5, key).convert(hello).toString());
  });

  test('BouncyCastle ChaCha20Poly1305 支持 encrypt/decrypt 双向及 doFinal 缓冲', () {
    final rt = _bootCryptoRuntime();
    addTearDown(rt.dispose);

    final res = rt.evaluate('''
      (function() {
        var BC = Packages.org.bouncycastle.crypto;
        var key = new Uint8Array(32); for (var i = 0; i < 32; i++) key[i] = i + 1;
        var nonce = new Uint8Array(12); for (var j = 0; j < 12; j++) nonce[j] = j + 10;
        var pt = new Uint8Array([72, 101, 108, 108, 111, 33]);
        var enc = new BC.modes.ChaCha20Poly1305();
        enc.init(true, new BC.params.AEADParameters(new BC.params.KeyParameter(key), 128, nonce, null));
        var ct = new Uint8Array(64);
        var n1 = enc.processBytes(pt, 0, 3, ct, 0);
        n1 += enc.processBytes(pt, 3, 3, ct, n1);
        n1 += enc.doFinal(ct, n1);
        var dec = new BC.modes.ChaCha20Poly1305();
        dec.init(false, new BC.params.AEADParameters(new BC.params.KeyParameter(key), 128, nonce, null));
        var out = new Uint8Array(64);
        var n2 = dec.processBytes(ct, 0, n1, out, 0);
        n2 += dec.doFinal(out, n2);
        var text = '';
        for (var k = 0; k < n2; k++) text += String.fromCharCode(out[k]);
        return JSON.stringify({ ctLen: n1, pt: text });
      })()
    ''');
    expect(res.isError, isFalse, reason: res.stringResult);
    final data = jsonDecode(res.stringResult) as Map<String, dynamic>;
    expect(data['ctLen'], 6 + 16);
    expect(data['pt'], 'Hello!');
  });

  test('Mp4CencDecryptor 与 Mp4CencBoxParser 修复多轨 16B/8B IV 覆盖与 sencEnd 越界', () async {
    const keyHex = '00112233445566778899aabbccddeeff';
    final key = Mp4CencDecryptor.hexToBytes(keyHex);
    final iv16 = Uint8List.fromList(List.generate(16, (i) => i + 5));
    final plain = Uint8List.fromList(utf8.encode('fmp4_16byte_iv_plaintext_payload'));
    final cipher = Uint8List(plain.length);
    pc.CTRStreamCipher(pc.AESEngine())
      ..init(true, pc.ParametersWithIV(pc.KeyParameter(key), iv16))
      ..processBytes(plain, 0, plain.length, cipher, 0);

    // track 1: video encrypted with 16-byte IV
    final tkhd1 = _box('tkhd', [0, 0, 0, 0, ...List.filled(8, 0), ..._u32(1), ...List.filled(64, 0)]);
    final tenc1 = _box('tenc', [0, 0, 0, 0, 0, 0, 1, 16, ...List.filled(16, 0)]);
    final trak1 = _box('trak', [...tkhd1, ..._box('mdia', _box('minf', _box('stbl', _box('sinf', _box('schi', tenc1)))))]);

    // track 2: unencrypted audio (should NOT clobber track 1's 16-byte IV)
    final tkhd2 = _box('tkhd', [0, 0, 0, 0, ...List.filled(8, 0), ..._u32(2), ...List.filled(64, 0)]);
    final trak2 = _box('trak', tkhd2);

    final ftyp = _box('ftyp', utf8.encode('isom\x00\x00\x02\x00isom'));
    final moov = _box('moov', [...trak1, ...trak2]);

    // moof/traf with senc placed BEFORE trun (triggers old cPos + sz bug)
    final tfhd = _box('tfhd', [0, 0, 0, 0x10, ..._u32(1), ..._u32(cipher.length)]);
    final senc = _box('senc', [0, 0, 0, 0, ..._u32(1), ...iv16]);
    final trunPlaceholder = _box('trun', [0, 0, 0, 0x01, ..._u32(1), ..._u32(0)]);
    final mfhd = _box('mfhd', [0, 0, 0, 0, ..._u32(1)]);
    final trafLen = 8 + tfhd.length + senc.length + trunPlaceholder.length;
    final moofLen = 8 + mfhd.length + trafLen;
    final dataOffset = moofLen + 8;
    final trun = _box('trun', [0, 0, 0, 0x01, ..._u32(1), ..._u32(dataOffset)]);
    final traf = _box('traf', [...tfhd, ...senc, ...trun]);
    final moof = _box('moof', [...mfhd, ...traf]);
    final mdat = _box('mdat', cipher);

    final fullFile = Uint8List.fromList([...ftyp, ...moov, ...moof, ...mdat]);
    final plan = await Mp4CencBoxParser.parse(_MemoryByteSource(fullFile));
    expect(plan.samples.length, 1);
    expect(plan.samples.first.iv16, iv16);

    final decryptedCopy = Uint8List.fromList(fullFile);
    Mp4CencDecryptor.decryptInPlace(decryptedCopy, keyHex);
    final payloadStart = ftyp.length + moov.length + moof.length + 8;
    expect(decryptedCopy.sublist(payloadStart), equals(plain));
  });

  test('DownloadHlsMerger 支持 #EXT-X-MEDIA-SEQUENCE 隐式 IV，且错误密钥返回 null 不写密文', () async {
    final tmpDir = await Directory.systemTemp.createTemp('hls_seq_test_');
    addTearDown(() => tmpDir.delete(recursive: true));

    final keyBytes = Uint8List.fromList(List.generate(16, (i) => 20 + i));
    final encrypter = enc.Encrypter(enc.AES(enc.Key(keyBytes), mode: enc.AESMode.cbc));
    Uint8List seqIv(int seq) {
      final iv = Uint8List(16);
      var v = seq;
      for (int i = 15; i >= 0 && v > 0; i--) {
        iv[i] = v & 0xff;
        v >>= 8;
      }
      return iv;
    }

    final p0 = Uint8List.fromList([0x47, 0x01, 0x02, 0x03, 0x04, 0x05]);
    final p1 = Uint8List.fromList([0x47, 0x06, 0x07, 0x08, 0x09, 0x0A]);
    final c0 = encrypter.encryptBytes(p0, iv: enc.IV(seqIv(100))).bytes;
    final c1 = encrypter.encryptBytes(p1, iv: enc.IV(seqIv(101))).bytes;

    final keyFile = File(p.join(tmpDir.path, 'enc.key'))..writeAsBytesSync(keyBytes);
    final seg0 = File(p.join(tmpDir.path, 's0.ts'))..writeAsBytesSync(c0);
    final seg1 = File(p.join(tmpDir.path, 's1.ts'))..writeAsBytesSync(c1);
    final m3u8 = File(p.join(tmpDir.path, 'index.m3u8'))..writeAsStringSync('#EXTM3U\n');

    final mergedBad = await DownloadHlsMerger.mergeToSingleVideo(
      taskDir: tmpDir,
      segmentFiles: [seg0, seg1],
      localM3u8Path: m3u8.path,
      encKeyPath: keyFile.path,
      mediaSequence: 0, // 错误序列号应解密失败并返回 null，保留切片不生成黑屏文件
    );
    expect(mergedBad, isNull);
    expect(seg0.existsSync(), isTrue);

    final mergedOk = await DownloadHlsMerger.mergeToSingleVideo(
      taskDir: tmpDir,
      segmentFiles: [seg0, seg1],
      localM3u8Path: m3u8.path,
      encKeyPath: keyFile.path,
      mediaSequence: 100,
    );
    expect(mergedOk, isNotNull);
    expect(File(mergedOk!.path).readAsBytesSync(), equals([...p0, ...p1]));
  });

  test('PngHlsUnwrapper 支持 JPEG/WebP 伪装头与长前缀 188B TS 同步提取', () {
    final ts = <int>[];
    for (var pkt = 0; pkt < 3; pkt++) {
      ts.add(0x47);
      for (var i = 1; i < 188; i++) {
        ts.add((pkt + i) & 0xFF);
      }
    }
    final jpegDisguised = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, ...List.filled(60, 0xAA), ...ts]);
    final extracted = PngHlsUnwrapper.extractPayload(jpegDisguised);
    expect(extracted, isNotNull);
    expect(extracted!.length, ts.length);
    expect(extracted[0], 0x47);
    expect(extracted[188], 0x47);
    expect(extracted[376], 0x47);
  });

  test('ComicImageDecryptor 纯 JS Base64 在无 Buffer/atob 环境下无损保留 >=0x80 二进制密文', () {
    final rt = getJavascriptRuntime();
    addTearDown(rt.dispose);
    final rawBinary = Uint8List.fromList([0x00, 0x7F, 0x80, 0xFE, 0xFF, 0x89, 0x50, 0x4E, 0x47]);
    final wrapper = ComicImageDecryptor.buildImageJsWrapper(
      'function(input) { return input.readAllBytes(); }',
    );
    final res = rt.evaluate('''
      var global = globalThis;
      var window = globalThis;
      delete globalThis.atob;
      delete globalThis.Buffer;
      globalThis.base64Decode = function() { throw new Error("should not call UTF-8 base64Decode"); };
      globalThis.input = "__b64__:${base64Encode(rawBinary)}";
      $wrapper
    ''');
    expect(res.isError, isFalse, reason: res.stringResult);
    final parsed = ComicImageDecryptor.parseDecryptedOutput(res.stringResult);
    expect(parsed.bytes, equals(rawBinary));
  });
}

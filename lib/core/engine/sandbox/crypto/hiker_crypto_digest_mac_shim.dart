/// JS 层 `java.security.MessageDigest` 与 `javax.crypto.Mac` 多算法流式垫片脚本
class HikerCryptoDigestMacShim {
  HikerCryptoDigestMacShim._();

  static String build() {
    return r'''
      function _appendBytes(target, data) {
        if (!data) return;
        for (var i = 0; i < data.length; i++) target.push(data[i] & 0xff);
      }
      function _hexToSignedInt8(hex) {
        var out = new Int8Array(Math.floor(hex.length / 2));
        for (var i = 0; i < out.length * 2; i += 2) {
          var b = parseInt(hex.substr(i, 2), 16);
          out[i / 2] = b > 127 ? b - 256 : b;
        }
        return out;
      }
      function _resolveDigestFn(C, algo) {
        var norm = String(algo || 'SHA-256').toUpperCase().replace(/[^A-Z0-9]/g, '');
        if (norm === 'MD5' && C.MD5) return { fn: C.MD5, len: 16 };
        if (norm === 'SHA1' && C.SHA1) return { fn: C.SHA1, len: 20 };
        if (norm === 'SHA224' && C.SHA224) return { fn: C.SHA224, len: 28 };
        if (norm === 'SHA384' && C.SHA384) return { fn: C.SHA384, len: 48 };
        if (norm === 'SHA512' && C.SHA512) return { fn: C.SHA512, len: 64 };
        return { fn: C.SHA256, len: 32 };
      }
      function _resolveHmacFn(C, algo) {
        var norm = String(algo || 'HmacSHA256').toUpperCase().replace(/[^A-Z0-9]/g, '');
        if (norm === 'HMACMD5' && C.HmacMD5) return { fn: C.HmacMD5, len: 16 };
        if (norm === 'HMACSHA1' && C.HmacSHA1) return { fn: C.HmacSHA1, len: 20 };
        if (norm === 'HMACSHA224' && C.HmacSHA224) return { fn: C.HmacSHA224, len: 28 };
        if (norm === 'HMACSHA384' && C.HmacSHA384) return { fn: C.HmacSHA384, len: 48 };
        if (norm === 'HMACSHA512' && C.HmacSHA512) return { fn: C.HmacSHA512, len: 64 };
        return { fn: C.HmacSHA256, len: 32 };
      }

      // 6. MessageDigest (按 algo 派发 MD5 / SHA-1 / SHA-224 / SHA-256 / SHA-384 / SHA-512，支持 update+digest 拼接)
      global.java.security.MessageDigest = {
        getInstance: function(algo) {
          var _buf = [];
          return {
            getAlgorithm: function() { return String(algo || 'SHA-256'); },
            reset: function() { _buf = []; },
            update: function(data, off, len) {
              if (!data) return;
              if (typeof off === 'number' && typeof len === 'number') {
                for (var i = off; i < off + len && i < data.length; i++) _buf.push(data[i] & 0xff);
              } else {
                _appendBytes(_buf, data);
              }
            },
            digest: function(input) {
              if (input) _appendBytes(_buf, input);
              var data = _buf;
              _buf = [];
              var C = (typeof CryptoJS !== 'undefined') ? CryptoJS : (global.CryptoJS || null);
              if (C) {
                var spec = _resolveDigestFn(C, algo);
                if (typeof spec.fn === 'function') {
                  var words = C.enc.Hex.parse(_bytesToHex(data));
                  return _hexToSignedInt8(spec.fn(words).toString(C.enc.Hex));
                }
                return new Int8Array(spec.len);
              }
              return new Int8Array(32);
            }
          };
        }
      };

      // 7. Mac (按 algo 派发 HmacMD5 / HmacSHA1 / HmacSHA224 / HmacSHA256 / HmacSHA384 / HmacSHA512，支持流式 update)
      global.javax.crypto.Mac = {
        getInstance: function(algo) {
          var _keyBytes = null;
          var _buf = [];
          return {
            getAlgorithm: function() { return String(algo || 'HmacSHA256'); },
            reset: function() { _buf = []; },
            init: function(keySpec) {
              _keyBytes = (keySpec && keySpec.getEncoded) ? keySpec.getEncoded() : (keySpec ? (keySpec.key || keySpec) : null);
              _buf = [];
            },
            update: function(data, off, len) {
              if (!data) return;
              if (typeof off === 'number' && typeof len === 'number') {
                for (var i = off; i < off + len && i < data.length; i++) _buf.push(data[i] & 0xff);
              } else {
                _appendBytes(_buf, data);
              }
            },
            doFinal: function(dataBytes) {
              if (dataBytes) _appendBytes(_buf, dataBytes);
              var data = _buf;
              _buf = [];
              var C = (typeof CryptoJS !== 'undefined') ? CryptoJS : (global.CryptoJS || null);
              if (C) {
                var spec = _resolveHmacFn(C, algo);
                if (typeof spec.fn === 'function') {
                  var keyWords = C.enc.Hex.parse(_bytesToHex(_keyBytes));
                  var dataWords = C.enc.Hex.parse(_bytesToHex(data));
                  return _hexToSignedInt8(spec.fn(dataWords, keyWords).toString(C.enc.Hex));
                }
                return new Int8Array(spec.len);
              }
              return new Int8Array(32);
            }
          };
        }
      };
    ''';
  }
}

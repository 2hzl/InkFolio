import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(r'hiker_shim_bridge getCryptoJS returns object instead of quoted string and preserves $.require', () {
    final src = File('lib/core/engine/sandbox/hiker_shim_bridge.dart').readAsStringSync();
    expect(
      src,
      isNot(contains('return "(typeof globalThis')),
      reason: 'getCryptoJS() must return the CryptoJS object, not a string literal',
    );
    expect(src, contains("? globalThis.CryptoJS : (typeof global!=='undefined'?global.CryptoJS:undefined)"));
    expect(src, contains("k === 'require'"));
  });

  test('module_resolver_api_script does not short-circuit hiker://assets/crypto-java.js to legacy global.CryptoUtil', () {
    final src = File('lib/core/engine/sandbox/module_loader/module_resolver_api_script.dart').readAsStringSync();
    expect(src, isNot(contains('return global.CryptoUtil;')));
  });
}

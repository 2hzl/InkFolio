import 'dart:io';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import '../engine/bridge/engine_filesystem_bridge.dart';
import '../kernel/slot_mount_models.dart';
import '../kernel/web_bundle_manifest.dart';
import '../kernel/web_bundle_static_server.dart';
import '../market/market_service.dart';
import 'workspace_kit_models.dart';
import 'workspace_kit_security.dart';

/// 方案包内声明的外部 WebBundle 下载、SHA-256 校验与安全解包挂载器
class WorkspaceKitBundleInstaller {
  WorkspaceKitBundleInstaller._();

  static const int maxZipBytes = 25 * 1024 * 1024;

  static Future<int> installBundleRef(
    WorkspaceKitBundleRef ref, {
    Dio? dioOverride,
  }) async {
    final cleanUrl = ref.url.trim();
    if (!WorkspaceKitSecurity.isSafePublicUrl(cleanUrl, rejectSensitiveQuery: false)) {
      throw const FormatException('拒绝从非公开或私网地址下载扩展包');
    }

    final dio = dioOverride ??
        Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 25),
          responseType: ResponseType.bytes,
        ));
    final candidates = MarketService.buildMirrorUrls(cleanUrl);
    List<int>? zipBytes;
    Object? lastErr;
    for (final candidate in candidates) {
      if (!WorkspaceKitSecurity.isSafePublicUrl(candidate, rejectSensitiveQuery: false)) {
        continue;
      }
      try {
        final resp = await dio.get<List<int>>(candidate);
        final data = resp.data;
        if (resp.statusCode == 200 && data != null && data.isNotEmpty) {
          if (data.length > maxZipBytes) {
            throw const FormatException('扩展包体积超过 25 MiB 上限');
          }
          zipBytes = data;
          break;
        }
      } catch (e) {
        lastErr = e;
      }
    }
    if (zipBytes == null) {
      throw FormatException('下载扩展包失败${lastErr != null ? "：$lastErr" : ""}');
    }
    if (!WorkspaceKitSecurity.verifyOptionalSha256(zipBytes, ref.sha256)) {
      throw const FormatException('扩展包 SHA-256 校验不匹配，已拒绝安装');
    }

    final tmpDir = await Directory.systemTemp.createTemp('dckit_bundle_');
    final tmpZip = File(p.join(tmpDir.path, 'bundle.zip'));
    try {
      await tmpZip.writeAsBytes(zipBytes, flush: true);
      final root = EngineFileSystemBridge.persistentRootDirectory ??
          Directory.systemTemp.path;
      final bundlesRoot = Directory(p.join(root, 'slot_bundles'));
      final res = await WebBundleManifest.extractZipSafely(
        zipFile: tmpZip,
        bundlesRoot: bundlesRoot,
      );
      if (res.manifest == null || res.rootDir == null) {
        throw FormatException(res.errors.join('；'));
      }
      await WebBundleStaticServer.instance.unmountBundle(res.rootDir!);
      final mf = res.manifest!;
      final nextMounts = [
        for (final decl in mf.slots)
          SlotMountDescriptor(
            id: 'bundle_${decl.slot}',
            providerId: mf.id,
            slot: decl.slot,
            carrier: SlotCarrier.webBundle,
            label: decl.label.isNotEmpty ? decl.label : mf.name,
            icon: decl.icon,
            source: 'bundle',
            permissions: mf.permissions,
            target: {
              'bundlePath': res.rootDir!.path,
              'entryHtml': mf.entryHtml,
              'sourceUrl': cleanUrl,
            },
          ),
      ];
      await UserSlotMountStore.instance.replaceBundleMounts(
        providerId: mf.id,
        nextMounts: nextMounts,
      );
      return nextMounts.length;
    } finally {
      try {
        await tmpDir.delete(recursive: true);
      } catch (_) {}
    }
  }
}

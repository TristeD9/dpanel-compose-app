import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yaml/yaml.dart';

import '../../core/providers/app_providers.dart';

enum ClipboardComposeKind { yaml, remoteUrl, gitUrl }

class ClipboardComposeCandidate {
  const ClipboardComposeCandidate({
    required this.kind,
    required this.rawContent,
    required this.suggestedName,
    this.services = const [],
  });

  final ClipboardComposeKind kind;
  final String rawContent;
  final String suggestedName;
  final List<String> services;

  String get fingerprint =>
      '${kind.name}:${rawContent.hashCode}:${rawContent.length}';

  String get subtitle {
    switch (kind) {
      case ClipboardComposeKind.yaml:
        if (services.isEmpty) return '包含有效 Compose YAML 配置';
        final preview = services.take(3).join(', ');
        final suffix = services.length > 3 ? ' 等 ${services.length} 个服务' : '';
        return '包含 ${services.length} 个服务 ($preview$suffix)';
      case ClipboardComposeKind.remoteUrl:
        return rawContent;
      case ClipboardComposeKind.gitUrl:
        return rawContent;
    }
  }
}

class ClipboardSniffer {
  static ClipboardComposeCandidate? inspect(String raw) {
    final text = raw.trim();
    if (text.isEmpty || text.length > 200000) return null;

    if (!text.contains('\n')) {
      final uri = Uri.tryParse(text);
      if (uri != null &&
          (uri.scheme == 'http' || uri.scheme == 'https') &&
          uri.host.isNotEmpty) {
        final lower = text.toLowerCase();
        if (lower.endsWith('.yml') || lower.endsWith('.yaml')) {
          final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
          final candidate =
              segs.length >= 2 ? segs[segs.length - 2] : 'compose-app';
          return ClipboardComposeCandidate(
            kind: ClipboardComposeKind.remoteUrl,
            rawContent: text,
            suggestedName: sanitizeComposeName(candidate),
          );
        }
        if (lower.endsWith('.git') ||
            uri.host.contains('github.com') ||
            uri.host.contains('gitlab.com') ||
            uri.host.contains('gitee.com')) {
          final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
          if (segs.length >= 2) {
            final repo = segs[1].replaceAll(RegExp(r'\.git$'), '');
            return ClipboardComposeCandidate(
              kind: ClipboardComposeKind.gitUrl,
              rawContent: text,
              suggestedName: sanitizeComposeName(repo),
            );
          }
        }
      }
      return null;
    }

    if (!RegExp(r'^\s*services\s*:', multiLine: true).hasMatch(text)) {
      return null;
    }

    try {
      final doc = loadYaml(text);
      if (doc is! YamlMap) return null;
      final servicesNode = doc['services'];
      if (servicesNode is! YamlMap || servicesNode.isEmpty) return null;

      final services = servicesNode.keys.map((k) => k.toString()).toList();
      final explicitName = doc['name']?.toString().trim() ?? '';
      final inferred = explicitName.isNotEmpty
          ? explicitName
          : (services.isNotEmpty ? services.first : 'my-compose');

      return ClipboardComposeCandidate(
        kind: ClipboardComposeKind.yaml,
        rawContent: text,
        suggestedName: sanitizeComposeName(inferred),
        services: services,
      );
    } catch (_) {
      return null;
    }
  }

  static String sanitizeComposeName(String raw) {
    final lower = raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]+'), '-');
    final trimmed = lower.replaceAll(RegExp(r'^[-_]+|[-_]+$'), '');
    return trimmed.isEmpty ? 'compose-app' : trimmed;
  }
}

class ClipboardBannerNotifier extends Notifier<ClipboardComposeCandidate?> {
  String? _dismissedFingerprint;

  @override
  ClipboardComposeCandidate? build() => null;

  Future<void> checkClipboard({bool force = false}) async {
    final autoDetect = ref.read(appSettingsProvider).clipboardAutoDetect;
    if (!force && !autoDetect) {
      state = null;
      return;
    }
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text ?? '';
      final candidate = ClipboardSniffer.inspect(text);
      if (candidate == null) {
        state = null;
        return;
      }
      if (!force && candidate.fingerprint == _dismissedFingerprint) {
        return;
      }
      state = candidate;
    } catch (_) {}
  }

  void dismissCurrent() {
    if (state != null) {
      _dismissedFingerprint = state!.fingerprint;
    }
    state = null;
  }
}

final clipboardBannerProvider =
    NotifierProvider<ClipboardBannerNotifier, ClipboardComposeCandidate?>(
  ClipboardBannerNotifier.new,
);

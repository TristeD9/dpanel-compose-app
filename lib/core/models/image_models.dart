import 'dart:convert';

String formatImageBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  double value = bytes.toDouble();
  var idx = 0;
  while (value >= 1024 && idx < units.length - 1) {
    value /= 1024;
    idx++;
  }
  if (idx == 0) return '${value.toInt()} B';
  return '${value.toStringAsFixed(value >= 100 ? 0 : 1)} ${units[idx]}';
}

String formatImageTimestamp(int unixSeconds) {
  if (unixSeconds <= 0) return '-';
  final dt = DateTime.fromMillisecondsSinceEpoch(unixSeconds * 1000).toLocal();
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '$y-$m-$d $hh:$mm';
}

String formatIsoDateTime(String raw) {
  if (raw.isEmpty) return '-';
  final parsed = DateTime.tryParse(raw)?.toLocal();
  if (parsed == null) return raw;
  final y = parsed.year.toString().padLeft(4, '0');
  final m = parsed.month.toString().padLeft(2, '0');
  final d = parsed.day.toString().padLeft(2, '0');
  final hh = parsed.hour.toString().padLeft(2, '0');
  final mm = parsed.minute.toString().padLeft(2, '0');
  return '$y-$m-$d $hh:$mm';
}

class DockerImageItem {
  const DockerImageItem({
    required this.id,
    this.repoTags = const [],
    this.repoDigests = const [],
    this.size = 0,
    this.created = 0,
    this.containers = 0,
    this.labels = const {},
  });

  final String id;
  final List<String> repoTags;
  final List<String> repoDigests;
  final int size;
  final int created;
  final int containers;
  final Map<String, String> labels;

  String get shortId {
    final cleaned = id.startsWith('sha256:') ? id.substring(7) : id;
    return cleaned.length > 12 ? cleaned.substring(0, 12) : cleaned;
  }

  String get primaryTag {
    if (repoTags.isEmpty) return '<none>:<none>';
    return repoTags.first;
  }

  bool get isDangling {
    if (repoTags.isEmpty) return true;
    final first = repoTags.first.trim().toLowerCase();
    return first == 'none' ||
        first == '<none>:<none>' ||
        first.endsWith(':none') ||
        first.endsWith(':<none>');
  }

  String get repoName {
    final tag = primaryTag;
    if (tag == 'none' || tag == '<none>:<none>') return '<none>';
    final lastColon = tag.lastIndexOf(':');
    final lastSlash = tag.lastIndexOf('/');
    if (lastColon > lastSlash) {
      return tag.substring(0, lastColon);
    }
    return tag;
  }

  String get tagName {
    final tag = primaryTag;
    if (tag == 'none' || tag == '<none>:<none>') return 'none';
    final lastColon = tag.lastIndexOf(':');
    final lastSlash = tag.lastIndexOf('/');
    if (lastColon > lastSlash) {
      return tag.substring(lastColon + 1);
    }
    return 'latest';
  }

  String get arch => labels['com.dpanel.image.arch'] ?? '';

  bool get isInUse => containers > 0;

  String get formattedSize => formatImageBytes(size);

  String get formattedCreatedAt => formatImageTimestamp(created);

  factory DockerImageItem.fromJson(Map<String, dynamic> json) {
    final rawTags = json['RepoTags'];
    final tags = rawTags is List
        ? rawTags.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : const <String>[];
    final rawDigests = json['RepoDigests'];
    final digests = rawDigests is List
        ? rawDigests
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList()
        : const <String>[];
    final rawLabels = json['Labels'];
    final labels = <String, String>{};
    if (rawLabels is Map) {
      rawLabels.forEach((k, v) {
        if (k != null && v != null) {
          labels[k.toString()] = v.toString();
        }
      });
    }
    return DockerImageItem(
      id: (json['Id'] ?? json['id'] ?? '').toString(),
      repoTags: tags,
      repoDigests: digests,
      size: _toInt(json['Size'] ?? json['size']),
      created: _toInt(json['Created'] ?? json['created']),
      containers: _toInt(json['Containers'] ?? json['containers']),
      labels: labels,
    );
  }
}

class DockerImageDetail {
  const DockerImageDetail({
    required this.id,
    this.repoTags = const [],
    this.repoDigests = const [],
    this.architecture = '',
    this.os = '',
    this.variant = '',
    this.size = 0,
    this.created = '',
    this.dockerVersion = '',
    this.env = const [],
    this.exposedPorts = const [],
    this.volumes = const [],
    this.cmd = const [],
    this.entrypoint = const [],
    this.workingDir = '',
    this.labels = const {},
  });

  final String id;
  final List<String> repoTags;
  final List<String> repoDigests;
  final String architecture;
  final String os;
  final String variant;
  final int size;
  final String created;
  final String dockerVersion;
  final List<String> env;
  final List<String> exposedPorts;
  final List<String> volumes;
  final List<String> cmd;
  final List<String> entrypoint;
  final String workingDir;
  final Map<String, String> labels;

  String get shortId {
    final cleaned = id.startsWith('sha256:') ? id.substring(7) : id;
    return cleaned.length > 12 ? cleaned.substring(0, 12) : cleaned;
  }

  String get primaryTag => repoTags.isNotEmpty ? repoTags.first : shortId;

  String get formattedSize => formatImageBytes(size);

  String get formattedCreated => formatIsoDateTime(created);

  String get platformLabel {
    final parts = <String>[
      if (os.isNotEmpty) os,
      if (architecture.isNotEmpty) architecture,
      if (variant.isNotEmpty) variant,
    ];
    return parts.join('/');
  }

  /// Suggested lowercase Compose project/service name derived from image repo.
  String get suggestedComposeName {
    final raw = primaryTag;
    final lastColon = raw.lastIndexOf(':');
    final lastSlash = raw.lastIndexOf('/');
    var base = lastColon > lastSlash ? raw.substring(0, lastColon) : raw;
    if (base.contains('/')) {
      base = base.split('/').last;
    }
    base = base
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_-]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (base.isEmpty || base == 'none') return 'app';
    return base;
  }

  /// Generates a clean starter `docker-compose.yml` pre-filled from image metadata.
  String generateStarterComposeYaml() {
    final serviceName = suggestedComposeName;
    final imageRef = repoTags.isNotEmpty &&
            repoTags.first != 'none' &&
            !repoTags.first.endsWith(':none')
        ? repoTags.first
        : id;

    final buf = StringBuffer()
      ..writeln('services:')
      ..writeln('  $serviceName:')
      ..writeln('    image: $imageRef')
      ..writeln('    container_name: $serviceName')
      ..writeln('    restart: unless-stopped');

    final parsedPorts = <String>[];
    for (final p in exposedPorts) {
      final clean = p.trim();
      if (clean.isEmpty) continue;
      final portNum = clean.split('/').first;
      if (int.tryParse(portNum) != null) {
        final protoSuffix = clean.endsWith('/udp') ? '/udp' : '';
        parsedPorts.add('"$portNum:$portNum$protoSuffix"');
      }
    }
    if (parsedPorts.isNotEmpty) {
      buf.writeln('    ports:');
      for (final p in parsedPorts) {
        buf.writeln('      - $p');
      }
    }

    // Include useful non-system env vars as editable starter entries.
    const skipEnvPrefixes = ['PATH=', 'HOME=', 'HOSTNAME=', 'GPG_KEYS='];
    final usefulEnv = env.where((e) {
      final upper = e.toUpperCase();
      return e.contains('=') &&
          !skipEnvPrefixes.any((prefix) => upper.startsWith(prefix));
    }).take(12).toList();
    if (usefulEnv.isNotEmpty) {
      buf.writeln('    environment:');
      for (final item in usefulEnv) {
        final idx = item.indexOf('=');
        final key = item.substring(0, idx).trim();
        final val = item.substring(idx + 1);
        final escaped = val.replaceAll('"', r'\"');
        buf.writeln('      $key: "$escaped"');
      }
    }

    if (volumes.isNotEmpty) {
      buf.writeln('    volumes:');
      for (final v in volumes) {
        final seg = v
            .split('/')
            .where((s) => s.isNotEmpty)
            .join('_')
            .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
        final hostDir = seg.isEmpty ? 'data' : seg;
        buf.writeln('      - ./$hostDir:$v');
      }
    }

    return buf.toString();
  }

  factory DockerImageDetail.fromApiResponse(Map<String, dynamic> data) {
    final info = data['info'] is Map
        ? Map<String, dynamic>.from(data['info'] as Map)
        : data;
    final config = info['Config'] is Map
        ? Map<String, dynamic>.from(info['Config'] as Map)
        : const <String, dynamic>{};

    final rawTags = info['RepoTags'];
    final tags = rawTags is List
        ? rawTags.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : const <String>[];
    final rawDigests = info['RepoDigests'];
    final digests = rawDigests is List
        ? rawDigests
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList()
        : const <String>[];
    final rawEnv = config['Env'];
    final envList = rawEnv is List
        ? rawEnv.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : const <String>[];

    final exposed = <String>[];
    if (config['ExposedPorts'] is Map) {
      for (final key in (config['ExposedPorts'] as Map).keys) {
        exposed.add(key.toString());
      }
      exposed.sort();
    }

    final volumeList = <String>[];
    if (config['Volumes'] is Map) {
      for (final key in (config['Volumes'] as Map).keys) {
        volumeList.add(key.toString());
      }
      volumeList.sort();
    }

    final cmdList = config['Cmd'] is List
        ? (config['Cmd'] as List).map((e) => e.toString()).toList()
        : const <String>[];
    final entryList = config['Entrypoint'] is List
        ? (config['Entrypoint'] as List).map((e) => e.toString()).toList()
        : const <String>[];

    final labels = <String, String>{};
    if (config['Labels'] is Map) {
      (config['Labels'] as Map).forEach((k, v) {
        if (k != null && v != null) {
          labels[k.toString()] = v.toString();
        }
      });
    }

    return DockerImageDetail(
      id: (info['Id'] ?? '').toString(),
      repoTags: tags,
      repoDigests: digests,
      architecture: (info['Architecture'] ?? '').toString(),
      os: (info['Os'] ?? '').toString(),
      variant: (info['Variant'] ?? '').toString(),
      size: _toInt(info['Size']),
      created: (info['Created'] ?? '').toString(),
      dockerVersion: (info['DockerVersion'] ?? '').toString(),
      env: envList,
      exposedPorts: exposed,
      volumes: volumeList,
      cmd: cmdList,
      entrypoint: entryList,
      workingDir: (config['WorkingDir'] ?? '').toString(),
      labels: labels,
    );
  }
}

class ImageSearchItem {
  const ImageSearchItem({
    required this.name,
    this.description = '',
    this.starCount = 0,
    this.isOfficial = false,
    this.isAutomated = false,
  });

  final String name;
  final String description;
  final int starCount;
  final bool isOfficial;
  final bool isAutomated;

  factory ImageSearchItem.fromJson(Map<String, dynamic> json) {
    return ImageSearchItem(
      name: (json['name'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      starCount: _toInt(json['star_count']),
      isOfficial: json['is_official'] == true,
      isAutomated: json['is_automated'] == true,
    );
  }
}

class ImagePullLayerProgress {
  const ImagePullLayerProgress({
    required this.layerId,
    required this.downloading,
    required this.extracting,
  });

  final String layerId;
  final double downloading;
  final double extracting;

  static final RegExp _hexLayerIdPattern = RegExp(r'^[0-9a-fA-F]{8,}$');

  static List<ImagePullLayerProgress> parseFromWsData(dynamic raw) {
    Map<String, dynamic>? map;
    if (raw is Map) {
      map = Map<String, dynamic>.from(raw);
    } else if (raw is String && raw.trim().startsWith('{')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          map = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }
    if (map == null || map.isEmpty) return const [];

    final result = <ImagePullLayerProgress>[];
    map.forEach((key, value) {
      final cleanId = key.trim();
      if (cleanId.isEmpty) return;
      if (value is Map) {
        final dl = _toDouble(value['downloading']).clamp(0.0, 100.0);
        final ex = _toDouble(value['extracting']).clamp(0.0, 100.0);
        // Docker pull stream emits non-layer status lines whose `id` is empty
        // (Digest/Status) or the image tag name (e.g. "latest", "s6") with 0%.
        if (!_hexLayerIdPattern.hasMatch(cleanId) && dl <= 0 && ex <= 0) {
          return;
        }
        result.add(
          ImagePullLayerProgress(
            layerId: cleanId,
            downloading: dl,
            extracting: ex,
          ),
        );
      }
    });
    result.sort((a, b) => a.layerId.compareTo(b.layerId));
    return result;
  }
}

int _toInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

double _toDouble(dynamic value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0.0;
}

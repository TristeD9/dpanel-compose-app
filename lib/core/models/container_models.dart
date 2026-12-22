import 'dart:convert';

import 'image_models.dart';

class ContainerPortBinding {
  const ContainerPortBinding({
    this.ip = '',
    this.privatePort = 0,
    this.publicPort = 0,
    this.type = 'tcp',
  });

  final String ip;
  final int privatePort;
  final int publicPort;
  final String type;

  String get shortLabel => publicPort > 0 ? ':$publicPort' : ':$privatePort';

  String get mappingLabel {
    if (publicPort > 0 && privatePort > 0) {
      return '$publicPort:$privatePort';
    }
    if (publicPort > 0) return ':$publicPort';
    return '$privatePort/$type';
  }

  factory ContainerPortBinding.fromJson(Map<String, dynamic> json) {
    return ContainerPortBinding(
      ip: (json['IP'] ?? json['ip'] ?? '').toString(),
      privatePort: _asInt(json['PrivatePort'] ?? json['privatePort']),
      publicPort: _asInt(json['PublicPort'] ?? json['publicPort']),
      type: (json['Type'] ?? json['type'] ?? 'tcp').toString(),
    );
  }
}

class ContainerMountInfo {
  const ContainerMountInfo({
    this.type = 'bind',
    this.source = '',
    this.destination = '',
    this.rw = true,
  });

  final String type;
  final String source;
  final String destination;
  final bool rw;

  factory ContainerMountInfo.fromJson(Map<String, dynamic> json) {
    return ContainerMountInfo(
      type: (json['Type'] ?? json['type'] ?? 'bind').toString(),
      source: (json['Source'] ?? json['source'] ?? '').toString(),
      destination: (json['Destination'] ?? json['destination'] ?? '').toString(),
      rw: json['RW'] is bool ? json['RW'] as bool : (json['rw'] != false),
    );
  }
}

class ContainerNetworkInfo {
  const ContainerNetworkInfo({
    required this.name,
    this.ipAddress = '',
    this.gateway = '',
  });

  final String name;
  final String ipAddress;
  final String gateway;
}

enum ContainerVisualState { running, stopped, paused, error }

class DockerContainerItem {
  const DockerContainerItem({
    required this.id,
    this.names = const [],
    this.image = '',
    this.imageId = '',
    this.state = '',
    this.status = '',
    this.created = 0,
    this.ports = const [],
    this.labels = const {},
    this.mounts = const [],
    this.networks = const [],
  });

  final String id;
  final List<String> names;
  final String image;
  final String imageId;
  final String state;
  final String status;
  final int created;
  final List<ContainerPortBinding> ports;
  final Map<String, String> labels;
  final List<ContainerMountInfo> mounts;
  final List<ContainerNetworkInfo> networks;

  String get cleanName {
    if (names.isEmpty) return shortId;
    final n = names.first.trim();
    return n.startsWith('/') ? n.substring(1) : n;
  }

  String get shortId => id.length > 12 ? id.substring(0, 12) : id;

  String get lowerState => state.toLowerCase();

  bool get isRunning => lowerState == 'running';
  bool get isPaused => lowerState == 'paused';
  bool get isError =>
      lowerState == 'dead' || lowerState == 'restarting' || lowerState == 'oom';
  bool get isStopped => !isRunning && !isPaused && !isError;

  ContainerVisualState get visualState {
    if (isRunning) return ContainerVisualState.running;
    if (isPaused) return ContainerVisualState.paused;
    if (isError) return ContainerVisualState.error;
    return ContainerVisualState.stopped;
  }

  String get stateLabel => switch (visualState) {
        ContainerVisualState.running => '运行中',
        ContainerVisualState.paused => '已暂停',
        ContainerVisualState.error =>
            lowerState == 'restarting' ? '重启中' : '异常',
        ContainerVisualState.stopped => '已停止',
      };

  bool get isDpanelSelf {
    final flag = labels['com.dpanel.container.dpanel-self'] ??
        labels['dpanel.self'] ??
        '';
    return flag == 'true' || flag == '1';
  }

  String get composeProject {
    final raw = labels['com.docker.compose.project'] ?? '';
    if (raw.startsWith('dpanel-c-')) {
      return raw.substring('dpanel-c-'.length);
    }
    return raw;
  }

  bool get isComposeManaged => composeProject.isNotEmpty;

  String get sourceTag {
    if (isDpanelSelf) return '面板自身';
    if (composeProject.isNotEmpty) return composeProject;
    return '独立';
  }

  List<ContainerPortBinding> get publishedPorts {
    final seen = <String>{};
    final out = <ContainerPortBinding>[];
    for (final p in ports) {
      if (p.publicPort > 0) {
        final key = '${p.publicPort}:${p.privatePort}';
        if (seen.add(key)) out.add(p);
      }
    }
    return out;
  }

  String get compactPortSummary {
    final pub = publishedPorts;
    if (pub.isEmpty) return '';
    if (pub.length == 1) return ':${pub.first.publicPort}';
    return ':${pub[0].publicPort} · :${pub[1].publicPort}';
  }

  String get compactStatusText {
    final s = status.trim();
    if (s.isEmpty) return stateLabel;
    // Strip "(healthy)" etc. for compact card footer
    final noParen = s.replaceAll(RegExp(r'\s*\([^)]*\)'), '').trim();
    return noParen
        .replaceAll('Up ', 'Up ')
        .replaceAll('About an hour', '1小时')
        .replaceAll('About a minute', '1分钟')
        .replaceAll('Less than a second', '<1秒')
        .replaceAll(' seconds', '秒')
        .replaceAll(' second', '秒')
        .replaceAll(' minutes', '分钟')
        .replaceAll(' minute', '分钟')
        .replaceAll(' hours', '小时')
        .replaceAll(' hour', '小时')
        .replaceAll(' days', '天')
        .replaceAll(' day', '天')
        .replaceAll(' weeks', '周')
        .replaceAll(' week', '周')
        .replaceAll(' months', '月')
        .replaceAll(' month', '月')
        .replaceAll('Exited ', '已退出 ')
        .replaceAll(' ago', '前');
  }

  factory DockerContainerItem.fromJson(Map<String, dynamic> json) {
    final rawNames = json['Names'];
    final names = rawNames is List
        ? rawNames.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : const <String>[];

    final rawPorts = json['Ports'];
    final ports = rawPorts is List
        ? rawPorts
            .whereType<Map>()
            .map((e) => ContainerPortBinding.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : const <ContainerPortBinding>[];

    final labels = <String, String>{};
    if (json['Labels'] is Map) {
      (json['Labels'] as Map).forEach((k, v) {
        if (k != null && v != null) labels[k.toString()] = v.toString();
      });
    }

    final rawMounts = json['Mounts'];
    final mounts = rawMounts is List
        ? rawMounts
            .whereType<Map>()
            .map((e) => ContainerMountInfo.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : const <ContainerMountInfo>[];

    final networks = <ContainerNetworkInfo>[];
    final netSettings = json['NetworkSettings'];
    if (netSettings is Map && netSettings['Networks'] is Map) {
      (netSettings['Networks'] as Map).forEach((k, v) {
        if (v is Map) {
          networks.add(
            ContainerNetworkInfo(
              name: k.toString(),
              ipAddress: (v['IPAddress'] ?? '').toString(),
              gateway: (v['Gateway'] ?? '').toString(),
            ),
          );
        }
      });
    }

    return DockerContainerItem(
      id: (json['Id'] ?? json['ID'] ?? json['id'] ?? '').toString(),
      names: names,
      image: (json['Image'] ?? '').toString(),
      imageId: (json['ImageID'] ?? '').toString(),
      state: (json['State'] ?? '').toString(),
      status: (json['Status'] ?? '').toString(),
      created: _asInt(json['Created']),
      ports: ports,
      labels: labels,
      mounts: mounts,
      networks: networks,
    );
  }
}

class DockerContainerDetail {
  const DockerContainerDetail({
    required this.id,
    required this.name,
    this.image = '',
    this.state = '',
    this.running = false,
    this.paused = false,
    this.restarting = false,
    this.created = '',
    this.startedAt = '',
    this.restartPolicy = '',
    this.ports = const [],
    this.networks = const [],
    this.mounts = const [],
    this.env = const [],
    this.cmd = const [],
    this.entrypoint = const [],
    this.workingDir = '',
    this.labels = const {},
  });

  final String id;
  final String name;
  final String image;
  final String state;
  final bool running;
  final bool paused;
  final bool restarting;
  final String created;
  final String startedAt;
  final String restartPolicy;
  final List<ContainerPortBinding> ports;
  final List<ContainerNetworkInfo> networks;
  final List<ContainerMountInfo> mounts;
  final List<String> env;
  final List<String> cmd;
  final List<String> entrypoint;
  final String workingDir;
  final Map<String, String> labels;

  String get cleanName => name.startsWith('/') ? name.substring(1) : name;
  bool get canOpenTerminal =>
      running && !paused && !restarting &&
      (state.isEmpty || state.toLowerCase() == 'running');
  String get shortId => id.length > 12 ? id.substring(0, 12) : id;

  bool get isDpanelSelf {
    final flag = labels['com.dpanel.container.dpanel-self'] ??
        labels['dpanel.self'] ??
        '';
    return flag == 'true' || flag == '1';
  }

  String get composeProject {
    final raw = labels['com.docker.compose.project'] ?? '';
    if (raw.startsWith('dpanel-c-')) {
      return raw.substring('dpanel-c-'.length);
    }
    return raw;
  }

  ContainerVisualState get visualState {
    if (running && !paused) return ContainerVisualState.running;
    if (paused) return ContainerVisualState.paused;
    if (restarting || state.toLowerCase() == 'dead') {
      return ContainerVisualState.error;
    }
    return ContainerVisualState.stopped;
  }

  String get stateLabel => switch (visualState) {
        ContainerVisualState.running => '运行中',
        ContainerVisualState.paused => '已暂停',
        ContainerVisualState.error => restarting ? '重启中' : '异常',
        ContainerVisualState.stopped => '已停止',
      };

  String get formattedCreated => formatIsoDateTime(created);
  String get formattedStarted => formatIsoDateTime(startedAt);

  factory DockerContainerDetail.fromApiResponse(Map<String, dynamic> data) {
    final info = data['detail'] is Map
        ? Map<String, dynamic>.from(data['detail'] as Map)
        : (data['info'] is Map
            ? Map<String, dynamic>.from(data['info'] as Map)
            : data);

    final stateMap = info['State'] is Map
        ? Map<String, dynamic>.from(info['State'] as Map)
        : const <String, dynamic>{};
    final config = info['Config'] is Map
        ? Map<String, dynamic>.from(info['Config'] as Map)
        : const <String, dynamic>{};
    final hostConfig = info['HostConfig'] is Map
        ? Map<String, dynamic>.from(info['HostConfig'] as Map)
        : const <String, dynamic>{};
    final netSettings = info['NetworkSettings'] is Map
        ? Map<String, dynamic>.from(info['NetworkSettings'] as Map)
        : const <String, dynamic>{};

    final restartPolicyMap = hostConfig['RestartPolicy'] is Map
        ? Map<String, dynamic>.from(hostConfig['RestartPolicy'] as Map)
        : const <String, dynamic>{};

    // Parse published ports from NetworkSettings.Ports
    final ports = <ContainerPortBinding>[];
    final seenPorts = <String>{};
    if (netSettings['Ports'] is Map) {
      (netSettings['Ports'] as Map).forEach((containerPortKey, bindings) {
        final parts = containerPortKey.toString().split('/');
        final privatePort = int.tryParse(parts.first) ?? 0;
        final proto = parts.length > 1 ? parts[1] : 'tcp';
        if (bindings is List && bindings.isNotEmpty) {
          for (final b in bindings) {
            if (b is Map) {
              final pub = int.tryParse((b['HostPort'] ?? '').toString()) ?? 0;
              final ip = (b['HostIp'] ?? '').toString();
              final dedupKey = '$pub:$privatePort/$proto';
              if (pub > 0 && seenPorts.add(dedupKey)) {
                ports.add(
                  ContainerPortBinding(
                    ip: ip,
                    privatePort: privatePort,
                    publicPort: pub,
                    type: proto,
                  ),
                );
              }
            }
          }
        }
      });
    }

    final networks = <ContainerNetworkInfo>[];
    if (netSettings['Networks'] is Map) {
      (netSettings['Networks'] as Map).forEach((k, v) {
        if (v is Map) {
          networks.add(
            ContainerNetworkInfo(
              name: k.toString(),
              ipAddress: (v['IPAddress'] ?? '').toString(),
              gateway: (v['Gateway'] ?? '').toString(),
            ),
          );
        }
      });
    }

    final mounts = <ContainerMountInfo>[];
    if (info['Mounts'] is List) {
      for (final m in info['Mounts'] as List) {
        if (m is Map) {
          mounts.add(ContainerMountInfo.fromJson(Map<String, dynamic>.from(m)));
        }
      }
    }

    final env = config['Env'] is List
        ? (config['Env'] as List).map((e) => e.toString()).toList()
        : const <String>[];
    final cmd = config['Cmd'] is List
        ? (config['Cmd'] as List).map((e) => e.toString()).toList()
        : const <String>[];
    final entrypoint = config['Entrypoint'] is List
        ? (config['Entrypoint'] as List).map((e) => e.toString()).toList()
        : const <String>[];

    final labels = <String, String>{};
    if (config['Labels'] is Map) {
      (config['Labels'] as Map).forEach((k, v) {
        if (k != null && v != null) labels[k.toString()] = v.toString();
      });
    }

    return DockerContainerDetail(
      id: (info['Id'] ?? '').toString(),
      name: (info['Name'] ?? '').toString(),
      image: (config['Image'] ?? info['Image'] ?? '').toString(),
      state: (stateMap['Status'] ?? '').toString(),
      running: stateMap['Running'] == true,
      paused: stateMap['Paused'] == true,
      restarting: stateMap['Restarting'] == true,
      created: (info['Created'] ?? '').toString(),
      startedAt: (stateMap['StartedAt'] ?? '').toString(),
      restartPolicy: (restartPolicyMap['Name'] ?? '').toString(),
      ports: ports,
      networks: networks,
      mounts: mounts,
      env: env,
      cmd: cmd,
      entrypoint: entrypoint,
      workingDir: (config['WorkingDir'] ?? '').toString(),
      labels: labels,
    );
  }
}

class ContainerLiveStats {
  const ContainerLiveStats({
    this.cpuPercent = 0,
    this.memUsedBytes = 0,
    this.memLimitBytes = 0,
    this.netRxBytes = 0,
    this.netTxBytes = 0,
    this.blockReadBytes = 0,
    this.blockWriteBytes = 0,
  });

  final double cpuPercent;
  final double memUsedBytes;
  final double memLimitBytes;
  final double netRxBytes;
  final double netTxBytes;
  final double blockReadBytes;
  final double blockWriteBytes;

  double get memPercent {
    if (memLimitBytes <= 0) return 0;
    return ((memUsedBytes / memLimitBytes) * 100).clamp(0.0, 100.0);
  }

  String get formattedMemUsed => formatImageBytes(memUsedBytes.round());
  String get formattedMemLimit =>
      memLimitBytes > 0 ? formatImageBytes(memLimitBytes.round()) : '-';
  String get formattedNetRx => formatImageBytes(netRxBytes.round());
  String get formattedNetTx => formatImageBytes(netTxBytes.round());
  String get formattedBlockRead => formatImageBytes(blockReadBytes.round());
  String get formattedBlockWrite => formatImageBytes(blockWriteBytes.round());

  static ContainerLiveStats? parseFromWsData(dynamic raw) {
    dynamic payload = raw;
    if (payload is String) {
      final trimmed = payload.trim();
      if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
        try {
          payload = jsonDecode(trimmed);
        } catch (_) {}
      }
    }
    Map<String, dynamic>? map;
    if (payload is Map) {
      map = Map<String, dynamic>.from(payload);
    } else if (payload is List && payload.isNotEmpty && payload.first is Map) {
      map = Map<String, dynamic>.from(payload.first as Map);
    }
    if (map == null) return null;

    double readIn(dynamic obj) =>
        obj is Map ? _asDouble(obj['in'] ?? obj['In']) : 0.0;
    double readOut(dynamic obj) =>
        obj is Map ? _asDouble(obj['out'] ?? obj['Out']) : 0.0;

    final netMap = map['networkTotal'] ?? map['networkIO'];
    final blkMap = map['blockTotal'] ?? map['blockIO'];

    // In DPanel's Go stats.Usage:
    //   Memory: In = used, Out = limit
    //   NetworkTotal: In = netWrite (Tx), Out = netRead (Rx)
    //   BlockTotal:   In = blkWrite, Out = blkRead
    return ContainerLiveStats(
      cpuPercent: _asDouble(map['cpu']).clamp(0.0, 9999.0),
      memUsedBytes: readIn(map['memory']),
      memLimitBytes: readOut(map['memory']),
      netRxBytes: readOut(netMap),
      netTxBytes: readIn(netMap),
      blockReadBytes: readOut(blkMap),
      blockWriteBytes: readIn(blkMap),
    );
  }
}

int _asInt(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v?.toString() ?? '') ?? 0;
}

double _asDouble(dynamic v) {
  if (v is double) return v;
  if (v is num) return v.toDouble();
  return double.tryParse(v?.toString() ?? '') ?? 0.0;
}

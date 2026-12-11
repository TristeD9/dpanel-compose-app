class DockerEnvInfo {
  const DockerEnvInfo({
    required this.name,
    required this.title,
    this.address = '',
    this.serverUrl = '',
    this.isDefault = false,
    this.available = true,
    this.remoteType = '',
    this.enable = true,
  });

  final String name;
  final String title;
  final String address;
  final String serverUrl;
  final bool isDefault;
  final bool available;
  final String remoteType;
  final bool enable;

  String get displayName => title.isNotEmpty ? title : name;

  factory DockerEnvInfo.fromJson(Map<String, dynamic> json) {
    final status = json['dockerStatus'];
    bool available = true;
    if (status is Map && status['available'] is bool) {
      available = status['available'] as bool;
    }
    return DockerEnvInfo(
      name: json['name']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      address: json['address']?.toString() ?? '',
      serverUrl: json['serverUrl']?.toString() ?? '',
      isDefault: json['default'] as bool? ?? false,
      available: available,
      remoteType: json['remoteType']?.toString() ?? '',
      enable: json['enable'] as bool? ?? true,
    );
  }
}

class EnvListResponse {
  const EnvListResponse({
    required this.currentName,
    required this.currentTitle,
    required this.list,
  });

  final String currentName;
  final String currentTitle;
  final List<DockerEnvInfo> list;

  factory EnvListResponse.fromJson(Map<String, dynamic> json) {
    final rawList = json['list'];
    final items = rawList is List
        ? rawList
            .whereType<Map<String, dynamic>>()
            .map(DockerEnvInfo.fromJson)
            .toList()
        : <DockerEnvInfo>[];
    return EnvListResponse(
      currentName: json['currentName']?.toString() ?? '',
      currentTitle: json['currentTitle']?.toString() ?? '',
      list: items,
    );
  }
}

class EnvValueOption {
  const EnvValueOption({required this.name, required this.value});

  final String name;
  final String value;

  Map<String, dynamic> toJson() => {'name': name, 'value': value};

  factory EnvValueOption.fromJson(Map<String, dynamic> json) {
    return EnvValueOption(
      name: json['name']?.toString() ?? '',
      value: json['value']?.toString() ?? '',
    );
  }
}

class EnvValueRule {
  const EnvValueRule({this.kind = 0, this.option = const []});

  static const int flagRequired = 1 << 0;
  static const int flagDisabled = 1 << 1;
  static const int flagInEnvFile = 1 << 2;
  static const int flagTypeNumber = 1 << 10;
  static const int flagTypeText = 1 << 11;
  static const int flagTypeSelect = 1 << 12;
  static const int flagTypeSelectMultiple = 1 << 13;

  final int kind;
  final List<EnvValueOption> option;

  bool get isRequired => (kind & flagRequired) != 0;
  bool get isDisabled => (kind & flagDisabled) != 0;
  bool get isNumber => (kind & flagTypeNumber) != 0;
  bool get isSelect => (kind & flagTypeSelect) != 0;
  bool get isSelectMultiple => (kind & flagTypeSelectMultiple) != 0;

  Map<String, dynamic> toJson() => {
        'kind': kind,
        if (option.isNotEmpty) 'option': option.map((e) => e.toJson()).toList(),
      };

  factory EnvValueRule.fromJson(Map<String, dynamic> json) {
    final rawOpt = json['option'];
    return EnvValueRule(
      kind: (json['kind'] as num?)?.toInt() ?? 0,
      option: rawOpt is List
          ? rawOpt
              .whereType<Map<String, dynamic>>()
              .map(EnvValueOption.fromJson)
              .toList()
          : const [],
    );
  }
}

class ComposeEnvItem {
  const ComposeEnvItem({
    required this.name,
    required this.value,
    this.label = '',
    this.labels = const {},
    this.rule,
  });

  final String name;
  final String value;
  final String label;
  final Map<String, String> labels;
  final EnvValueRule? rule;

  String get displayLabel {
    final zh = labels['zh'] ?? labels['zh-CN'];
    if (zh != null && zh.isNotEmpty) return zh;
    if (label.isNotEmpty) return label;
    return name;
  }

  bool get looksSensitive {
    final upper = name.toUpperCase();
    return upper.contains('PASS') ||
        upper.contains('SECRET') ||
        upper.contains('TOKEN') ||
        upper.contains('KEY') ||
        upper.contains('PWD');
  }

  ComposeEnvItem copyWith({
    String? name,
    String? value,
    String? label,
    Map<String, String>? labels,
    EnvValueRule? rule,
  }) {
    return ComposeEnvItem(
      name: name ?? this.name,
      value: value ?? this.value,
      label: label ?? this.label,
      labels: labels ?? this.labels,
      rule: rule ?? this.rule,
    );
  }

  Map<String, dynamic> toJson() => {
        if (label.isNotEmpty) 'label': label,
        if (labels.isNotEmpty) 'labels': labels,
        'name': name,
        'value': value,
        if (rule != null) 'rule': rule!.toJson(),
      };

  factory ComposeEnvItem.fromJson(Map<String, dynamic> json) {
    final rawLabels = json['labels'];
    final labelsMap = <String, String>{};
    if (rawLabels is Map) {
      for (final e in rawLabels.entries) {
        labelsMap[e.key.toString()] = e.value?.toString() ?? '';
      }
    }
    return ComposeEnvItem(
      name: json['name']?.toString() ?? '',
      value: json['value']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      labels: labelsMap,
      rule: json['rule'] is Map<String, dynamic>
          ? EnvValueRule.fromJson(json['rule'] as Map<String, dynamic>)
          : null,
    );
  }
}

class ContainerPublisher {
  const ContainerPublisher({
    required this.url,
    required this.targetPort,
    required this.publishedPort,
    required this.protocol,
  });

  final String url;
  final int targetPort;
  final int publishedPort;
  final String protocol;

  String get displayLabel =>
      publishedPort > 0 ? '$publishedPort→$targetPort/$protocol' : '$targetPort/$protocol';

  factory ContainerPublisher.fromJson(Map<String, dynamic> json) {
    return ContainerPublisher(
      url: json['url']?.toString() ?? '',
      targetPort: (json['targetPort'] as num?)?.toInt() ?? 0,
      publishedPort: (json['publishedPort'] as num?)?.toInt() ?? 0,
      protocol: json['protocol']?.toString() ?? 'tcp',
    );
  }
}

class ComposeContainerItem {
  const ComposeContainerItem({
    required this.name,
    required this.project,
    required this.service,
    required this.state,
    required this.status,
    this.health = '',
    this.publishers = const [],
  });

  final String name;
  final String project;
  final String service;
  final String state;
  final String status;
  final String health;
  final List<ContainerPublisher> publishers;

  bool get isRunning => state.toLowerCase() == 'running';

  String get cleanName => name.startsWith('/') ? name.substring(1) : name;

  factory ComposeContainerItem.fromJson(Map<String, dynamic> json) {
    final pubsRaw = json['publishers'];
    return ComposeContainerItem(
      name: json['name']?.toString() ?? '',
      project: json['project']?.toString() ?? '',
      service: json['service']?.toString() ?? '',
      state: json['state']?.toString() ?? '',
      status: json['status']?.toString() ?? '',
      health: json['health']?.toString() ?? '',
      publishers: pubsRaw is List
          ? pubsRaw
              .whereType<Map<String, dynamic>>()
              .map(ContainerPublisher.fromJson)
              .toList()
          : const [],
    );
  }
}

enum ComposeVisualState { running, stopped, waiting, error, deploying }

class ComposeSetting {
  const ComposeSetting({
    this.status = 'waiting',
    this.dangling = false,
    this.delegate,
    this.type = 'text',
    this.uri = const [],
    this.remoteUrl = '',
    this.store = '',
    this.environment = const [],
    this.dockerEnvName = '',
    this.deployServiceName = const [],
    this.createdAt = '',
    this.updatedAt = '',
    this.message = '',
  });

  final String status;
  final bool dangling;
  final bool? delegate;
  final String type;
  final List<String> uri;
  final String remoteUrl;
  final String store;
  final List<ComposeEnvItem> environment;
  final String dockerEnvName;
  final List<String> deployServiceName;
  final String createdAt;
  final String updatedAt;
  final String message;

  bool get isError => status.toLowerCase() == 'error';
  bool get isDeploying => status.toLowerCase() == 'deploying';
  bool get isWaiting => status.isEmpty || status.toLowerCase() == 'waiting';
  bool get isRunning => status.toLowerCase().contains('running');
  bool get isStopped => !isWaiting && !isRunning && !isError && !isDeploying;
  bool get isOutPath => type == 'outPath';

  ComposeVisualState get visualState {
    if (isError) return ComposeVisualState.error;
    if (isDeploying) return ComposeVisualState.deploying;
    if (isWaiting) return ComposeVisualState.waiting;
    if (isRunning) return ComposeVisualState.running;
    return ComposeVisualState.stopped;
  }

  factory ComposeSetting.fromJson(Map<String, dynamic> json) {
    final uriRaw = json['uri'];
    final envRaw = json['environment'];
    final deployRaw = json['deployServiceName'];
    return ComposeSetting(
      status: json['status']?.toString() ?? 'waiting',
      dangling: json['dangling'] as bool? ?? false,
      delegate: json['delegate'] as bool?,
      type: json['type']?.toString() ?? 'text',
      uri: uriRaw is List ? uriRaw.map((e) => e.toString()).toList() : const [],
      remoteUrl: json['remoteUrl']?.toString() ?? '',
      store: json['store']?.toString() ?? '',
      environment: envRaw is List
          ? envRaw
              .whereType<Map<String, dynamic>>()
              .map(ComposeEnvItem.fromJson)
              .toList()
          : const [],
      dockerEnvName: json['dockerEnvName']?.toString() ?? '',
      deployServiceName: deployRaw is List
          ? deployRaw.map((e) => e.toString()).toList()
          : const [],
      createdAt: json['createdAt']?.toString() ?? '',
      updatedAt: json['updatedAt']?.toString() ?? '',
      message: json['message']?.toString() ?? '',
    );
  }
}

class ComposeItem {
  const ComposeItem({
    required this.id,
    required this.name,
    required this.title,
    required this.setting,
  });

  final int id;
  final String name;
  final String title;
  final ComposeSetting setting;

  /// DPanel APIs accept numeric DB ID for managed tasks or project name for outPath tasks.
  String get apiId => id > 0 ? id.toString() : name;

  bool get isManaged => id > 0;

  factory ComposeItem.fromJson(Map<String, dynamic> json) {
    return ComposeItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      setting: json['setting'] is Map<String, dynamic>
          ? ComposeSetting.fromJson(json['setting'] as Map<String, dynamic>)
          : const ComposeSetting(),
    );
  }
}

class ComposeListResponse {
  const ComposeListResponse({
    required this.list,
    required this.containerList,
  });

  final List<ComposeItem> list;
  final List<ComposeContainerItem> containerList;

  List<ComposeContainerItem> containersForProject(String projectName) {
    return containerList.where((c) => c.project == projectName).toList();
  }

  factory ComposeListResponse.fromJson(Map<String, dynamic> json) {
    final listRaw = json['list'];
    final cRaw = json['containerList'];
    return ComposeListResponse(
      list: listRaw is List
          ? listRaw
              .whereType<Map<String, dynamic>>()
              .map(ComposeItem.fromJson)
              .toList()
          : const [],
      containerList: cRaw is List
          ? cRaw
              .whereType<Map<String, dynamic>>()
              .map(ComposeContainerItem.fromJson)
              .toList()
          : const [],
    );
  }
}

class ComposeDetailResponse {
  const ComposeDetailResponse({
    required this.detail,
    required this.yaml,
    required this.yamlOverride,
    required this.containerList,
    required this.serviceNames,
    this.workingDir = '',
    this.error = '',
  });

  final ComposeItem detail;
  final String yaml;
  final String yamlOverride;
  final List<ComposeContainerItem> containerList;
  final List<String> serviceNames;
  final String workingDir;
  final String error;

  factory ComposeDetailResponse.fromJson(Map<String, dynamic> json) {
    final yamlRaw = json['yaml'];
    String mainYaml = '';
    String overrideYaml = '';
    if (yamlRaw is List) {
      if (yamlRaw.isNotEmpty) mainYaml = yamlRaw[0]?.toString() ?? '';
      if (yamlRaw.length > 1) overrideYaml = yamlRaw[1]?.toString() ?? '';
    } else if (yamlRaw is String) {
      mainYaml = yamlRaw;
    }

    final services = <String>[];
    final project = json['project'];
    if (project is Map && project['services'] is Map) {
      for (final key in (project['services'] as Map).keys) {
        services.add(key.toString());
      }
    }

    final cRaw = json['containerList'];
    return ComposeDetailResponse(
      detail: json['detail'] is Map<String, dynamic>
          ? ComposeItem.fromJson(json['detail'] as Map<String, dynamic>)
          : const ComposeItem(
              id: 0,
              name: '',
              title: '',
              setting: ComposeSetting(),
            ),
      yaml: mainYaml,
      yamlOverride: overrideYaml,
      containerList: cRaw is List
          ? cRaw
              .whereType<Map<String, dynamic>>()
              .map(ComposeContainerItem.fromJson)
              .toList()
          : const [],
      serviceNames: services,
      workingDir: json['workingDir']?.toString() ?? '',
      error: json['error']?.toString() ?? '',
    );
  }
}

class ComposeCreateResult {
  const ComposeCreateResult({required this.id, required this.backupId});

  final String id;
  final String backupId;

  factory ComposeCreateResult.fromJson(Map<String, dynamic> json) {
    return ComposeCreateResult(
      id: json['id']?.toString() ?? '',
      backupId: json['backupId']?.toString() ?? '',
    );
  }
}

import 'package:yaml/yaml.dart';

import '../../core/models/compose_models.dart';

class YamlValidationResult {
  const YamlValidationResult({
    required this.isValid,
    this.errorMessage,
    this.errorLine,
    this.services = const [],
  });

  final bool isValid;
  final String? errorMessage;
  final int? errorLine;
  final List<String> services;
}

/// Validates compose YAML syntax and extracts top-level service names.
YamlValidationResult validateComposeYaml(String source) {
  final trimmed = source.trim();
  if (trimmed.isEmpty) {
    return const YamlValidationResult(
      isValid: false,
      errorMessage: 'YAML 内容为空',
    );
  }

  try {
    final doc = loadYaml(trimmed);
    if (doc is! YamlMap) {
      return const YamlValidationResult(
        isValid: false,
        errorMessage: '根节点必须是 YAML 映射对象（需包含 services:）',
      );
    }
    final servicesNode = doc['services'];
    if (servicesNode == null) {
      return const YamlValidationResult(
        isValid: false,
        errorMessage: '缺少顶层 services: 配置项',
      );
    }
    if (servicesNode is! YamlMap || servicesNode.isEmpty) {
      return const YamlValidationResult(
        isValid: false,
        errorMessage: 'services 下至少需要定义一个服务',
      );
    }
    final services = servicesNode.keys.map((k) => k.toString()).toList();
    return YamlValidationResult(isValid: true, services: services);
  } on YamlException catch (e) {
    final line = e.span?.start.line;
    final lineNum = line != null ? line + 1 : null;
    final prefix = lineNum != null ? '第 $lineNum 行语法错误: ' : 'YAML 语法错误: ';
    return YamlValidationResult(
      isValid: false,
      errorMessage: '$prefix${e.message}',
      errorLine: lineNum,
    );
  } catch (e) {
    return YamlValidationResult(
      isValid: false,
      errorMessage: 'YAML 解析异常: $e',
    );
  }
}

/// Extracts `${VAR}`, `${VAR:-default}`, `${VAR-default}`, `${VAR:?msg}` from YAML
/// and merges them into [existing] without overwriting already-filled values.
List<ComposeEnvItem> extractEnvVarsFromYaml(
  String yamlContent,
  List<ComposeEnvItem> existing,
) {
  final pattern = RegExp(
    r'\$\{([A-Za-z_][A-Za-z0-9_]*)(?:(?::-|-|:\?|\?|:\+|\+)(.*?))?\}',
  );
  final existingMap = <String, ComposeEnvItem>{
    for (final item in existing)
      if (item.name.trim().isNotEmpty) item.name.trim(): item,
  };

  final result = List<ComposeEnvItem>.from(existing);
  final added = <String>{...existingMap.keys};

  for (final match in pattern.allMatches(yamlContent)) {
    final key = match.group(1)?.trim() ?? '';
    if (key.isEmpty || added.contains(key)) continue;
    final rawDefault = match.group(2) ?? '';
    final isRequiredOp = match.group(0)?.contains('?') ?? false;
    result.add(
      ComposeEnvItem(
        name: key,
        value: isRequiredOp ? '' : rawDefault,
      ),
    );
    added.add(key);
  }
  return result;
}

String envItemsToDotEnvText(List<ComposeEnvItem> items) {
  final lines = <String>[];
  for (final item in items) {
    final key = item.name.trim();
    if (key.isEmpty) continue;
    final value = item.value;
    final needsQuote = value.contains(' ') ||
        value.contains('#') ||
        value.contains('\n');
    final formatted = needsQuote
        ? '"${value.replaceAll('"', r'\"')}"'
        : value;
    lines.add('$key=$formatted');
  }
  return lines.join('\n');
}

List<ComposeEnvItem> parseDotEnvText(
  String raw,
  List<ComposeEnvItem> existing,
) {
  final oldByName = <String, ComposeEnvItem>{
    for (final item in existing) item.name.trim(): item,
  };

  final parsed = <ComposeEnvItem>[];
  final seen = <String>{};

  for (final rawLine in raw.split(RegExp(r'\r?\n'))) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final cleanLine =
        line.startsWith('export ') ? line.substring(7).trim() : line;
    final eqIdx = cleanLine.indexOf('=');
    if (eqIdx <= 0) continue;

    final key = cleanLine.substring(0, eqIdx).trim();
    if (key.isEmpty || seen.contains(key)) continue;
    var val = cleanLine.substring(eqIdx + 1).trim();
    if (val.length >= 2 &&
        ((val.startsWith('"') && val.endsWith('"')) ||
            (val.startsWith("'") && val.endsWith("'")))) {
      val = val.substring(1, val.length - 1);
    }

    final old = oldByName[key];
    parsed.add(
      old != null
          ? old.copyWith(value: val)
          : ComposeEnvItem(name: key, value: val),
    );
    seen.add(key);
  }
  return parsed;
}

/// Extracts resolved `image:` references from a Compose YAML document.
/// When [onlyServices] is non-empty, only images from those services are returned.
List<String> extractComposeImages(
  String yamlContent, {
  List<ComposeEnvItem> envItems = const [],
  List<String> onlyServices = const [],
}) {
  final trimmed = yamlContent.trim();
  if (trimmed.isEmpty) return const [];

  final envMap = <String, String>{
    for (final item in envItems)
      if (item.name.trim().isNotEmpty) item.name.trim(): item.value,
  };
  final serviceFilter = onlyServices.toSet();

  String resolveEnv(String input) {
    final bracedPattern = RegExp(
      r'\$\{([A-Za-z_][A-Za-z0-9_]*)(?:(:-|-)([^}]*))?\}',
    );
    var resolved = input.replaceAllMapped(bracedPattern, (m) {
      final key = m.group(1) ?? '';
      final op = m.group(2);
      final fallback = m.group(3) ?? '';
      final val = envMap[key];
      if (op == ':-') {
        return (val == null || val.isEmpty) ? fallback : val;
      }
      if (op == '-') {
        return val ?? fallback;
      }
      return val ?? m.group(0) ?? '';
    });
    final simplePattern = RegExp(r'\$([A-Za-z_][A-Za-z0-9_]*)');
    resolved = resolved.replaceAllMapped(simplePattern, (m) {
      final key = m.group(1) ?? '';
      return envMap[key] ?? m.group(0) ?? '';
    });
    return resolved.trim();
  }

  try {
    final doc = loadYaml(trimmed);
    if (doc is! YamlMap) return const [];
    final services = doc['services'];
    if (services is! YamlMap) return const [];

    final images = <String>[];
    final seen = <String>{};
    for (final entry in services.entries) {
      final serviceName = entry.key.toString();
      if (serviceFilter.isNotEmpty && !serviceFilter.contains(serviceName)) {
        continue;
      }
      final cfg = entry.value;
      if (cfg is! YamlMap) continue;
      final rawImage = cfg['image'];
      if (rawImage == null) continue;
      final resolved = resolveEnv(rawImage.toString());
      if (resolved.isNotEmpty && seen.add(resolved)) {
        images.add(resolved);
      }
    }
    return images;
  } catch (_) {
    return const [];
  }
}

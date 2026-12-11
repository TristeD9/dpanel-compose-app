import 'dart:convert';

import 'package:dio/dio.dart';

class DpanelApiException implements Exception {
  const DpanelApiException(
    this.message, {
    this.statusCode,
    this.code,
    this.errorKey,
    this.rawError,
    this.isRouteNotFound = false,
  });

  final String message;
  final int? statusCode;
  final int? code;
  final String? errorKey;
  final String? rawError;
  final bool isRouteNotFound;

  bool get isUnauthorized => statusCode == 401 || errorKey == '.userLogin';

  bool get requiresTwoFa =>
      errorKey == '.userTwoFaEmpty' ||
      (rawError?.contains('userTwoFaEmpty') ?? false);

  bool get isTwoFaInvalid =>
      errorKey == '.userTwoFaNotCorrect' ||
      (rawError?.contains('userTwoFaNotCorrect') ?? false);

  @override
  String toString() => message;

  static DpanelApiException fromDioError(DioException err) {
    final statusCode = err.response?.statusCode;
    final data = err.response?.data;

    if (err.type == DioExceptionType.connectionTimeout ||
        err.type == DioExceptionType.receiveTimeout ||
        err.type == DioExceptionType.sendTimeout) {
      return DpanelApiException(
        '连接服务器超时，请检查网络或地址是否可达',
        statusCode: statusCode,
      );
    }
    if (err.type == DioExceptionType.connectionError) {
      return DpanelApiException(
        '无法连接到 DPanel 服务器，请检查地址、端口及证书设置',
        statusCode: statusCode,
      );
    }

    if (data != null) {
      final parsed = _parseServerErrorBody(data, statusCode);
      if (parsed != null) return parsed;
    }

    return DpanelApiException(
      err.message ?? '请求失败 (HTTP ${statusCode ?? '-'})',
      statusCode: statusCode,
      isRouteNotFound: statusCode == 404,
    );
  }

  static DpanelApiException? _parseServerErrorBody(
    dynamic data,
    int? statusCode,
  ) {
    if (data is Map) {
      final rawMsg =
          data['error']?.toString() ?? data['message']?.toString() ?? '';
      final code = data['code'] is int ? data['code'] as int : null;
      if (rawMsg.isNotEmpty) {
        return fromRawMessage(rawMsg, statusCode: statusCode, code: code);
      }
    } else if (data is String && data.trim().isNotEmpty) {
      final trimmed = data.trim();
      if (trimmed.startsWith('<!DOCTYPE') ||
          trimmed.startsWith('<!doctype') ||
          trimmed.startsWith('<html')) {
        return DpanelApiException(
          '服务器返回了 HTML 页面，可能该接口不存在或启用了「安全入口」',
          statusCode: statusCode,
          rawError: trimmed.length > 160 ? trimmed.substring(0, 160) : trimmed,
          isRouteNotFound: true,
        );
      }
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map) {
          return _parseServerErrorBody(decoded, statusCode);
        }
      } catch (_) {}
      return fromRawMessage(trimmed, statusCode: statusCode);
    }
    return null;
  }

  static DpanelApiException fromRawMessage(
    String raw, {
    int? statusCode,
    int? code,
  }) {
    String? key;
    String detail = raw;

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> && decoded['title'] is String) {
        key = decoded['title'] as String;
        final args = <String>[];
        final msgField = decoded['message'];
        if (msgField is String && msgField.isNotEmpty) {
          try {
            final parsedArgs = jsonDecode(msgField);
            if (parsedArgs is List) {
              for (final item in parsedArgs) {
                args.add(item.toString());
              }
            }
          } catch (_) {}
        }
        detail = _translateErrorKey(key, args) ?? '$key ${args.join(' ')}'.trim();
      }
    } catch (_) {
      final match = RegExp(r'\{"title":"([^"]+)"').firstMatch(raw);
      if (match != null) {
        key = match.group(1);
        detail = _translateErrorKey(key!, const []) ?? raw;
      }
    }

    if (detail.contains('read/write on closed pipe') ||
        detail.contains('context canceled')) {
      detail = '服务端执行管道被中断（网络波动或 WebSocket 断开会触发 DPanel 中止当前任务），请刷新状态或点击重试';
    }

    return DpanelApiException(
      detail,
      statusCode: statusCode,
      code: code,
      errorKey: key,
      rawError: raw,
      isRouteNotFound: statusCode == 404 || code == 404,
    );
  }

  static String? _translateErrorKey(String key, List<String> args) {
    String extra() {
      if (args.length >= 2) {
        final pairs = <String>[];
        for (var i = 0; i + 1 < args.length; i += 2) {
          pairs.add('${args[i]}: ${args[i + 1]}');
        }
        return ' (${pairs.join(', ')})';
      }
      if (args.isNotEmpty) return ' (${args.join(', ')})';
      return '';
    }

    switch (key) {
      case '.userLogin':
        return '登录状态已失效，请重新登录';
      case '.userUsernameOrPasswordError':
        return '用户名或密码错误';
      case '.userDisable':
        return '该账号已被禁用或当前版本不支持非创始人账号登录';
      case '.userTwoFaEmpty':
        return '该服务器已开启 2FA 双因素认证，请输入动态验证码';
      case '.userTwoFaNotCorrect':
        return '2FA 验证码不正确，请重试';
      case '.userNoPermission':
        return '没有执行该操作的权限';
      case '.commonDataNotFoundOrDeleted':
        return '目标数据不存在或已被删除';
      case '.commonIdAlreadyExists':
        return '同名 Compose 任务或容器已存在${extra()}';
      case '.commonDeployIncorrect':
        return '部署未完全成功，请查看部署日志排查原因';
      case '.composeNameInvalid':
        return 'Compose 名称格式不合法（仅允许小写字母、数字、- 和 _）';
      case '.composeNotFoundYaml':
        return '未找到有效的 Compose YAML 文件';
      case '.composeDeleteFileMustDeleteTask':
        return '删除目录前必须同时勾选删除任务记录';
      case '.systemEnvDockerApiFailed':
        return '连接目标 Docker 环境失败${extra()}';
      default:
        return null;
    }
  }
}

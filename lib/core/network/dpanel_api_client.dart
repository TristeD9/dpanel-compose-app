import 'dart:async';
import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';

import '../models/compose_models.dart';
import '../models/container_models.dart';
import '../models/image_models.dart';
import '../models/server_profile.dart';
import '../../features/editor/yaml_env_utils.dart';
import 'api_exception.dart';

typedef TokenUpdatedCallback = Future<void> Function(
  String serverId,
  String newToken,
);
typedef CurrentFdGetter = String? Function();

class DpanelApiClient {
  DpanelApiClient({
    required ServerProfile profile,
    this.fdGetter,
    this.onTokenUpdated,
  }) : _profile = profile {
    _cookieJar = CookieJar();
    _dio = _createDio(profile);
    _authDio = _createDio(profile, attachAuthInterceptor: false);
  }

  ServerProfile _profile;
  final CurrentFdGetter? fdGetter;
  final TokenUpdatedCallback? onTokenUpdated;
  late final CookieJar _cookieJar;
  late final Dio _dio;
  late final Dio _authDio;

  Completer<String>? _reloginCompleter;
  bool _useLegacyGetTask = false;
  bool _syncDirUnsupported = false;

  ServerProfile get profile => _profile;

  void updateProfile(ServerProfile next) {
    _profile = next;
  }

  Dio _createDio(ServerProfile profile, {bool attachAuthInterceptor = true}) {
    final dio = Dio(
      BaseOptions(
        baseUrl: profile.normalizedBaseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(minutes: 5),
        sendTimeout: const Duration(seconds: 30),
        contentType: Headers.jsonContentType,
        responseType: ResponseType.json,
        headers: {'Accept': 'application/json'},
      ),
    );

    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient();
        if (profile.allowSelfSignedCert) {
          client.badCertificateCallback = (_, _, _) => true;
        }
        return client;
      },
    );

    dio.interceptors.add(CookieManager(_cookieJar));

    if (attachAuthInterceptor) {
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final token = _profile.token;
            if (token != null && token.isNotEmpty) {
              options.headers['X-DPanel-Authorization'] = 'Bearer $token';
              options.headers['Authorization'] = 'Bearer $token';
            }
            final fd = fdGetter?.call();
            if (fd != null && fd.isNotEmpty) {
              options.headers['AuthorizationFd'] = fd;
            }
            handler.next(options);
          },
          onError: (err, handler) async {
            final status = err.response?.statusCode;
            final alreadyRetried = err.requestOptions.extra['_retried'] == true;
            if (status == 401 &&
                !alreadyRetried &&
                _profile.username.isNotEmpty &&
                _profile.password.isNotEmpty) {
              try {
                final newToken = await _silentRelogin();
                final retryOpts = err.requestOptions;
                retryOpts.extra['_retried'] = true;
                retryOpts.headers['X-DPanel-Authorization'] =
                    'Bearer $newToken';
                retryOpts.headers['Authorization'] = 'Bearer $newToken';
                final retryResp = await _dio.fetch<dynamic>(retryOpts);
                return handler.resolve(retryResp);
              } catch (_) {
                return handler.next(err);
              }
            }
            handler.next(err);
          },
        ),
      );
    }

    return dio;
  }

  Future<String> _silentRelogin() async {
    if (_reloginCompleter != null) {
      return _reloginCompleter!.future;
    }
    final completer = Completer<String>();
    _reloginCompleter = completer;
    try {
      final token = await login(
        username: _profile.username,
        password: _profile.password,
      );
      completer.complete(token);
      return token;
    } catch (e) {
      completer.completeError(e);
      rethrow;
    } finally {
      _reloginCompleter = null;
    }
  }

  /// Visits security entrance if configured to obtain `DPanelEntrance` cookie.
  Future<void> warmupEntrance() async {
    final entrance = _profile.normalizedEntrance;
    if (entrance.isEmpty) return;
    try {
      await _authDio.get<dynamic>(
        '/$entrance',
        options: Options(
          responseType: ResponseType.plain,
          followRedirects: true,
          validateStatus: (s) => s != null && s < 500,
        ),
      );
    } catch (_) {
      // Best-effort warmup; login call will surface connectivity errors.
    }
  }

  Future<String> login({
    required String username,
    required String password,
    String code = '',
    bool autoLogin = true,
  }) async {
    await warmupEntrance();
    final data = await _postMap(
      '/dpanel/api/common/user/login',
      {
        'username': username,
        'password': password,
        'autoLogin': autoLogin,
        if (code.trim().isNotEmpty) 'code': code.trim(),
      },
      useAuthDio: true,
    );
    final token = data['accessToken']?.toString() ?? '';
    if (token.isEmpty) {
      throw const DpanelApiException('登录成功但未返回 accessToken，请检查 DPanel 版本');
    }
    _profile = _profile.copyWith(token: token);
    if (onTokenUpdated != null) {
      await onTokenUpdated!(_profile.id, token);
    }
    return token;
  }

  Future<EnvListResponse> getEnvList() async {
    final data = await _postMap('/dpanel/api/common/env/get-list', {});
    return EnvListResponse.fromJson(data);
  }

  Future<void> switchEnv(String name) async {
    await _postMap('/dpanel/api/common/env/switch', {'name': name});
  }

  Future<ComposeListResponse> getComposeList({String name = ''}) async {
    final data = await _postMap('/dpanel/api/app/compose/get-list', {
      if (name.trim().isNotEmpty) 'name': name.trim(),
    });
    return ComposeListResponse.fromJson(data);
  }

  Future<ComposeDetailResponse> getComposeDetail({
    required String id,
    String? name,
    String? dockerEnvName,
  }) async {
    final payload = <String, dynamic>{};
    if (id.isNotEmpty) {
      payload['id'] = id;
    } else {
      payload['name'] = name ?? '';
      payload['dockerEnvName'] = dockerEnvName ?? '';
    }

    if (_useLegacyGetTask) {
      final data = await _postMap('/dpanel/api/app/compose/get-task', payload);
      return ComposeDetailResponse.fromJson(data);
    }

    try {
      final data = await _postMap('/dpanel/api/app/compose/get-detail', payload);
      return ComposeDetailResponse.fromJson(data);
    } on DpanelApiException catch (e) {
      if (e.isRouteNotFound || e.statusCode == 404) {
        _useLegacyGetTask = true;
        final data = await _postMap('/dpanel/api/app/compose/get-task', payload);
        return ComposeDetailResponse.fromJson(data);
      }
      rethrow;
    }
  }

  Future<ComposeCreateResult> saveCompose({
    String id = '',
    required String name,
    String title = '',
    String type = 'text',
    String yaml = '',
    String yamlOverride = '',
    String remoteUrl = '',
    List<ComposeEnvItem> environment = const [],
  }) async {
    final data = await _postMap('/dpanel/api/app/compose/create', {
      if (id.isNotEmpty) 'id': id,
      'title': title,
      'name': name.trim().toLowerCase(),
      'type': type,
      'yaml': yaml,
      'yamlOverride': yamlOverride,
      if (remoteUrl.isNotEmpty) 'remoteUrl': remoteUrl,
      'environment': environment.map((e) => e.toJson()).toList(),
    });
    return ComposeCreateResult.fromJson(data);
  }

  Future<String> getYamlFromUri(String uri) async {
    final data = await _postMap('/dpanel/api/app/compose/get-from-uri', {
      'uri': uri.trim(),
    });
    return data['content']?.toString() ?? '';
  }

  Future<String> importFromGit({
    required String uri,
    required String name,
  }) async {
    final data = await _postMap('/dpanel/api/app/compose/get-from-git', {
      'uri': uri.trim(),
      'name': name.trim().toLowerCase(),
    });
    return data['id']?.toString() ?? '';
  }

  Future<void> syncComposeDir({
    required String id,
    String backupId = '',
  }) async {
    if (_syncDirUnsupported) return;
    try {
      await _postMap('/dpanel/api/app/compose/sync-dir', {
        'id': id,
        if (backupId.isNotEmpty) 'backupId': backupId,
      });
    } on DpanelApiException catch (e) {
      // DPanel <= v1.11.1 does not expose /app/compose/sync-dir.
      if (e.isRouteNotFound || e.statusCode == 404) {
        _syncDirUnsupported = true;
        return;
      }
      rethrow;
    }
  }

  Future<void> deployCompose({
    required String id,
    String backupId = '',
    List<ComposeEnvItem> environment = const [],
    List<String> deployServiceName = const [],
    bool createPath = true,
    bool removeOrphans = false,
    bool pullImage = false,
    bool build = false,
  }) async {
    await _postMap('/dpanel/api/app/compose/container-deploy', {
      'id': id,
      if (backupId.isNotEmpty) 'backupId': backupId,
      'environment': environment.map((e) => e.toJson()).toList(),
      'deployServiceName': deployServiceName,
      'createPath': createPath,
      'removeOrphans': removeOrphans,
      'pullImage': pullImage,
      'build': build,
    });
  }

  Future<void> ctrlCompose({
    required String id,
    required String op,
  }) async {
    await _postMap('/dpanel/api/app/compose/container-ctrl', {
      'id': id,
      'op': op,
    });
  }

  /// Pure Docker SDK container control (bypasses `io.Pipe` and WS cancellation).
  Future<void> containerStatus({
    required String md5,
    required String operate,
  }) async {
    await _postMap('/dpanel/api/app/container/status', {
      'md5': md5,
      'operate': operate,
    });
  }

  /// Pure Docker SDK container stop + remove (bypasses `io.Pipe` and WS cancellation).
  Future<void> containerDelete({
    required String md5,
    bool deleteImage = false,
    bool deleteVolume = false,
    bool deleteLink = false,
  }) async {
    await _postMap('/dpanel/api/app/container/delete', {
      'md5': md5,
      'deleteImage': deleteImage,
      'deleteVolume': deleteVolume,
      'deleteLink': deleteLink,
    });
  }

  /// Reliable Compose start/stop/restart via pure Docker SDK per container,
  /// avoiding DPanel's `io.Pipe` / WS disconnect `closed pipe` failures.
  Future<void> ctrlComposeReliable({
    required String id,
    required String op,
    List<ComposeContainerItem>? containers,
    void Function(String line)? onLog,
  }) async {
    var targets = containers ?? const <ComposeContainerItem>[];
    if (targets.isEmpty) {
      try {
        final detail = await getComposeDetail(id: id);
        targets = detail.containerList;
      } catch (_) {}
    }

    const sdkOps = {'start', 'stop', 'restart', 'pause', 'unpause'};
    if (targets.isNotEmpty && sdkOps.contains(op)) {
      for (final c in targets) {
        final targetName = c.cleanName.isNotEmpty ? c.cleanName : c.name;
        if (targetName.isEmpty) continue;
        onLog?.call('容器 $targetName: 正在执行 $op ...');
        await containerStatus(md5: targetName, operate: op);
        onLog?.call('容器 $targetName: $op 完成');
      }
      return;
    }

    await ctrlCompose(id: id, op: op);
  }

  /// Reliable Compose destroy: removes all containers via pure Docker SDK first,
  /// then calls `container-destroy` when `ContainerList` is empty so DPanel
  /// skips the fragile `io.Pipe` / WS progress block completely.
  Future<void> destroyComposeReliable({
    required String id,
    List<ComposeContainerItem>? containers,
    bool deleteContainer = true,
    bool deleteImage = false,
    bool deleteVolume = false,
    bool deleteData = false,
    bool deletePath = false,
    void Function(String line)? onLog,
  }) async {
    var targets = containers;
    if (targets == null) {
      try {
        final detail = await getComposeDetail(id: id);
        targets = detail.containerList;
      } catch (_) {
        targets = const [];
      }
    }

    final shouldRemoveContainers =
        deleteContainer || deleteImage || deleteVolume || deleteData || deletePath;
    if (shouldRemoveContainers) {
      if (targets.isEmpty) {
        onLog?.call('当前项目无关联容器，跳过容器移除');
      } else {
        for (final c in targets) {
          final targetName = c.cleanName.isNotEmpty ? c.cleanName : c.name;
          if (targetName.isEmpty) continue;
          onLog?.call('正在停止并移除容器 $targetName ...');
          await containerDelete(
            md5: targetName,
            deleteImage: deleteImage,
            deleteVolume: deleteVolume,
          );
          onLog?.call('容器 $targetName 已移除');
        }
      }
    }

    if (deleteData && deletePath) {
      onLog?.call('正在删除 Compose 任务记录与宿主机配置目录...');
    } else if (deleteData) {
      onLog?.call('正在删除 Compose 任务记录...');
    } else {
      onLog?.call('正在同步 Compose 任务状态...');
    }

    try {
      await destroyCompose(
        id: id,
        deleteImage: deleteImage,
        deleteVolume: deleteVolume,
        deleteData: deleteData,
        deletePath: deletePath,
      );
      if (deleteData && deletePath) {
        onLog?.call('Compose 任务记录与宿主机配置目录已彻底移除');
      }
    } on DpanelApiException catch (e) {
      // Unmanaged outPath tasks disappear from `LsItem` as soon as their last
      // container is deleted via SDK, so "not found" here means cleanup succeeded.
      if (!deleteData &&
          !deletePath &&
          targets.isNotEmpty &&
          e.errorKey == '.commonDataNotFoundOrDeleted') {
        onLog?.call('外部 Compose 容器已全部清理完成');
        return;
      }
      rethrow;
    }
  }

  Future<void> destroyCompose({
    required String id,
    bool deleteImage = false,
    bool deleteVolume = false,
    bool deleteData = false,
    bool deletePath = false,
    List<String> destroyServiceName = const [],
  }) async {
    await _postMap('/dpanel/api/app/compose/container-destroy', {
      'id': id,
      'deleteImage': deleteImage,
      'deleteVolume': deleteVolume,
      'deleteData': deleteData,
      'deletePath': deletePath,
      'destroyServiceName': destroyServiceName,
    });
  }

  /// Starts streaming logs over WS (`compose:log:<id>`) or downloads plain log text.
  Future<String?> requestComposeLog({
    required String id,
    int lineTotal = 200,
    bool showTime = true,
    bool download = false,
    CancelToken? cancelToken,
  }) async {
    try {
      final resp = await _dio.post<dynamic>(
        '/dpanel/api/app/compose/container-log',
        data: {
          'id': id,
          'lineTotal': lineTotal,
          'showTime': showTime,
          'download': download,
        },
        cancelToken: cancelToken,
        options: Options(
          responseType: download ? ResponseType.plain : ResponseType.json,
          receiveTimeout: download
              ? const Duration(seconds: 30)
              : const Duration(hours: 2),
        ),
      );
      if (download) {
        return resp.data?.toString() ?? '';
      }
      _unwrapResponse(resp.data, resp.statusCode);
      return null;
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) return null;
      throw DpanelApiException.fromDioError(e);
    }
  }

  // ==================== Image APIs ====================

  Future<List<DockerImageItem>> getImageList({
    String tag = '',
    int use = 0,
  }) async {
    final data = await _postMap('/dpanel/api/app/image/get-list', {
      'tag': tag,
      'use': use,
    });
    final raw = data['list'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => DockerImageItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<DockerImageDetail> getImageDetail({
    required String md5,
    bool showLayer = false,
  }) async {
    final data = await _postMap('/dpanel/api/app/image/get-detail', {
      'md5': md5,
      'showLayer': showLayer,
    });
    return DockerImageDetail.fromApiResponse(data);
  }

  Future<void> deleteImages({required List<String> md5List}) async {
    if (md5List.isEmpty) return;
    await _postMap('/dpanel/api/app/image/delete', {
      'md5': md5List,
    });
  }

  Future<void> pruneImages({
    bool enableUnuseTag = true,
    bool enableDependImage = false,
  }) async {
    await _postMap('/dpanel/api/app/image/prune', {
      'enableUnuseTag': enableUnuseTag,
      'enableDependImage': enableDependImage,
    });
  }

  Future<void> pullImage({
    required String tag,
    String platform = '',
  }) async {
    try {
      final resp = await _dio.post<dynamic>(
        '/dpanel/api/app/image/tag-sync',
        data: {
          'tag': tag.trim(),
          'type': 'pull',
          'platform': platform.trim(),
        },
        options: Options(
          receiveTimeout: const Duration(minutes: 30),
        ),
      );
      _unwrapResponse(resp.data, resp.statusCode);
    } on DioException catch (e) {
      throw DpanelApiException.fromDioError(e);
    }
  }

  /// Pulls all images declared in a Compose project via DPanel's panel pull
  /// endpoint (`/app/image/tag-sync`), so DPanel's configured registry proxies
  /// and credentials are used before running `compose up`.
  Future<void> pullComposeImagesViaPanel({
    required String id,
    String? yamlText,
    List<ComposeEnvItem> envItems = const [],
    List<String> deployServiceNames = const [],
    void Function(String line)? onLog,
  }) async {
    var effectiveYaml = yamlText ?? '';
    var effectiveEnv = envItems;
    if (effectiveYaml.trim().isEmpty) {
      onLog?.call('[面板拉取] 正在读取 Compose 配置以解析镜像...');
      final detail = await getComposeDetail(id: id);
      effectiveYaml = detail.yaml;
      if (effectiveEnv.isEmpty) {
        effectiveEnv = detail.detail.setting.environment;
      }
    }

    final images = extractComposeImages(
      effectiveYaml,
      envItems: effectiveEnv,
      onlyServices: deployServiceNames,
    );
    if (images.isEmpty) {
      onLog?.call('[面板拉取] 未检测到需拉取的镜像，继续执行部署...');
      return;
    }

    for (var i = 0; i < images.length; i++) {
      final img = images[i];
      onLog?.call('[面板拉取] (${i + 1}/${images.length}) 正在拉取 $img ...');
      await pullImage(tag: img);
      onLog?.call('[面板拉取] $img 拉取完成');
    }
  }

  Future<void> addImageTag({
    required String md5,
    required String tag,
  }) async {
    await _postMap('/dpanel/api/app/image/tag-add', {
      'md5': md5,
      'tag': tag.trim(),
    });
  }

  Future<void> deleteImageTag({
    required String tag,
    bool force = false,
  }) async {
    await _postMap('/dpanel/api/app/image/tag-delete', {
      'tag': tag,
      'force': force,
    });
  }

  Future<List<ImageSearchItem>> searchImages({required String keyword}) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) return const [];
    final data = await _postMap('/dpanel/api/app/image/tag-search', {
      'keyword': trimmed,
    });
    final raw = data['list'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => ImageSearchItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  // ==================== Container APIs ====================

  Future<List<DockerContainerItem>> getContainerList({
    String siteTitle = '',
    String image = '',
  }) async {
    final data = await _postMap('/dpanel/api/app/container/get-list', {
      'siteTitle': siteTitle,
      'image': image,
    });
    final raw = data['list'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map(
          (e) => DockerContainerItem.fromJson(Map<String, dynamic>.from(e)),
        )
        .toList();
  }

  Future<DockerContainerDetail> getContainerDetail({
    required String md5,
  }) async {
    final data = await _postMap('/dpanel/api/app/container/get-detail', {
      'md5': md5,
    });
    return DockerContainerDetail.fromApiResponse(data);
  }

  Future<void> pruneContainers() async {
    await _postMap('/dpanel/api/app/container/prune', {});
  }

  Future<String?> requestContainerLog({
    required String id,
    int lineTotal = 200,
    bool showTime = true,
    bool download = false,
    CancelToken? cancelToken,
  }) async {
    try {
      final resp = await _dio.post<dynamic>(
        '/dpanel/api/app/log/run',
        data: {
          'id': id,
          'lineTotal': lineTotal,
          'showTime': showTime,
          'download': download,
        },
        cancelToken: cancelToken,
        options: Options(
          responseType: download ? ResponseType.plain : ResponseType.json,
          receiveTimeout: download
              ? const Duration(seconds: 30)
              : const Duration(hours: 2),
        ),
      );
      if (download) {
        return resp.data?.toString() ?? '';
      }
      _unwrapResponse(resp.data, resp.statusCode);
      return null;
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) return null;
      throw DpanelApiException.fromDioError(e);
    }
  }

  Future<void> requestContainerStats({
    required String id,
    CancelToken? cancelToken,
  }) async {
    try {
      final resp = await _dio.post<dynamic>(
        '/dpanel/api/app/container/get-stat-info',
        data: {'id': id},
        cancelToken: cancelToken,
        options: Options(
          receiveTimeout: const Duration(hours: 2),
        ),
      );
      _unwrapResponse(resp.data, resp.statusCode);
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) return;
      throw DpanelApiException.fromDioError(e);
    }
  }

  /// One-shot HTTP stats snapshot (`follow: false`), does not require WS/fd.
  Future<ContainerLiveStats?> getContainerStatSnapshot({
    required String containerId,
    String containerName = '',
    CancelToken? cancelToken,
  }) async {
    try {
      final resp = await _dio.post<dynamic>(
        '/dpanel/api/common/home/get-stat-list',
        data: const {'follow': false},
        cancelToken: cancelToken,
        options: Options(
          receiveTimeout: const Duration(seconds: 20),
        ),
      );
      final data = _unwrapResponse(resp.data, resp.statusCode);
      final list = data['docker'];
      if (list is! List) return null;
      final cleanTarget = containerName.startsWith('/')
          ? containerName.substring(1)
          : containerName;
      for (final item in list) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final cid = (map['container'] ?? '').toString();
        final rawName = (map['name'] ?? '').toString();
        final cname = rawName.startsWith('/') ? rawName.substring(1) : rawName;
        final idMatches = cid.isNotEmpty &&
            (cid == containerId ||
                cid.startsWith(containerId) ||
                containerId.startsWith(cid));
        final nameMatches = cleanTarget.isNotEmpty && cname == cleanTarget;
        if (idMatches || nameMatches) {
          return ContainerLiveStats.parseFromWsData(map);
        }
      }
      return null;
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) return null;
      throw DpanelApiException.fromDioError(e);
    }
  }

  Future<Map<String, dynamic>> _postMap(
    String path,
    Map<String, dynamic> body, {
    bool useAuthDio = false,
  }) async {
    final client = useAuthDio ? _authDio : _dio;
    try {
      final resp = await client.post<dynamic>(path, data: body);
      return _unwrapResponse(resp.data, resp.statusCode);
    } on DioException catch (e) {
      throw DpanelApiException.fromDioError(e);
    }
  }

  Map<String, dynamic> _unwrapResponse(dynamic raw, int? statusCode) {
    if (raw == null) return const {};
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.startsWith('<!DOCTYPE') ||
          trimmed.startsWith('<!doctype') ||
          trimmed.startsWith('<html')) {
        throw DpanelApiException(
          '服务器返回了 HTML 页面，可能该接口不存在或启用了「安全入口」',
          statusCode: statusCode,
          rawError: trimmed.length > 160 ? trimmed.substring(0, 160) : trimmed,
          isRouteNotFound: true,
        );
      }
      throw DpanelApiException.fromRawMessage(raw, statusCode: statusCode);
    }
    if (raw is Map) {
      final map = Map<String, dynamic>.from(raw);
      final code = map['code'];
      if (code is int && code != 200 && code != 0) {
        final errText = map['error']?.toString() ??
            map['message']?.toString() ??
            '请求失败 (code: $code)';
        throw DpanelApiException.fromRawMessage(
          errText,
          statusCode: statusCode,
          code: code,
        );
      }
      if (map.containsKey('error') &&
          map['error'] != null &&
          map['error'].toString().isNotEmpty &&
          !map.containsKey('data')) {
        throw DpanelApiException.fromRawMessage(
          map['error'].toString(),
          statusCode: statusCode,
        );
      }
      final data = map['data'];
      if (data is Map) {
        return Map<String, dynamic>.from(data);
      }
      if (map.containsKey('data') && data == null) {
        return const {};
      }
      return map;
    }
    return const {};
  }

  void close() {
    _dio.close();
    _authDio.close();
  }
}

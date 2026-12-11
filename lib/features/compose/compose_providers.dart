import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/compose_models.dart';
import '../../core/network/api_exception.dart';
import '../../core/providers/app_providers.dart';

enum ComposeFilter { all, running, stopped, waiting, error }

class ComposeListNotifier extends AsyncNotifier<ComposeListResponse> {
  @override
  Future<ComposeListResponse> build() async {
    final (initialized, _, _, _) = ref.watch(
      serverSessionProvider.select(
        (s) => (
          s.initialized,
          s.activeServerId,
          s.currentEnvName,
          s.clientRevision,
        ),
      ),
    );
    final api = ref.watch(activeApiClientProvider);
    if (!initialized || api == null) {
      return const ComposeListResponse(list: [], containerList: []);
    }
    return api.getComposeList();
  }

  Future<void> refresh() async {
    final api = ref.read(activeApiClientProvider);
    if (api == null) return;
    state = const AsyncLoading();
    state = await AsyncValue.guard(() => api.getComposeList());
  }

  Future<void> ctrl(String apiId, String op) async {
    final api = ref.read(activeApiClientProvider);
    if (api == null) throw const DpanelApiException('未连接服务器');
    await api.ctrlCompose(id: apiId, op: op);
    await refresh();
  }

  Future<void> destroy({
    required String apiId,
    bool deleteImage = false,
    bool deleteVolume = false,
    bool deleteData = false,
    bool deletePath = false,
    List<String> destroyServiceName = const [],
  }) async {
    final api = ref.read(activeApiClientProvider);
    if (api == null) throw const DpanelApiException('未连接服务器');
    await api.destroyCompose(
      id: apiId,
      deleteImage: deleteImage,
      deleteVolume: deleteVolume,
      deleteData: deleteData,
      deletePath: deletePath,
      destroyServiceName: destroyServiceName,
    );
    await refresh();
  }
}

final composeListProvider =
    AsyncNotifierProvider<ComposeListNotifier, ComposeListResponse>(
  ComposeListNotifier.new,
);

final composeDetailProvider = FutureProvider.autoDispose
    .family<ComposeDetailResponse, String>((ref, apiId) async {
  final api = ref.watch(activeApiClientProvider);
  if (api == null) {
    throw const DpanelApiException('请先连接 DPanel 服务器');
  }
  return api.getComposeDetail(id: apiId);
});

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/container_models.dart';
import '../../core/providers/app_providers.dart';

class ContainerListNotifier extends AsyncNotifier<List<DockerContainerItem>> {
  @override
  Future<List<DockerContainerItem>> build() async {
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
    if (!initialized || api == null) return const [];
    return api.getContainerList();
  }

  Future<void> refresh() async {
    final api = ref.read(activeApiClientProvider);
    if (api == null) return;
    state = await AsyncValue.guard(() => api.getContainerList());
  }
}

final containerListProvider =
    AsyncNotifierProvider<ContainerListNotifier, List<DockerContainerItem>>(
  ContainerListNotifier.new,
);

final containerDetailProvider =
    FutureProvider.family<DockerContainerDetail, String>((ref, md5) async {
  ref.watch(
    serverSessionProvider.select(
      (s) => (s.activeServerId, s.currentEnvName, s.clientRevision),
    ),
  );
  final api = ref.watch(activeApiClientProvider);
  if (api == null) {
    throw Exception('未连接到 DPanel 服务器');
  }
  return api.getContainerDetail(md5: md5);
});

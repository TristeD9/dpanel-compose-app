import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/image_models.dart';
import '../../core/providers/app_providers.dart';

class ImageListNotifier extends AsyncNotifier<List<DockerImageItem>> {
  @override
  Future<List<DockerImageItem>> build() async {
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
    return api.getImageList();
  }

  Future<void> refresh() async {
    final api = ref.read(activeApiClientProvider);
    if (api == null) return;
    state = await AsyncValue.guard(() => api.getImageList());
  }
}

final imageListProvider =
    AsyncNotifierProvider<ImageListNotifier, List<DockerImageItem>>(
  ImageListNotifier.new,
);

final imageDetailProvider =
    FutureProvider.family<DockerImageDetail, String>((ref, md5) async {
  ref.watch(
    serverSessionProvider.select(
      (s) => (s.activeServerId, s.currentEnvName, s.clientRevision),
    ),
  );
  final api = ref.watch(activeApiClientProvider);
  if (api == null) {
    throw Exception('未连接到 DPanel 服务器');
  }
  return api.getImageDetail(md5: md5, showLayer: false);
});

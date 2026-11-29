import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/dio_client.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../data/repositories/profile_repository_impl.dart';
import '../../domain/entities/profile.dart';
import '../../domain/repositories/profile_repository.dart';

final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => ProfileRepositoryImpl(ref.watch(dioProvider)),
);

/// The signed-in user from `GET /auth/me`. Dropped when the profile screen
/// closes, so each visit loads the latest. A changed role or name is saved
/// with the session, which also changes the tabs.
final profileProvider = FutureProvider.autoDispose<Profile>(
  (ref) async {
    // Read before the await: the provider may be disposed by then.
    final auth = ref.read(authControllerProvider.notifier);
    final profile = await ref.watch(profileRepositoryProvider).me();
    await auth.applyProfile(
      id: profile.id,
      role: profile.role,
      name: profile.name,
    );
    return profile;
  },
  // Riverpod would otherwise retry a failed load up to 10 times behind the
  // saved details. The screen offers Retry and pull to refresh.
  retry: (_, _) => null,
);

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shows [child] with [container], and disposes the container with the
/// widget tree, as [ProviderScope] does.
///
/// A test that only disposes it with `addTearDown` does so after Flutter has
/// checked for pending timers, so a provider's timer fails the test even
/// though the provider cancels it when disposed.
class DisposingProviderScope extends StatefulWidget {
  const DisposingProviderScope({
    super.key,
    required this.container,
    required this.child,
  });

  final ProviderContainer container;
  final Widget child;

  @override
  State<DisposingProviderScope> createState() => _DisposingProviderScopeState();
}

class _DisposingProviderScopeState extends State<DisposingProviderScope> {
  // Runs after the child's own dispose, which may still use the container.
  @override
  void dispose() {
    widget.container.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => UncontrolledProviderScope(
    container: widget.container,
    child: widget.child,
  );
}

/// A provider `retry` that turns off Riverpod's automatic retry.
///
/// For a load whose screen has its own Try again. While Riverpod retries
/// on its own, the provider stays loading with the old error for up to
/// ~40 seconds, and a manual retry in that time looks the same, so the
/// screen could not show it is reloading.
Duration? noRetry(int retryCount, Object error) => null;

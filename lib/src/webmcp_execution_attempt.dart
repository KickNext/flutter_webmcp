import 'dart:async';

/// An in-flight WebMCP tool execution that can be cancelled via `AbortSignal`.
final class WebMcpExecutionAttempt {
  /// Creates an execution attempt backed by [result] and [cancel].
  WebMcpExecutionAttempt({
    required this.result,
    required FutureOr<void> Function() cancel,
  }) : _cancel = cancel;

  /// Completes with the stringified tool result when execution succeeds.
  final Future<String> result;

  final FutureOr<void> Function() _cancel;
  bool _isCancelled = false;
  Future<void>? _cancellation;

  /// Whether [cancel] has been called on this attempt.
  bool get isCancelled => _isCancelled;

  /// Cancels the in-flight execution by aborting its `AbortSignal`.
  ///
  /// Calling [cancel] more than once returns the same completion future.
  Future<void> cancel() {
    if (_isCancelled) return _cancellation ?? Future<void>.value();
    _isCancelled = true;
    return _cancellation = Future<void>.sync(_cancel);
  }
}

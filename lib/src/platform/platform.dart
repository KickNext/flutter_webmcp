import '../webmcp_discovered_tool.dart';
import '../webmcp_execution_attempt.dart';
import '../webmcp_lifecycle_event.dart';
import '../webmcp_registration_attempt.dart';
import '../webmcp_support.dart';
import '../webmcp_tool.dart';

/// Internal adapter implemented by browser and non-browser runtimes.
abstract interface class WebMcpPlatform {
  /// Current WebMCP support state.
  WebMcpSupport get support;

  /// Whether both lifecycle event handlers are exposed by ModelContext.
  bool get isLifecycleEventsSupported;

  /// Browser lifecycle notifications; listeners own their subscriptions.
  Stream<WebMcpLifecycleEvent> get lifecycleEvents;

  /// Whether `ontoolchange` and EventTarget listeners are exposed.
  bool get isToolChangeSupported;

  /// Notifications emitted when registered tools exposed to this document
  /// change; listeners own their subscriptions.
  Stream<void> get toolChanges;

  /// Whether `document.modelContext.waitForToolsUntil` is exposed.
  bool get isWaitForToolsSupported;

  /// Signals that tool readiness should wait until [future] settles.
  void waitForToolsUntil(Future<Object?> future);

  /// Whether `getTools` and `executeTool` are exposed on `ModelContext`.
  bool get isConsumerSupported;

  /// Discovers tools exposed to this document from same-origin and
  /// [fromOrigins] documents.
  Future<List<WebMcpDiscoveredTool>> getTools({
    required List<String> fromOrigins,
  });

  /// Starts executing a discovered [tool] with [input] and returns a
  /// cancellable attempt handle.
  WebMcpExecutionAttempt startToolExecution(
    WebMcpDiscoveredTool tool, {
    required Map<String, Object?> input,
  });

  /// Starts registering [tool] for the requested origins.
  WebMcpRegistrationAttempt startToolRegistration(
    WebMcpTool tool, {
    required List<String> exposedTo,
  });
}

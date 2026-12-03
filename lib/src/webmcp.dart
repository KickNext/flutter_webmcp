import 'dart:convert';

import 'platform/platform.dart';
import 'platform/platform_stub.dart'
    if (dart.library.js_interop) 'platform/platform_web.dart';
import 'webmcp_discovered_tool.dart';
import 'webmcp_execution_attempt.dart';
import 'webmcp_lifecycle_event.dart';
import 'webmcp_logging.dart';
import 'webmcp_registration.dart';
import 'webmcp_registration_attempt.dart';
import 'webmcp_support.dart';
import 'webmcp_tool.dart';

/// Entry point for WebMCP feature detection, tool registration, and in-page
/// tool discovery and execution.
abstract final class WebMcp {
  static final WebMcpPlatform _platform = createWebMcpPlatform();

  /// Whether the current browser exposes `document.modelContext`.
  static bool get isSupported => support.isSupported;

  /// Detailed feature-detection result for the current page.
  static WebMcpSupport get support => _platform.support;

  /// Whether the browser exposes both ModelContext lifecycle event handlers.
  ///
  /// Older browsers may support registration without these events.
  static bool get isLifecycleEventsSupported =>
      _platform.isLifecycleEventsSupported;

  /// Activation and cancellation notifications for this document's tools.
  ///
  /// Each access creates a broadcast stream bound to the current ModelContext.
  /// Native listeners attach on the first subscription and detach when the last
  /// subscription is cancelled. Events are not buffered without listeners.
  /// Unsupported runtimes return an empty stream.
  ///
  /// Cancel subscriptions when their owner ends. Events contain no invocation
  /// ID; use [WebMcpExecutionContext.isCancelled] inside individual handlers.
  static Stream<WebMcpLifecycleEvent> get lifecycleEvents =>
      _platform.lifecycleEvents;

  /// Whether the browser exposes the `toolchange` event on `ModelContext`.
  static bool get isToolChangeSupported => _platform.isToolChangeSupported;

  /// Notifications emitted when the set of tools exposed to this document
  /// changes.
  ///
  /// Each access creates a broadcast stream bound to the current ModelContext.
  /// Native listeners attach on the first subscription and detach when the last
  /// subscription is cancelled. Unsupported runtimes return an empty stream.
  static Stream<void> get toolChanges => _platform.toolChanges;

  /// Whether the browser exposes `document.modelContext.waitForToolsUntil`.
  static bool get isWaitForToolsSupported => _platform.isWaitForToolsSupported;

  /// Signals that tool consumers should wait until [future] settles before
  /// reading this document's tools.
  ///
  /// Safe no-op on non-browser runtimes or browser builds that do not yet
  /// implement `waitForToolsUntil`. Check [isWaitForToolsSupported] for
  /// explicit detection.
  static void waitForToolsUntil(Future<Object?> future) =>
      _platform.waitForToolsUntil(future);

  /// Whether the browser exposes the in-page consumer API (`getTools` and
  /// `executeTool`) on `document.modelContext`.
  static bool get isConsumerSupported => _platform.isConsumerSupported;

  /// Receives completed tool calls for debugging and observability.
  static set logger(WebMcpLogger? value) => webMcpLogger = value;

  /// The callback that currently receives completed tool calls, if any.
  static WebMcpLogger? get logger => webMcpLogger;

  /// Discovers registered tools exposed to this document from same-origin
  /// documents and any origins listed in [fromOrigins].
  static Future<List<WebMcpDiscoveredTool>> getTools({
    List<String> fromOrigins = const [],
  }) {
    _validateOrigins(fromOrigins, 'fromOrigins');
    return _platform.getTools(fromOrigins: fromOrigins);
  }

  /// Executes a [tool] previously obtained from [getTools] and resolves to its
  /// stringified result.
  static Future<String> executeTool(
    WebMcpDiscoveredTool tool, {
    Map<String, Object?> input = const {},
  }) {
    return startToolExecution(tool, input: input).result;
  }

  /// Starts executing a [tool] previously obtained from [getTools] and returns
  /// a cancellable handle backed by `AbortSignal`.
  static WebMcpExecutionAttempt startToolExecution(
    WebMcpDiscoveredTool tool, {
    Map<String, Object?> input = const {},
  }) {
    _validateJsonMap(input, 'input', 'Tool input');
    return _platform.startToolExecution(tool, input: input);
  }

  /// Registers [tool] until the returned handle is unregistered.
  static Future<WebMcpRegistration> registerTool(
    WebMcpTool tool, {
    List<String> exposedTo = const [],
  }) {
    return startToolRegistration(tool, exposedTo: exposedTo).ready;
  }

  /// Starts registering [tool] and returns a handle that can cancel it.
  static WebMcpRegistrationAttempt startToolRegistration(
    WebMcpTool tool, {
    List<String> exposedTo = const [],
  }) {
    _validate(tool, exposedTo);
    return _platform.startToolRegistration(tool, exposedTo: exposedTo);
  }

  static void _validate(WebMcpTool tool, List<String> exposedTo) {
    if (!RegExp(r'^[A-Za-z0-9_.-]{1,128}$').hasMatch(tool.name)) {
      throw ArgumentError.value(
        tool.name,
        'tool.name',
        'Use 1-128 ASCII letters, digits, underscores, hyphens, or dots.',
      );
    }
    if (tool.description.trim().isEmpty) {
      throw ArgumentError.value(
        tool.description,
        'tool.description',
        'Description must not be empty.',
      );
    }
    _validateOrigins(exposedTo, 'exposedTo');
    _validateJsonMap(tool.inputSchema, 'tool.inputSchema', 'Schema');
    final outputSchema = tool.outputSchema;
    if (outputSchema != null) {
      _validateJsonMap(outputSchema, 'tool.outputSchema', 'Output schema');
    }
  }

  static void _validateOrigins(List<String> origins, String parameterName) {
    for (final origin in origins) {
      final uri = Uri.tryParse(origin);
      if (uri == null || !uri.hasScheme || !uri.hasAuthority) {
        throw ArgumentError.value(
          origin,
          parameterName,
          'Expected an origin URL.',
        );
      }
    }
  }

  static void _validateJsonMap(
    Map<String, Object?> value,
    String parameterName,
    String label,
  ) {
    try {
      jsonEncode(value);
    } catch (error) {
      throw ArgumentError.value(
        value,
        parameterName,
        '$label must contain JSON-serializable values: $error',
      );
    }
  }
}

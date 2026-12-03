@JS()
library;

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import '../webmcp_annotations.dart';
import '../webmcp_discovered_tool.dart';
import '../webmcp_exception.dart';
import '../webmcp_execution_attempt.dart';
import '../webmcp_lifecycle_event.dart';
import '../webmcp_logging.dart';
import '../webmcp_registration.dart';
import '../webmcp_registration_attempt.dart';
import '../webmcp_result.dart';
import '../webmcp_support.dart';
import '../webmcp_tool.dart';
import 'platform.dart';

/// Creates the browser platform adapter.
WebMcpPlatform createWebMcpPlatform() => const _BrowserWebMcpPlatform();

final Expando<JSObject> _discoveredHandles =
    Expando<JSObject>('WebMcpDiscoveredTool');

final class _BrowserWebMcpPlatform implements WebMcpPlatform {
  const _BrowserWebMcpPlatform();

  _ModelContext? get _modelContext => _document.modelContext;

  bool _hasEventTarget(_ModelContext? context) =>
      context != null &&
      context.getProperty<JSAny?>('addEventListener'.toJS).isA<JSFunction>() &&
      context.getProperty<JSAny?>('removeEventListener'.toJS).isA<JSFunction>();

  bool _supportsLifecycleEvents(_ModelContext? context) =>
      support.isSupported &&
      _hasEventTarget(context) &&
      context!.hasProperty('ontoolactivated'.toJS).toDart &&
      context.hasProperty('ontoolcancel'.toJS).toDart;

  bool _supportsToolChange(_ModelContext? context) =>
      support.isSupported &&
      _hasEventTarget(context) &&
      context!.hasProperty('ontoolchange'.toJS).toDart;

  @override
  bool get isLifecycleEventsSupported =>
      _supportsLifecycleEvents(_modelContext);

  @override
  Stream<WebMcpLifecycleEvent> get lifecycleEvents {
    final context = _modelContext;
    if (!_supportsLifecycleEvents(context)) return const Stream.empty();
    final modelContext = context!;
    late final StreamController<WebMcpLifecycleEvent> controller;
    final activated = ((_ToolEvent event) {
      controller.add(WebMcpLifecycleEvent(
        type: WebMcpLifecycleEventType.activated,
        toolName: event.toolName,
      ));
    }).toJS;
    final cancelled = ((_ToolEvent event) {
      controller.add(WebMcpLifecycleEvent(
        type: WebMcpLifecycleEventType.cancelled,
        toolName: event.toolName,
      ));
    }).toJS;
    controller = StreamController<WebMcpLifecycleEvent>.broadcast(
      onListen: () {
        modelContext.addEventListener('toolactivated', activated);
        modelContext.addEventListener('toolcancel', cancelled);
      },
      onCancel: () {
        modelContext.removeEventListener('toolactivated', activated);
        modelContext.removeEventListener('toolcancel', cancelled);
      },
    );
    return controller.stream;
  }

  @override
  bool get isToolChangeSupported => _supportsToolChange(_modelContext);

  @override
  Stream<void> get toolChanges {
    final context = _modelContext;
    if (!_supportsToolChange(context)) return const Stream.empty();
    final modelContext = context!;
    late final StreamController<void> controller;
    final onChange = ((JSObject _) {
      controller.add(null);
    }).toJS;
    controller = StreamController<void>.broadcast(
      onListen: () {
        modelContext.addEventListener('toolchange', onChange);
      },
      onCancel: () {
        modelContext.removeEventListener('toolchange', onChange);
      },
    );
    return controller.stream;
  }

  @override
  bool get isWaitForToolsSupported {
    final context = _modelContext;
    return support.isSupported &&
        context != null &&
        context.getProperty<JSAny?>('waitForToolsUntil'.toJS).isA<JSFunction>();
  }

  @override
  void waitForToolsUntil(Future<Object?> future) {
    final context = _modelContext;
    if (!isWaitForToolsSupported || context == null) return;
    final settled = future
        .then<JSAny?>(
          (_) => null,
          onError: (Object _, StackTrace __) => null,
        )
        .toJS;
    try {
      context.callMethodVarArgs<JSAny?>(
        'waitForToolsUntil'.toJS,
        [settled],
      );
    } catch (error) {
      throw WebMcpException(
        'Could not defer WebMCP tool readiness.',
        error,
      );
    }
  }

  @override
  bool get isConsumerSupported {
    final context = _modelContext;
    return support.isSupported &&
        context != null &&
        context.getProperty<JSAny?>('getTools'.toJS).isA<JSFunction>() &&
        context.getProperty<JSAny?>('executeTool'.toJS).isA<JSFunction>();
  }

  @override
  WebMcpSupport get support {
    if (!_isSecureContext) {
      return const WebMcpSupport(
        WebMcpSupportStatus.insecureContext,
        'WebMCP requires a secure context such as HTTPS or localhost.',
      );
    }
    if (_modelContext == null) {
      return const WebMcpSupport(
        WebMcpSupportStatus.browserApiUnavailable,
        'This browser does not expose document.modelContext.',
      );
    }
    return const WebMcpSupport(
      WebMcpSupportStatus.supported,
      'WebMCP is available.',
    );
  }

  @override
  Future<List<WebMcpDiscoveredTool>> getTools({
    required List<String> fromOrigins,
  }) async {
    final modelContext = _modelContext;
    if (modelContext == null) {
      throw const WebMcpException(
        'This browser does not expose document.modelContext.',
      );
    }
    if (!isConsumerSupported) {
      throw const WebMcpException(
        'This browser does not expose document.modelContext.getTools().',
      );
    }

    try {
      final promise = fromOrigins.isEmpty
          ? modelContext.callMethod<JSPromise<JSArray<JSObject>>>(
              'getTools'.toJS,
            )
          : modelContext.callMethod<JSPromise<JSArray<JSObject>>>(
              'getTools'.toJS,
              <String, Object?>{'fromOrigins': fromOrigins}.jsify() as JSObject,
            );
      final rawTools = (await promise.toDart).toDart;
      final discovered = <WebMcpDiscoveredTool>[];
      for (final item in rawTools) {
        final name = item.getProperty<JSString?>('name'.toJS)?.toDart ?? '';
        final title = item.getProperty<JSString?>('title'.toJS)?.toDart ?? '';
        final description =
            item.getProperty<JSString?>('description'.toJS)?.toDart ?? '';
        final origin = item.getProperty<JSString?>('origin'.toJS)?.toDart ?? '';
        final inputSchema = _optionalStringKeyedMap(
          item.getProperty<JSAny?>('inputSchema'.toJS)?.dartify(),
        );
        final outputSchema = item.hasProperty('outputSchema'.toJS).toDart
            ? _optionalStringKeyedMap(
                item.getProperty<JSAny?>('outputSchema'.toJS)?.dartify(),
              )
            : null;
        // 3 Dec 2026 spec defines `tool.source`; Chrome 158 still exposes
        // `tool.window`.
        final bool hasActiveSource;
        if (item.hasProperty('source'.toJS).toDart) {
          hasActiveSource =
              !item.getProperty<JSAny?>('source'.toJS).isUndefinedOrNull;
        } else if (item.hasProperty('window'.toJS).toDart) {
          hasActiveSource =
              !item.getProperty<JSAny?>('window'.toJS).isUndefinedOrNull;
        } else {
          hasActiveSource = false;
        }
        final annotations = _parseAnnotations(
          item.getProperty<JSAny?>('annotations'.toJS),
        );
        final tool = WebMcpDiscoveredTool(
          name: name,
          title: title,
          description: description,
          inputSchema: inputSchema,
          outputSchema: outputSchema,
          origin: origin,
          hasActiveSource: hasActiveSource,
          annotations: annotations,
        );
        _discoveredHandles[tool] = item;
        discovered.add(tool);
      }
      return List<WebMcpDiscoveredTool>.unmodifiable(discovered);
    } catch (error) {
      if (error is WebMcpException) rethrow;
      throw WebMcpException('Could not read WebMCP tools.', error);
    }
  }

  @override
  WebMcpExecutionAttempt startToolExecution(
    WebMcpDiscoveredTool tool, {
    required Map<String, Object?> input,
  }) {
    final modelContext = _modelContext;
    if (modelContext == null) {
      return WebMcpExecutionAttempt(
        result: Future<String>.error(
          const WebMcpException(
            'This browser does not expose document.modelContext.',
          ),
        ),
        cancel: () {},
      );
    }
    if (!isConsumerSupported) {
      return WebMcpExecutionAttempt(
        result: Future<String>.error(
          const WebMcpException(
            'This browser does not expose document.modelContext.executeTool().',
          ),
        ),
        cancel: () {},
      );
    }
    final jsTool = _discoveredHandles[tool];
    if (jsTool == null) {
      return WebMcpExecutionAttempt(
        result: Future<String>.error(
          WebMcpException(
            'Tool `${tool.name}` was not obtained from WebMcp.getTools().',
          ),
        ),
        cancel: () {},
      );
    }

    final controller = _AbortController();
    return WebMcpExecutionAttempt(
      result: _executeDiscoveredTool(
        modelContext,
        tool.name,
        jsTool,
        input,
        controller,
      ),
      cancel: () => controller.abort(),
    );
  }

  Future<String> _executeDiscoveredTool(
    _ModelContext modelContext,
    String toolName,
    JSObject jsTool,
    Map<String, Object?> input,
    _AbortController controller,
  ) async {
    final jsInput = input.jsify() as JSObject;
    final jsOptions = _ExecuteToolOptions(signal: controller.signal);

    try {
      final raw = await modelContext.callMethodVarArgs<JSPromise<JSAny?>>(
        'executeTool'.toJS,
        [jsTool, jsInput, jsOptions],
      ).toDart;
      if (controller.signal.aborted) {
        throw WebMcpException('Execution of tool `$toolName` was cancelled.');
      }
      if (raw == null || raw.isUndefinedOrNull) return 'null';
      if (raw.isA<JSString>()) return (raw as JSString).toDart;
      return jsonEncode(raw.dartify());
    } catch (error) {
      if (error is WebMcpException) rethrow;
      if (controller.signal.aborted) {
        throw WebMcpException(
          'Execution of tool `$toolName` was cancelled.',
          error,
        );
      }
      throw WebMcpException('Could not execute tool `$toolName`.', error);
    }
  }

  @override
  WebMcpRegistrationAttempt startToolRegistration(
    WebMcpTool tool, {
    required List<String> exposedTo,
  }) {
    final controller = _AbortController();
    return WebMcpRegistrationAttempt(
      ready: _registerTool(tool, exposedTo, controller),
      cancel: () => controller.abort(),
    );
  }

  Future<WebMcpRegistration> _registerTool(
    WebMcpTool tool,
    List<String> exposedTo,
    _AbortController controller,
  ) async {
    final modelContext = _modelContext;
    if (modelContext == null) {
      throw const WebMcpException(
        'This browser does not expose document.modelContext.',
      );
    }

    final annotations = tool.annotations;
    final jsAnnotations = annotations == null ? null : JSObject();
    if (annotations != null) {
      final hints = {
        'readOnlyHint': annotations.readOnly,
        'untrustedContentHint': annotations.untrustedContent,
        'consequentialHint': annotations.consequential,
        'debugging': annotations.debugging,
      };
      for (final entry in hints.entries) {
        final value = entry.value;
        if (value != null) {
          jsAnnotations!.setProperty(entry.key.toJS, value.toJS);
        }
      }
    }

    // Omit unset optional dictionary keys instead of passing JS null so WebIDL
    // object/USVString members validate cleanly per the 3 Dec 2026 spec.
    final jsTool = JSObject()
      ..setProperty('name'.toJS, tool.name.toJS)
      ..setProperty('description'.toJS, tool.description.toJS)
      ..setProperty('inputSchema'.toJS, tool.inputSchema.jsify() as JSObject)
      ..setProperty(
        'execute'.toJS,
        ((JSObject input, [_ExecuteOptions? options]) =>
            _execute(tool, input, options).toJS).toJS,
      );
    final title = tool.title;
    if (title != null) {
      jsTool.setProperty('title'.toJS, title.toJS);
    }
    final outputSchema = tool.outputSchema;
    if (outputSchema != null) {
      jsTool.setProperty('outputSchema'.toJS, outputSchema.jsify() as JSObject);
    }
    if (jsAnnotations != null) {
      jsTool.setProperty('annotations'.toJS, jsAnnotations);
    }

    final options = _RegisterOptions(
      signal: controller.signal,
      exposedTo: exposedTo.map((origin) => origin.toJS).toList().toJS,
    );

    try {
      final result = modelContext.registerTool(jsTool, options);
      if (result.isDefinedAndNotNull && result.isA<JSPromise<JSAny?>>()) {
        await (result as JSPromise<JSAny?>).toDart;
      }
    } catch (error) {
      if (controller.signal.aborted) {
        throw WebMcpException(
          'Registration of tool `${tool.name}` was cancelled.',
          error,
        );
      }
      throw WebMcpException('Could not register tool `${tool.name}`.', error);
    }

    if (controller.signal.aborted) {
      throw WebMcpException(
        'Registration of tool `${tool.name}` was cancelled.',
      );
    }

    return WebMcpRegistration(tool.name, () => controller.abort());
  }

  Future<JSAny?> _execute(
    WebMcpTool tool,
    JSObject input,
    _ExecuteOptions? options,
  ) async {
    final stopwatch = Stopwatch()..start();
    Map<String, Object?> dartInput = const {};
    try {
      dartInput = _stringKeyedMap(input.dartify());
      final result = await tool.execute(
        dartInput,
        WebMcpExecutionContext(
          isCancelled: () => options?.signal?.aborted ?? false,
        ),
      );
      final wireResult = result is WebMcpResult ? result.toJson() : result;
      jsonEncode(wireResult);
      stopwatch.stop();
      emitWebMcpLog(
        WebMcpToolCallEvent(
          toolName: tool.name,
          input: dartInput,
          status: WebMcpToolCallStatus.succeeded,
          duration: stopwatch.elapsed,
          result: wireResult,
        ),
      );
      return wireResult.jsify();
    } catch (error, stackTrace) {
      stopwatch.stop();
      emitWebMcpLog(
        WebMcpToolCallEvent(
          toolName: tool.name,
          input: dartInput,
          status: WebMcpToolCallStatus.failed,
          duration: stopwatch.elapsed,
          error: error,
          stackTrace: stackTrace,
        ),
      );
      final errorResult = switch (error) {
        WebMcpToolException(:final code, :final message, :final details) =>
          WebMcpResult.error(
            code: code,
            message: message,
            details: details,
          ),
        _ => WebMcpResult.error(
            code: 'internal_error',
            message: 'Tool `${tool.name}` failed.',
          ),
      };
      return errorResult.toJson().jsify();
    }
  }
}

Map<String, Object?> _stringKeyedMap(Object? value) {
  if (value is! Map) {
    throw const WebMcpException('Tool input must be a JSON object.');
  }
  return value.map((key, value) => MapEntry(key.toString(), value));
}

Map<String, Object?>? _optionalStringKeyedMap(Object? value) {
  if (value is! Map) return null;
  return value.map((key, value) => MapEntry(key.toString(), value));
}

WebMcpAnnotations? _parseAnnotations(JSAny? raw) {
  if (raw == null || raw.isUndefinedOrNull || !raw.isA<JSObject>()) {
    return null;
  }
  final obj = raw as JSObject;
  bool? readBool(String key) {
    final value = obj.getProperty<JSAny?>(key.toJS);
    if (value != null && value.isA<JSBoolean>()) {
      return (value as JSBoolean).toDart;
    }
    return null;
  }

  return WebMcpAnnotations(
    readOnly: readBool('readOnlyHint'),
    untrustedContent: readBool('untrustedContentHint'),
    consequential: readBool('consequentialHint'),
    debugging: readBool('debugging'),
  );
}

@JS('document')
external _Document get _document;

@JS('isSecureContext')
external bool get _isSecureContext;

extension type _Document._(JSObject _) implements JSObject {
  external _ModelContext? get modelContext;
}

extension type _ModelContext._(JSObject _) implements JSObject {
  external void addEventListener(String type, JSFunction listener);
  external void removeEventListener(String type, JSFunction listener);
  external JSAny? registerTool(
    JSObject tool, [
    _RegisterOptions options,
  ]);
}

extension type _ToolEvent._(JSObject _) implements JSObject {
  external String get toolName;
}

@JS()
@anonymous
extension type _RegisterOptions._(JSObject _) implements JSObject {
  external factory _RegisterOptions({
    required _AbortSignal signal,
    required JSArray<JSString> exposedTo,
  });
}

@JS()
@anonymous
extension type _ExecuteToolOptions._(JSObject _) implements JSObject {
  external factory _ExecuteToolOptions({
    required _AbortSignal signal,
  });
}

@JS()
@anonymous
extension type _ExecuteOptions._(JSObject _) implements JSObject {
  external _AbortSignal? get signal;
}

@JS('AbortController')
extension type _AbortController._(JSObject _) implements JSObject {
  external factory _AbortController();
  external _AbortSignal get signal;
  external void abort();
}

extension type _AbortSignal._(JSObject _) implements JSObject {
  external bool get aborted;
}

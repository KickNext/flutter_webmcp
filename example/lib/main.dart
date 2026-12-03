import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_webmcp/flutter_webmcp.dart';

import 'studio_theme.dart';
import 'url_opener.dart';

void main() => runApp(const WebMcpStudioApp());

const _chromeFlagUrl = 'chrome://flags/#enable-webmcp-testing';
const _pubUrl = 'https://pub.dev/packages/flutter_webmcp';
const _repoUrl = 'https://github.com/KickNext/flutter_webmcp';

enum _InspectorTab { runner, registry, code }

enum _LogKind { activated, cancelled, toolchange, succeeded, failed, scope }

final class _ChecklistItem {
  const _ChecklistItem({
    required this.id,
    required this.title,
    required this.priority,
    this.done = false,
  });

  final int id;
  final String title;
  final String priority;
  final bool done;

  _ChecklistItem copyWith({bool? done}) => _ChecklistItem(
        id: id,
        title: title,
        priority: priority,
        done: done ?? this.done,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'priority': priority,
        'done': done,
      };
}

final class _LogEntry {
  const _LogEntry({
    required this.timestamp,
    required this.kind,
    required this.toolName,
    required this.summary,
    this.payload,
  });

  final String timestamp;
  final _LogKind kind;
  final String toolName;
  final String summary;
  final String? payload;
}

final class _AddItemInput {
  const _AddItemInput({required this.title, required this.priority});

  factory _AddItemInput.fromJson(Map<String, Object?> json) {
    final title = json['title'];
    if (title is! String || title.trim().isEmpty) {
      throw const WebMcpToolException(
        code: 'invalid_title',
        message: 'Field "title" must be a non-empty string.',
      );
    }
    final rawPriority = json['priority'];
    final priority = rawPriority is String &&
            const {'p0', 'p1', 'p2'}.contains(rawPriority.toLowerCase())
        ? rawPriority.toLowerCase()
        : 'p1';
    return _AddItemInput(title: title.trim(), priority: priority);
  }

  final String title;
  final String priority;
}

class WebMcpStudioApp extends StatefulWidget {
  const WebMcpStudioApp({super.key});

  @override
  State<WebMcpStudioApp> createState() => _WebMcpStudioAppState();
}

class _WebMcpStudioAppState extends State<WebMcpStudioApp> {
  bool _isDark = true;

  @override
  Widget build(BuildContext context) {
    final palette = _isDark ? StudioPalette.dark : StudioPalette.light;
    return WidgetsApp(
      title: 'flutter_webmcp — Typed WebMCP tools for Flutter Web',
      color: palette.blue,
      debugShowCheckedModeBanner: false,
      home: _StudioPage(
        palette: palette,
        onToggleTheme: () => setState(() => _isDark = !_isDark),
      ),
      pageRouteBuilder: <T>(RouteSettings settings, WidgetBuilder builder) {
        return PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, _, __) => builder(context),
        );
      },
    );
  }
}

class _StudioPage extends StatefulWidget {
  const _StudioPage({
    required this.palette,
    required this.onToggleTheme,
  });

  final StudioPalette palette;
  final VoidCallback onToggleTheme;

  @override
  State<_StudioPage> createState() => _StudioPageState();
}

class _StudioPageState extends State<_StudioPage> {
  final _inputController = TextEditingController();
  final _inputFocus = FocusNode();
  String _selectedPriority = 'p1';

  final List<_ChecklistItem> _items = [
    const _ChecklistItem(
      id: 1,
      title: 'Align bindings with 3 Dec 2026 WebMCP draft',
      priority: 'p0',
      done: true,
    ),
    const _ChecklistItem(
      id: 2,
      title: 'Verify Permissions-Policy: tools=() rejection',
      priority: 'p1',
    ),
    const _ChecklistItem(
      id: 3,
      title: 'Inspect toolchange, toolactivated, and toolcancel',
      priority: 'p0',
    ),
  ];
  int _nextId = 4;

  bool _scopeEnabled = true;
  final Set<String> _mountedToolNames = {
    'checklist_list',
    'checklist_add',
    'checklist_clear_done',
    'checklist_audit_slow',
  };

  late final List<WebMcpTool> _allTools;
  late final Map<String, WebMcpTool> _toolByName;

  StreamSubscription<WebMcpLifecycleEvent>? _lifecycleSub;
  StreamSubscription<void>? _toolChangeSub;
  bool _hasCompletedInitialBoot = false;
  Object? _scopeError;

  _InspectorTab _tab = _InspectorTab.runner;
  List<WebMcpDiscoveredTool> _discoveredTools = const [];
  bool _loadingTools = false;
  String? _discoveryError;

  bool _slowRunning = false;
  Future<void> Function()? _abortActiveCall;
  String? _copiedBadge;

  final List<_LogEntry> _logs = [];

  @override
  void initState() {
    super.initState();
    _initTools();
    _attachObservability();
    Future<void>.delayed(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      _hasCompletedInitialBoot = true;
      if (WebMcp.isConsumerSupported) {
        unawaited(_refreshDiscoveredTools());
      }
    });
  }

  void _initTools() {
    final listTool = WebMcpTool(
      name: 'checklist_list',
      title: 'Read release checklist',
      description:
          'Returns every visible checklist item, open/done counts, and priorities.',
      annotations: const WebMcpAnnotations(
        readOnly: true,
        consequential: false,
        debugging: false,
      ),
      inputSchema: const {
        'type': 'object',
        'properties': {
          'onlyOpen': {
            'type': 'boolean',
            'description': 'When true, omit completed items.',
          },
        },
      },
      outputSchema: const {
        'type': 'object',
        'properties': {
          'structuredContent': {
            'type': 'object',
            'properties': {
              'total': {'type': 'integer'},
              'open': {'type': 'integer'},
              'done': {'type': 'integer'},
              'items': {'type': 'array'},
            },
            'required': ['total', 'open', 'done', 'items'],
          },
        },
      },
      execute: (input, context) {
        final onlyOpen = input['onlyOpen'] == true;
        final visible = onlyOpen
            ? _items.where((item) => !item.done).toList()
            : List<_ChecklistItem>.of(_items);
        return WebMcpResult.structured({
          'total': _items.length,
          'open': _items.where((item) => !item.done).length,
          'done': _items.where((item) => item.done).length,
          'items': [for (final item in visible) item.toJson()],
        });
      },
    );

    final addTool = WebMcpTypedTool<_AddItemInput>(
      name: 'checklist_add',
      title: 'Add checklist item',
      description:
          'Appends a validated item to the visible release checklist on this page.',
      annotations: const WebMcpAnnotations(
        readOnly: false,
        consequential: false,
        debugging: false,
      ),
      inputSchema: const {
        'type': 'object',
        'properties': {
          'title': {
            'type': 'string',
            'description': 'Short actionable task title.',
          },
          'priority': {
            'type': 'string',
            'enum': ['p0', 'p1', 'p2'],
            'description': 'Task priority tag (defaults to p1).',
          },
        },
        'required': ['title'],
      },
      outputSchema: const {
        'type': 'object',
        'properties': {
          'structuredContent': {
            'type': 'object',
            'properties': {
              'created': {'type': 'object'},
              'total': {'type': 'integer'},
            },
            'required': ['created', 'total'],
          },
        },
      },
      decodeInput: _AddItemInput.fromJson,
      execute: (input, context) {
        if (!mounted || context.isCancelled) {
          throw const WebMcpToolException(
            code: 'cancelled',
            message: 'Checklist page is unavailable or call was cancelled.',
          );
        }
        final created = _ChecklistItem(
          id: _nextId++,
          title: input.title,
          priority: input.priority,
        );
        setState(() => _items.add(created));
        return WebMcpResult.structured({
          'created': created.toJson(),
          'total': _items.length,
        });
      },
    );

    final clearDoneTool = WebMcpTool(
      name: 'checklist_clear_done',
      title: 'Purge completed items',
      description:
          'Permanently removes all completed items from the visible checklist.',
      annotations: const WebMcpAnnotations(
        readOnly: false,
        consequential: true,
        debugging: false,
      ),
      inputSchema: const {'type': 'object', 'properties': <String, Object?>{}},
      outputSchema: const {
        'type': 'object',
        'properties': {
          'structuredContent': {
            'type': 'object',
            'properties': {
              'removed': {'type': 'integer'},
              'remaining': {'type': 'integer'},
            },
            'required': ['removed', 'remaining'],
          },
        },
      },
      execute: (input, context) {
        if (!mounted || context.isCancelled) {
          throw const WebMcpToolException(
            code: 'cancelled',
            message: 'Checklist page is unavailable or call was cancelled.',
          );
        }
        final removed = _items.where((item) => item.done).length;
        setState(() => _items.removeWhere((item) => item.done));
        return WebMcpResult.structured({
          'removed': removed,
          'remaining': _items.length,
        });
      },
    );

    final slowAuditTool = WebMcpTool(
      name: 'checklist_audit_slow',
      title: 'Run cancellable audit (2.5s)',
      description:
          'Debug tool that runs for 2.5 seconds and honors AbortSignal cancellation.',
      annotations: const WebMcpAnnotations(
        readOnly: true,
        consequential: false,
        debugging: true,
      ),
      inputSchema: const {'type': 'object', 'properties': <String, Object?>{}},
      outputSchema: const {
        'type': 'object',
        'properties': {
          'structuredContent': {
            'type': 'object',
            'properties': {
              'status': {'type': 'string'},
              'checkedItems': {'type': 'integer'},
              'openP0': {'type': 'integer'},
            },
            'required': ['status', 'checkedItems', 'openP0'],
          },
        },
      },
      execute: (input, context) async {
        for (var step = 1; step <= 25; step++) {
          if (context.isCancelled || !mounted) {
            throw const WebMcpToolException(
              code: 'cancelled',
              message: 'Audit aborted via AbortSignal before completion.',
            );
          }
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        return WebMcpResult.structured({
          'status': 'healthy',
          'checkedItems': _items.length,
          'openP0': _items
              .where((item) => !item.done && item.priority == 'p0')
              .length,
        });
      },
    );

    _allTools = [listTool, addTool, clearDoneTool, slowAuditTool];
    _toolByName = {for (final tool in _allTools) tool.name: tool};
  }

  void _attachObservability() {
    WebMcp.logger = (event) {
      if (!mounted) return;
      final isOk = event.status == WebMcpToolCallStatus.succeeded;
      final wire = isOk
          ? _compactJson(event.result)
          : _compactJson({'error': event.error?.toString() ?? 'failed'});
      _appendLog(
        _LogEntry(
          timestamp: _nowStamp(),
          kind: isOk ? _LogKind.succeeded : _LogKind.failed,
          toolName: event.toolName,
          summary:
              '${event.status.name} • ${event.duration.inMilliseconds}ms • WebMcp.logger',
          payload: 'in: ${_compactJson(event.input)}\nout: $wire',
        ),
      );
    };

    if (WebMcp.isLifecycleEventsSupported) {
      _lifecycleSub = WebMcp.lifecycleEvents.listen((event) {
        if (!mounted) return;
        final isActivated = event.type == WebMcpLifecycleEventType.activated;
        _appendLog(
          _LogEntry(
            timestamp: _nowStamp(),
            kind: isActivated ? _LogKind.activated : _LogKind.cancelled,
            toolName: event.toolName,
            summary:
                '${isActivated ? 'toolactivated' : 'toolcancel'} • document.modelContext',
          ),
        );
      });
    }

    if (WebMcp.isToolChangeSupported) {
      _toolChangeSub = WebMcp.toolChanges.listen((_) {
        if (!mounted) return;
        if (WebMcp.isConsumerSupported) {
          unawaited(_refreshDiscoveredTools());
        }
        if (_hasCompletedInitialBoot) {
          _appendLog(
            _LogEntry(
              timestamp: _nowStamp(),
              kind: _LogKind.toolchange,
              toolName: 'toolchange',
              summary: 'document.modelContext registry updated',
            ),
          );
        }
      });
    }
  }

  @override
  void dispose() {
    WebMcp.logger = null;
    final sub = _lifecycleSub;
    if (sub != null) unawaited(sub.cancel());
    final changeSub = _toolChangeSub;
    if (changeSub != null) unawaited(changeSub.cancel());
    final abort = _abortActiveCall;
    if (abort != null) unawaited(abort());
    _inputController.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  List<WebMcpTool> get _activeScopedTools => [
        for (final tool in _allTools)
          if (_mountedToolNames.contains(tool.name)) tool,
      ];

  void _appendLog(_LogEntry entry) {
    setState(() {
      _logs.insert(0, entry);
      if (_logs.length > 40) _logs.removeLast();
    });
  }

  Future<void> _refreshDiscoveredTools() async {
    if (!WebMcp.isConsumerSupported) return;
    setState(() {
      _loadingTools = true;
      _discoveryError = null;
    });
    try {
      final tools = await WebMcp.getTools();
      if (!mounted) return;
      setState(() {
        _discoveredTools = tools;
        _loadingTools = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _discoveryError = error.toString();
        _loadingTools = false;
      });
    }
  }

  void _toggleScopeEnabled() {
    setState(() {
      _scopeEnabled = !_scopeEnabled;
      _scopeError = null;
    });
    _appendLog(
      _LogEntry(
        timestamp: _nowStamp(),
        kind: _LogKind.scope,
        toolName: 'WebMcpToolScope',
        summary: _scopeEnabled
            ? 'Scope enabled (${_mountedToolNames.length} tools)'
            : 'Scope disabled (all tools unregistered)',
      ),
    );
    if (!WebMcp.isToolChangeSupported && WebMcp.isConsumerSupported) {
      Future<void>.delayed(
        const Duration(milliseconds: 100),
        () => unawaited(_refreshDiscoveredTools()),
      );
    }
  }

  void _toggleSingleTool(String name) {
    final willMount = !_mountedToolNames.contains(name);
    setState(() {
      if (willMount) {
        _mountedToolNames.add(name);
      } else {
        _mountedToolNames.remove(name);
      }
      _scopeError = null;
    });
    _appendLog(
      _LogEntry(
        timestamp: _nowStamp(),
        kind: _LogKind.scope,
        toolName: name,
        summary: willMount
            ? 'Added to WebMcpToolScope'
            : 'Removed from WebMcpToolScope (unchanged slots stay registered)',
      ),
    );
    if (!WebMcp.isToolChangeSupported && WebMcp.isConsumerSupported) {
      Future<void>.delayed(
        const Duration(milliseconds: 100),
        () => unawaited(_refreshDiscoveredTools()),
      );
    }
  }

  void _addManualItem() {
    final title = _inputController.text.trim();
    if (title.isEmpty) return;
    setState(() {
      _items.add(
        _ChecklistItem(
          id: _nextId++,
          title: title,
          priority: _selectedPriority,
        ),
      );
      _inputController.clear();
    });
  }

  void _toggleItemDone(int id) {
    setState(() {
      for (var i = 0; i < _items.length; i++) {
        if (_items[i].id == id) {
          _items[i] = _items[i].copyWith(done: !_items[i].done);
          break;
        }
      }
    });
  }

  Future<void> _copyText(String key, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copiedBadge = key);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted && _copiedBadge == key) {
        setState(() => _copiedBadge = null);
      }
    });
  }

  Future<void> _runScenario({
    required String toolName,
    required Map<String, Object?> input,
    bool isSlow = false,
  }) async {
    if (isSlow && _slowRunning) return;

    if (WebMcp.isConsumerSupported) {
      await _runViaConsumerApi(
        toolName: toolName,
        input: input,
        isSlow: isSlow,
      );
    } else {
      await _runViaLocalSimulation(
        toolName: toolName,
        input: input,
        isSlow: isSlow,
      );
    }
  }

  Future<void> _runViaConsumerApi({
    required String toolName,
    required Map<String, Object?> input,
    required bool isSlow,
  }) async {
    try {
      final tools = await WebMcp.getTools();
      if (!mounted) return;
      setState(() => _discoveredTools = tools);

      WebMcpDiscoveredTool? target;
      for (final item in tools) {
        if (item.name == toolName) {
          target = item;
          break;
        }
      }
      if (target == null) {
        _appendLog(
          _LogEntry(
            timestamp: _nowStamp(),
            kind: _LogKind.failed,
            toolName: toolName,
            summary: 'Not registered in document.modelContext.getTools()',
          ),
        );
        return;
      }

      final attempt = WebMcp.startToolExecution(target, input: input);
      if (isSlow) {
        setState(() {
          _slowRunning = true;
          _abortActiveCall = attempt.cancel;
        });
      }

      final raw = await attempt.result;
      if (!mounted) return;
      _appendLog(
        _LogEntry(
          timestamp: _nowStamp(),
          kind: _LogKind.succeeded,
          toolName: toolName,
          summary: 'WebMcp.startToolExecution() resolved',
          payload: raw,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      _appendLog(
        _LogEntry(
          timestamp: _nowStamp(),
          kind: _LogKind.failed,
          toolName: toolName,
          summary: 'WebMcp.startToolExecution() rejected',
          payload: error.toString(),
        ),
      );
    } finally {
      if (mounted && isSlow) {
        setState(() {
          _slowRunning = false;
          _abortActiveCall = null;
        });
      }
    }
  }

  Future<void> _runViaLocalSimulation({
    required String toolName,
    required Map<String, Object?> input,
    required bool isSlow,
  }) async {
    if (!_scopeEnabled || !_mountedToolNames.contains(toolName)) {
      _appendLog(
        _LogEntry(
          timestamp: _nowStamp(),
          kind: _LogKind.failed,
          toolName: toolName,
          summary: 'Not mounted in WebMcpToolScope (simulated)',
        ),
      );
      return;
    }
    final tool = _toolByName[toolName];
    if (tool == null) return;

    var cancelled = false;
    final stopwatch = Stopwatch()..start();
    if (isSlow) {
      setState(() {
        _slowRunning = true;
        _abortActiveCall = () async {
          cancelled = true;
          _appendLog(
            _LogEntry(
              timestamp: _nowStamp(),
              kind: _LogKind.cancelled,
              toolName: toolName,
              summary: 'AbortSignal triggered (simulated)',
            ),
          );
        };
      });
    }

    _appendLog(
      _LogEntry(
        timestamp: _nowStamp(),
        kind: _LogKind.activated,
        toolName: toolName,
        summary: 'toolactivated (simulated — open in Chrome for native events)',
      ),
    );

    try {
      final result = await tool.execute(
        input,
        WebMcpExecutionContext(isCancelled: () => cancelled),
      );
      stopwatch.stop();
      if (!mounted) return;
      final wire = result is WebMcpResult ? result.toJson() : result;
      _appendLog(
        _LogEntry(
          timestamp: _nowStamp(),
          kind: _LogKind.succeeded,
          toolName: toolName,
          summary: 'succeeded • ${stopwatch.elapsedMilliseconds}ms (simulated)',
          payload: 'in: ${_compactJson(input)}\nout: ${_compactJson(wire)}',
        ),
      );
    } on WebMcpToolException catch (error) {
      stopwatch.stop();
      if (!mounted) return;
      final wire = WebMcpResult.error(
        code: error.code,
        message: error.message,
        details: error.details,
      ).toJson();
      _appendLog(
        _LogEntry(
          timestamp: _nowStamp(),
          kind: _LogKind.failed,
          toolName: toolName,
          summary:
              'WebMcpToolException (${error.code}) • ${stopwatch.elapsedMilliseconds}ms',
          payload: 'in: ${_compactJson(input)}\nout: ${_compactJson(wire)}',
        ),
      );
    } finally {
      if (mounted && isSlow) {
        setState(() {
          _slowRunning = false;
          _abortActiveCall = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final support = WebMcp.support;
    final nativeEvents = WebMcp.isLifecycleEventsSupported;
    final nativeToolChange = WebMcp.isToolChangeSupported;
    final nativeConsumer = WebMcp.isConsumerSupported;
    final nativeWait = WebMcp.isWaitForToolsSupported;

    return WebMcpToolScope(
      enabled: _scopeEnabled,
      tools: _activeScopedTools,
      onError: (error, _) {
        if (mounted) {
          setState(() => _scopeError = error);
        }
      },
      child: DefaultTextStyle(
        style: p.sans(),
        child: Container(
          color: p.bg,
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 980;
                return SingleChildScrollView(
                  padding: EdgeInsets.symmetric(
                    horizontal: wide ? 28 : 16,
                    vertical: 20,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1240),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildHeader(
                            p: p,
                            support: support,
                            nativeEvents: nativeEvents,
                            nativeToolChange: nativeToolChange,
                            nativeConsumer: nativeConsumer,
                            nativeWait: nativeWait,
                          ),
                          if (!support.isSupported || _scopeError != null) ...[
                            const SizedBox(height: 14),
                            _buildSetupBanner(p, support),
                          ],
                          const SizedBox(height: 18),
                          if (wide)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: 10,
                                  child: _buildLeftWorkspace(p),
                                ),
                                const SizedBox(width: 18),
                                Expanded(
                                  flex: 11,
                                  child: _buildRightInspector(
                                    p,
                                    nativeConsumer,
                                  ),
                                ),
                              ],
                            )
                          else ...[
                            _buildLeftWorkspace(p),
                            const SizedBox(height: 16),
                            _buildRightInspector(p, nativeConsumer),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader({
    required StudioPalette p,
    required WebMcpSupport support,
    required bool nativeEvents,
    required bool nativeToolChange,
    required bool nativeConsumer,
    required bool nativeWait,
  }) {
    return Wrap(
      spacing: 12,
      runSpacing: 10,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'flutter_webmcp',
              style: p.mono(
                size: 18,
                weight: FontWeight.w700,
                color: p.text,
                letterSpacing: -0.3,
              ),
            ),
            StudioBadge(palette: p, label: 'v0.4.0', accent: p.blue),
            StudioBadge(
              palette: p,
              label: support.isSupported
                  ? 'modelContext • LIVE'
                  : 'modelContext • OFF',
              accent: support.isSupported ? p.green : p.amber,
              dotColor: support.isSupported ? p.green : p.amber,
            ),
            if (support.isSupported) ...[
              StudioBadge(
                palette: p,
                label: nativeEvents ? 'lifecycle • ON' : 'lifecycle • OFF',
                accent: nativeEvents ? p.purple : p.muted,
              ),
              StudioBadge(
                palette: p,
                label:
                    nativeToolChange ? 'toolchange • ON' : 'toolchange • OFF',
                accent: nativeToolChange ? p.blue : p.muted,
              ),
              StudioBadge(
                palette: p,
                label: nativeConsumer ? 'consumer • ON' : 'consumer • OFF',
                accent: nativeConsumer ? p.green : p.muted,
              ),
              StudioBadge(
                palette: p,
                label: nativeWait ? 'waitForTools • ON' : 'waitForTools • SHIM',
                accent: nativeWait ? p.green : p.muted,
              ),
            ],
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            StudioButton(
              palette: p,
              label: p.isDark ? 'LIGHT' : 'DARK',
              compact: true,
              onTap: widget.onToggleTheme,
            ),
            StudioButton(
              palette: p,
              label: 'pub.dev ↗',
              compact: true,
              onTap: () => openExternalUrl(_pubUrl),
            ),
            StudioButton(
              palette: p,
              label: 'GitHub ↗',
              compact: true,
              onTap: () => openExternalUrl(_repoUrl),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSetupBanner(StudioPalette p, WebMcpSupport support) {
    final hasError = _scopeError != null;
    final accent = hasError ? p.red : p.amber;
    final message = hasError
        ? 'Registration error: $_scopeError'
        : '${support.message} Running in local Dart simulation mode — open in Chrome with #enable-webmcp-testing to test live WebMcp.getTools(), executeTool(), toolchange, and lifecycleEvents.';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: p.wash(accent, p.isDark ? 0.11 : 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.stroke(accent, 0.4)),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Text(
              message,
              style: p.sans(size: 12.5, color: p.text, height: 1.45),
            ),
          ),
          if (!support.isSupported)
            StudioButton(
              palette: p,
              label: _copiedBadge == 'flag'
                  ? 'Copied flag URL'
                  : 'Copy $_chromeFlagUrl',
              accent: p.amber,
              compact: true,
              onTap: () => _copyText('flag', _chromeFlagUrl),
            ),
        ],
      ),
    );
  }

  Widget _buildLeftWorkspace(StudioPalette p) {
    final openCount = _items.where((i) => !i.done).length;
    final doneCount = _items.length - openCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioPanel(
          palette: p,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'WebMcpToolScope',
                        style: p.mono(
                          size: 13.5,
                          weight: FontWeight.w700,
                          color: p.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Toggle slots to register/unregister tools and emit native toolchange.',
                        style: p.sans(size: 12.5, color: p.muted),
                      ),
                    ],
                  ),
                  StudioButton(
                    palette: p,
                    label: _scopeEnabled ? 'SCOPE: ON' : 'SCOPE: OFF',
                    accent: _scopeEnabled ? p.green : p.red,
                    leadingDot: _scopeEnabled ? p.green : p.red,
                    compact: true,
                    onTap: _toggleScopeEnabled,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final tool in _allTools)
                    StudioButton(
                      palette: p,
                      label: tool.name,
                      compact: true,
                      accent:
                          _scopeEnabled && _mountedToolNames.contains(tool.name)
                              ? _accentForTool(p, tool)
                              : null,
                      leadingDot:
                          _scopeEnabled && _mountedToolNames.contains(tool.name)
                              ? _accentForTool(p, tool)
                              : p.faint,
                      onTap: () => _toggleSingleTool(tool.name),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        StudioPanel(
          palette: p,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Release Checklist (shared UI + agent state)',
                    style: p.sans(
                      size: 14.5,
                      weight: FontWeight.w700,
                      color: p.text,
                    ),
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      StudioBadge(
                        palette: p,
                        label: '$openCount open',
                        accent: p.blue,
                      ),
                      StudioBadge(
                        palette: p,
                        label: '$doneCount done',
                        accent: p.green,
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _buildManualInputBar(p),
              const SizedBox(height: 14),
              if (_items.isEmpty)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: p.surfaceRaised,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.border),
                  ),
                  child: Text(
                    'Checklist is empty. Add an item above or invoke checklist_add.',
                    style: p.mono(size: 12, color: p.muted),
                  ),
                )
              else
                Column(
                  children: [
                    for (var i = 0; i < _items.length; i++) ...[
                      if (i > 0) const SizedBox(height: 8),
                      _buildChecklistRow(p, _items[i]),
                    ],
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildManualInputBar(StudioPalette p) {
    return Row(
      children: [
        Expanded(
          child: GestureDetector(
            onTap: _inputFocus.requestFocus,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: p.inset,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.border),
              ),
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  AnimatedBuilder(
                    animation: _inputController,
                    builder: (context, _) {
                      if (_inputController.text.isNotEmpty) {
                        return const SizedBox.shrink();
                      }
                      return Text(
                        'Add item manually (or run checklist_add on the right)...',
                        style: p.sans(size: 12.5, color: p.faint),
                        overflow: TextOverflow.ellipsis,
                      );
                    },
                  ),
                  EditableText(
                    controller: _inputController,
                    focusNode: _inputFocus,
                    style: p.sans(size: 13, color: p.text),
                    cursorColor: p.blue,
                    backgroundCursorColor: p.border,
                    selectionColor: p.wash(p.blue, 0.35),
                    onSubmitted: (_) => _addManualItem(),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        StudioButton(
          palette: p,
          label: _selectedPriority.toUpperCase(),
          compact: true,
          accent: _priorityColor(p, _selectedPriority),
          onTap: () {
            setState(() {
              _selectedPriority = switch (_selectedPriority) {
                'p0' => 'p1',
                'p1' => 'p2',
                _ => 'p0',
              };
            });
          },
        ),
        const SizedBox(width: 8),
        StudioButton(
          palette: p,
          label: '+ Add',
          filled: true,
          accent: p.blue,
          onTap: _addManualItem,
        ),
      ],
    );
  }

  Widget _buildChecklistRow(StudioPalette p, _ChecklistItem item) {
    final prioColor = _priorityColor(p, item.priority);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => _toggleItemDone(item.id),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: p.surfaceRaised,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: p.border),
          ),
          child: Row(
            children: [
              Container(
                width: 18,
                height: 18,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: item.done ? p.green : const Color(0x00000000),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: item.done ? p.green : p.borderStrong,
                    width: 1.5,
                  ),
                ),
                child: item.done
                    ? Text(
                        '✓',
                        style: p.mono(
                          size: 11,
                          weight: FontWeight.w800,
                          color: p.onAccent,
                          height: 1,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  item.title,
                  style: p
                      .sans(
                        size: 13,
                        color: item.done ? p.muted : p.text,
                      )
                      .copyWith(
                        decoration:
                            item.done ? TextDecoration.lineThrough : null,
                      ),
                ),
              ),
              const SizedBox(width: 8),
              StudioBadge(
                palette: p,
                label: item.priority.toUpperCase(),
                accent: prioColor,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRightInspector(StudioPalette p, bool nativeConsumer) {
    return StudioPanel(
      palette: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 6,
                children: [
                  StudioButton(
                    palette: p,
                    label: 'RUNNER',
                    compact: true,
                    filled: _tab == _InspectorTab.runner,
                    onTap: () => setState(() => _tab = _InspectorTab.runner),
                  ),
                  StudioButton(
                    palette: p,
                    label: 'REGISTRY & SCHEMAS',
                    compact: true,
                    filled: _tab == _InspectorTab.registry,
                    onTap: () {
                      setState(() => _tab = _InspectorTab.registry);
                      if (nativeConsumer) {
                        unawaited(_refreshDiscoveredTools());
                      }
                    },
                  ),
                  StudioButton(
                    palette: p,
                    label: 'CODE',
                    compact: true,
                    filled: _tab == _InspectorTab.code,
                    onTap: () => setState(() => _tab = _InspectorTab.code),
                  ),
                ],
              ),
              StudioBadge(
                palette: p,
                label:
                    nativeConsumer ? 'WebMcp.executeTool()' : 'Simulated Dart',
                accent: nativeConsumer ? p.green : p.amber,
              ),
            ],
          ),
          const SizedBox(height: 16),
          switch (_tab) {
            _InspectorTab.runner => _buildRunnerTab(p, nativeConsumer),
            _InspectorTab.registry => _buildRegistryTab(p, nativeConsumer),
            _InspectorTab.code => _buildCodeTab(p),
          },
        ],
      ),
    );
  }

  Widget _buildRunnerTab(StudioPalette p, bool nativeConsumer) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          nativeConsumer
              ? 'Uses package:flutter_webmcp consumer API directly (WebMcp.getTools() + WebMcp.startToolExecution()) so Chrome fires real toolactivated, toolcancel, and toolchange events.'
              : 'Runs the same Dart WebMcpTool handlers locally. Open in Chrome with #enable-webmcp-testing to execute via WebMcp.executeTool().',
          style: p.sans(size: 12.5, color: p.muted),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            StudioButton(
              palette: p,
              label: 'checklist_list',
              accent: p.blue,
              onTap: () => _runScenario(
                toolName: 'checklist_list',
                input: const {'onlyOpen': false},
              ),
            ),
            StudioButton(
              palette: p,
              label: 'checklist_add (P0)',
              accent: p.green,
              onTap: () => _runScenario(
                toolName: 'checklist_add',
                input: const {
                  'title': 'Verify 0.4.0 spec parity in Chrome',
                  'priority': 'p0',
                },
              ),
            ),
            StudioButton(
              palette: p,
              label: 'checklist_add (invalid)',
              accent: p.amber,
              onTap: () => _runScenario(
                toolName: 'checklist_add',
                input: const {'title': ''},
              ),
            ),
            StudioButton(
              palette: p,
              label: 'checklist_clear_done',
              accent: p.red,
              onTap: () => _runScenario(
                toolName: 'checklist_clear_done',
                input: const {},
              ),
            ),
            StudioButton(
              palette: p,
              label: _slowRunning
                  ? 'checklist_audit_slow (running...)'
                  : 'checklist_audit_slow (2.5s)',
              accent: p.purple,
              enabled: !_slowRunning,
              onTap: () => _runScenario(
                toolName: 'checklist_audit_slow',
                input: const {},
                isSlow: true,
              ),
            ),
            if (_slowRunning)
              StudioButton(
                palette: p,
                label: 'Abort (AbortSignal)',
                accent: p.red,
                filled: true,
                onTap: () {
                  final abort = _abortActiveCall;
                  if (abort != null) unawaited(abort());
                },
              ),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Live Telemetry (${_logs.length})',
              style: p.mono(
                size: 12.5,
                weight: FontWeight.w700,
                color: p.text,
              ),
            ),
            if (_logs.isNotEmpty)
              StudioButton(
                palette: p,
                label: 'Clear',
                compact: true,
                onTap: () => setState(_logs.clear),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (_logs.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: p.surfaceRaised,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.border),
            ),
            child: Text(
              'No tool calls or ModelContext events yet. Trigger any tool above or toggle a WebMcpToolScope slot on the left.',
              style: p.mono(size: 11.5, color: p.muted),
            ),
          )
        else
          Column(
            children: [
              for (var i = 0; i < _logs.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                _buildLogCard(p, _logs[i]),
              ],
            ],
          ),
      ],
    );
  }

  Widget _buildLogCard(StudioPalette p, _LogEntry entry) {
    final accent = switch (entry.kind) {
      _LogKind.activated => p.purple,
      _LogKind.cancelled => p.amber,
      _LogKind.toolchange => p.blue,
      _LogKind.succeeded => p.green,
      _LogKind.failed => p.red,
      _LogKind.scope => p.blue,
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: p.surfaceRaised,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: p.stroke(accent, 0.32)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(entry.timestamp, style: p.mono(size: 11, color: p.faint)),
              StudioBadge(palette: p, label: entry.toolName, accent: accent),
              Text(entry.summary, style: p.mono(size: 11.5, color: p.text)),
            ],
          ),
          if (entry.payload != null) ...[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: p.inset,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                entry.payload!,
                style: p.mono(size: 11, color: p.muted, height: 1.4),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRegistryTab(StudioPalette p, bool nativeConsumer) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                nativeConsumer
                    ? 'Live WebMcp.getTools() (${_discoveredTools.length})'
                    : 'Configured WebMcpTool schemas (${_activeScopedTools.length} mounted)',
                style: p.mono(
                  size: 12.5,
                  weight: FontWeight.w700,
                  color: p.text,
                ),
              ),
            ),
            if (nativeConsumer)
              StudioButton(
                palette: p,
                label: _loadingTools ? 'Refreshing...' : 'Refresh',
                compact: true,
                enabled: !_loadingTools,
                onTap: () => unawaited(_refreshDiscoveredTools()),
              ),
          ],
        ),
        if (_discoveryError != null) ...[
          const SizedBox(height: 8),
          Text(
            _discoveryError!,
            style: p.mono(size: 11.5, color: p.red),
          ),
        ],
        const SizedBox(height: 12),
        if (nativeConsumer) ...[
          if (_discoveredTools.isEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: p.surfaceRaised,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.border),
              ),
              child: Text(
                'WebMcp.getTools() returned 0 tools. Enable WebMcpToolScope or mount a tool on the left.',
                style: p.mono(size: 12, color: p.muted),
              ),
            )
          else
            for (var i = 0; i < _discoveredTools.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              _buildSchemaCard(
                p: p,
                name: _discoveredTools[i].name,
                title: _discoveredTools[i].title,
                description: _discoveredTools[i].description,
                annotations: _annotationsMap(_discoveredTools[i].annotations),
                inputSchema: _discoveredTools[i].inputSchema ?? const {},
                outputSchema: _discoveredTools[i].outputSchema ??
                    _toolByName[_discoveredTools[i].name]?.outputSchema,
                outputSchemaFromBrowser:
                    _discoveredTools[i].outputSchema != null,
                origin: _discoveredTools[i].origin,
                hasActiveSource: _discoveredTools[i].hasActiveSource,
              ),
            ],
        ] else ...[
          for (var i = 0; i < _allTools.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            _buildSchemaCard(
              p: p,
              name: _allTools[i].name,
              title: _allTools[i].title,
              description: _allTools[i].description,
              annotations: _annotationsMap(_allTools[i].annotations),
              inputSchema: _allTools[i].inputSchema,
              outputSchema: _allTools[i].outputSchema,
              outputSchemaFromBrowser: false,
              mountedFlag: _scopeEnabled &&
                  _mountedToolNames.contains(_allTools[i].name),
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildSchemaCard({
    required StudioPalette p,
    required String name,
    required String? title,
    required String description,
    required Map<String, Object?> annotations,
    required Map<String, Object?> inputSchema,
    required Map<String, Object?>? outputSchema,
    required bool outputSchemaFromBrowser,
    String? origin,
    bool? hasActiveSource,
    bool? mountedFlag,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.surfaceRaised,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                name,
                style: p.mono(
                  size: 12.5,
                  weight: FontWeight.w700,
                  color: p.text,
                ),
              ),
              if (title != null && title.isNotEmpty)
                Text('— $title', style: p.sans(size: 12, color: p.muted)),
              if (mountedFlag != null)
                StudioBadge(
                  palette: p,
                  label: mountedFlag ? 'mounted' : 'unmounted',
                  accent: mountedFlag ? p.green : p.faint,
                ),
              if (origin != null && origin.isNotEmpty)
                StudioBadge(palette: p, label: origin, accent: p.blue),
              if (hasActiveSource != null)
                StudioBadge(
                  palette: p,
                  label: hasActiveSource ? 'source: active' : 'source: null',
                  accent: hasActiveSource ? p.green : p.amber,
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(description, style: p.sans(size: 12, color: p.muted)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final entry in annotations.entries)
                StudioBadge(
                  palette: p,
                  label: '${entry.key}: ${entry.value}',
                  accent: entry.value == true
                      ? (entry.key.contains('consequential')
                          ? p.red
                          : entry.key.contains('debugging')
                              ? p.purple
                              : p.blue)
                      : null,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text('inputSchema', style: p.mono(size: 10.5, color: p.faint)),
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: p.inset,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              const JsonEncoder.withIndent('  ').convert(inputSchema),
              style: p.mono(size: 11, color: p.muted, height: 1.35),
            ),
          ),
          if (outputSchema != null) ...[
            const SizedBox(height: 8),
            Text(
              outputSchemaFromBrowser
                  ? 'outputSchema (browser)'
                  : 'outputSchema (registered in Dart)',
              style: p.mono(size: 10.5, color: p.faint),
            ),
            const SizedBox(height: 4),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: p.inset,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                const JsonEncoder.withIndent('  ').convert(outputSchema),
                style: p.mono(size: 11, color: p.muted, height: 1.35),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCodeTab(StudioPalette p) {
    const installCmd = 'flutter pub add flutter_webmcp';
    const snippet =
        '''// 1. Observe lifecycle & toolchange events (3 Dec 2026 spec)
WebMcp.lifecycleEvents.listen((e) => debugPrint('\${e.toolName}: \${e.type.name}'));
WebMcp.toolChanges.listen((_) async => debugPrint('Tools: \${(await WebMcp.getTools()).length}'));

// 2. Declare typed tool with annotations + outputSchema
final clearDone = WebMcpTool(
  name: 'checklist_clear_done',
  description: 'Removes completed items from the visible checklist.',
  outputSchema: const {'type': 'object', 'properties': {'removed': {'type': 'integer'}}},
  annotations: const WebMcpAnnotations(readOnly: false, consequential: true),
  execute: (input, ctx) {
    if (ctx.isCancelled) throw const WebMcpToolException(code: 'cancelled', message: 'Aborted');
    return WebMcpResult.structured({'removed': removeCompleted()});
  },
);

// 3. Scope registration + automatic waitForToolsUntil() readiness
WebMcpToolScope(tools: [clearDone], child: child);

// 4. In-page consumer discovery & cancellable execution
final tools = await WebMcp.getTools();
final attempt = WebMcp.startToolExecution(tools.first, input: const {});
final jsonResult = await attempt.result;''';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: p.inset,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  installCmd,
                  style: p.mono(size: 12, color: p.text),
                ),
              ),
              StudioButton(
                palette: p,
                label: _copiedBadge == 'install' ? 'Copied' : 'Copy',
                compact: true,
                accent: p.blue,
                onTap: () => _copyText('install', installCmd),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: p.inset,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: p.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Dart API (0.4.0)',
                    style: p.mono(size: 11.5, color: p.muted),
                  ),
                  StudioButton(
                    palette: p,
                    label:
                        _copiedBadge == 'snippet' ? 'Copied' : 'Copy snippet',
                    compact: true,
                    onTap: () => _copyText('snippet', snippet),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                snippet,
                style: p.mono(size: 11.5, color: p.text, height: 1.45),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Color _accentForTool(StudioPalette p, WebMcpTool tool) {
    final a = tool.annotations;
    if (a?.consequential == true) return p.red;
    if (a?.debugging == true) return p.purple;
    if (a?.readOnly == true) return p.blue;
    return p.green;
  }

  Color _priorityColor(StudioPalette p, String priority) => switch (priority) {
        'p0' => p.red,
        'p1' => p.amber,
        _ => p.blue,
      };

  Map<String, Object?> _annotationsMap(WebMcpAnnotations? a) {
    if (a == null) return const {};
    return {
      if (a.readOnly != null) 'readOnlyHint': a.readOnly,
      if (a.untrustedContent != null)
        'untrustedContentHint': a.untrustedContent,
      if (a.consequential != null) 'consequentialHint': a.consequential,
      if (a.debugging != null) 'debugging': a.debugging,
    };
  }

  String _nowStamp() {
    final now = DateTime.now();
    final h = now.hour.toString().padLeft(2, '0');
    final m = now.minute.toString().padLeft(2, '0');
    final s = now.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  String _compactJson(Object? value) {
    try {
      return jsonEncode(value);
    } on Object {
      return value.toString();
    }
  }
}

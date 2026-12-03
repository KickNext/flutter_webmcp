## 0.4.0 - 2026-12-04

- Aligned browser bindings and documentation with the WebMCP Draft Community
  Group Report dated 3 December 2026.
- Added `consequential` and `debugging` annotations (`WebMcpAnnotations`),
  preserving explicit false values and omitting null hints.
- Added optional `outputSchema` support on `WebMcpTool` and `WebMcpTypedTool`,
  omitting unset optional dictionary members per WebIDL rules.
- Added typed ModelContext lifecycle events (`WebMcp.lifecycleEvents` /
  `WebMcp.isLifecycleEventsSupported`) and tool registry change notifications
  (`WebMcp.toolChanges` / `WebMcp.isToolChangeSupported`).
- Added `WebMcp.waitForToolsUntil` (`WebMcp.isWaitForToolsSupported`) and
  automatic readiness signaling in `WebMcpToolScope(waitForTools: true)`.
- Added the normative in-page consumer API: `WebMcp.isConsumerSupported`,
  `WebMcp.getTools({fromOrigins})`, `WebMcp.executeTool`,
  `WebMcp.startToolExecution`, `WebMcpDiscoveredTool`, and
  `WebMcpExecutionAttempt` (including a compatibility shim between the
  specification's `Tool.source` and Chrome's `Tool.window`).
- Verified native lifecycle events, consumer API, and HTTP
  `Permissions-Policy: tools=()` enforcement in real Chrome builds.
- Replaced the example app with a zero-dependency pure-`widgets.dart`
  interactive WebMCP Studio and inspector.

## 0.3.0 - 2026-09-04

- Added cancellable registration attempts so Flutter scopes can abort stale
  browser registrations before starting replacements.
- Replaced the asynchronous `WebMcpToolRegistrar` override with the cancellable
  `WebMcpToolRegistrationStarter` contract.
- Reconciled scoped tools independently by name.

## 0.2.1

- Aligned the browser bindings and compatibility tests with the WebMCP Draft
  Community Group Report dated 26 August 2026.
- Expanded browser regression coverage for the current tool definition,
  annotations, registration options, and execution cancellation shape.
- Tolerate experimental browser builds where `registerTool` returns
  synchronously instead of returning the draft's `Promise<void>`.

## 0.2.0

- Added `WebMcpToolScope` for automatic Flutter lifecycle management.
- Added typed inputs with `WebMcpTypedTool<T>`.
- Added `WebMcpResult` helpers for text, structured, raw, and error results.
- Added structured `WebMcpToolException` handling without opaque Dart promise
  failures.
- Added detailed support diagnostics through `WebMcp.support`.
- Added tool-call logging with status, duration, result, and local errors.
- Made execution cancellation data tolerant of browser implementations that do
  not provide an `AbortSignal`.
- Added VM, browser, and Flutter widget regression tests.
- Added strict public API documentation, security guidance, package validation,
  and continuous integration checks for JavaScript and WebAssembly builds.

## 0.1.0

- Initial typed imperative WebMCP API.
- Tool registration and abort-based unregistration.
- Feature detection, JSON Schema input, annotations, and exposed origins.
- Dart VM fallback and tests.

import 'webmcp_annotations.dart';

/// A snapshot of a WebMCP tool discovered through `WebMcp.getTools`.
///
/// Each call to `WebMcp.getTools` produces fresh instances tied to the
/// underlying browser tool registration. Pass an instance obtained from
/// `WebMcp.getTools` directly to `WebMcp.executeTool` or
/// `WebMcp.startToolExecution`.
final class WebMcpDiscoveredTool {
  /// Creates a snapshot of a discovered WebMCP tool.
  WebMcpDiscoveredTool({
    required this.name,
    required this.description,
    required this.origin,
    this.title = '',
    this.inputSchema,
    this.outputSchema,
    this.annotations,
    this.hasActiveSource = true,
  });

  /// Stable identifier registered by the tool owner.
  final String name;

  /// Human-readable label exposed by the tool owner, or an empty string.
  final String title;

  /// Natural-language explanation of when and how the tool should be used.
  final String description;

  /// JSON Schema describing expected arguments, or `null` if omitted.
  final Map<String, Object?>? inputSchema;

  /// JSON Schema describing the structured output, or `null` if omitted.
  final Map<String, Object?>? outputSchema;

  /// Serialized origin of the document that registered this tool.
  final String origin;

  /// Whether the registering document's window is still active.
  final bool hasActiveSource;

  /// Optional safety and behavior hints registered with this tool.
  final WebMcpAnnotations? annotations;
}

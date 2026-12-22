import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:nodeflux/nodeflux.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AnnotationSize {
  small('P', 12),
  medium('M', 16),
  large('G', 24);

  const AnnotationSize(this.label, this.pixels);
  final String label;
  final double pixels;
}

enum AnnotationAnchor { automatic, canvas, block }

class AnnotationContent {
  const AnnotationContent(
    this.text, {
    this.emoji = false,
    this.size = AnnotationSize.medium,
    this.bold = false,
    this.italic = false,
  });
  final String text;
  final bool emoji, bold, italic;
  final AnnotationSize size;

  Map<String, Object?> toJson() => {
    'text': text,
    'emoji': emoji,
    'size': size.name,
    'bold': bold,
    'italic': italic,
  };

  factory AnnotationContent.fromJson(Map raw) {
    final text = raw['text'];
    if (text is! String ||
        text.trim().isEmpty ||
        text.length > 240 ||
        raw['emoji'] is! bool ||
        raw['bold'] is! bool ||
        raw['italic'] is! bool) {
      throw const FormatException('Conteúdo de anotação inválido');
    }
    return AnnotationContent(
      text,
      emoji: raw['emoji'] as bool,
      size: AnnotationSize.values.byName(raw['size'] as String),
      bold: raw['bold'] as bool,
      italic: raw['italic'] as bool,
    );
  }
}

/// [position] is a world point for free annotations, and a node-local
/// displacement for attached annotations. [fallback] is the last world point.
class CanvasAnnotation {
  const CanvasAnnotation({
    required this.id,
    required this.content,
    required this.scope,
    required this.position,
    required this.fallback,
    this.nodeId,
  });
  final String id, scope;
  final String? nodeId;
  final AnnotationContent content;
  final Offset position, fallback;

  Offset world(FlowNode? node) => nodeId == null
      ? position
      : (node == null ? fallback : node.position + position);

  CanvasAnnotation withContent(AnnotationContent value) => CanvasAnnotation(
    id: id,
    content: value,
    scope: scope,
    position: position,
    fallback: fallback,
    nodeId: nodeId,
  );

  CanvasAnnotation at(Offset point, FlowNode? node, String level) =>
      CanvasAnnotation(
        id: id,
        content: content,
        scope: level,
        nodeId: node?.id,
        position: node == null ? point : point - node.position,
        fallback: point,
      );

  Map<String, Object?> toJson() => {
    'id': id,
    'scope': scope,
    'nodeId': nodeId,
    'x': position.dx,
    'y': position.dy,
    'fallbackX': fallback.dx,
    'fallbackY': fallback.dy,
    ...content.toJson(),
  };
  factory CanvasAnnotation.fromJson(Map raw) {
    Offset coord(String x, String y) {
      final v = Offset((raw[x] as num).toDouble(), (raw[y] as num).toDouble());
      if (!v.isFinite) throw const FormatException('Coordenadas inválidas');
      return v;
    }

    final id = raw['id'] as String;
    final scope = raw['scope'] as String;
    if (id.isEmpty || scope.isEmpty) {
      throw const FormatException('Identidade inválida');
    }
    return CanvasAnnotation(
      id: id,
      content: AnnotationContent.fromJson(raw),
      scope: scope,
      nodeId: raw['nodeId'] as String?,
      position: coord('x', 'y'),
      fallback: coord('fallbackX', 'fallbackY'),
    );
  }
}

class AnnotationDrag {
  const AnnotationDrag(this.content, this.anchor, {this.id});
  final AnnotationContent content;
  final AnnotationAnchor anchor;
  final String? id;
}

class AnnotationDocument extends ChangeNotifier {
  final _items = <String, CanvasAnnotation>{};
  Iterable<CanvasAnnotation> get items => _items.values;
  CanvasAnnotation? byId(String id) => _items[id];
  int _serial = 0;
  Iterable<CanvasAnnotation> visible(String scope) =>
      items.where((a) => a.scope == scope);

  CanvasAnnotation place(
    AnnotationDrag data,
    Offset point,
    FlowNode? node,
    String scope,
  ) {
    if (!point.isFinite) throw const FormatException('Ponto inválido');
    if (data.anchor == AnnotationAnchor.block && node == null) {
      throw const FormatException('Solte sobre um bloco');
    }
    final target = data.anchor == AnnotationAnchor.canvas ? null : node;
    var id = data.id;
    if (id == null) {
      do {
        id = 'a${DateTime.now().microsecondsSinceEpoch}-${_serial++}';
      } while (_items.containsKey(id));
    }
    // Anchored markers live in the node's top-right corner at a standard
    // size, never over its text; extra markers line up to the left.
    final slot = target == null
        ? 0
        : _items.values
              .where((a) => a.nodeId == target.id && a.id != id)
              .length;
    final anchored = target == null
        ? null
        : Offset(target.size.width - 26 - slot * 44, 26);
    final item = CanvasAnnotation(
      id: id,
      content: data.content,
      scope: scope,
      position: anchored ?? point,
      fallback: target == null ? point : target.position + anchored!,
      nodeId: target?.id,
    );
    _items[id] = item;
    notifyListeners();
    return item;
  }

  void edit(CanvasAnnotation item) {
    _items[item.id] = item;
    notifyListeners();
  }

  void remove(String id) {
    if (_items.remove(id) != null) notifyListeners();
  }

  void replace(Iterable<CanvasAnnotation> values) {
    _items.clear();
    for (final a in values) {
      _items[a.id] = a;
    }
    notifyListeners();
  }

  List<Map<String, Object?>> toJson() => items.map((a) => a.toJson()).toList();

  static List<CanvasAnnotation> decode(Object? raw) {
    if (raw == null) return [];
    if (raw is! List) throw const FormatException('Anotações inválidas');
    final result = raw.map((v) => CanvasAnnotation.fromJson(v as Map)).toList();
    if (result.map((a) => a.id).toSet().length != result.length) {
      throw const FormatException('IDs de anotação repetidos');
    }
    return result;
  }

  /// Reconcile the last position and scope against the complete serialized
  /// graph. If a node moves to another group with a unique ID, keep its anchor.
  /// Missing nodes retain the last world point and can be restored by Undo.
  void reconcile(Map<String, Object?> graph) {
    final locations = <String, List<(String, Offset)>>{};
    void walk(Map g, List<String> path) {
      final scope = jsonEncode(path);
      for (final raw in g['nodes'] as List) {
        final id = raw['id'] as String;
        final p = Offset(
          (raw['x'] as num).toDouble(),
          (raw['y'] as num).toDouble(),
        );
        (locations[id] ??= []).add((scope, p));
        if (raw['subflow'] is Map) walk(raw['subflow'] as Map, [...path, id]);
      }
    }

    walk(graph, []);
    for (final a in items.toList()) {
      final id = a.nodeId;
      if (id == null) continue;
      final candidates = locations[id] ?? [];
      final same = candidates.where((c) => c.$1 == a.scope).firstOrNull;
      final location =
          same ?? (candidates.length == 1 ? candidates.single : null);
      if (location == null) continue;
      _items[a.id] = CanvasAnnotation(
        id: a.id,
        content: a.content,
        scope: location.$1,
        position: a.position,
        fallback: location.$2 + a.position,
        nodeId: id,
      );
    }
  }
}

/// Integration port: replace this adapter with a remote repository when the
/// student/session ID and synchronization policy become available.
abstract interface class WorkspaceStore {
  Future<Map<String, dynamic>?> read();
  Future<void> write(Map<String, Object?> value);

  /// Remote changes to apply live (the teacher building the map in front
  /// of the student). Local-only stores emit nothing.
  Stream<Map<String, dynamic>> watch();
}

class SharedPreferencesWorkspaceStore implements WorkspaceStore {
  static const key = 'fibo.study_workspace.v1';
  final Future<SharedPreferences> _prefs = SharedPreferences.getInstance();
  @override
  Future<Map<String, dynamic>?> read() async {
    final raw = (await _prefs).getString(key);
    if (raw == null) return null;
    return jsonDecode(raw) as Map<String, dynamic>;
  }

  @override
  Future<void> write(Map<String, Object?> value) async {
    final ok = await (await _prefs).setString(key, jsonEncode(value));
    if (!ok) throw StateError('Não foi possível salvar o mapa localmente.');
  }

  @override
  Stream<Map<String, dynamic>> watch() => const Stream.empty();
}

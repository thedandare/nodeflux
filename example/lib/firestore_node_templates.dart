import 'dart:async';
import 'dart:ui' show Color, Size;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:nodeflux/nodeflux.dart';

/// Mirrors the accepted block types (`NodeTemplate`) into Firestore, one
/// document per template under `node_templates/{type}`. Each write uses
/// merge, so the remote catalogue always reflects the templates the editor
/// is running with; listeners on the collection see changes live.
Future<void> mirrorNodeTemplates(
  List<NodeTemplate> templates, {
  String collection = 'node_templates',
  FirebaseFirestore? firestore,
}) async {
  final db = firestore ?? FirebaseFirestore.instance;
  final batch = db.batch();
  for (final t in templates) {
    batch.set(
      db.collection(collection).doc(t.type),
      {
        'type': t.type,
        'label': t.label,
        'color': t.color.toARGB32(),
        'size': {'width': t.size.width, 'height': t.size.height},
        'data': t.data,
        'ports': [
          for (final p in t.ports)
            {
              'id': p.id,
              'side': p.side.name,
              'type': p.type.name,
              'typeColor': p.type.color.toARGB32(),
            },
        ],
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }
  await batch.commit();
}

/// Removes the `node_templates/{type}` document so it disappears from every
/// listener of the collection.
Future<void> deleteNodeTemplate(
  String type, {
  String collection = 'node_templates',
  FirebaseFirestore? firestore,
}) async {
  final db = firestore ?? FirebaseFirestore.instance;
  await db.collection(collection).doc(type).delete();
}

/// Streams `node_templates` and replaces the entries of [templates] in place
/// (matched by `type`) whenever Firestore changes, so the editor updates live.
StreamSubscription<QuerySnapshot<Map<String, dynamic>>> watchNodeTemplates(
  List<NodeTemplate> templates, {
  String collection = 'node_templates',
  FirebaseFirestore? firestore,
  void Function()? onChanged,
}) {
  final db = firestore ?? FirebaseFirestore.instance;
  return db.collection(collection).snapshots().listen((snap) {
    for (final doc in snap.docs) {
      final d = doc.data();
      final index = templates.indexWhere((t) => t.type == d['type']);
      if (index < 0) continue;
      final size = d['size'] as Map<String, dynamic>?;
      templates[index] = NodeTemplate(
        type: templates[index].type,
        label: d['label'] as String? ?? templates[index].label,
        color: Color(d['color'] as int? ?? templates[index].color.toARGB32()),
        ports: [
          for (final p in (d['ports'] as List? ?? const []).cast<Map>())
            Port(
              id: p['id'] as String,
              side: PortSide.values.byName(p['side'] as String),
              type: PortType(
                p['type'] as String,
                Color(p['typeColor'] as int),
              ),
            ),
        ],
        size: size == null
            ? templates[index].size
            : Size(
                (size['width'] as num).toDouble(),
                (size['height'] as num).toDouble(),
              ),
        data: d['data'],
      );
    }
    onChanged?.call();
  });
}

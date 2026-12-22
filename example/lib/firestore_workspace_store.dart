import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import 'aluno_controller.dart';
import 'annotations.dart';
import 'firebase_options.dart';

/// WorkspaceStore backed by the student's own Firestore document,
/// `usuarios/{AlunoController.userId}`, in the production shape: the map
/// lives nested under the `mapa` field (`mapa.workspace`, with
/// `mapa.origin` as the anti-echo marker and `mapa.updatedAt`), written
/// with merge so other fields of the user document are preserved.
///
/// A teacher (or a model in the loop) writing that field changes the
/// student's map live: snapshots stream in through [watch] and the editor
/// applies them through its restore path. Local SharedPreferences remains
/// the offline copy; remote writes are best-effort.
class FirestoreWorkspaceStore implements WorkspaceStore {
  FirestoreWorkspaceStore(this._doc, this._origin);

  final DocumentReference<Map<String, dynamic>> _doc;
  final String _origin;
  final _local = SharedPreferencesWorkspaceStore();

  static Future<FirestoreWorkspaceStore> connect({
    String collection = 'usuarios',
    String? document,
  }) async {
    await Firebase.initializeApp(options: fiboLumeWebOptions);
    final auth = FirebaseAuth.instance;
    final user = auth.currentUser ?? (await auth.signInAnonymously()).user;
    final origin =
        '${user?.uid ?? 'anon'}-${DateTime.now().microsecondsSinceEpoch}';
    return FirestoreWorkspaceStore(
      FirebaseFirestore.instance
          .collection(collection)
          .doc(document ?? AlunoController.userId),
      origin,
    );
  }

  Map<String, dynamic>? _decode(Map<String, dynamic>? data) {
    final mapa = data?['mapa'];
    // Fallback to the flat POC shape (`workspace` at the document root).
    final workspace = mapa is Map ? mapa['workspace'] : data?['workspace'];
    if (workspace is! Map) return null;
    return jsonDecode(jsonEncode(workspace)) as Map<String, dynamic>;
  }

  Object? _originOf(Map<String, dynamic>? data) {
    final mapa = data?['mapa'];
    return mapa is Map ? mapa['origin'] : data?['origin'];
  }

  @override
  Future<Map<String, dynamic>?> read() async {
    try {
      final remote = _decode((await _doc.get()).data());
      if (remote != null) return remote;
    } catch (_) {
      // Offline or rules: fall through to the local copy.
    }
    return _local.read();
  }

  @override
  Stream<Map<String, dynamic>> watch() => _doc
      .snapshots()
      .where((snap) => _originOf(snap.data()) != _origin)
      .map((snap) => _decode(snap.data()))
      .where((workspace) => workspace != null)
      .cast<Map<String, dynamic>>();

  @override
  Future<void> write(Map<String, Object?> value) async {
    await _local.write(value);
    try {
      await _doc.set(
        {
          'mapa': {
            'workspace': value,
            'origin': _origin,
            'updatedAt': FieldValue.serverTimestamp(),
          },
        },
        SetOptions(merge: true),
      );
    } catch (_) {
      // Rules or offline: the local copy above is the student's record
      // until the remote write lands.
    }
  }
}

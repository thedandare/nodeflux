import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:nodeflux/nodeflux.dart';

import 'firestore_node_templates.dart';

class TemplatesPage extends StatefulWidget {
  const TemplatesPage({super.key, required this.templates});
  final List<NodeTemplate> templates;

  @override
  State<TemplatesPage> createState() => _TemplatesPageState();
}

class _TemplatesPageState extends State<TemplatesPage> {
  NodeTemplate? current;
  bool creating = false;
  final type = TextEditingController();
  final label = TextEditingController();
  final color = TextEditingController();
  final data = TextEditingController();

  @override
  void initState() {
    super.initState();
    final first = widget.templates.isEmpty ? null : widget.templates.first;
    if (first != null) {
      current = first;
      load(first);
    } else {
      clear();
    }
  }

  void load(NodeTemplate t) {
    creating = false;
    type.text = t.type;
    label.text = t.label;
    color.text = t.color.toARGB32().toRadixString(16).padLeft(8, '0');
    data.text = t.data == null
        ? ''
        : const JsonEncoder.withIndent('  ').convert(t.data);
  }

  void clear() {
    type.clear();
    label.clear();
    color.text = 'FF3B5BDB';
    data.clear();
  }

  void _select(NodeTemplate t) => setState(() {
    current = t;
    load(t);
  });

  void _new() => setState(() {
    current = null;
    creating = true;
    clear();
  });

  void _save() {
    final messenger = ScaffoldMessenger.of(context);
    void fail(String m) =>
        messenger.showSnackBar(SnackBar(content: Text(m)));

    final typeName = type.text.trim();
    if (typeName.isEmpty) return fail('Type is required');
    if (creating && widget.templates.any((t) => t.type == typeName)) {
      return fail('Type already exists');
    }
    final hex = color.text.trim().replaceFirst('#', '');
    final argb = int.tryParse(hex.length == 6 ? 'FF$hex' : hex, radix: 16);
    if (argb == null) return fail('Color must be a hex value');
    Object? parsed;
    if (data.text.trim().isNotEmpty) {
      try {
        parsed = jsonDecode(data.text);
      } catch (_) {
        return fail('Default data is not valid JSON');
      }
    }
    final name = label.text.trim();
    final template = NodeTemplate(
      type: typeName,
      label: name.isEmpty ? typeName : name,
      color: Color(argb),
      ports: current?.ports ?? const [],
      size: current?.size ?? FlowNode.defaultSize,
      data: parsed,
    );
    setState(() {
      if (creating) {
        widget.templates.add(template);
      } else {
        widget.templates[widget.templates.indexOf(current!)] = template;
      }
      current = template;
      load(template);
    });
    unawaited(mirrorNodeTemplates(widget.templates));
    messenger.showSnackBar(
      SnackBar(content: Text('Template "$typeName" saved')),
    );
  }

  void _delete() {
    final t = current;
    if (t == null || creating) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      widget.templates.remove(t);
      if (widget.templates.isEmpty) {
        current = null;
        clear();
      } else {
        current = widget.templates.first;
        load(current!);
      }
    });
    unawaited(deleteNodeTemplate(t.type));
    messenger.showSnackBar(
      SnackBar(content: Text('Template "${t.type}" removed')),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Edit templates'),
      actions: [
        IconButton(
          key: const Key('template-new'),
          tooltip: 'New template',
          onPressed: _new,
          icon: const Icon(Icons.add),
        ),
        IconButton(
          key: const Key('template-delete'),
          tooltip: 'Delete template',
          onPressed: current == null || creating ? null : _delete,
          icon: const Icon(Icons.delete_outline),
        ),
        FilledButton(
          key: const Key('template-save'),
          onPressed: _save,
          child: const Text('Save'),
        ),
        const SizedBox(width: 12),
      ],
    ),
    body: Center(
      child: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButton<NodeTemplate>(
              key: const Key('template-select'),
              isExpanded: true,
              hint: const Text('New template'),
              value: current,
              items: [
                for (final t in widget.templates)
                  DropdownMenuItem(value: t, child: Text(t.type)),
              ],
              onChanged: (t) {
                if (t != null) _select(t);
              },
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('template-type'),
              controller: type,
              enabled: creating,
              decoration: const InputDecoration(
                labelText: 'Type (unique id)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('template-label'),
              controller: label,
              decoration: const InputDecoration(
                labelText: 'Label',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('template-color'),
              controller: color,
              decoration: const InputDecoration(
                labelText: 'Color (ARGB hex, e.g. FF3B5BDB)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('template-data'),
              controller: data,
              maxLines: 8,
              decoration: const InputDecoration(
                labelText: 'Default data (JSON)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

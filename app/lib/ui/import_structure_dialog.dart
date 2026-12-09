import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../model/course_structure.dart';
import '../state/app_state.dart';
import 'onote_dialog.dart';

/// Build a project's notebooks and pages from an outline, before the sessions
/// start: copy the prompt into any AI, paste its answer here, and every
/// notebook and page is made at once.
Future<void> showImportStructureDialog(
    BuildContext context, AppState app) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final outline = await showOnoteDialog<List<OutlineNotebook>>(
    context: context,
    builder: (_) => const ImportStructureDialog(),
  );
  if (outline == null || outline.isEmpty) return;
  final made = await app.importStructure(outline);
  messenger?.showSnackBar(SnackBar(
      content: Text(made.notebooks == 0 && made.pages == 0
          ? 'Everything in that outline is already here.'
          : 'Created ${_count(made.notebooks, 'notebook')} and '
              '${_count(made.pages, 'page')}.')));
}

String _count(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';

class ImportStructureDialog extends StatefulWidget {
  const ImportStructureDialog({super.key});

  @override
  State<ImportStructureDialog> createState() => _ImportStructureDialogState();
}

class _ImportStructureDialogState extends State<ImportStructureDialog> {
  final _text = TextEditingController();
  List<OutlineNotebook> _parsed = const [];
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _text.addListener(() {
      final next = parseCourseStructure(_text.text);
      setState(() => _parsed = next);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _copyPrompt() async {
    await Clipboard.setData(const ClipboardData(text: courseStructurePrompt));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pages = _parsed.fold<int>(0, (n, o) => n + o.pages.length);
    final summary = _parsed.isEmpty
        ? 'Nothing recognised yet.'
        : '${_count(_parsed.length, 'notebook')}, ${_count(pages, 'page')}';
    return AlertDialog(
      title: const Text('Import structure'),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Set up this project\'s notebooks and pages in one go. Copy the '
              'prompt, fill in your course details in any AI, then paste its '
              'answer below.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: Icon(_copied ? Icons.check : Icons.copy_outlined, size: 16),
              label: Text(_copied ? 'Prompt copied' : 'Copy prompt'),
              onPressed: _copyPrompt,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _text,
              minLines: 8,
              maxLines: 14,
              style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: '# Week 1\n- Day 1\n- Day 2\n\n# Week 2\n- Day 3',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '$summary  ·  A notebook that already exists gets only the pages '
              'it does not have.',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed:
              _parsed.isEmpty ? null : () => Navigator.of(context).pop(_parsed),
          child: const Text('Create'),
        ),
      ],
    );
  }
}

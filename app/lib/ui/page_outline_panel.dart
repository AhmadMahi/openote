/// The contents of one paged page, down the right-hand edge, and the dialog
/// that lays a page out from an outline. Experimental: shown only when
/// Settings > Experimental > Page sections is on. See `model/page_outline.dart`.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../model/models.dart';
import '../model/page_outline.dart';
import '../state/app_state.dart';
import '../theme/onote_theme.dart';
import 'onote_dialog.dart';

String _count(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';

/// Copy the prompt, paste the AI's outline, and lay the open page out from it.
Future<void> showPageOutlineDialog(BuildContext context, AppState app) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final outline = await showOnoteDialog<List<PageOutlineSection>>(
    context: context,
    builder: (_) => PageOutlineDialog(
      paged: app.pageProps.isPaged,
      hasContent: app.blocks.any((b) =>
          b.type != BlockType.text ||
          ((b.content['text'] as String?) ?? '').trim().isNotEmpty),
    ),
  );
  if (outline == null || outline.isEmpty) return;
  final made = app.importPageOutline(outline);
  if (made.sections == 0) return;
  messenger?.showSnackBar(SnackBar(
      content: Text('Added ${_count(made.sections, 'section')} and '
          '${_count(made.subsections, 'subsection')} over '
          '${_count(made.sheets, 'page')}.')));
}

class PageOutlineDialog extends StatefulWidget {
  const PageOutlineDialog(
      {super.key, required this.paged, required this.hasContent});

  /// Whether the page is already in pages. If not, importing switches it.
  final bool paged;

  /// Whether the page already has writing, so the outline starts after it.
  final bool hasContent;

  @override
  State<PageOutlineDialog> createState() => _PageOutlineDialogState();
}

class _PageOutlineDialogState extends State<PageOutlineDialog> {
  final _text = TextEditingController();
  List<PageOutlineSection> _parsed = const [];
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _text.addListener(() {
      final next = parsePageOutline(_text.text);
      setState(() => _parsed = next);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _copyPrompt() async {
    await Clipboard.setData(const ClipboardData(text: pageOutlinePrompt));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final plan =
        planPageOutline(_parsed, startSheet: 0, sheetHeight: 1000, firstTop: 0);
    final sections = plan.headings.where((h) => h.level == 1).length;
    final summary = _parsed.isEmpty
        ? 'Nothing recognised yet.'
        : '${_count(sections, 'section')}, '
            '${_count(plan.headings.length - sections, 'subsection')}, '
            '${_count(plan.sheets, 'page')}';
    final notes = [
      if (!widget.paged)
        'This page will switch to pages (your default size, or A4).',
      if (widget.hasContent)
        'The outline starts on a new page after what is already here.',
      'Blank pages a section does not use are removed once the next section '
          'has about a page of writing. Ctrl+Z brings them back.',
    ];
    return AlertDialog(
      title: const Text('Lay out this page from an outline'),
      content: SizedBox(
        width: 540,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Copy the prompt, add your topic in any AI, then paste its answer '
              'below. Each section starts on a new page with its subsections '
              'spread over the pages planned for it.',
              style: TextStyle(fontSize: 13, height: 1.35),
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
                hintText: '# What RAG is | 2 pages\n'
                    '## Why models need context\n'
                    '## The pipeline at a glance\n\n'
                    '# Ingestion | 3 pages\n'
                    '## Loading\n## Chunking\n## Embeddings',
              ),
            ),
            const SizedBox(height: 8),
            Text(summary,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant)),
            const SizedBox(height: 4),
            for (final n in notes)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(n,
                    style: TextStyle(
                        fontSize: 12,
                        height: 1.3,
                        color: scheme.onSurfaceVariant)),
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
          child: const Text('Lay out'),
        ),
      ],
    );
  }
}

/// The page's sections and subsections, read off the page, with the one you
/// are in marked. Click one to go there.
class PageOutlinePanel extends StatelessWidget {
  const PageOutlinePanel({super.key, required this.app, required this.dark});

  final AppState app;
  final bool dark;

  static const double width = 248;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final entries = app.outlineHeadings();
    // You are "in" the last heading at or above a line a little below the top
    // of the view, so a heading just scrolled under the edge still counts.
    final at = app.canvas.topPageY + 120;
    var current = -1;
    for (var i = 0; i < entries.length; i++) {
      if (entries[i].y <= at) current = i;
    }
    final muted = dark ? OnoteColors.moon300 : OnoteColors.graphite400;
    return Listener(
      // The panel's clicks are not the canvas's: no stroke starts under it.
      onPointerDown: (e) => app.claimedPointers.add(e.pointer),
      child: MouseRegion(
        cursor: SystemMouseCursors.basic,
        child: Container(
          width: width,
          decoration: BoxDecoration(
            color: (dark ? OnoteColors.night0 : OnoteColors.paper0)
                .withValues(alpha: .94),
            border: Border(
                left: BorderSide(
                    color: dark ? OnoteColors.night300 : OnoteColors.paper300)),
          ),
          child: Column(children: [
            // Clears the canvas controls that float over this corner.
            const SizedBox(height: 48),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 6, 6),
              child: Row(children: [
                const Expanded(
                  child: Text('Contents',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 16),
                  tooltip: 'Close the contents',
                  visualDensity: VisualDensity.compact,
                  onPressed: app.toggleOutlinePanel,
                ),
              ]),
            ),
            const Divider(height: 1),
            Expanded(
              child: entries.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      child: Text(
                        'No sections on this page yet.\n\nCopy the prompt, '
                        'ask any AI for an outline of your topic, and paste '
                        'it in: the page is laid out in numbered sections '
                        'with the pages planned for each.',
                        style:
                            TextStyle(fontSize: 12, height: 1.4, color: muted),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                      itemCount: entries.length,
                      itemBuilder: (context, i) {
                        final e = entries[i];
                        final on = i == current;
                        final sub = e.level == 2;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Material(
                            color: on
                                ? scheme.primary.withValues(alpha: .12)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(6),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: () => app.goToOutlineHeading(e.id),
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                    sub ? 22 : 8, sub ? 5 : 7, 8, sub ? 5 : 7),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        e.title.isEmpty ? 'Untitled' : e.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: sub ? 12.5 : 13,
                                          height: 1.3,
                                          fontWeight: sub
                                              ? FontWeight.w400
                                              : FontWeight.w600,
                                          color: on
                                              ? scheme.primary
                                              : (sub ? muted : null),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Tooltip(
                                      message: 'Page ${e.sheet + 1}',
                                      child: Text('${e.sheet + 1}',
                                          style: TextStyle(
                                              fontSize: 11, color: muted)),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: SizedBox(
                width: double.infinity,
                child: TextButton.icon(
                  icon: const Icon(Icons.playlist_add, size: 18),
                  label: Text(entries.isEmpty
                      ? 'Import an outline'
                      : 'Add sections from an outline'),
                  onPressed: () => showPageOutlineDialog(context, app),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

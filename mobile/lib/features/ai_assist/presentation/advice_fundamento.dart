import 'dart:async';

import 'package:control_contable/api/generated/models/activity_link.dart';
import 'package:control_contable/api/generated/models/legal_citation.dart';
import 'package:control_contable/api/generated/models/legal_document_code.dart';
import 'package:control_contable/core/links/url_opener.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The "Fundamento" of a grounded advice answer (LG-3.4, ADR-0017): each
/// verified citation the server rendered from its corpus, with its document
/// and reference, a collapsed verbatim excerpt, a link to the official
/// source, and the legal-version stamp.
///
/// It shows only what the server sends; callers keep the plain
/// `legal_basis` line when there are no citations (flag OFF or an older
/// server).
class AdviceFundamento extends StatelessWidget {
  /// The section of [citations] (at least one), stamped with
  /// [corpusVersion] when the server sends it.
  const new({required this.citations, this.corpusVersion, super.key});

  /// The verified citations, in the server's order.
  final List<LegalCitation> citations;

  /// The immutable corpus version (`2027.0`), or `null` when none is sent.
  final String? corpusVersion;

  /// A corpus version that starts with its fiscal year (`2027.0`).
  static final RegExp _yearVersion = RegExp(r'^(\d{4})\.');

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final muted = text.bodyMedium?.copyWith(color: context.tokens.colors.muted);
    final stamp = _stamp(l10n);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.xs,
      children: [
        Semantics(
          header: true,
          child: Text(l10n.adviceFundamentoTitle, style: text.titleSmall),
        ),
        for (final citation in citations)
          _CitationEntry(key: ValueKey(citation.id), citation: citation),
        if (stamp != null) Text(stamp, style: muted),
      ],
    );
  }

  String? _stamp(AppLocalizations l10n) {
    final version = corpusVersion;
    if (version == null || version.isEmpty) return null;
    final year = _yearVersion.firstMatch(version)?.group(1);
    return year == null
        ? l10n.adviceCorpusVersion(version)
        : l10n.adviceCorpusStamp(year, version);
  }
}

/// One citation: "LISR · Artículo 27, fracción I", the excerpt behind a
/// toggle that announces its expanded state, and the official link.
class _CitationEntry extends ConsumerStatefulWidget {
  const new({required this.citation, super.key});

  final LegalCitation citation;

  @override
  ConsumerState<_CitationEntry> createState() => _CitationEntryState();
}

class _CitationEntryState extends ConsumerState<_CitationEntry> {
  bool _isOpen = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final muted = text.bodyMedium?.copyWith(color: context.tokens.colors.muted);
    final citation = widget.citation;
    final document = _documentLabel(l10n, citation.document);
    final published = DateTime.tryParse(citation.publishedOn);
    final buttonStyle = TextButton.styleFrom(
      minimumSize: const Size.square(AppSizes.cobaltoMinTarget),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          document == null
              ? citation.reference
              : l10n.adviceCitationTitle(document, citation.reference),
          style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          // One node: the button announces its own expanded state.
          child: MergeSemantics(
            child: Semantics(
              expanded: _isOpen,
              child: TextButton.icon(
                style: buttonStyle,
                icon: Icon(_isOpen ? Icons.expand_less : Icons.expand_more),
                label: Text(
                  _isOpen
                      ? l10n.adviceCitationHideText
                      : l10n.adviceCitationShowText,
                ),
                onPressed: () => setState(() => _isOpen = !_isOpen),
              ),
            ),
          ),
        ),
        if (_isOpen) ...[
          Text(citation.excerpt, style: text.bodyMedium),
          if (published != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xxs),
              child: Text(
                l10n.adviceCitationPublished(published),
                style: muted,
              ),
            ),
        ],
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            style: buttonStyle,
            icon: const Icon(Icons.open_in_new),
            label: Text(l10n.adviceCitationOfficialSource),
            onPressed: () => unawaited(_openSource(citation)),
          ),
        ),
      ],
    );
  }

  /// Opens the official source in the in-app browser view; a snack bar
  /// says so when it cannot be opened.
  Future<void> _openSource(LegalCitation citation) async {
    final failed = AppLocalizations.of(context).adviceCitationOpenFailed;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final url = Uri.tryParse(citation.officialUrl);
    // The contract pins official_url to https; anything else never opens.
    final opened =
        url != null &&
        url.scheme == 'https' &&
        await ref.read(urlOpenerProvider)(url);
    if (!opened) messenger?.showSnackBar(SnackBar(content: Text(failed)));
  }

  /// The document's label: the annexes read `RMF Anexo N` and every other
  /// known code shows as sent (`LISR`, `LIVA`, `CFF`); `null` when the
  /// generated enum has no wire value for it (a code this build does not know).
  static String? _documentLabel(
    AppLocalizations l10n,
    LegalDocumentCode code,
  ) => switch (code) {
    LegalDocumentCode.rmfAnexo3 => l10n.adviceCitationAnnex('3'),
    LegalDocumentCode.rmfAnexo7 => l10n.adviceCitationAnnex('7'),
    _ => code.json,
  };
}

/// One short line on whether the expense relates to the taxpayer's
/// activity (LG-3.4). Built only through [maybe], so `not_evaluated`, an
/// absent link and an unknown value show nothing.
class AdviceActivityLine extends StatelessWidget {
  const new _(this.link);

  /// The line for [link], or `null` when there is nothing to say.
  static AdviceActivityLine? maybe(ActivityLink? link) => switch (link) {
    ActivityLink.related ||
    ActivityLink.unrelated ||
    ActivityLink.unclear => AdviceActivityLine._(link!),
    _ => null,
  };

  /// The server's activity link.
  final ActivityLink link;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Text(switch (link) {
      ActivityLink.related => l10n.adviceActivityRelated,
      ActivityLink.unrelated => l10n.adviceActivityUnrelated,
      _ => l10n.adviceActivityUnclear,
    }, style: Theme.of(context).textTheme.bodyMedium);
  }
}

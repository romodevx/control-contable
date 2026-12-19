import 'package:control_contable/core/links/url_opener.dart';
import 'package:control_contable/features/auth/application/legal_documents.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Opens the current privacy notice from an AI consent prompt.
Future<void> openAiPrivacyNotice(BuildContext context, WidgetRef ref) async {
  final documentsFuture = ref.read(legalDocumentsProvider.future);
  final openUrl = ref.read(urlOpenerProvider);
  final documents = await documentsFuture;
  if (!context.mounted) return;
  final url = Uri.tryParse(documents.privacyNotice.url);
  if (url != null) await openUrl(url);
}

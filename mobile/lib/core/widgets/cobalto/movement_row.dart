import 'package:control_contable/core/forms/money.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/text_weight.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

/// Which way a movement moves money.
enum MovementKind {
  /// Money in: `+`, the income color, an arrow in.
  income,

  /// Money out: `−`, the expense color, an arrow out.
  expense,
}

/// Opacity of the kind's color behind its icon (the artboard's pale tile).
/// Derived from the token until the direction defines tint tokens.
const double _tileTintOpacity = 0.12;

/// Icon tile side (Movimientos artboard).
const double _tileSize = 36;

/// Icon size inside the tile.
const double _iconSize = 18;

/// Receipt clip icon size.
const double _clipSize = 14;

/// From this system text scale on, the amount moves under the words.
const double _stackedTextScale = 1.5;

/// Row height in the artboard; also above the 44 px target.
const double _minHeight = 62;

/// One income or expense in a Cobalto list (PLAN-redesign-cobalto RD-1.3):
/// a kind icon, the [title] and [subtitle], and the signed amount.
///
/// The kind is never told by color alone: the amount carries its sign
/// (`+$18,000.00`, `−$1,450.00`), the icon points in or out, and screen
/// readers hear the kind, the sign and the amount as words. [amountCents]
/// is the server's figure, shown as is through [formatPesos]: nothing is
/// computed. The whole row is one target that opens the record.
class CobaltoMovementRow extends StatelessWidget {
  /// A row for one movement.
  const new({
    required this.kind,
    required this.title,
    required this.amountCents,
    required this.onOpen,
    this.subtitle,
    this.hasReceipt = false,
    this.deleteLabel,
    this.onDelete,
    super.key,
  }) : assert(amountCents >= 0, 'the kind carries the sign'),
       assert(
         (deleteLabel == null) == (onDelete == null),
         'a delete needs its spoken name',
       );

  /// Income or expense.
  final MovementKind kind;

  /// What it was ("Honorarios diseño web").
  final String title;

  /// Who paid, or the category ("Grupo Altavista").
  final String? subtitle;

  /// The server figure the list shows (a record's document total,
  /// `total_cents`), in centavos, unsigned.
  final int amountCents;

  /// Whether a receipt (CFDI, photo) is attached.
  final bool hasReceipt;

  /// Opens the record.
  final VoidCallback onOpen;

  /// The delete's name for screen readers ("Eliminar gasto: Gasolina");
  /// set with [onDelete].
  final String? deleteLabel;

  /// Deletes the record, when it can be deleted from where the row is
  /// (offered to screen readers as a named action; a swipe is the
  /// caller's).
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final isIncome = kind == MovementKind.income;
    final color = isIncome ? tokens.colors.income : tokens.colors.expense;
    final amount = '${isIncome ? '+' : '−'}${formatPesos(amountCents)}';
    final subtitle = this.subtitle;
    final strong = theme.textTheme.bodyMedium?.weighted(
      FontWeight.w600,
      tokens.typography,
    );
    final amountText = Text(amount, style: strong?.copyWith(color: color));
    // With large text the words would break mid-word beside the amount.
    final stacked =
        MediaQuery.textScalerOf(context).scale(1) >= _stackedTextScale;
    final deleteLabel = this.deleteLabel;
    final onDelete = this.onDelete;
    return Semantics(
      container: true,
      button: true,
      label: _spoken(l10n, isIncome: isIncome),
      onTap: onOpen,
      customSemanticsActions: deleteLabel == null || onDelete == null
          ? null
          : {CustomSemanticsAction(label: deleteLabel): onDelete},
      excludeSemantics: true,
      child: InkWell(
        onTap: onOpen,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _minHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              children: [
                _KindTile(isIncome: isIncome, color: color),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: strong),
                      if (subtitle != null || hasReceipt)
                        _Subtitle(text: subtitle, hasReceipt: hasReceipt),
                      if (stacked) amountText,
                    ],
                  ),
                ),
                if (!stacked) ...[
                  const SizedBox(width: AppSpacing.sm),
                  amountText,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// "Ingreso. Honorarios. Grupo Altavista. Más 18,000 pesos. Con
  /// comprobante": the amount in words ([spokenMoney]), never "$".
  String _spoken(AppLocalizations l10n, {required bool isIncome}) {
    final pesos = spokenMoney(amountCents);
    return [
      if (isIncome) l10n.cobaltoMovementIncome else l10n.cobaltoMovementExpense,
      title,
      ?subtitle,
      if (isIncome)
        l10n.cobaltoMovementIncomeSpoken(pesos)
      else
        l10n.cobaltoMovementExpenseSpoken(pesos),
      if (hasReceipt) l10n.cobaltoMovementReceipt,
    ].join('. ');
  }
}

class _KindTile extends StatelessWidget {
  const new({required this.isIncome, required this.color});

  final bool isIncome;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: _tileSize,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: _tileTintOpacity),
        borderRadius: BorderRadius.circular(context.tokens.radii.control),
      ),
      child: Icon(
        isIncome ? Icons.south_west : Icons.north_east,
        size: _iconSize,
        color: color,
      ),
    ),
  );
}

class _Subtitle extends StatelessWidget {
  const new({required this.text, required this.hasReceipt});

  final String? text;
  final bool hasReceipt;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    final text = this.text;
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          if (text != null) TextSpan(text: text),
          if (hasReceipt)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsets.only(left: AppSpacing.xxs),
                child: Icon(
                  Icons.attach_file,
                  size: _clipSize,
                  color: style?.color,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

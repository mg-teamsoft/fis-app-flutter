part of '../../page/home_page.dart';

final class _HomeHeader extends StatelessWidget {
  const _HomeHeader({
    required this.dateString,
    required this.ringDiameter,
    required this.compactness,
    required this.model,
    required this.onPreviousMonth,
    required this.onNextMonth,
    required this.onOpenExpenses,
  });

  final double ringDiameter;
  final double compactness;
  final ModelHome model;
  final String dateString;
  final VoidCallback? onPreviousMonth;
  final VoidCallback? onNextMonth;
  final VoidCallback onOpenExpenses;

  @override
  Widget build(BuildContext context) {
    final currencyFormatter =
        NumberFormat.currency(locale: 'tr_TR', symbol: '₺');
    final totalSpentText = currencyFormatter.format(model.totalSpent);
    final hasMonthlyLimit = model.monthlyLimitAmount > 0;
    final usageFraction = hasMonthlyLimit && model.monthlyLimitAmount > 0
        ? (model.totalSpent / model.monthlyLimitAmount).clamp(0.0, 1.2)
        : 0.0;
    final percentageText = hasMonthlyLimit
        ? '${(usageFraction * 100).clamp(0, 120).round()}%'
        : '—';

    return Column(
      children: [
        ThemeTypography.h4(
          context,
          'Aylık Harcama',
          weight: FontWeight.w900,
          color: context.colorScheme.onSurface,
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 48,
              height: 48,
              child: onPreviousMonth == null
                  ? null
                  : IconButton(
                      tooltip: 'Önceki ay',
                      onPressed: onPreviousMonth,
                      icon: const Icon(Icons.chevron_left),
                    ),
            ),
            Flexible(
              child: Semantics(
                liveRegion: true,
                child: ThemeTypography.bodyMedium(
                  context,
                  dateString,
                  textAlign: TextAlign.center,
                  color: context.colorScheme.onSurface.withValues(alpha: 0.7),
                ),
              ),
            ),
            SizedBox(
              width: 48,
              height: 48,
              child: onNextMonth == null
                  ? null
                  : IconButton(
                      tooltip: 'Sonraki ay',
                      onPressed: onNextMonth,
                      icon: const Icon(Icons.chevron_right),
                    ),
            ),
          ],
        ),
        SizedBox(height: ThemeSize.spacingXs - 4 * compactness),
        ThemeTypography.h2(
          context,
          totalSpentText,
          weight: FontWeight.w900,
          textAlign: TextAlign.center,
          color: context.colorScheme.onSurface,
        ),
        SizedBox(height: ThemeSize.spacingM - 8 * compactness),
        Semantics(
          button: true,
          label: 'Günlük harcama detaylarını aç',
          child: InkWell(
            key: const ValueKey('open-monthly-expenses'),
            onTap: onOpenExpenses,
            borderRadius: BorderRadius.circular(24),
            child: Padding(
              padding: EdgeInsets.all(8 - 4 * compactness),
              child: _TargetProgressRing(
                progress: usageFraction,
                diameter: ringDiameter,
                compactness: compactness,
                percentageText: percentageText,
                hasLimit: hasMonthlyLimit,
                limitText: hasMonthlyLimit
                    ? currencyFormatter.format(model.monthlyLimitAmount)
                    : 'Limit tanımlı değil',
              ),
            ),
          ),
        ),
      ],
    );
  }
}

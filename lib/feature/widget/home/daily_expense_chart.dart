import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

class DailyExpenseChart extends StatelessWidget {
  const DailyExpenseChart({
    required this.month,
    required this.totals,
    required this.selectedDay,
    required this.onSelected,
    super.key,
  });

  final List<double> totals;
  final DateTime month;
  final int selectedDay;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final maximum = totals.fold<double>(0, math.max);
    final ceiling = maximum > 0 ? (maximum / 100).ceil() * 100.0 : 100.0;
    final axisFormat = NumberFormat.compact(locale: 'tr_TR');
    final money = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');
    final axisStyle = Theme.of(context).textTheme.bodySmall;
    final axisPainter = TextPainter(
      text: TextSpan(text: axisFormat.format(ceiling), style: axisStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final axisWidth = axisPainter.width.ceilToDouble() + 8;
    axisPainter.dispose();
    final ticks = MediaQuery.textScalerOf(context).scale(14) > 20
        ? [1, 15, totals.length]
        : [1, 5, 10, 15, 20, 25, totals.length];
    final active = colors.brightness == Brightness.dark
        ? colors.secondary
        : colors.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Günlük harcamalar · ₺',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 20),
        SizedBox(
          height: 190,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: axisWidth,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(axisFormat.format(ceiling), style: axisStyle),
                    Text(axisFormat.format(ceiling / 2), style: axisStyle),
                    Text('0', style: axisStyle),
                  ],
                ),
              ),
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: List.generate(
                          3,
                          (_) => Divider(
                            height: 1,
                            color: colors.onSurface.withValues(alpha: 0.08),
                          ),
                        ),
                      ),
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: List.generate(totals.length, (index) {
                        final day = index + 1;
                        final selected = day == selectedDay;
                        return Expanded(
                          child: Semantics(
                            selected: selected,
                            button: true,
                            label: '$day. gün, ${money.format(totals[index])}',
                            child: Tooltip(
                              message:
                                  '$day. gün: ${money.format(totals[index])}',
                              child: InkWell(
                                key: ValueKey('expense-day-$day'),
                                onTap: () => onSelected(day),
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 1,
                                    ),
                                    child: AnimatedContainer(
                                      duration:
                                          MediaQuery.disableAnimationsOf(
                                            context,
                                          )
                                          ? Duration.zero
                                          : const Duration(milliseconds: 180),
                                      height: math.max(
                                        3,
                                        totals[index] / ceiling * 190,
                                      ),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? active
                                            : active.withValues(alpha: 0.25),
                                        borderRadius:
                                            const BorderRadius.vertical(
                                              top: Radius.circular(4),
                                            ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: EdgeInsets.only(left: axisWidth),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: ticks.map((day) {
              final date = DateTime(month.year, month.month, day);
              final isWeekend =
                  date.weekday == DateTime.saturday ||
                  date.weekday == DateTime.sunday;
              return Text(
                '$day',
                semanticsLabel: DateFormat('d MMMM EEEE', 'tr_TR').format(date),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: isWeekend ? colors.error : colors.onSurfaceVariant,
                  fontWeight: isWeekend ? FontWeight.w600 : FontWeight.w400,
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Detayları görmek için bir güne dokun.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

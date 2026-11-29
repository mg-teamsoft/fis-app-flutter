part of '../page/home_page.dart';

final class _HomeView extends StatelessWidget {
  const _HomeView({
    required this.model,
    required this.ringDiameter,
    required this.compactness,
    required this.size,
    required this.dateString,
    required this.onPreviousMonth,
    required this.onNextMonth,
    required this.onOpenExpenses,
  });

  final double ringDiameter;
  final double compactness;
  final ModelHome model;
  final Size size;
  final String dateString;
  final VoidCallback? onPreviousMonth;
  final VoidCallback? onNextMonth;
  final VoidCallback onOpenExpenses;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _HomeHeader(
          model: model,
          ringDiameter: ringDiameter,
          compactness: compactness,
          dateString: dateString,
          onPreviousMonth: onPreviousMonth,
          onNextMonth: onNextMonth,
          onOpenExpenses: onOpenExpenses,
        ),
        SizedBox(height: ThemeSize.spacingS - 4 * compactness),
        _HomeActions(
          size: size,
        ),
        SizedBox(height: ThemeSize.spacingL - 8 * compactness),
        _HomeRecentReceipts(model: model),
      ],
    );
  }
}

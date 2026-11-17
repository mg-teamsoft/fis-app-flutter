part of '../page/home_page.dart';

final class _HomeView extends StatelessWidget {
  const _HomeView({
    required this.model,
    required this.size,
    required this.dateString,
    required this.onPreviousMonth,
    required this.onNextMonth,
    required this.onOpenExpenses,
  });

  final ModelHome model;
  final Size size;
  final String dateString;
  final VoidCallback? onPreviousMonth;
  final VoidCallback? onNextMonth;
  final VoidCallback onOpenExpenses;

  @override
  Widget build(BuildContext context) {
    return Column(
      spacing: ThemeSize.spacingL,
      children: [
        _HomeHeader(
          model: model,
          dateString: dateString,
          onPreviousMonth: onPreviousMonth,
          onNextMonth: onNextMonth,
          onOpenExpenses: onOpenExpenses,
        ),
        _HomeActions(
          size: size,
        ),
        _HomeRecentReceipts(model: model),
      ],
    );
  }
}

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
      children: [
        _HomeHeader(
          model: model,
          dateString: dateString,
          onPreviousMonth: onPreviousMonth,
          onNextMonth: onNextMonth,
          onOpenExpenses: onOpenExpenses,
        ),
        const SizedBox(height: ThemeSize.spacingS),
        _HomeActions(
          size: size,
        ),
        const SizedBox(height: ThemeSize.spacingL),
        _HomeRecentReceipts(model: model),
      ],
    );
  }
}

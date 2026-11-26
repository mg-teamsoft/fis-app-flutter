part of '../../page/home_page.dart';

final class _LoadingHome extends StatelessWidget {
  const _LoadingHome({
    required this.dateString,
    required this.onPreviousMonth,
    required this.onNextMonth,
    required this.onOpenExpenses,
    required this.summary,
    required this.reload,
    required this.size,
  });

  final Future<ModelHome> summary;
  final Future<void> Function() reload;
  final Size size;
  final String dateString;
  final VoidCallback? onPreviousMonth;
  final VoidCallback? onNextMonth;
  final VoidCallback onOpenExpenses;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: summary,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return _HomeError(
            details: snapshot.error?.toString(),
            onRetry: reload,
          );
        }

        final summary = snapshot.data;
        if (summary == null) {
          return _HomeError(onRetry: reload);
        }

        return RefreshIndicator(
          onRefresh: reload,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            children: [
              _HomeView(
                size: size,
                model: snapshot.data!,
                dateString: dateString,
                onPreviousMonth: onPreviousMonth,
                onNextMonth: onNextMonth,
                onOpenExpenses: onOpenExpenses,
              ),
            ],
          ),
        );
      },
    );
  }
}

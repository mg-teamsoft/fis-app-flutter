import 'package:fis_app_flutter/app/services/receipt_api_service.dart';
import 'package:fis_app_flutter/feature/model/monthly_expenses.dart';
import 'package:fis_app_flutter/feature/model/receipt_model.dart';
import 'package:fis_app_flutter/feature/widget/home/daily_expense_chart.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

class PageMonthlyExpenses extends StatefulWidget {
  const PageMonthlyExpenses({
    required this.month,
    this.loadReceipts,
    super.key,
  });

  final DateTime month;
  final Future<List<ModelReceipt>> Function(DateTime month)? loadReceipts;

  @override
  State<PageMonthlyExpenses> createState() => _PageMonthlyExpensesState();
}

class _PageMonthlyExpensesState extends State<PageMonthlyExpenses> {
  late Future<MonthlyExpenses> _future;
  late int _selectedDay;
  final _money = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedDay =
        widget.month.year == now.year && widget.month.month == now.month
        ? now.day
        : 1;
    _future = _load();
  }

  Future<MonthlyExpenses> _load() async {
    final month = DateTime(widget.month.year, widget.month.month);
    final receipts =
        await (widget.loadReceipts?.call(month) ??
            ReceiptApiService().listReceipts(month: month));
    return MonthlyExpenses(month, receipts);
  }

  Future<void> _reload() async {
    final future = _load();
    setState(() {
      _future = future;
    });
    try {
      await future;
    } on Exception catch (_) {
      // The FutureBuilder displays the error and offers a retry.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Harcama detayları')),
      body: FutureBuilder<MonthlyExpenses>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError || snapshot.data == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Harcamalar yüklenemedi.'),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _reload,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Tekrar dene'),
                    ),
                  ],
                ),
              ),
            );
          }
          return _buildExpenses(snapshot.data!);
        },
      ),
    );
  }

  Widget _buildExpenses(MonthlyExpenses expenses) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final date = DateTime(
      expenses.month.year,
      expenses.month.month,
      _selectedDay,
    );
    final receipts = expenses.days[_selectedDay - 1];
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            DateFormat('MMMM yyyy', 'tr_TR').format(expenses.month),
            textAlign: TextAlign.center,
            style: textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            _money.format(expenses.total),
            key: const ValueKey('monthly-expense-total'),
            textAlign: TextAlign.center,
            style: textTheme.headlineLarge?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const Text('Bu ayki toplam harcama', textAlign: TextAlign.center),
          if (expenses.totalVat != null) ...[
            const SizedBox(height: 8),
            Text(
              'Toplam KDV: ${_money.format(expenses.totalVat)}',
              textAlign: TextAlign.center,
            ),
          ],
          const SizedBox(height: 24),
          Card(
            color: colors.surfaceContainerLow,
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: DailyExpenseChart(
                month: expenses.month,
                totals: List.generate(
                  expenses.days.length,
                  (i) => expenses.totalForDay(i + 1),
                ),
                selectedDay: _selectedDay,
                onSelected: (day) => setState(() => _selectedDay = day),
              ),
            ),
          ),
          if (expenses.days.every((day) => day.isEmpty)) ...[
            const SizedBox(height: 16),
            const Text(
              'Bu aya ait harcama bulunmuyor.',
              textAlign: TextAlign.center,
            ),
          ],
          const SizedBox(height: 16),
          Semantics(
            liveRegion: true,
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Önceki gün',
                      onPressed: _selectedDay > 1
                          ? () => setState(() => _selectedDay--)
                          : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: Text(
                        DateFormat('d MMMM yyyy', 'tr_TR').format(date),
                        textAlign: TextAlign.center,
                        style: textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Sonraki gün',
                      onPressed: _selectedDay < expenses.days.length
                          ? () => setState(() => _selectedDay++)
                          : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 16,
                  children: [
                    Text('${receipts.length} harcama'),
                    Text(
                      _money.format(expenses.totalForDay(_selectedDay)),
                      key: const ValueKey('daily-expense-total'),
                      style: textTheme.titleMedium,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (receipts.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Bu güne ait harcama bulunmuyor.',
                textAlign: TextAlign.center,
              ),
            )
          else
            ...receipts.map(
              (receipt) => Card(
                elevation: 0,
                color: colors.surfaceContainerLow,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        receipt.businessName.isEmpty
                            ? 'İşletme belirtilmemiş'
                            : receipt.businessName,
                        style: textTheme.titleMedium,
                      ),
                      if (receipt.receiptNumber.isNotEmpty)
                        Text('Fiş no: ${receipt.receiptNumber}'),
                      const SizedBox(height: 8),
                      Text(
                        _money.format(receipt.totalAmount),
                        style: textTheme.titleLarge,
                      ),
                      Text(
                        receipt.vatAmount == null
                            ? 'KDV bilgisi bulunmuyor'
                            : 'KDV: ${_money.format(receipt.vatAmount)}',
                      ),
                      if (receipt.vatBreakdown.isEmpty &&
                          receipt.vatRate != null)
                        Text(
                          'KDV oranı: %${NumberFormat.decimalPattern('tr_TR').format(receipt.vatRate)}',
                          style: textTheme.bodySmall,
                        ),
                      ...receipt.vatBreakdown
                          .where(
                            (vat) =>
                                vat.vatRate != null && vat.vatAmount != null,
                          )
                          .map(
                            (vat) => Text(
                              '%${NumberFormat.decimalPattern('tr_TR').format(vat.vatRate)} KDV: '
                              '${_money.format(vat.vatAmount)}',
                              style: textTheme.bodySmall,
                            ),
                          ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

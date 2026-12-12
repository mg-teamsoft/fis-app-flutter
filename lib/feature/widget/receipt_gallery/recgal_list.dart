part of '../../page/receipt_gallery_page.dart';

const int _kPageSize = 10;

final class _ReceiptsList extends StatefulWidget {
  const _ReceiptsList({
    required this.receipts,
    required this.onOpenDetails,
  });

  final List<ModelReceipt> receipts;
  final void Function(ModelReceipt) onOpenDetails;

  @override
  State<_ReceiptsList> createState() => _ReceiptsListState();
}

class _ReceiptsListState extends State<_ReceiptsList> {
  /// Tracks which month groups are expanded (by label).
  final Set<String> _expandedMonths = {};

  /// Tracks the current page index per month group (by label).
  final Map<String, int> _pagePerMonth = {};

  /// Whether we've done the initial expand of the most recent month.
  bool _didInitialExpand = false;

  List<_ReceiptMonthGroup> _buildGroups() {
    final monthFormatter = DateFormat('MMMM yyyy', 'tr_TR');

    final grouped = <DateTime?, List<ModelReceipt>>{};
    for (final receipt in widget.receipts) {
      final date = receipt.transactionDate;
      final key = (date == null) ? null : DateTime(date.year, date.month);
      grouped.putIfAbsent(key, () => []).add(receipt);
    }

    final groups = grouped.entries.map((entry) {
      final items = [...entry.value]..sort((a, b) {
          final aDate =
              a.transactionDate ?? DateTime.fromMillisecondsSinceEpoch(0);
          final bDate =
              b.transactionDate ?? DateTime.fromMillisecondsSinceEpoch(0);
          return bDate.compareTo(aDate);
        });
      final label = entry.key != null
          ? capitalize(monthFormatter.format(entry.key!))
          : 'Tarihsiz';
      return _ReceiptMonthGroup(label: label, items: items, sortKey: entry.key);
    }).toList()
      ..sort((a, b) {
        if (a.sortKey == null && b.sortKey == null) return 0;
        if (a.sortKey == null) return 1;
        if (b.sortKey == null) return -1;
        return b.sortKey!.compareTo(a.sortKey!);
      });

    return groups;
  }

  @override
  Widget build(BuildContext context) {
    final dateFormatter = DateFormat('d MMMM', 'tr_TR');
    final currencyFormatter =
        NumberFormat.currency(locale: 'tr_TR', symbol: '₺');
    final colors = context.colorScheme;
    final groups = _buildGroups();

    if (!_didInitialExpand && groups.isNotEmpty) {
      _expandedMonths.add(groups.first.label);
      _didInitialExpand = true;
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      itemCount: groups.length,
      itemBuilder: (context, index) {
        final group = groups[index];
        final totalItems = group.items.length;
        final totalPages = (totalItems / _kPageSize).ceil();
        final currentPage =
            (_pagePerMonth[group.label] ?? 0).clamp(0, totalPages - 1);
        final startIndex = currentPage * _kPageSize;
        final endIndex = (startIndex + _kPageSize).clamp(0, totalItems);
        final visibleItems = group.items.sublist(startIndex, endIndex);

        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Card(
            margin: EdgeInsets.zero,
            elevation: 0,
            clipBehavior: Clip.antiAlias,
            color: colors.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: ThemeRadius.circular16,
              side: BorderSide(color: colors.onSurface.withValues(alpha: 0.08)),
            ),
            child: ExpansionTile(
              key: ValueKey(group.label),
              initiallyExpanded: _expandedMonths.contains(group.label),
              onExpansionChanged: (expanded) {
                if (expanded) {
                  _expandedMonths.add(group.label);
                } else {
                  _expandedMonths.remove(group.label);
                }
              },
              tilePadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              childrenPadding: EdgeInsets.zero,
              backgroundColor: colors.secondaryContainer,
              collapsedBackgroundColor: colors.secondaryContainer,
              shape: const Border(),
              collapsedShape: const Border(),
              textColor: colors.onSecondaryContainer,
              collapsedTextColor: colors.onSecondaryContainer,
              iconColor: colors.onSecondaryContainer,
              collapsedIconColor: colors.onSecondaryContainer,
              leading: Icon(
                Icons.calendar_month_outlined,
                color: colors.onSecondaryContainer,
              ),
              title: Row(
                children: [
                  Expanded(
                    child: Text(
                      group.label,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$totalItems fiş',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: colors.onSecondaryContainer),
                  ),
                ],
              ),
              children: [
                Container(
                  width: double.infinity,
                  color: colors.surface,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Column(
                    children: [
                      Divider(
                        height: 1,
                        color: colors.onSurface.withValues(alpha: 0.08),
                      ),
                      const SizedBox(height: 12),
                      ...visibleItems.map((receipt) {
                        final date = receipt.transactionDate;
                        return _ReceiptListTile(
                          summary: receipt,
                          dateText: date == null
                              ? 'Tarih bilgisi yok'
                              : dateFormatter.format(date),
                          amountText:
                              currencyFormatter.format(receipt.totalAmount),
                          onOpenDetails: widget.onOpenDetails,
                        );
                      }),
                      if (totalPages > 1)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                tooltip: 'Önceki sayfa',
                                onPressed: currentPage > 0
                                    ? () => setState(() {
                                          _pagePerMonth[group.label] =
                                              currentPage - 1;
                                        })
                                    : null,
                                icon: const Icon(Icons.chevron_left_rounded),
                              ),
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 16),
                                child: Text('${currentPage + 1} / $totalPages'),
                              ),
                              IconButton(
                                tooltip: 'Sonraki sayfa',
                                onPressed: currentPage < totalPages - 1
                                    ? () => setState(() {
                                          _pagePerMonth[group.label] =
                                              currentPage + 1;
                                        })
                                    : null,
                                icon: const Icon(Icons.chevron_right_rounded),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

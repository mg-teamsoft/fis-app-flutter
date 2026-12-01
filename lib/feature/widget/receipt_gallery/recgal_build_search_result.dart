part of '../../page/receipt_gallery_page.dart';

final class _ReceiptGalleryBuildSearchResult extends StatelessWidget {
  const _ReceiptGalleryBuildSearchResult({
    required this.theme,
    required this.openDetails,
    required this.filteredReceipts,
  });

  final Future<void> Function(ModelReceipt) openDetails;
  final List<ModelReceipt> filteredReceipts;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    if (filteredReceipts.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 32),
        child: ThemeTypography.titleMedium(
          context,
          'Sonuç bulunamadı.',
          color: context.colorScheme.onSurface,
          textAlign: TextAlign.center,
        ),
      );
    }

    final dateFormatter = DateFormat('d MMMM yyyy', 'tr_TR');
    final currencyFormatter =
        NumberFormat.currency(locale: 'tr_TR', symbol: '₺');

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
      itemCount: filteredReceipts.length,
      itemBuilder: (context, index) {
        final receipt = filteredReceipts[index];
        final date = receipt.transactionDate;
        final dateText =
            date != null ? dateFormatter.format(date) : 'Tarih bilgisi yok';
        final amountText = currencyFormatter.format(receipt.totalAmount);

        return _ReceiptListTile(
          summary: receipt,
          dateText: dateText,
          amountText: amountText,
          onOpenDetails: openDetails,
        );
      },
    );
  }
}

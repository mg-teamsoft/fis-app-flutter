part of '../page/receipt_table_page.dart';

class _ReceiptTableView extends StatelessWidget {
  const _ReceiptTableView({
    required this.scalarRows,
    required this.vatEditor,
  });

  final Widget vatEditor;

  final List<
      ({
        TextEditingController ctrl,
        String key,
        String? err,
        bool highlight,
        String label,
        bool readOnly
      })> scalarRows;

  @override
  Widget build(BuildContext context) {
    return _ReceiptTableMainField(scalarRows: scalarRows, vatEditor: vatEditor);
  }
}

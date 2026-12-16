import 'package:fis_app_flutter/app/import/theme.dart';
import 'package:fis_app_flutter/feature/page/receipt_result_page.dart';
import 'package:fis_app_flutter/feature/widget/vat/vat_editor.dart';
import 'package:fis_app_flutter/model/vat_detail.dart';
import 'package:material_ui/material_ui.dart';

part '../controller/receipt_table_controller.dart';
part '../view/receip_table_view.dart';
part '../widget/receipt_table/rectab_input_decoration.dart';
part '../widget/receipt_table/rectab_main_field.dart';
part '../widget/receipt_table/rectab_text_row.dart';

class PageReceiptTable extends StatefulWidget {
  const PageReceiptTable({
    required this.data,
    required this.onChanged,
    required this.showErrors,
    super.key,
  });

  final Map<String, dynamic> data;
  final ReceiptChangedCallback? onChanged;
  final bool showErrors;

  @override
  State<PageReceiptTable> createState() => _PageReceiptTableState();
}

class _PageReceiptTableState extends State<PageReceiptTable>
    with _ConnectionReceiptTable {
  @override
  Widget build(BuildContext context) {
    return _ReceiptTableView(
      scalarRows: _scalarRows,
      vatEditor: VatEditor(
        rows: _vatRows,
        reviewMessage: _warningOf('vatBreakdown'),
        total: VatDetail.number(_vat.text) ?? 0,
        onChanged: (rows) {
          _editedFields.add('vatBreakdown');
          _vatRows = rows;
          _current['vatBreakdown'] = rows;
          final rateText = rows.length > 1
              ? '0'
              : rows.isEmpty
              ? ''
              : _fmtVatRate(rows.single['vatRate']);
          if (_vatRate.text == rateText) {
            _onScalarChanged();
          } else {
            _vatRate.text = rateText;
          }
        },
      ),
    );
  }
}

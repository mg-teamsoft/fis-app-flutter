import 'dart:async';

import 'package:fis_app_flutter/app/import/theme.dart';
import 'package:fis_app_flutter/app/services/customer_service.dart';
import 'package:fis_app_flutter/app/services/file_download_service.dart';
import 'package:fis_app_flutter/app/services/quick_scan_queue.dart';
import 'package:fis_app_flutter/app/services/receipt_api_service.dart';
import 'package:fis_app_flutter/app/utils/receipt_search.dart';
import 'package:fis_app_flutter/core/capitalize.dart';
import 'package:fis_app_flutter/feature/model/receipt_model.dart';
import 'package:fis_app_flutter/feature/page/receipt_detail_page.dart';
import 'package:fis_app_flutter/feature/widget/receipt_edit_dialog.dart';
import 'package:fis_app_flutter/feature/widget/receipt_jobs_dialog.dart';
import 'package:fis_app_flutter/feature/widget/receipt_status_badges.dart';
import 'package:fis_app_flutter/model/receipt_export.dart';
import 'package:fis_app_flutter/model/receipt_status.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

part '../controller/receipt_gallery_controller.dart';
part '../view/receipt_gallery_view.dart';
part '../widget/receipt_gallery/recgal_build_search_result.dart';
part '../widget/receipt_gallery/recgal_content.dart';
part '../widget/receipt_gallery/recgal_empty_state.dart';
part '../widget/receipt_gallery/recgal_error.dart';
part '../widget/receipt_gallery/recgal_export_controls.dart';
part '../widget/receipt_gallery/recgal_list.dart';
part '../widget/receipt_gallery/recgal_list_tile.dart';
part '../widget/receipt_gallery/recgal_month_group.dart';
part '../widget/receipt_gallery/recgal_search_bar.dart';
part '../widget/receipt_gallery/recgal_search_result.dart';

final class PageReceiptGallery extends StatefulWidget {
  const PageReceiptGallery({super.key, this.initialCustomerId});

  final String? initialCustomerId;

  @override
  State<PageReceiptGallery> createState() => _PageReceiptGalleryState();
}

class _PageReceiptGalleryState extends State<PageReceiptGallery>
    with _ConnectionReceiptGallery {
  @override
  Widget build(BuildContext context) {
    return AbsorbPointer(
      absorbing: _exporting,
      child: _ReceiptGalleryView(
        exportControls: _exportControls(),
        loadReceipts: _loadReceipts,
        showOverlay: _showOverlay,
        openDetails: _openDetails,
        pickDateRange: _pickDateRange,
        clearDateRange: _clearDateRange,
        customerItems: _customerItems,
        selectedCustomerId: _selectedCustomerId,
        appliedCustomerId: _appliedCustomerId,
        isLoadingCustomers: _isLoadingCustomers,
        onCustomerChanged: _onCustomerChanged,
        applyCustomerSelection: _applyCustomerSelection,
        onSearchChanged: _onSearchChanged,
        receiptApiService: _receiptApiService,
        isLoadingInitial: _isLoadingInitial,
        allReceipts: _allReceipts
            .where((r) => _statusFilter.matches(r.receiptStatus))
            .toList(),
        searchController: _searchController,
        scrollController: _scrollController,
        searchQuery: _searchQuery,
        isSearching: _isSearching,
        filteredReceipts: _filteredReceipts,
        error: _error,
        selectedDateRange: _selectedDateRange,
      ),
    );
  }
}

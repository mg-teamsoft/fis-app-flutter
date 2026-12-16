import 'dart:math' as math;

import 'package:fis_app_flutter/app/import/theme.dart';
import 'package:fis_app_flutter/app/services/home_service.dart';
import 'package:fis_app_flutter/app/widget/twice_button.dart';
import 'package:fis_app_flutter/feature/model/home_model.dart';
import 'package:fis_app_flutter/feature/page/monthly_expenses_page.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

part '../controller/home_controller.dart';
part '../view/home_view.dart';
part '../widget/home/hm_action.dart';
part '../widget/home/hm_error.dart';
part '../widget/home/hm_header.dart';
part '../widget/home/hm_invoice_item.dart';
part '../widget/home/hm_loading.dart';
part '../widget/home/hm_recent_receipt.dart';
part '../widget/home/hm_target_progress_ring.dart';

class PageHome extends StatefulWidget {
  const PageHome({super.key});

  @override
  State<PageHome> createState() => _PageHomeState();
}

class _PageHomeState extends State<PageHome> with _ConnectionHome {
  double _horizontalDragDistance = 0;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const ValueKey('dashboard-month-swipe'),
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) => _horizontalDragDistance = 0,
      onHorizontalDragUpdate: (details) {
        _horizontalDragDistance += details.primaryDelta ?? 0;
      },
      onHorizontalDragCancel: () => _horizontalDragDistance = 0,
      onHorizontalDragEnd: (details) {
        final distance = _horizontalDragDistance;
        _horizontalDragDistance = 0;
        final velocity = details.primaryVelocity ?? 0;
        if (distance.abs() < 48 &&
            (distance.abs() < 12 || velocity.abs() < 350)) {
          return;
        }
        final direction = distance.abs() >= 48 ? distance : velocity;
        _changeMonth(direction > 0 ? -1 : 1);
      },
      child: _LoadingHome(
        summary: _futureSummary,
        reload: _reload,
        size: _size,
        dateString: _dateString,
        onPreviousMonth: _canGoBack ? () => _changeMonth(-1) : null,
        onNextMonth: _canGoForward ? () => _changeMonth(1) : null,
        onOpenExpenses: () => Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => PageMonthlyExpenses(month: _date),
          ),
        ),
      ),
    );
  }
}

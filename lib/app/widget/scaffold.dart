import 'package:fis_app_flutter/app/import/theme.dart';
import 'package:fis_app_flutter/app/widget/appbar.dart';
import 'package:fis_app_flutter/app/widget/bottombar.dart';
import 'package:material_ui/material_ui.dart';

class WidgetScaffold extends StatelessWidget {
  const WidgetScaffold({
    required this.onSelected,
    required this.currentIndex,
    required this.onTabSelected,
    required this.showBackButton,
    required this.body,
    required this.onCameraPressed,
    this.onBackPressed,
    super.key,
  });
  final Widget body;
  final void Function(String)? onSelected;
  final int currentIndex;
  final void Function(int) onTabSelected;
  final bool showBackButton;
  final Future<void> Function() onCameraPressed;
  final VoidCallback? onBackPressed;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      bottomNavigationBar: WidgetBottomBar(
        currentIndex: currentIndex,
        onTap: onTabSelected,
        onCameraPressed: onCameraPressed,
      ),
      appBar: WidgetAppbar(
        showBackButton: showBackButton,
        onSelected: onSelected,
        onBackPressed: onBackPressed,
      ),
      body: Padding(padding: const ThemePadding.all16(), child: body),
    );
  }
}

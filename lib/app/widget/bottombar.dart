import 'dart:math' as math;

import 'package:fis_app_flutter/app/import/theme.dart';
import 'package:material_ui/material_ui.dart';

class WidgetBottomBar extends StatelessWidget {
  const WidgetBottomBar({
    required this.currentIndex,
    required this.onTap,
    required this.onCameraPressed,
    super.key,
  });

  static const double _navIconSize = 24;
  static const double _navItemSpacing = 2;

  final Future<void> Function() onCameraPressed;
  final int currentIndex;
  final void Function(int) onTap;
  @override
  Widget build(BuildContext context) {
    final label = ThemeTypography.bodySmall(context, 'Fotoğraf');
    final painter = TextPainter(
      text: TextSpan(
        text: label.data,
        style: DefaultTextStyle.of(context).style.merge(label.style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    // Keep icon and accessible text at their natural size, with room for padding.
    final height = math.max(
      ThemeSize.bottomBarHeight,
      36 + _navItemSpacing + painter.height.ceilToDouble() + 16,
    );
    painter.dispose();
    return BottomAppBar(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: context.colorScheme.surface,
      elevation: ThemeSize.spacingS,
      shadowColor: context.colorScheme.onSurface,
      surfaceTintColor: context.colorScheme.onSurface,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _buildNavItem(
            context,
            icon: Icons.home_rounded,
            index: 0,
            label: 'AnaSayfa',
          ),
          _buildNavItem(
            context,
            icon: Icons.receipt_rounded,
            index: 1,
            label: 'Fişler',
          ),
          _buildNavItem(
            context,
            icon: Icons.camera_alt_rounded,
            index: -1,
            label: 'Fotoğraf',
            onPressed: onCameraPressed,
          ),
          _buildNavItem(
            context,
            icon: Icons.group_rounded,
            index: 2,
            label: 'Kişiler',
          ),
          _buildNavItem(
            context,
            icon: Icons.settings,
            index: 3,
            label: 'Ayarlar',
          ),
        ],
      ),
    );
  }

  Widget _buildNavItem(
    BuildContext context, {
    required IconData icon,
    required int index,
    required String label,
    VoidCallback? onPressed,
  }) {
    final isCamera = icon == Icons.camera_alt_rounded;
    final isSelected = index >= 0 && currentIndex == index;
    final color = isSelected
        ? context.colorScheme.primary
        : context.colorScheme.onSurface.withValues(alpha: 0.9);
    return Expanded(
      child: InkWell(
        onTap:
            onPressed ??
            () {
              if (!isSelected) {
                onTap(index);
              }
            },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: isCamera
                  ? const BoxDecoration(
                      color: Colors.blue,
                      shape: BoxShape.circle,
                    )
                  : null,
              child: Icon(
                icon,
                size: _navIconSize,
                color: isCamera ? Colors.white : color,
                semanticLabel: label,
              ),
            ),
            const SizedBox(height: _navItemSpacing),
            ThemeTypography.bodySmall(
              context,
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              color: context.colorScheme.onSurface,
            ),
          ],
        ),
      ),
    );
  }
}

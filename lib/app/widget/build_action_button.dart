import 'package:fis_app_flutter/app/import/theme.dart';
import 'package:material_ui/material_ui.dart';

class WidgetBuildActionButton extends StatelessWidget {
  const WidgetBuildActionButton({
    required this.onPressed,
    required this.icon,
    required this.label,
    super.key,
  });
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: onPressed,
        icon: Icon(
          icon,
          size: ThemeSize.iconMedium,
        ),
        label: ThemeTypography.bodyLarge(
          context,
          label,
          color: context.colorScheme.onPrimary,
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: context.colorScheme.primary,
          foregroundColor: context.colorScheme.onPrimary,
          padding: const ThemePadding.verticalSymmetricMedium(),
          textStyle: ThemeTypography.bodyLarge(
            context,
            '',
            style: context.textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ).style,
          shape: RoundedRectangleBorder(
            borderRadius: ThemeRadius.circular12,
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

class FirstRunCard extends StatelessWidget {
  const FirstRunCard({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    this.primaryLabel,
    this.primaryIcon,
    this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
    this.onClose,
    this.loading = false,
  });

  final IconData icon;
  final String title;
  final String description;
  final String? primaryLabel;
  final IconData? primaryIcon;
  final VoidCallback? onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final VoidCallback? onClose;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      elevation: 5,
      color: colors.surface,
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: loading
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(icon, color: colors.onPrimaryContainer, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  // 찾는 중 → 결과로 바뀌면 화면 읽기 프로그램이 읽어 준다.
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                if (onClose != null)
                  IconButton(
                    onPressed: onClose,
                    tooltip: '안내 닫기',
                    icon: const Icon(Icons.close, size: 20),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              description,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.35,
              ),
            ),
            if (primaryLabel != null || secondaryLabel != null) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (primaryLabel case final label?)
                    FilledButton.icon(
                      onPressed: onPrimary,
                      icon: Icon(primaryIcon, size: 18),
                      label: Text(label),
                    ),
                  if (secondaryLabel case final label?)
                    TextButton(onPressed: onSecondary, child: Text(label)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

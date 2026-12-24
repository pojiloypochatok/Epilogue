import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'bridge.dart';

class ConnectionLoading extends StatelessWidget {
  const ConnectionLoading({
    super.key,
    required this.target,
    required this.step,
    required this.progress,
    required this.canceling,
    required this.onCancel,
    required this.onFinished,
  });

  final String target;
  final int step;
  final Json? progress;
  final bool canceling;
  final VoidCallback onCancel;
  final VoidCallback onFinished;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final current = (progress?['Bytes'] ?? progress?['Current']) as int?;
    final total = (progress?['TotalBytes'] ?? progress?['Total']) as int?;
    final fraction = current != null && total != null && total > 0 && step == 1
        ? (current / total).clamp(0.0, 1.0)
        : null;
    final discovered = progress?['Discovered'] as int?;
    final title = canceling
        ? 'Отмена…'
        : const [
            'Открываем источник',
            'Читаем и обрабатываем логи',
            'Подготавливаем просмотр',
            'Всё готово',
          ][step];
    final detail = step == 0
        ? 'Подключаемся и проверяем доступ'
        : step == 1 && discovered != null
        ? 'Найдено файлов: $discovered · записей: ${progress?['Entries'] ?? 0}'
        : fraction != null
        ? '${(fraction * 100).round()}% обработано'
        : const [
            'Подключаемся к источнику',
            'Это может занять некоторое время',
            'Загружаем первые 250 записей',
            'Источник открыт',
          ][step];
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: step == 3 ? 1 : 0),
      duration: Duration(
        milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 180,
      ),
      curve: Curves.easeOutCubic,
      onEnd: () {
        if (step == 3) onFinished();
      },
      builder: (context, completed, child) => ColoredBox(
        color: const Color(0x66000000),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 390),
              child: Material(
                color: colors.surface,
                elevation: 12,
                shadowColor: const Color(0x44000000),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(
                    color: colors.outline.withValues(alpha: .45),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 56,
                        height: 56,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Opacity(
                              opacity: 1 - completed,
                              child: SizedBox.expand(
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: colors.primary,
                                  backgroundColor: colors.primary.withValues(
                                    alpha: .08,
                                  ),
                                ),
                              ),
                            ),
                            Icon(
                              step == 3
                                  ? LucideIcons.circleCheck
                                  : LucideIcons.folderSync,
                              size: 23,
                              color: colors.primary,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),
                      SizedBox(
                        height: 24,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          child: Text(
                            title,
                            key: ValueKey(title),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Tooltip(
                        message: target,
                        child: Text(
                          target,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: colors.onSurface.withValues(alpha: .65),
                          ),
                        ),
                      ),
                      const SizedBox(height: 22),
                      Row(
                        children: [
                          for (var index = 0; index < 3; index++) ...[
                            if (index > 0)
                              Expanded(
                                child: Container(
                                  height: 1,
                                  color: colors.outline.withValues(alpha: .4),
                                ),
                              ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                curve: Curves.easeOutCubic,
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: index <= step
                                      ? colors.primary.withValues(alpha: .12)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  index < step
                                      ? LucideIcons.check
                                      : const [
                                          LucideIcons.plug,
                                          LucideIcons.fileSearch,
                                          LucideIcons.list,
                                        ][index],
                                  size: 16,
                                  color: index <= step
                                      ? colors.primary
                                      : colors.onSurface.withValues(alpha: .35),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 16),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: step == 3 ? 1 : fraction,
                          minHeight: 3,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        detail,
                        style: TextStyle(
                          fontSize: 11,
                          color: colors.onSurface.withValues(alpha: .6),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextButton.icon(
                        onPressed: canceling || step == 3 ? null : onCancel,
                        icon: const Icon(LucideIcons.x, size: 14),
                        label: const Text(
                          'Отменить',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

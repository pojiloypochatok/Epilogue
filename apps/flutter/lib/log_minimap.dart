import 'package:material_ui/material_ui.dart';

import 'bridge.dart';

class LogMinimap extends StatelessWidget {
  const LogMinimap({
    super.key,
    required this.entries,
    required this.controller,
    required this.levelColor,
  });
  final List<LogEntry> entries;
  final ScrollController controller;
  final Color Function(String) levelColor;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message:
          'Миникарта · ${entries.length} загруженных записей\nНажмите или потяните для перехода',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(2, 12, 8, 12),
        child: SizedBox(
          width: 68,
          child: LayoutBuilder(
            builder: (context, constraints) {
              void seek(Offset position, {required bool animate}) {
                if (!controller.hasClients || constraints.maxHeight <= 0) {
                  return;
                }
                final scroll = controller.position;
                final content =
                    scroll.maxScrollExtent + scroll.viewportDimension;
                final target =
                    (position.dy / constraints.maxHeight * content -
                            scroll.viewportDimension / 2)
                        .clamp(0.0, scroll.maxScrollExtent);
                if (animate) {
                  controller.animateTo(
                    target,
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                  );
                } else {
                  controller.jumpTo(target);
                }
              }

              return Semantics(
                label: 'Миникарта логов',
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (event) =>
                        seek(event.localPosition, animate: true),
                    onVerticalDragStart: (event) =>
                        seek(event.localPosition, animate: false),
                    onVerticalDragUpdate: (event) =>
                        seek(event.localPosition, animate: false),
                    child: RepaintBoundary(
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: _LogMinimapPainter(
                          entries: entries,
                          controller: controller,
                          levelColor: levelColor,
                          accent: colors.primary,
                          background: colors.surfaceContainerHighest,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _LogMinimapPainter extends CustomPainter {
  _LogMinimapPainter({
    required this.entries,
    required this.controller,
    required this.levelColor,
    required this.accent,
    required this.background,
  }) : super(repaint: controller);
  final List<LogEntry> entries;
  final ScrollController controller;
  final Color Function(String) levelColor;
  final Color accent;
  final Color background;

  Size? _cachedSize;
  final _stripes = <({double y, double length, Color color, bool alert})>[];

  void _cacheStripes(Size size) {
    if (_cachedSize == size) return;
    _cachedSize = size;
    _stripes.clear();
    final rows = (size.height / 3).floor().clamp(1, entries.length);
    final stride = entries.length / rows;
    final pitch = size.height / rows;
    const errors = {'ERROR', 'CRIT', 'FATAL', 'PANIC'};
    for (var row = 0; row < rows; row++) {
      var entry = entries[(row * stride).floor()];
      for (
        var index = (row * stride).floor();
        index < ((row + 1) * stride).floor();
        index++
      ) {
        final candidate = entries[index];
        if (errors.contains(candidate.level)) {
          entry = candidate;
          break;
        }
        if (candidate.level == 'WARN') entry = candidate;
      }
      final alert = entry.level == 'WARN' || errors.contains(entry.level);
      _stripes.add((
        y: row * pitch + pitch / 2,
        length:
            (entry.message.isEmpty ? entry.raw.length : entry.message.length)
                .clamp(8, 160) /
            160,
        color: levelColor(entry.level).withValues(alpha: alert ? .8 : .3),
        alert: alert,
      ));
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || entries.isEmpty) return;
    final bounds = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(bounds, const Radius.circular(6)),
      Paint()..color = background.withValues(alpha: .25),
    );
    canvas.save();
    canvas.clipRect(bounds);
    _cacheStripes(size);
    final ink = Paint()
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    for (final stripe in _stripes) {
      ink.color = stripe.color;
      canvas.drawLine(
        Offset(5, stripe.y),
        Offset(5 + (size.width - 10) * stripe.length, stripe.y),
        ink,
      );
      if (stripe.alert) {
        canvas.drawLine(Offset(1, stripe.y), Offset(3, stripe.y), ink);
      }
    }
    if (controller.hasClients) {
      final scroll = controller.position;
      final extent = scroll.maxScrollExtent + scroll.viewportDimension;
      if (extent > 0) {
        final height = (scroll.viewportDimension / extent * size.height).clamp(
          size.height < 12 ? size.height : 12.0,
          size.height,
        );
        final top = (scroll.pixels / extent * size.height).clamp(
          0.0,
          size.height - height,
        );
        final viewport = RRect.fromRectAndRadius(
          Rect.fromLTWH(0, top, size.width, height),
          const Radius.circular(4),
        );
        canvas.drawRRect(
          viewport,
          Paint()..color = accent.withValues(alpha: .10),
        );
        canvas.drawRRect(
          viewport,
          Paint()
            ..color = accent.withValues(alpha: .35)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LogMinimapPainter oldDelegate) =>
      oldDelegate.entries != entries ||
      oldDelegate.controller != controller ||
      oldDelegate.accent != accent ||
      oldDelegate.background != background;
}

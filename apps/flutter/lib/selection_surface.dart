import 'package:material_ui/material_ui.dart';

const _selectionShadow = [
  BoxShadow(color: Color(0x28000000), blurRadius: 10, offset: Offset(0, 3)),
];

class SelectionSurface extends StatefulWidget {
  const SelectionSurface({
    super.key,
    required this.child,
    this.onTap,
    this.selected = false,
    this.color = Colors.transparent,
  });
  final Widget child;
  final VoidCallback? onTap;
  final bool selected;
  final Color color;

  @override
  State<SelectionSurface> createState() => SelectionSurfaceState();
}

class SelectionSurfaceState extends State<SelectionSurface> {
  bool _hover = false;
  bool _focus = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final base = widget.selected
        ? Theme.of(context).colorScheme.surfaceContainerHighest
        : widget.color;
    final tint = _pressed ? .13 : (_focus ? .10 : (_hover ? .06 : 0.0));
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: widget.onTap,
        onHover: (value) => setState(() => _hover = value),
        onFocusChange: (value) => setState(() => _focus = value),
        onHighlightChanged: (value) => setState(() => _pressed = value),
        borderRadius: BorderRadius.circular(14),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              Theme.of(context).colorScheme.primary.withValues(alpha: tint),
              base,
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: widget.selected
                  ? const Color(0x12ffffff)
                  : Colors.transparent,
            ),
            boxShadow: widget.selected ? _selectionShadow : const [],
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

class SelectionOption extends StatelessWidget {
  const SelectionOption({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => SelectionSurface(
    selected: selected,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              style: const TextStyle(fontSize: 12),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    ),
  );
}

class SelectionToggle extends StatelessWidget {
  const SelectionToggle({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.selected,
    required this.onTap,
  });
  final String tooltip;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: SelectionSurface(
      selected: selected,
      onTap: onTap,
      child: SizedBox(width: 36, height: 36, child: Icon(icon, size: 18)),
    ),
  );
}

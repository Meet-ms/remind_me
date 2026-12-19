import 'package:material_ui/material_ui.dart';

/// Tabs shaped like folder dividers: the selected one joins the sheet below.
class FolderTabs extends StatelessWidget {
  const FolderTabs({
    super.key,
    required this.labels,
    required this.badges,
    required this.selected,
    required this.onSelected,
    required this.color,
  });

  final List<String> labels;

  /// A count shown on each tab; zero hides it.
  final List<int> badges;
  final int selected;
  final ValueChanged<int> onSelected;

  /// The colour of the sheet below.
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: Semantics(
              selected: i == selected,
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onSelected(i),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: i == selected ? 14 : 10,
                  ),
                  decoration: BoxDecoration(
                    color: i == selected
                        ? color
                        : theme.colorScheme.surface.withValues(alpha: 0.6),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(24),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          labels[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: i == selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                      if (badges[i] > 0) ...[
                        const SizedBox(width: 6),
                        Badge(label: Text('${badges[i]}')),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

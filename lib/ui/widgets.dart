import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../core/providers.dart';
import '../l10n/s.dart';

/// Page padding and the space that keeps the last item clear of the floating action button.
const double pageGutter = 16;
const double fabClearance = 96;

/// A top-level tab: Material 3 large collapsing title above [slivers].
class TabPage extends StatelessWidget {
  const TabPage({super.key, required this.title, required this.slivers});

  final String title;
  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      key: PageStorageKey<String>(title),
      slivers: [
        SliverAppBar.large(title: Text(title)),
        ...slivers,
        const SliverToBoxAdapter(child: SizedBox(height: fabClearance)),
      ],
    );
  }
}

/// Sliver padding with the standard page gutter.
class Gutter extends StatelessWidget {
  const Gutter({super.key, required this.sliver});
  final Widget sliver;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: pageGutter),
    sliver: sliver,
  );
}

/// Gutter around a box widget inside a sliver list.
Widget gutterBox(Widget child) =>
    Gutter(sliver: SliverToBoxAdapter(child: child));

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Small grey caps in English; Arabic has no case and must keep its letters joined.
    final latin = Localizations.localeOf(context).languageCode != 'ar';
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 24, 16, 8),
      child: Semantics(
        header: true,
        child: Text(
          latin ? text.toUpperCase() : text,
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            letterSpacing: latin ? 0.6 : null,
          ),
        ),
      ),
    );
  }
}

/// Inset grouped list: one rounded surface with hairline separators that stop short of the edge,
/// as in iOS Settings. [dividerIndent] lines the separator up with the text after a leading icon.
class TileGroup extends StatelessWidget {
  const TileGroup({super.key, required this.children, this.dividerIndent = 16});
  final List<Widget> children;
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Divider(
                height: 0.5,
                thickness: 0.5,
                indent: dividerIndent,
                color: scheme.outlineVariant,
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// A row for [TileGroup]: title with an optional value on the trailing side.
class InfoTile extends StatelessWidget {
  const InfoTile({
    super.key,
    required this.title,
    this.value,
    this.leading,
    this.trailing,
    this.onTap,
    this.destructive = false,
  });

  final String title;
  final String? value;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListTile(
      leading: leading,
      minTileHeight: 56,
      contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 16),
      title: Text(
        title,
        style: theme.textTheme.bodyLarge?.copyWith(
          color: destructive ? scheme.error : null,
        ),
      ),
      trailing:
          trailing ??
          (value == null && onTap == null
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (value != null)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 180),
                        child: Text(
                          value!,
                          textAlign: TextAlign.end,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    if (onTap != null && !destructive)
                      Icon(
                        // Points the other way in right-to-left layouts.
                        Directionality.of(context) == TextDirection.rtl
                            ? Icons.chevron_left_rounded
                            : Icons.chevron_right_rounded,
                        color: scheme.outline,
                      ),
                  ],
                )),
      onTap: onTap,
    );
  }
}

/// Reads the once-per-second clock. Only the widget returned by [builder] rebuilds each second.
class NowBuilder extends ConsumerWidget {
  const NowBuilder({super.key, required this.builder});
  final Widget Function(BuildContext context, int nowMs) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      builder(context, ref.watch(nowProvider));
}

/// Live countdown: a big number with its caption ("Due in" / "Overdue by") underneath.
class CountdownText extends StatelessWidget {
  const CountdownText({
    super.key,
    required this.dueAt,
    required this.style,
    this.color,
    this.center = false,
  });

  final int dueAt;
  final TextStyle? style;
  final Color? color;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    return NowBuilder(
      builder: (context, now) {
        final fmt = Fmt(s, now);
        final remaining = dueAt - now;
        final overdue = remaining <= 0;
        final caption = overdue ? s.t('overdue_by') : s.t('due_in');
        final shown = overdue ? theme.colorScheme.error : color;
        return Semantics(
          label: '$caption ${fmt.countdown(remaining)}',
          excludeSemantics: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: center
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: center
                    ? Alignment.center
                    : AlignmentDirectional.centerStart,
                child: Text(
                  fmt.countdown(remaining),
                  style: style?.copyWith(
                    color: shown,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (overdue)
                    Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsetsDirectional.only(end: 6),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.error,
                        shape: BoxShape.circle,
                      ),
                    ),
                  Text(
                    caption,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: shown ?? theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
      child: Column(
        children: [
          Container(
            width: 96,
            height: 96,
            decoration: ShapeDecoration(
              color: scheme.secondaryContainer,
              shape: MaterialShapeBorder(shape: MaterialShapes.softBurst),
            ),
            child: Icon(icon, size: 44, color: scheme.onSecondaryContainer),
          ),
          const SizedBox(height: 20),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            body,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows a progress indicator while the first snapshot loads and a retry prompt if it fails.
class SnapshotGate extends ConsumerWidget {
  const SnapshotGate({super.key, required this.builder});
  final Widget Function(BuildContext context, Snapshot snapshot) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    return ref
        .watch(snapshotProvider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(s.t('loading_failed')),
                const SizedBox(height: 12),
                FilledButton.tonal(
                  onPressed: () => ref.invalidate(snapshotProvider),
                  child: Text(s.t('retry')),
                ),
              ],
            ),
          ),
          data: (data) => builder(context, data),
        );
  }
}

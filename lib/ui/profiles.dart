import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/models.dart';
import '../core/providers.dart';
import '../l10n/s.dart';

/// Display name of a profile; the unnamed default profile is "Me".
String profileLabel(S s, Profile p) =>
    p.name.isEmpty ? s.t('profile_me') : p.name;

/// Container and content colours for a profile's colour index, tuned for the current brightness.
({Color container, Color onContainer}) profileColors(
  ColorScheme scheme,
  int index,
) {
  const hues = [172.0, 215.0, 268.0, 325.0, 12.0, 38.0, 88.0, 142.0];
  final hue = hues[index.clamp(0, hues.length - 1)];
  final dark = scheme.brightness == Brightness.dark;
  final container = HSLColor.fromAHSL(
    1,
    hue,
    dark ? 0.35 : 0.6,
    dark ? 0.26 : 0.86,
  );
  final on = HSLColor.fromAHSL(1, hue, dark ? 0.7 : 0.8, dark ? 0.86 : 0.18);
  return (container: container.toColor(), onContainer: on.toColor());
}

/// Readable name of an alarm tone value. [tone] null means "follow the app tone" (profiles only).
String toneLabel(S s, String? tone, String? title) {
  if (tone == null) return s.t('tone_app');
  if (tone == 'default') return s.t('tone_default');
  if (tone == 'silent') return s.t('tone_silent');
  return title ?? s.t('tone_custom');
}

/// The owner of [m], but only when there is more than one profile (otherwise it adds nothing).
Profile? ownerOf(WidgetRef ref, Medication m) {
  final data = ref.watch(snapshotProvider).value;
  if (data == null || !data.hasSeveralProfiles) return null;
  return data.profile(m.profileId);
}

/// Small pill with the person's initial colour and name, shown next to a medication.
class OwnerTag extends StatelessWidget {
  const OwnerTag({super.key, required this.profile, this.dense = false});

  final Profile profile;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final c = profileColors(theme.colorScheme, profile.color);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: dense ? 8 : 10, vertical: 2),
      decoration: BoxDecoration(
        color: c.container,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        profileLabel(s, profile),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.labelMedium?.copyWith(
          color: c.onContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Row of choice chips to pick a profile. With [allowAll] there is a leading "All" chip and
/// [selected] null means everyone.
class ProfileChips extends StatelessWidget {
  const ProfileChips({
    super.key,
    required this.profiles,
    required this.selected,
    required this.onSelected,
    this.allowAll = false,
  });

  final List<Profile> profiles;
  final int? selected;
  final ValueChanged<int?> onSelected;
  final bool allowAll;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: pageGutterValue),
      child: Row(
        children: [
          if (allowAll) ...[
            ChoiceChip(
              label: Text(s.t('all')),
              selected: selected == null,
              onSelected: (_) => onSelected(null),
            ),
            const SizedBox(width: 8),
          ],
          for (final p in profiles) ...[
            ChoiceChip(
              label: Text(profileLabel(s, p)),
              selected: selected == p.id,
              onSelected: (_) => onSelected(p.id),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

const pageGutterValue = 16.0;

/// Profile chips for History and Archive: always one person at a time, never combined.
class ViewProfileSwitcher extends ConsumerWidget {
  const ViewProfileSwitcher({super.key, required this.profiles});
  final List<Profile> profiles;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (profiles.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ProfileChips(
        profiles: profiles,
        selected: ref.watch(viewProfileProvider),
        onSelected: (id) =>
            ref.read(selectedProfileProvider.notifier).select(id!),
      ),
    );
  }
}

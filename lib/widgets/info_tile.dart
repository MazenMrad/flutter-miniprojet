import 'package:absence_management/widgets/theme.dart';
import 'package:flutter/material.dart';

/// A card row like [ListTile], but [trailing] can be as tall as it needs.
///
/// ListTile limits the height of `trailing`, so a status chip with a small
/// label under it overflowed by 1 px. This widget uses a plain [Row] instead.
class InfoTile extends StatelessWidget {
  const InfoTile({
    required this.leading,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
    super.key,
  });

  final Widget leading;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(color: AppColors.muted),
                  ),
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
          ],
        ),
      ),
    ),
  );
}

/// A status chip with a small label under it, for [InfoTile.trailing].
class ChipWithCaption extends StatelessWidget {
  const ChipWithCaption({required this.chip, required this.caption, super.key});

  final Widget chip;
  final String caption;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      chip,
      const SizedBox(height: 4),
      Text(caption, style: const TextStyle(fontSize: 11)),
    ],
  );
}

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../settings.dart';
import 'widgets.dart';

const gridTileMaxWidth = 180.0;
const gridTileAspect = 0.74;
const shelfCardWidth = 140.0;
const shelfHeight = 200.0;
const _cardCoverPixels = 400;

class MediaCard extends StatelessWidget {
  const MediaCard({
    super.key,
    required this.title,
    required this.onTap,
    this.subtitle = '',
    this.coverArt,
    this.icon,
    this.round = false,
    this.covers = const [],
    this.onDoubleTap,
  });

  final String title;
  final String subtitle;
  final String? coverArt;
  final IconData? icon;
  final bool round;
  final List<String> covers;
  final VoidCallback onTap;
  final VoidCallback? onDoubleTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      onDoubleTap: onDoubleTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.maxWidth;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (covers.isNotEmpty)
                  CoverCollage(covers: covers, size: size, badge: icon)
                else if (icon != null)
                  Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(round ? size / 2 : 10),
                    ),
                    child: Icon(icon, size: size / 3, color: theme.colorScheme.primary),
                  )
                else
                  CoverArt(coverArt, size: size, pixels: _cardCoverPixels, radius: round ? size / 2 : 10),
                const SizedBox(height: 6),
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
                if (subtitle.isNotEmpty)
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
              ],
            );
          },
        ),
      ),
    );
  }
}

SliverGridDelegate mediaGridDelegate() => const SliverGridDelegateWithMaxCrossAxisExtent(
  maxCrossAxisExtent: gridTileMaxWidth,
  childAspectRatio: gridTileAspect,
);

class ViewOptionsBar extends StatelessWidget {
  const ViewOptionsBar({super.key, required this.page, required this.sorts, required this.defaultSort});

  final String page;
  final Map<String, String> sorts;
  final String defaultSort;

  @override
  Widget build(BuildContext context) {
    final settings = AuxScope.of(context).settings;
    final sort = settings.sortFor(page, defaultSort);
    final view = settings.viewFor(page);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
      child: Row(
        children: [
          const Icon(Icons.sort, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButton<String>(
              value: sorts.containsKey(sort) ? sort : defaultSort,
              isExpanded: true,
              underline: const SizedBox.shrink(),
              items: [for (final entry in sorts.entries) DropdownMenuItem(value: entry.key, child: Text(entry.value))],
              onChanged: (value) => settings.setSort(page, value!),
            ),
          ),
          IconButton(
            tooltip: view == ViewMode.list ? 'Show as grid' : 'Show as list',
            icon: Icon(view == ViewMode.list ? Icons.grid_view : Icons.view_list),
            onPressed: () => settings.setView(page, view == ViewMode.list ? ViewMode.grid : ViewMode.list),
          ),
        ],
      ),
    );
  }
}

class Shelf extends StatelessWidget {
  const Shelf({super.key, required this.itemCount, required this.itemBuilder});

  final int itemCount;
  final Widget Function(BuildContext context, int index) itemBuilder;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: shelfHeight,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        itemCount: itemCount,
        itemBuilder: (context, index) => SizedBox(width: shelfCardWidth, child: itemBuilder(context, index)),
      ),
    );
  }
}

const _collageTiles = 4;
const _collageBadgeRatio = 0.2;

class CoverCollage extends StatelessWidget {
  const CoverCollage({super.key, required this.covers, required this.size, this.badge, this.radius = 10});

  final List<String> covers;
  final double size;
  final IconData? badge;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final half = size / 2;
    final pixels = (half * MediaQuery.devicePixelRatioOf(context)).round();
    final Widget art = covers.length >= _collageTiles
        ? Column(
            children: [
              for (var row = 0; row < 2; row++)
                Row(
                  children: [
                    for (var column = 0; column < 2; column++)
                      CoverArt(covers[row * 2 + column], size: half, pixels: pixels, radius: 0),
                  ],
                ),
            ],
          )
        : covers.isNotEmpty
        ? CoverArt(covers.first, size: size, pixels: pixels * 2, radius: 0)
        : Container(width: size, height: size, color: colors.secondaryContainer);
    final badgeSize = size * _collageBadgeRatio;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          children: [
            art,
            if (badge != null)
              Positioned(
                left: badgeSize * 0.35,
                bottom: badgeSize * 0.35,
                child: Container(
                  width: badgeSize * 1.4,
                  height: badgeSize * 1.4,
                  decoration: BoxDecoration(color: colors.primary, shape: BoxShape.circle),
                  child: Icon(badge, size: badgeSize * 0.85, color: colors.onPrimary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

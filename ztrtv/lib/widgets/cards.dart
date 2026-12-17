import 'dart:async';

import 'package:flutter/material.dart';

import '../catalog.dart';
import '../stalker.dart';
import 'stb.dart';

bool isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= 800;

double sidePad(BuildContext context) => isWide(context) ? 28 : 18;

/// Film or series poster. Without an image, the title is written on it.
class PosterCard extends StatelessWidget {
  final VodItem item;
  final double width;
  final VoidCallback onTap;
  final bool showTitle;
  const PosterCard(
      {super.key,
      required this.item,
      required this.width,
      required this.onTap,
      this.showTitle = true});

  @override
  Widget build(BuildContext context) {
    final h = width * 1.5;
    return SizedBox(
      width: width,
      child: StbFocus(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        builder: (context, f) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FocusFrame(
              focused: f,
              radius: 16,
              child: Stack(children: [
                PosterImage(item: item, width: width, height: h),
                if (hasRating(item))
                  Positioned(top: 8, left: 8, child: RatingPill(item.rating)),
              ]),
            ),
            if (showTitle) ...[
              const SizedBox(height: 8),
              Text(item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: f ? kAccent : kText,
                      fontSize: 13,
                      fontWeight: FontWeight.w700)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Rounded picture with a green ring when the remote is on it.
class FocusFrame extends StatelessWidget {
  final bool focused;
  final double radius;
  final Widget child;
  const FocusFrame(
      {super.key,
      required this.focused,
      required this.radius,
      required this.child});

  @override
  Widget build(BuildContext context) => Container(
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
              color: focused ? kAccent : const Color(0x14FFFFFF),
              width: focused ? 3 : 1),
        ),
        child: ClipRRect(
            borderRadius: BorderRadius.circular(radius), child: child),
      );
}

class PosterImage extends StatelessWidget {
  final VodItem item;
  final double width;
  final double height;
  const PosterImage(
      {super.key,
      required this.item,
      required this.width,
      required this.height});

  static const _tints = [
    Color(0xFF1F4B43),
    Color(0xFF4A2B3C),
    Color(0xFF2B3A5C),
    Color(0xFF574022),
    Color(0xFF3B2F5A),
    Color(0xFF244A5A),
  ];

  @override
  Widget build(BuildContext context) {
    final tint = _tints[item.name.hashCode.abs() % _tints.length];
    final ph = Container(
      width: width,
      height: height,
      padding: EdgeInsets.all(width * 0.1),
      alignment: Alignment.bottomLeft,
      decoration: BoxDecoration(
        gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [tint, Color.lerp(tint, Colors.black, 0.6)!]),
      ),
      child: Text(item.name,
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              color: kText,
              height: 1.15,
              fontSize: (width * 0.115).clamp(13.0, 28.0),
              fontWeight: FontWeight.w800)),
    );
    final u = item.poster;
    if (u == null || !u.startsWith('http')) return ph;
    return Image.network(
      u,
      width: width,
      height: height,
      fit: BoxFit.cover,
      cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round(),
      errorBuilder: (_, __, ___) => ph,
      loadingBuilder: (_, child, p) => p == null
          ? child
          : Container(width: width, height: height, color: kPanelLight),
    );
  }
}

bool hasRating(VodItem i) => (double.tryParse(i.rating) ?? 0) > 0;

class RatingPill extends StatelessWidget {
  final String rating;
  const RatingPill(this.rating, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
            color: const Color(0xB3000000),
            borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.star_rounded, size: 13, color: Color(0xFFFFC94D)),
          const SizedBox(width: 3),
          Text(double.parse(rating).toStringAsFixed(1),
              style: const TextStyle(
                  color: kText, fontSize: 11.5, fontWeight: FontWeight.w700)),
        ]),
      );
}

/// Square-ish channel tile used on the home page.
class ChannelCard extends StatelessWidget {
  final StbChannel channel;
  final double width;
  final VoidCallback onTap;
  const ChannelCard(
      {super.key,
      required this.channel,
      required this.width,
      required this.onTap});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        child: StbFocus(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          builder: (context, f) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FocusFrame(
                focused: f,
                radius: 16,
                child: Container(
                  width: width,
                  height: width * 0.62,
                  color: kPanelLight,
                  padding: const EdgeInsets.all(14),
                  child: ChannelLogo(
                      channel: channel,
                      width: width - 28,
                      height: width * 0.62 - 28),
                ),
              ),
              const SizedBox(height: 8),
              Text(channel.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: f ? kAccent : kText,
                      fontSize: 13,
                      fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      );
}

/// Channel logo, or its initials when the playlist gives none.
class ChannelLogo extends StatelessWidget {
  final StbChannel channel;
  final double width;
  final double height;
  const ChannelLogo(
      {super.key,
      required this.channel,
      required this.width,
      required this.height});

  @override
  Widget build(BuildContext context) {
    final words = channel.name
        .replaceAll(RegExp(r'[^\p{L}\p{N} ]', unicode: true), ' ')
        .split(' ')
        .where((w) => w.isNotEmpty);
    final ph = SizedBox(
      width: width,
      height: height,
      child: Center(
        child: Text(
            words.take(2).map((w) => w.characters.first.toUpperCase()).join(),
            style: TextStyle(
                color: kMuted,
                fontSize: (height * 0.5).clamp(14.0, 30.0),
                fontWeight: FontWeight.w800)),
      ),
    );
    final u = channel.logo;
    if (u == null || !u.startsWith('http')) return ph;
    return Image.network(u,
        width: width,
        height: height,
        fit: BoxFit.contain,
        cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round(),
        errorBuilder: (_, __, ___) => ph,
        loadingBuilder: (_, child, p) => p == null ? child : ph);
  }
}

/// Programme on air, asked only once the row has stayed on screen.
class NowPlaying extends StatefulWidget {
  final String channelId;
  const NowPlaying({super.key, required this.channelId});

  @override
  State<NowPlaying> createState() => _NowPlayingState();
}

class _NowPlayingState extends State<NowPlaying> {
  Timer? _t;
  EpgEntry? _now;

  @override
  void initState() {
    super.initState();
    _t = Timer(const Duration(milliseconds: 600), () async {
      final l = await Catalog.epg(widget.channelId);
      if (mounted && l.isNotEmpty) setState(() => _now = l.first);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = _now;
    if (e == null) return const SizedBox.shrink();
    final total = e.end.difference(e.start).inSeconds;
    final done = DateTime.now().difference(e.start).inSeconds;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 3),
      Text(e.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: kMuted, fontSize: 12.5)),
      const SizedBox(height: 6),
      ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: LinearProgressIndicator(
            value: total <= 0 ? 0 : (done / total).clamp(0.0, 1.0),
            minHeight: 3,
            color: kAccent,
            backgroundColor: kLine),
      ),
    ]);
  }
}

/// Title + horizontal row. Hidden when there is nothing to show.
class Shelf<T> extends StatefulWidget {
  final String title;
  final Future<List<T>> Function() load;
  final Widget Function(BuildContext context, List<T> items, int index) item;
  final double height;
  final VoidCallback? onSeeAll;
  const Shelf(
      {super.key,
      required this.title,
      required this.load,
      required this.item,
      required this.height,
      this.onSeeAll});

  @override
  State<Shelf<T>> createState() => _ShelfState<T>();
}

class _ShelfState<T> extends State<Shelf<T>>
    with AutomaticKeepAliveClientMixin {
  List<T>? _items;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    widget.load().then((v) {
      if (mounted) setState(() => _items = v);
    }, onError: (_) {
      if (mounted) setState(() => _items = const []);
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final items = _items;
    if (items != null && items.isEmpty) return const SizedBox.shrink();
    final pad = sidePad(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionTitle(widget.title, onSeeAll: widget.onSeeAll),
        const SizedBox(height: 12),
        SizedBox(
          height: widget.height,
          child: items == null
              ? const SizedBox.shrink()
              : ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(horizontal: pad),
                  itemCount: items.length.clamp(0, 30),
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (c, i) => widget.item(c, items, i),
                ),
        ),
      ]),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  final VoidCallback? onSeeAll;
  const SectionTitle(this.text, {super.key, this.onSeeAll});

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.symmetric(horizontal: sidePad(context)),
        child: Row(children: [
          Expanded(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: kText,
                    fontSize: 19,
                    letterSpacing: -0.3,
                    fontWeight: FontWeight.w800)),
          ),
          if (onSeeAll != null)
            StbFocus(
              onTap: onSeeAll,
              borderRadius: BorderRadius.circular(20),
              builder: (_, f) => Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                    color: f ? kAccent : Colors.transparent,
                    borderRadius: BorderRadius.circular(20)),
                child: Text('Tout voir',
                    style: TextStyle(
                        color: f ? kOnAccent : kAccent,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700)),
              ),
            ),
        ]),
      );
}

/// Rounded filter / category button.
class Pill extends StatelessWidget {
  final String text;
  final bool selected;
  final VoidCallback onTap;
  const Pill(
      {super.key,
      required this.text,
      required this.selected,
      required this.onTap});

  @override
  Widget build(BuildContext context) => StbFocus(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        builder: (_, f) => Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            color: selected ? kAccent : kPanelLight,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: f ? kText : Colors.transparent, width: 2),
          ),
          child: Center(
            widthFactor: 1,
            child: Text(text,
                style: TextStyle(
                    color: selected ? kOnAccent : kText,
                    fontSize: 14,
                    fontWeight: FontWeight.w700)),
          ),
        ),
      );
}

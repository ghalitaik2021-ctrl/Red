import 'package:flutter/material.dart';

const kAll = 'Tout';
const kFav = 'Favoris';

const kBg = Color(0xFF0B1220);
const kPanel = Color(0xFF131C2E);

/// A card that grows and gets a bright border when focused with a TV remote.
class TvCard extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool autofocus;
  final double radius;

  const TvCard({
    super.key,
    required this.child,
    required this.onTap,
    this.onLongPress,
    this.autofocus = false,
    this.radius = 14,
  });

  @override
  State<TvCard> createState() => _TvCardState();
}

class _TvCardState extends State<TvCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(widget.radius);
    return AnimatedScale(
      scale: _focused ? 1.05 : 1,
      duration: const Duration(milliseconds: 150),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          autofocus: widget.autofocus,
          borderRadius: r,
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          onFocusChange: (f) => setState(() => _focused = f),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            decoration: BoxDecoration(
              borderRadius: r,
              border: Border.all(
                color: _focused ? Colors.white : Colors.transparent,
                width: 3,
              ),
              boxShadow: _focused
                  ? [
                      BoxShadow(
                          color: Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: 0.6),
                          blurRadius: 18)
                    ]
                  : null,
            ),
            child: ClipRRect(borderRadius: r, child: widget.child),
          ),
        ),
      ),
    );
  }
}

class NetLogo extends StatelessWidget {
  final String? url;
  final double width;
  final double height;
  final BoxFit fit;
  final IconData fallbackIcon;

  const NetLogo({
    super.key,
    required this.url,
    this.width = 56,
    this.height = 40,
    this.fit = BoxFit.contain,
    this.fallbackIcon = Icons.tv,
  });

  @override
  Widget build(BuildContext context) {
    final fallback = Center(
        child: Icon(fallbackIcon,
            size: height.isFinite ? height * 0.6 : 40,
            color: Colors.white38));
    final u = url;
    return SizedBox(
      width: width,
      height: height,
      child: u == null
          ? fallback
          : Image.network(
              u,
              fit: fit,
              cacheWidth: 300,
              errorBuilder: (_, __, ___) => fallback,
            ),
    );
  }
}

/// Category list used in the side panel (TV) and in the bottom sheet (phone).
class GroupList extends StatelessWidget {
  final List<String> groups;
  final String selected;
  final int Function(String) count;
  final ValueChanged<String> onSelect;
  final bool autofocusFirst;

  const GroupList({
    super.key,
    required this.groups,
    required this.selected,
    required this.count,
    required this.onSelect,
    this.autofocusFirst = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListView.builder(
      itemCount: groups.length,
      itemBuilder: (_, i) {
        final g = groups[i];
        final sel = g == selected;
        return ListTile(
          autofocus: autofocusFirst && i == 0,
          dense: true,
          selected: sel,
          selectedTileColor: scheme.primary.withValues(alpha: 0.18),
          leading: Icon(
            g == kAll
                ? Icons.apps
                : g == kFav
                    ? Icons.star
                    : Icons.folder_outlined,
            color: g == kFav ? Colors.amber : null,
          ),
          title: Text(g, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: Text('${count(g)}',
              style: const TextStyle(color: Colors.white54)),
          onTap: () => onSelect(g),
        );
      },
    );
  }
}

/// Opens the category list as a bottom sheet (phones).
Future<void> pickGroup(
  BuildContext context, {
  required List<String> groups,
  required String selected,
  required int Function(String) count,
  required ValueChanged<String> onSelect,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: kPanel,
    builder: (ctx) => SizedBox(
      height: MediaQuery.of(ctx).size.height * 0.7,
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Catégories',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ),
          Expanded(
            child: GroupList(
              groups: groups,
              selected: selected,
              count: count,
              onSelect: (g) {
                Navigator.pop(ctx);
                onSelect(g);
              },
            ),
          ),
        ],
      ),
    ),
  );
}

class SearchBox extends StatelessWidget {
  final ValueChanged<String> onChanged;
  final String hint;
  const SearchBox({super.key, required this.onChanged, required this.hint});

  @override
  Widget build(BuildContext context) {
    return TextField(
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: const Icon(Icons.search),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.06),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        isDense: true,
      ),
      onChanged: onChanged,
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';

// Palette : noir doux + vert menthe.
const kBgTop = Color(0xFF0B0C10);
const kBgBottom = Color(0xFF0B0C10);
const kPanel = Color(0xFF16181F);
const kPanelLight = Color(0xFF20232C);
const kLine = Color(0xFF2A2E39);
const kAccent = Color(0xFF2EE6A6);
const kOnAccent = Color(0xFF00231A);
const kText = Colors.white;
const kMuted = Color(0xFF9A9FAD);

const kBgGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [kBgTop, kBgBottom],
);

/// Full-screen background used on every screen.
class StbBackground extends StatelessWidget {
  final Widget child;
  const StbBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(gradient: kBgGradient),
      child: SafeArea(child: child),
    );
  }
}

class StbLogo extends StatelessWidget {
  final double size;
  const StbLogo({super.key, this.size = 26});

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(children: [
        const TextSpan(text: 'ZTR', style: TextStyle(color: kText)),
        const TextSpan(text: ' TV', style: TextStyle(color: kAccent)),
      ]),
      style: TextStyle(
          fontSize: size, fontWeight: FontWeight.w800, letterSpacing: -0.5),
    );
  }
}

/// Live clock + date, like on a set-top box.
class StbClock extends StatefulWidget {
  final bool showDate;
  const StbClock({super.key, this.showDate = true});

  @override
  State<StbClock> createState() => _StbClockState();
}

class _StbClockState extends State<StbClock> {
  late Timer _t;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  static const _days = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim'];
  static const _months = [
    'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin',
    'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(hhmm(_now),
            style: const TextStyle(
                color: kText, fontSize: 22, fontWeight: FontWeight.w700)),
        if (widget.showDate)
          Text(
              '${_days[_now.weekday - 1]} ${_now.day} ${_months[_now.month - 1]} ${_now.year}',
              style: const TextStyle(color: kMuted, fontSize: 12)),
      ],
    );
  }
}

String hhmm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Top bar of the inner pages: round back button and a large title.
class StbTopBar extends StatelessWidget {
  final String? title;
  final bool back;
  final List<Widget> actions;
  const StbTopBar(
      {super.key, this.title, this.back = true, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
      child: Row(
        children: [
          if (back) ...[
            RoundButton(
                icon: Icons.arrow_back_rounded,
                tooltip: 'Retour',
                onTap: () => Navigator.maybePop(context)),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Text(title ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: kText,
                    fontSize: 24,
                    letterSpacing: -0.5,
                    fontWeight: FontWeight.w800)),
          ),
          ...actions,
        ],
      ),
    );
  }
}

class RoundButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color color;
  const RoundButton(
      {super.key,
      required this.icon,
      required this.tooltip,
      required this.onTap,
      this.color = kText});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: StbFocus(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          builder: (_, f) => Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
                shape: BoxShape.circle, color: f ? kAccent : kPanelLight),
            child: Icon(icon, size: 22, color: f ? kOnAccent : color),
          ),
        ),
      );
}

/// Focusable item that works with touch and with a TV remote.
class StbFocus extends StatefulWidget {
  final Widget Function(BuildContext context, bool focused) builder;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool autofocus;
  final BorderRadius borderRadius;
  final FocusNode? focusNode;

  const StbFocus({
    super.key,
    required this.builder,
    this.onTap,
    this.onLongPress,
    this.autofocus = false,
    this.focusNode,
    this.borderRadius = const BorderRadius.all(Radius.circular(10)),
  });

  @override
  State<StbFocus> createState() => _StbFocusState();
}

class _StbFocusState extends State<StbFocus> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        borderRadius: widget.borderRadius,
        focusColor: Colors.transparent,
        hoverColor: Colors.white10,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onFocusChange: (v) {
          if (v) {
            Scrollable.ensureVisible(context,
                alignment: 0.5, duration: const Duration(milliseconds: 150));
          }
          setState(() => _focused = v);
        },
        child: widget.builder(context, _focused),
      ),
    );
  }
}

/// Side-panel row (categories, channels).
class StbRow extends StatelessWidget {
  final String text;
  final String? leading;
  final Widget? leadingWidget;
  final Widget? trailing;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool autofocus;

  const StbRow({
    super.key,
    required this.text,
    this.leading,
    this.leadingWidget,
    this.trailing,
    this.selected = false,
    this.onTap,
    this.onLongPress,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    return StbFocus(
      autofocus: autofocus,
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(12),
      builder: (context, focused) {
        final hi = focused;
        final bg = hi
            ? kAccent
            : selected
                ? kPanelLight
                : Colors.transparent;
        final fg = hi ? kOnAccent : (selected ? kAccent : kText);
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              if (leading != null)
                SizedBox(
                  width: 42,
                  child: Text(leading!,
                      style: TextStyle(
                          color: hi ? kOnAccent : kMuted,
                          fontSize: 13,
                          fontWeight: FontWeight.w600)),
                ),
              if (leadingWidget != null) ...[
                leadingWidget!,
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: fg,
                        fontSize: 15,
                        fontWeight:
                            selected || hi ? FontWeight.w700 : FontWeight.w500)),
              ),
              if (trailing != null) trailing!,
            ],
          ),
        );
      },
    );
  }
}

class StbPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const StbPanel(
      {super.key, required this.child, this.padding = const EdgeInsets.all(6)});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: kPanel,
        borderRadius: BorderRadius.circular(20),
      ),
      child: child,
    );
  }
}

/// Channel logo / poster from the network with a neutral fallback.
class NetImage extends StatelessWidget {
  final String? url;
  final double width;
  final double height;
  final IconData fallback;
  final BoxFit fit;

  const NetImage({
    super.key,
    required this.url,
    required this.width,
    required this.height,
    this.fallback = Icons.live_tv,
    this.fit = BoxFit.contain,
  });

  @override
  Widget build(BuildContext context) {
    final ph = Container(
      width: width,
      height: height,
      color: kPanelLight,
      alignment: Alignment.center,
      child: Icon(fallback, color: kMuted, size: (height * 0.45).clamp(14.0, 48.0)),
    );
    final u = url;
    if (u == null || u.isEmpty || !u.startsWith('http')) return ph;
    return Image.network(
      u,
      // Decoded at display size: keeps memory low on TV boxes.
      cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round(),
      width: width,
      height: height,
      fit: fit,
      errorBuilder: (_, __, ___) => ph,
      loadingBuilder: (c, child, p) => p == null ? child : ph,
    );
  }
}

class StbMessage extends StatelessWidget {
  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  const StbMessage(
      {super.key,
      required this.icon,
      required this.text,
      this.action,
      this.onAction});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 52, color: kMuted),
            const SizedBox(height: 14),
            Text(text,
                textAlign: TextAlign.center,
                style: const TextStyle(color: kText, fontSize: 16)),
            if (action != null) ...[
              const SizedBox(height: 18),
              FilledButton(
                autofocus: true,
                style: FilledButton.styleFrom(
                    backgroundColor: kAccent, foregroundColor: kOnAccent),
                onPressed: onAction,
                child: Text(action!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class StbLoading extends StatelessWidget {
  final String? text;
  const StbLoading({super.key, this.text});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(color: kAccent),
          if (text != null) ...[
            const SizedBox(height: 14),
            Text(text!, style: const TextStyle(color: kMuted)),
          ],
        ],
      ),
    );
  }
}

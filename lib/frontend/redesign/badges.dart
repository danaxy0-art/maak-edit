import 'package:flutter/material.dart';

import '../../backend/services/volunteer_stats_service.dart';
import '../design/components.dart';
import '../design/tokens.dart';
import 'feedback.dart';

// Volunteer participation badges (Sprint 4 US3, US4). The level is derived in
// the database (20261126110000_volunteer_badges.sql); this only displays it.

/// Shown next to badges so "Expert" is not read as a medical qualification.
const badgeMeaning =
    'Badges count the help seekers a volunteer has supported on Ma\'ak. They are not a medical qualification.';

/// Chip background per level. Text is always ink and always carries the
/// level, so colour is never the only cue (ink on each keeps 4.5:1 or more).
Color _background(BadgeLevel level) => switch (level) {
  BadgeLevel.beginner => const Color(0xFFE6F2DC),
  BadgeLevel.intermediate => const Color(0xFFFDE8D2),
  BadgeLevel.expert => const Color(0xFFFDDDE0),
};

// Ladybug life cycle: worm (Beginner), larva (Intermediate), adult (Expert).
const _wormGreen = Color(0xFF5E9E3E);
const _wormLight = Color(0xFF9CCB6E);
const _bugBlack = Color(0xFF2A2A32);
const _larvaOrange = Color(0xFFF08A24);
const _ladybugRed = Color(0xFFD7263D);

/// The life-cycle stage drawn for a badge level. Decorative: the label next
/// to it names the level.
class BadgeIcon extends StatelessWidget {
  final BadgeLevel level;
  final double size;

  /// Greyed out for a stage not reached yet.
  final bool dimmed;
  const BadgeIcon(this.level, {super.key, this.size = 16, this.dimmed = false});

  @override
  Widget build(BuildContext context) {
    Widget icon = CustomPaint(
      size: Size.square(size),
      painter: _LifeCyclePainter(level),
    );
    if (dimmed) {
      icon = Opacity(
        opacity: 0.35,
        child: ColorFiltered(
          colorFilter: const ColorFilter.matrix([
            0.33, 0.33, 0.33, 0, 0, //
            0.33, 0.33, 0.33, 0, 0, //
            0.33, 0.33, 0.33, 0, 0, //
            0, 0, 0, 1, 0,
          ]),
          child: icon,
        ),
      );
    }
    return ExcludeSemantics(child: icon);
  }
}

/// Draws on a 24 x 24 grid scaled to the widget size.
class _LifeCyclePainter extends CustomPainter {
  final BadgeLevel level;
  const _LifeCyclePainter(this.level);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    switch (level) {
      case BadgeLevel.beginner:
        _worm(canvas);
      case BadgeLevel.intermediate:
        _larva(canvas);
      case BadgeLevel.expert:
        _ladybug(canvas);
    }
  }

  static Paint _fill(Color c) => Paint()
    ..color = c
    ..isAntiAlias = true;

  static Paint _stroke(Color c, double w) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..isAntiAlias = true;

  /// A small wriggling green worm.
  static void _worm(Canvas canvas) {
    final body = Path()
      ..moveTo(3.5, 16.5)
      ..cubicTo(7, 9.5, 10.5, 21, 14.5, 13.5);
    canvas.drawPath(body, _stroke(_wormGreen, 5.5));
    // Segment marks.
    for (final p in const [Offset(6.6, 14.6), Offset(10.4, 15.6)]) {
      canvas.drawCircle(p, 0.9, _fill(_wormLight));
    }
    // Head.
    canvas.drawCircle(const Offset(17.2, 11.2), 3.6, _fill(_wormGreen));
    canvas.drawCircle(const Offset(18.3, 10.3), 0.95, _fill(_bugBlack));
  }

  /// The ladybug larva: long dark tapered body, orange spots, six legs.
  static void _larva(Canvas canvas) {
    final legs = _stroke(_bugBlack, 1.3);
    for (final x in const [11.0, 14.5, 17.5]) {
      canvas.drawLine(Offset(x, 9.5), Offset(x + 0.8, 6), legs);
      canvas.drawLine(Offset(x, 14.5), Offset(x + 0.8, 18), legs);
    }
    final body = Path()
      ..moveTo(2.5, 12)
      ..quadraticBezierTo(8, 8.6, 15, 8.3)
      ..quadraticBezierTo(19.5, 8.6, 19.5, 12)
      ..quadraticBezierTo(19.5, 15.4, 15, 15.7)
      ..quadraticBezierTo(8, 15.4, 2.5, 12)
      ..close();
    canvas.drawPath(body, _fill(_bugBlack));
    canvas.drawCircle(const Offset(20.6, 12), 2.3, _fill(_bugBlack));
    final spot = _fill(_larvaOrange);
    canvas.drawCircle(const Offset(8.5, 12), 1.2, spot);
    canvas.drawCircle(const Offset(13.5, 10.4), 1.15, spot);
    canvas.drawCircle(const Offset(13.5, 13.6), 1.15, spot);
  }

  /// The adult ladybug: red shell, black spots, head and antennae.
  static void _ladybug(Canvas canvas) {
    final dark = _stroke(_bugBlack, 1.3);
    // Antennae and legs.
    canvas.drawLine(const Offset(10.8, 3.6), const Offset(8.6, 1.2), dark);
    canvas.drawLine(const Offset(13.2, 3.6), const Offset(15.4, 1.2), dark);
    for (final y in const [10.5, 14.0, 17.5]) {
      canvas.drawLine(Offset(6, y), Offset(2.6, y + 0.8), dark);
      canvas.drawLine(Offset(18, y), Offset(21.4, y + 0.8), dark);
    }
    // Head.
    canvas.drawCircle(const Offset(12, 6), 3.4, _fill(_bugBlack));
    canvas.drawCircle(const Offset(10.7, 5.2), 0.65, _fill(Colors.white));
    canvas.drawCircle(const Offset(13.3, 5.2), 0.65, _fill(Colors.white));
    // Shell, wing split and spots.
    canvas.drawCircle(const Offset(12, 14), 7.8, _fill(_ladybugRed));
    canvas.drawLine(const Offset(12, 6.6), const Offset(12, 21.6), dark);
    final spot = _fill(_bugBlack);
    canvas.drawCircle(const Offset(8.6, 11.4), 1.6, spot);
    canvas.drawCircle(const Offset(15.4, 11.4), 1.6, spot);
    canvas.drawCircle(const Offset(8.4, 16.6), 1.4, spot);
    canvas.drawCircle(const Offset(15.6, 16.6), 1.4, spot);
  }

  @override
  bool shouldRepaint(_LifeCyclePainter old) => old.level != level;
}

/// "Intermediate badge" pill with its life-cycle icon. Tap it for a small
/// message saying how many help seekers the badge takes.
class BadgeChip extends StatelessWidget {
  final BadgeLevel level;
  const BadgeChip(this.level, {super.key});
  @override
  Widget build(BuildContext context) {
    return _BadgeRequirementTip(
      level: level,
      child: Semantics(
        label: '${level.label} participation badge',
        excludeSemantics: true,
        child: Container(
          key: ValueKey('badge_${level.name}'),
          padding: const EdgeInsetsDirectional.fromSTEB(6, 3, 10, 3),
          decoration: BoxDecoration(
            color: _background(level),
            borderRadius: BorderRadius.circular(MaakRadius.pill),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              BadgeIcon(level, size: 18),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  '${level.label} badge',
                  overflow: TextOverflow.ellipsis,
                  style: MaakText.caption.copyWith(
                    color: MaakColors.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The badge picture alone, no text: a tinted circle with the life-cycle
/// icon, a little bigger than the one in [BadgeChip]. Shown to the left of
/// the "Volunteer" chip on a volunteer's profile. Tap it for the same small
/// message as the chip (how many help seekers the badge takes); screen
/// readers hear the badge name.
class BadgeAvatar extends StatelessWidget {
  final BadgeLevel level;
  final double size;
  const BadgeAvatar(this.level, {super.key, this.size = 34});
  @override
  Widget build(BuildContext context) => _BadgeRequirementTip(
    level: level,
    child: Semantics(
      label: '${level.label} participation badge',
      excludeSemantics: true,
      child: Container(
        key: ValueKey('badge_avatar_${level.name}'),
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _background(level),
          shape: BoxShape.circle,
        ),
        child: BadgeIcon(level, size: size * .72),
      ),
    ),
  );
}

/// Volunteer home page: the next badge and how many more help seekers it
/// takes ("Help 3 more help seekers to earn this badge"), with a progress
/// bar. At the highest badge it says so. Hidden while loading fails quietly:
/// the home page should not show an error card for this.
class HomeBadgeCard extends StatefulWidget {
  /// Test hook; defaults to the server.
  final Future<BadgeProgress?> Function()? load;
  const HomeBadgeCard({super.key, this.load});
  @override
  State<HomeBadgeCard> createState() => _HomeBadgeCardState();
}

class _HomeBadgeCardState extends State<HomeBadgeCard> {
  late final Future<BadgeProgress?> _future =
      (widget.load ?? VolunteerStatsService.myBadgeProgress)();

  /// "Help 3 more help seekers to earn this badge."
  static String message(BadgeProgress p) {
    final nextMin = p.nextMin;
    if (p.next == null || nextMin == null) {
      return 'You have earned the highest badge. Thank you for your support.';
    }
    final left = (nextMin - p.supported).clamp(1, 1 << 30);
    return left == 1
        ? 'Help 1 more help seeker to earn this badge.'
        : 'Help $left more help seekers to earn this badge.';
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<BadgeProgress?>(
    future: _future,
    builder: (context, snapshot) {
      final p = snapshot.data;
      if (snapshot.hasError || p == null) return const SizedBox.shrink();
      final level = p.next ?? p.badge ?? BadgeLevel.expert;
      final toward = p.towardNext;
      return SoftCard(
        key: const ValueKey('home_badge_card'),
        child: Row(
          children: [
            _BadgeRequirementTip(
              level: level,
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: _background(level),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: BadgeIcon(level, size: 34),
              ),
            ),
            const SizedBox(width: MaakSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.next == null
                        ? '${level.label} badge'
                        : 'Next: ${level.label} badge',
                    style: MaakText.itemTitle,
                  ),
                  const SizedBox(height: 4),
                  Text(message(p), style: MaakText.body.copyWith(fontSize: 13)),
                  if (toward != null) ...[
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(MaakRadius.pill),
                      child: LinearProgressIndicator(
                        value: toward,
                        minHeight: 6,
                        color: MaakColors.coralDeep,
                        backgroundColor: MaakColors.fill,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// The signed-in volunteer's life-cycle stages and progress to the next one,
/// for their own profile. Shows nothing for other members.
class MyBadgeProgressCard extends StatefulWidget {
  /// Test hook; defaults to the server.
  final Future<BadgeProgress?> Function()? load;
  const MyBadgeProgressCard({super.key, this.load});
  @override
  State<MyBadgeProgressCard> createState() => _MyBadgeProgressCardState();
}

class _MyBadgeProgressCardState extends State<MyBadgeProgressCard> {
  late Future<BadgeProgress?> _future;

  @override
  void initState() {
    super.initState();
    _future = _fetch();
  }

  Future<BadgeProgress?> _fetch() =>
      (widget.load ?? VolunteerStatsService.myBadgeProgress)();

  // Block body: an arrow would hand the new Future to setState.
  void _retry() => setState(() {
    _future = _fetch();
  });

  static String _people(int n) => n == 1 ? '1 help seeker' : '$n help seekers';

  /// The one progress sentence, shown from the info button.
  static String progressText(BadgeProgress p) {
    final next = p.next, nextMin = p.nextMin;
    if (p.badge == null) {
      return 'No badge yet. Support your first help seeker to earn the Beginner badge.';
    }
    if (next == null || nextMin == null) {
      return 'You have supported ${_people(p.supported)}. This is the highest badge.';
    }
    final left = nextMin - p.supported;
    return 'You have supported ${_people(p.supported)}. ${left == 1 ? '1 more' : '$left more'} to earn the ${next.label} badge.';
  }

  static const countsOnce = 'Each help seeker counts once.';
  static const notMedical =
      'Participation badges are not a medical qualification.';

  /// The info popup: the progress sentence, how help seekers are counted,
  /// and what a badge does not mean.
  static String infoText(BadgeProgress p) =>
      '${progressText(p)}\n$countsOnce\n$notMedical';

  @override
  Widget build(BuildContext context) => FutureBuilder<BadgeProgress?>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return _card(
          Row(
            children: [
              Expanded(
                child: Text(
                  'Could not load your badge. ${friendlyError(snapshot.error!)}',
                  style: MaakText.caption,
                ),
              ),
              TextButton(onPressed: _retry, child: const Text('Retry')),
            ],
          ),
        );
      }
      if (snapshot.connectionState != ConnectionState.done) {
        return Padding(
          padding: const EdgeInsets.only(bottom: MaakSpace.md),
          child: Semantics(
            label: 'Loading your badge',
            child: SkeletonBlock(height: 120),
          ),
        );
      }
      final p = snapshot.data;
      if (p == null) return const SizedBox.shrink();
      return _card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Flexible(
                  child: Text(
                    'My participation badge',
                    style: MaakText.itemTitle,
                  ),
                ),
                _InfoButton(infoText(p)),
              ],
            ),
            const SizedBox(height: MaakSpace.md),
            _LifeCycle(p),
          ],
        ),
      );
    },
  );

  Widget _card(Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: MaakSpace.md),
    child: SoftCard(
      key: const ValueKey('my_badge_card'),
      padding: const EdgeInsets.all(MaakSpace.lg),
      child: child,
    ),
  );
}

/// The "i" next to the badge: a real button (focusable, Enter/Space or a
/// tap opens it, 48 × 48 target around an 18 px icon) that shows [message]
/// in a popup. Screen readers announce it as "About your badge" with the
/// popup text.
class _InfoButton extends StatelessWidget {
  final String message;
  const _InfoButton(this.message);
  @override
  Widget build(BuildContext context) => Tooltip(
    key: const ValueKey('badge_progress_info'),
    message: message,
    // Opened by the button below, so a keyboard opens it the same way.
    triggerMode: TooltipTriggerMode.manual,
    preferBelow: true,
    margin: const EdgeInsets.symmetric(horizontal: MaakSpace.xl),
    padding: const EdgeInsets.all(MaakSpace.md),
    decoration: BoxDecoration(
      color: MaakColors.ink,
      borderRadius: BorderRadius.circular(MaakRadius.card / 1.5),
    ),
    textStyle: MaakText.caption.copyWith(color: Colors.white, height: 1.4),
    // The text is announced with the button (below), not a second time.
    excludeFromSemantics: true,
    child: Builder(
      // Opened on purpose, the popup stays until dismissed (readable at any
      // pace): a tap anywhere else, or Escape, closes it.
      builder: (context) => TapRegion(
        onTapOutside: (_) => Tooltip.dismissAllToolTips(),
        // One node for screen readers: "About your badge", button, then
        // the popup text as its hint.
        child: MergeSemantics(
          child: Semantics(
            label: 'About your badge',
            hint: message,
            child: IconButton(
              key: const ValueKey('badge_progress_info_button'),
              onPressed: () => context
                  .findAncestorStateOfType<TooltipState>()
                  ?.ensureTooltipVisible(),
              iconSize: 18,
              color: MaakColors.muted,
              // Standard 48 × 48 touch target; the icon itself stays 18 px.
              constraints: const BoxConstraints(
                minWidth: kMinInteractiveDimension,
                minHeight: kMinInteractiveDimension,
              ),
              // Named by the Semantics above; the icon itself is decorative.
              icon: const Icon(Icons.info_outline_rounded),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Worm -> larva -> ladybug in a row. Reached stages are in colour, the
/// current one is ringed, and the link to the next stage fills with progress.
class _LifeCycle extends StatelessWidget {
  final BadgeProgress progress;
  const _LifeCycle(this.progress);

  static const _accent = Color(0xFFC24D5A);
  static const _stage = {
    BadgeLevel.beginner: 'Worm',
    BadgeLevel.intermediate: 'Larva',
    BadgeLevel.expert: 'Ladybug',
  };

  @override
  Widget build(BuildContext context) {
    final current = progress.badge;
    final reached = current?.index ?? -1;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final level in BadgeLevel.values) ...[
          if (level.index > 0) Expanded(child: _link(level, reached)),
          _node(level, reached, level == current),
        ],
      ],
    );
  }

  /// The home card's orb colours (MaakGradients.orb), run along the line.
  static const _lineGradient = LinearGradient(
    begin: AlignmentDirectional.centerStart,
    end: AlignmentDirectional.centerEnd,
    colors: [MaakColors.orbPink, MaakColors.orbBlush, MaakColors.orbPeach],
    stops: [0, .48, 1],
  );

  /// The line leading into [level]'s stage: grey track, gradient fill.
  Widget _link(BadgeLevel level, int reached) {
    final nextMin = progress.nextMin;
    final double filled;
    if (level.index <= reached) {
      filled = 1;
    } else if (level == progress.next) {
      // From the current badge's threshold, not from zero: just after
      // reaching a badge the line to the next one starts empty.
      filled = progress.towardNext ?? 0;
    } else {
      filled = 0;
    }
    Widget line = Container(
      height: 8,
      color: MaakColors.fill,
      alignment: AlignmentDirectional.centerStart,
      child: FractionallySizedBox(
        key: ValueKey('link_${level.name}'),
        widthFactor: filled,
        heightFactor: 1,
        child: const DecoratedBox(
          decoration: BoxDecoration(gradient: _lineGradient),
        ),
      ),
    );
    if (level == progress.next && nextMin != null && nextMin > 0) {
      line = Semantics(
        container: true,
        label:
            'Progress to the ${level.label} badge: ${progress.supported} of $nextMin help seekers supported',
        excludeSemantics: true,
        child: line,
      );
    }
    return Padding(
      // Centred on the 56 px circles.
      padding: const EdgeInsets.fromLTRB(0, 24, 0, 0),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(MaakRadius.pill),
        child: line,
      ),
    );
  }

  Widget _node(BadgeLevel level, int reached, bool isCurrent) {
    final earned = level.index <= reached;
    final status = isCurrent
        ? 'your current badge'
        : (earned ? 'earned' : 'not earned yet');
    return _BadgeRequirementTip(
      level: level,
      stage: _stage[level],
      child: Semantics(
      container: true,
      label: '${_stage[level]}, ${level.label} badge, $status',
      excludeSemantics: true,
      // Fixed width so the links between stages always get room.
      child: SizedBox(
        width: 76,
        child: Column(
          key: ValueKey('stage_${level.name}'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: earned ? _background(level) : MaakColors.fill,
                border: Border.all(
                  color: isCurrent ? _accent : Colors.transparent,
                  width: 2,
                ),
                boxShadow: isCurrent
                    ? [
                        BoxShadow(
                          color: _accent.withValues(alpha: 0.18),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : null,
              ),
              child: BadgeIcon(level, size: 34, dimmed: !earned),
            ),
            const SizedBox(height: 6),
            Text(
              _stage[level]!,
              textAlign: TextAlign.center,
              style: MaakText.caption.copyWith(
                color: earned ? MaakColors.ink : MaakColors.muted,
                fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            Text(
              level.label,
              textAlign: TextAlign.center,
              style: MaakText.caption.copyWith(
                fontSize: 11,
                color: MaakColors.muted,
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

/// Tap (or long-press) a badge for a small message, styled like the progress
/// card's "i" button, saying how many help seekers the badge takes. The
/// numbers come from volunteer_badge_levels, which administrators can change;
/// screen readers read the message as the badge's tooltip.
class _BadgeRequirementTip extends StatelessWidget {
  final BadgeLevel level;

  /// Life-cycle stage name (Worm, Larva, Ladybug) when shown with the stages.
  final String? stage;
  final Widget child;
  const _BadgeRequirementTip({
    required this.level,
    required this.child,
    this.stage,
  });

  static String message(BadgeLevel level, int needed, {String? stage}) {
    final name = stage == null
        ? '${level.label} badge'
        : '$stage (${level.label} badge)';
    return needed == 1
        ? '$name: support your first help seeker to earn it.'
        : '$name: support $needed different help seekers to earn it.';
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<Map<BadgeLevel, int>>(
        future: VolunteerStatsService.badgeThresholds(),
        builder: (context, snapshot) {
          final needed = (snapshot.data ??
              VolunteerStatsService.defaultBadgeThresholds)[level]!;
          return Tooltip(
            key: ValueKey('badge_requirement_${level.name}'),
            message: message(level, needed, stage: stage),
            triggerMode: TooltipTriggerMode.tap,
            showDuration: const Duration(seconds: 6),
            preferBelow: true,
            margin: const EdgeInsets.symmetric(horizontal: MaakSpace.xl),
            padding: const EdgeInsets.all(MaakSpace.md),
            decoration: BoxDecoration(
              color: MaakColors.ink,
              borderRadius: BorderRadius.circular(MaakRadius.card / 1.5),
            ),
            textStyle: MaakText.caption.copyWith(
              color: Colors.white,
              height: 1.4,
            ),
            child: child,
          );
        },
      );
}

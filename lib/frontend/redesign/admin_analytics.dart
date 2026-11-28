part of 'admin.dart';

/// Period options for the activity part of the dashboard.
enum _AnalyticsRange { week, month, all }

extension on _AnalyticsRange {
  /// p_days for admin_get_analytics_dashboard (null = all time).
  int? get days => switch (this) {
    _AnalyticsRange.week => 7,
    _AnalyticsRange.month => 30,
    _AnalyticsRange.all => null,
  };
}

/// Admin analytics.
///
/// The page has two parts:
///  1. Overall totals first (users, connections, applications, moderation
///     status). They are loaded once, with no date range, and do not change
///     when another period is chosen; pull to refresh or the refresh button
///     reloads them.
///  2. The period buttons (7 days, 30 days, All time), then the activity that
///     follows the chosen period (growth, sessions, calls, reports and
///     appeals, ratings). Only this part reloads when the period changes, and
///     it keeps showing the previous numbers until the new ones arrive.
///
/// Styling uses the shared admin pieces (SurfaceCard, SectionTitle, IconBadge,
/// _FilterBar) and MaakColors, like the rest of the app.
class AdminAnalyticsPage extends StatefulWidget {
  const AdminAnalyticsPage({super.key});

  @override
  State<AdminAnalyticsPage> createState() => _AdminAnalyticsPageState();
}

class _AdminAnalyticsPageState extends State<AdminAnalyticsPage> {
  // Same red as the star rating elsewhere in the app (ratings.dart).
  static const _star = Color(0xFFC24D5A);
  static const _volunteerColor = MaakColors.coral;
  static const _seekerColor = MaakColors.orbPeach;

  _AnalyticsRange _range = _AnalyticsRange.all;

  Map<String, dynamic>? _overall;
  Object? _overallError;
  bool _overallLoading = true;

  Map<String, dynamic>? _period;
  Object? _periodError;
  bool _periodLoading = true;
  // Only the latest period request may update the page.
  int _periodRequest = 0;

  @override
  void initState() {
    super.initState();
    // After the first frame (which shows the loading spinners), because
    // _refresh calls setState.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refresh();
    });
  }

  Future<Map<String, dynamic>> _fetch(int? days) =>
      SupabaseService.getAdminAnalytics(days: days);

  /// Reloads both parts (pull to refresh, refresh button, Try again).
  Future<void> _refresh() async {
    setState(() {
      _overallLoading = true;
      _overallError = null;
    });
    final overall = _fetch(null);
    // "All time" uses the same numbers, so it shares the request.
    final period = _loadPeriod(
      reuse: _range == _AnalyticsRange.all ? overall : null,
    );
    try {
      final data = await overall;
      if (mounted) setState(() => _overall = data);
    } catch (e) {
      if (mounted) setState(() => _overallError = e);
    } finally {
      if (mounted) setState(() => _overallLoading = false);
    }
    await period;
  }

  Future<void> _loadPeriod({Future<Map<String, dynamic>>? reuse}) async {
    final request = ++_periodRequest;
    setState(() {
      _periodLoading = true;
      _periodError = null;
    });
    try {
      final data = await (reuse ?? _fetch(_range.days));
      if (mounted && request == _periodRequest) {
        setState(() => _period = data);
      }
    } catch (e) {
      if (mounted && request == _periodRequest) {
        setState(() => _periodError = e);
      }
    } finally {
      if (mounted && request == _periodRequest) {
        setState(() => _periodLoading = false);
      }
    }
  }

  void _changeRange(_AnalyticsRange range) {
    if (_range == range) return;
    setState(() => _range = range);
    _loadPeriod();
  }

  Map<String, dynamic> _section(Map<String, dynamic>? data, String key) =>
      Map<String, dynamic>.from(data?[key] as Map? ?? const {});

  int _number(Map<String, dynamic> data, String key) =>
      (data[key] as num?)?.toInt() ?? 0;

  String _duration(int seconds) {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final remaining = seconds % 60;
    if (hours > 0) return '${hours}h ${minutes}m';
    if (minutes > 0) return '${minutes}m ${remaining}s';
    return '${remaining}s';
  }

  @override
  Widget build(BuildContext context) => BotanicalScaffold(
    body: SafeArea(
      child: _AdminResponsiveBody(
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(20),
            children: [
              LogoHeader(
                trailing: IconButton(
                  tooltip: 'Refresh analytics',
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh),
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Platform analytics',
                style: TextStyle(
                  fontFamily: 'DMSans',
                  fontSize: 27,
                  fontWeight: FontWeight.w700,
                  color: MaakColors.ink,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Monitor platform activity and performance.',
                style: TextStyle(color: AppColors.textMuted, height: 1.5),
              ),
              const SizedBox(height: 4),
              ..._overallPart(),
              const SectionTitle('Activity'),
              _FilterBar<_AnalyticsRange>(
                keyPrefix: 'analytics_range',
                options: const {
                  _AnalyticsRange.week: '7 days',
                  _AnalyticsRange.month: '30 days',
                  _AnalyticsRange.all: 'All time',
                },
                selected: _range,
                onChanged: _changeRange,
              ),
              // Thin bar while new period numbers load; the old ones stay.
              SizedBox(
                height: 14,
                child: _periodLoading && _period != null
                    ? const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: LinearProgressIndicator(
                          minHeight: 2,
                          color: MaakColors.coral,
                          backgroundColor: MaakColors.blush,
                        ),
                      )
                    : null,
              ),
              ..._periodPart(),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _loading() => const Padding(
    padding: EdgeInsets.all(32),
    child: Center(child: CircularProgressIndicator(color: MaakColors.coral)),
  );

  // ---------------------------------------------------------------------------
  // 1. Overall totals (no date range)
  // ---------------------------------------------------------------------------
  List<Widget> _overallPart() {
    if (_overall == null) {
      if (_overallLoading) return [_loading()];
      return [
        EmptyState(
          'Could not load analytics',
          friendlyError(_overallError ?? 'Unknown error'),
          retry: _refresh,
        ),
      ];
    }
    final users = _section(_overall, 'users');
    final connections = _section(_overall, 'connections');
    final applications = _section(_overall, 'applications');
    final safety = _section(_overall, 'safety');
    final volunteers = _number(users, 'volunteers');
    final seekers = _number(users, 'help_seekers');

    return [
      const SectionTitle('Users'),
      SurfaceCard(
        key: const ValueKey('analytics_users'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _summary(
              'Registered users',
              _number(users, 'registered'),
              Icons.people_outline,
            ),
            const SizedBox(height: 16),
            _distributionBar(volunteers, seekers),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _legend('Volunteers', volunteers, _volunteerColor),
                ),
                Expanded(
                  child: _legend('Help Seekers', seekers, _seekerColor),
                ),
              ],
            ),
            const Divider(height: 28, color: MaakColors.border),
            _tiles(
              'Active accounts',
              _number(users, 'active').toString(),
              Icons.person_outline,
              'Deactivated',
              _number(users, 'deactivated').toString(),
              Icons.person_off_outlined,
            ),
            const SizedBox(height: 8),
            _tiles(
              'Active volunteers',
              _number(users, 'active_volunteers').toString(),
              Icons.volunteer_activism_outlined,
              'Active help seekers',
              _number(users, 'active_help_seekers').toString(),
              Icons.favorite_border,
            ),
          ],
        ),
      ),
      const SectionTitle('Connections'),
      SurfaceCard(
        key: const ValueKey('analytics_connections'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _summary(
              'Support requests',
              _number(connections, 'total'),
              Icons.handshake_outlined,
            ),
            const Divider(height: 28, color: MaakColors.border),
            _tiles(
              'Active',
              _number(connections, 'active').toString(),
              Icons.link,
              'Pending',
              _number(connections, 'pending').toString(),
              Icons.schedule,
            ),
            const SizedBox(height: 8),
            _tiles(
              'Ended',
              _number(connections, 'ended').toString(),
              Icons.link_off,
              'Restricted',
              _number(connections, 'restricted').toString(),
              Icons.lock_outline,
            ),
            const SizedBox(height: 6),
            _detailRow('Declined', _number(connections, 'declined')),
            _detailRow('Canceled', _number(connections, 'canceled')),
          ],
        ),
      ),
      const SectionTitle('Volunteer applications'),
      SurfaceCard(
        key: const ValueKey('analytics_applications'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _summary(
              'Applications',
              _number(applications, 'total'),
              Icons.assignment_outlined,
            ),
            const Divider(height: 28, color: MaakColors.border),
            _detailRow('Approved', _number(applications, 'approved')),
            _detailRow('Pending review', _number(applications, 'pending')),
            _detailRow('Rejected', _number(applications, 'rejected')),
          ],
        ),
      ),
      const SectionTitle('Moderation'),
      SurfaceCard(
        key: const ValueKey('analytics_moderation'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _tiles(
              'Open reports',
              _number(safety, 'open_reports').toString(),
              Icons.flag_outlined,
              'Blocked accounts',
              _number(safety, 'blocked_accounts').toString(),
              Icons.block,
            ),
            const SizedBox(height: 6),
            _detailRow('Pending appeals', _number(safety, 'pending_appeals')),
          ],
        ),
      ),
    ];
  }

  // ---------------------------------------------------------------------------
  // 2. Activity in the chosen period
  // ---------------------------------------------------------------------------
  List<Widget> _periodPart() {
    if (_period == null) {
      if (_periodLoading) return [_loading()];
      return [
        EmptyState(
          'Could not load activity',
          friendlyError(_periodError ?? 'Unknown error'),
          retry: _loadPeriod,
        ),
      ];
    }
    final users = _section(_period, 'users');
    final sessions = _section(_period, 'sessions');
    final calls = _section(_period, 'calls');
    final safety = _section(_period, 'safety');
    final ratings = _section(_period, 'ratings');
    final growth = (_period!['growth'] as List? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    final average = (ratings['average'] as num?)?.toDouble();

    return [
      if (_periodError != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            'Could not update the activity. ${friendlyError(_periodError!)}',
            style: const TextStyle(fontSize: 12, color: AppColors.error),
          ),
        ),
      const SectionTitle('User growth'),
      SurfaceCard(
        key: const ValueKey('analytics_growth'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _summary(
              'New registrations',
              _number(users, 'new_registrations'),
              Icons.person_add_alt,
            ),
            const SizedBox(height: 16),
            _growthChart(growth),
          ],
        ),
      ),
      const SectionTitle('Support sessions'),
      SurfaceCard(
        key: const ValueKey('analytics_sessions'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _summary(
              'Bookings',
              _number(sessions, 'total'),
              Icons.calendar_month_outlined,
            ),
            const Divider(height: 28, color: MaakColors.border),
            _tiles(
              'Confirmed',
              _number(sessions, 'confirmed').toString(),
              Icons.event_available,
              'Pending',
              _number(sessions, 'pending').toString(),
              Icons.schedule,
            ),
            const SizedBox(height: 6),
            _detailRow('Rejected', _number(sessions, 'rejected')),
            _detailRow('Canceled', _number(sessions, 'canceled')),
          ],
        ),
      ),
      const SectionTitle('Voice calls'),
      SurfaceCard(
        key: const ValueKey('analytics_calls'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _summary('Calls', _number(calls, 'total'), Icons.call_outlined),
            const Divider(height: 28, color: MaakColors.border),
            _tiles(
              'Connected',
              _number(calls, 'connected').toString(),
              Icons.phone_in_talk_outlined,
              'Missed',
              _number(calls, 'missed').toString(),
              Icons.call_missed,
            ),
            const SizedBox(height: 8),
            _tiles(
              'Total duration',
              _duration(_number(calls, 'total_duration_seconds')),
              Icons.timer_outlined,
              'Average duration',
              _duration(_number(calls, 'average_duration_seconds')),
              Icons.av_timer,
            ),
          ],
        ),
      ),
      const SectionTitle('Reports and appeals'),
      SurfaceCard(
        key: const ValueKey('analytics_reports'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _summary(
              'Reports',
              _number(safety, 'total_reports'),
              Icons.flag_outlined,
            ),
            const Divider(height: 28, color: MaakColors.border),
            _detailRow('Reviewed', _number(safety, 'reviewed_reports')),
            _detailRow('Dismissed', _number(safety, 'dismissed_reports')),
            _detailRow(
              'Conversation ended',
              _number(safety, 'conversation_ended_reports'),
            ),
            _detailRow('Appeals submitted', _number(safety, 'total_appeals')),
          ],
        ),
      ),
      const SectionTitle('Volunteer ratings'),
      SurfaceCard(
        key: const ValueKey('analytics_ratings'),
        child: Row(
          children: [
            const IconBadge(Icons.star_outline_rounded, size: 42),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    average == null
                        ? 'No ratings yet'
                        : '${average.toStringAsFixed(1)} / 5',
                    style: const TextStyle(
                      fontFamily: 'DMSans',
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: MaakColors.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Based on ${_number(ratings, 'total')} ratings',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            if (average != null) _stars(average),
          ],
        ),
      ),
    ];
  }

  // ---------------------------------------------------------------------------
  // Building blocks
  // ---------------------------------------------------------------------------

  /// Icon, label and the main number of a card.
  Widget _summary(String label, int value, IconData icon) => Row(
    children: [
      IconBadge(icon, size: 42),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          label,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 15,
            color: MaakColors.ink,
          ),
        ),
      ),
      Text(
        '$value',
        style: const TextStyle(
          fontFamily: 'DMSans',
          fontSize: 28,
          fontWeight: FontWeight.w700,
          color: MaakColors.ink,
        ),
      ),
    ],
  );

  /// Two equal tiles side by side.
  Widget _tiles(
    String firstLabel,
    String firstValue,
    IconData firstIcon,
    String secondLabel,
    String secondValue,
    IconData secondIcon,
  ) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: _tile(firstLabel, firstValue, firstIcon)),
        const SizedBox(width: 8),
        Expanded(child: _tile(secondLabel, secondValue, secondIcon)),
      ],
    ),
  );

  Widget _tile(String label, String value, IconData icon) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: MaakColors.blush,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, color: MaakColors.icon, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: const TextStyle(
                    fontFamily: 'DMSans',
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: MaakColors.ink,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
        ),
      ],
    ),
  );

  Widget _detailRow(String label, int value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
          ),
        ),
        Text(
          '$value',
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 14,
            color: MaakColors.ink,
          ),
        ),
      ],
    ),
  );

  Widget _distributionBar(int first, int second) => ClipRRect(
    borderRadius: BorderRadius.circular(MaakRadius.pill),
    child: SizedBox(
      height: 10,
      child: first + second == 0
          ? const ColoredBox(color: MaakColors.fill)
          : Row(
              children: [
                if (first > 0)
                  Expanded(
                    flex: first,
                    child: const ColoredBox(color: _volunteerColor),
                  ),
                if (second > 0)
                  Expanded(
                    flex: second,
                    child: const ColoredBox(color: _seekerColor),
                  ),
              ],
            ),
    ),
  );

  Widget _legend(String label, int value, Color color) => Row(
    children: [
      Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          '$label ($value)',
          style: const TextStyle(fontSize: 12, color: MaakColors.ink),
        ),
      ),
    ],
  );

  Widget _stars(double average) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < 5; i++)
        Icon(
          average - i >= 1
              ? Icons.star_rounded
              : average - i >= .5
              ? Icons.star_half_rounded
              : Icons.star_outline_rounded,
          color: _star,
          size: 22,
        ),
    ],
  );

  Widget _growthChart(List<Map<String, dynamic>> growth) {
    if (growth.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: Text(
            'No registrations in this period.',
            style: TextStyle(color: AppColors.textMuted),
          ),
        ),
      );
    }
    var maximum = 1;
    for (final item in growth) {
      final count = _number(item, 'count');
      if (count > maximum) maximum = count;
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final item in growth)
            SizedBox(
              width: 52,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    '${_number(item, 'count')}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: MaakColors.ink,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Container(
                    width: 24,
                    height: 100 * _number(item, 'count') / maximum,
                    decoration: const BoxDecoration(
                      color: MaakColors.coral,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(6),
                      ),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    _shortDate(item['date'].toString()),
                    style: const TextStyle(
                      fontSize: 10,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// "2026-11-28" -> "28/11", matching the day/month dates used in the app.
  String _shortDate(String date) {
    final parts = date.length >= 10 ? date.substring(0, 10).split('-') : null;
    if (parts == null || parts.length != 3) return date;
    return '${int.tryParse(parts[2]) ?? parts[2]}/${int.tryParse(parts[1]) ?? parts[1]}';
  }
}

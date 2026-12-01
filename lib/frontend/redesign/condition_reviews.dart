import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../backend/services/supabase_service.dart';
import '../../backend/validation/other_condition_policy.dart';
import '../design/tokens.dart';
import 'app_text_field.dart';
import 'feedback.dart';
import 'ui.dart';

/// Which condition requests the review page lists.
enum ConditionRequestFilter { all, pending, accepted, linked, rejected }

/// Status of a condition request: label and badge colours.
/// Pending orange, Accepted green, Linked blue, Rejected red, Withdrawn grey.
({String label, Color background, Color text}) conditionRequestStatusStyle(
  String? status,
) => switch (status) {
  'pending' => (
    label: 'Pending',
    background: const Color(0xFFFFEBD6),
    text: const Color(0xFF8A4300),
  ),
  'accepted' => (
    label: 'Accepted',
    background: const Color(0xFFDDF2E5),
    text: MaakColors.success,
  ),
  'linked' => (
    label: 'Linked',
    background: const Color(0xFFDCEBFA),
    text: const Color(0xFF1F4E79),
  ),
  'rejected' => (
    label: 'Rejected',
    background: const Color(0xFFFDE8E8),
    text: const Color(0xFFB42318),
  ),
  'withdrawn' => (
    label: 'Withdrawn',
    background: MaakColors.pending,
    text: MaakColors.muted,
  ),
  _ => (label: 'Unknown', background: MaakColors.pending, text: MaakColors.muted),
};

class ConditionStatusBadge extends StatelessWidget {
  final String? status;
  const ConditionStatusBadge(this.status, {super.key});
  @override
  Widget build(BuildContext context) {
    final style = conditionRequestStatusStyle(status);
    return Container(
      key: ValueKey('condition_status_${status ?? 'unknown'}'),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: style.background,
        borderRadius: BorderRadius.circular(MaakRadius.pill),
      ),
      child: Text(
        style.label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: style.text,
        ),
      ),
    );
  }
}

class ConditionRequestsPage extends StatefulWidget {
  const ConditionRequestsPage({super.key});
  @override
  State<ConditionRequestsPage> createState() => _ConditionRequestsPageState();
}

class _ConditionRequestsPageState extends State<ConditionRequestsPage> {
  final Set<String> _checking = {};
  // AI results are shown only for checks run on this visit and filter: they
  // disappear when the filter changes or the page is opened again.
  final Set<String> _aiShown = {};
  ConditionRequestFilter _filter = ConditionRequestFilter.pending;
  late Future<(List<Map<String, dynamic>>, Map<String, String>)> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  /// Requests, and condition names by id (for "Linked to Diabetes").
  Future<(List<Map<String, dynamic>>, Map<String, String>)> _load() async {
    final rows = await SupabaseService.getConditionRequests();
    var names = <String, String>{};
    try {
      final conditions = await SupabaseService.getConditions(
        activeOnly: false,
      );
      names = {
        for (final c in conditions) '${c['id']}': '${c['name']}',
      };
    } catch (_) {
      // Names are a nicety; the list still works without them.
    }
    return (rows, names);
  }

  void _refresh() => setState(() { _future = _load(); });

  static bool _inFilter(Map<String, dynamic> r, ConditionRequestFilter f) =>
      switch (f) {
        ConditionRequestFilter.all => true,
        ConditionRequestFilter.pending => r['status'] == 'pending',
        ConditionRequestFilter.accepted => r['status'] == 'accepted',
        ConditionRequestFilter.linked => r['status'] == 'linked',
        ConditionRequestFilter.rejected => r['status'] == 'rejected',
      };

  Future<void> _review(Map<String, dynamic> row) async {
    try {
      final options = await SupabaseService.getConditions();
      if (!mounted) return;
      final saved = await showDialog<bool>(
        context: context,
        builder: (_) => _ReviewConditionDialog(
          request: row,
          options: options.where((c) => c['is_other'] != true).toList(),
        ),
      );
      if (saved == true && mounted) {
        showSuccess(
          context,
          row['status'] == 'pending'
              ? 'Condition decision saved.'
              : 'Decision changed.',
        );
        _refresh();
      }
    } catch (e) {
      if (mounted) showAppError(context, e);
    }
  }

  Future<void> _check(String id) async {
    if (_checking.contains(id)) return;
    setState(() => _checking.add(id));
    try {
      final message = await SupabaseService.checkConditionName(id);
      if (!mounted) return;
      _aiShown.add(id);
      showSuccess(context, message);
      _refresh();
    } catch (e) {
      if (mounted) showAppError(context, e);
    } finally {
      if (mounted) setState(() => _checking.remove(id));
    }
  }

  Future<void> _openSource(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        showAppError(context, ArgumentError('Could not open the link.'));
      }
    }
  }

  Widget _filterBar(List<Map<String, dynamic>> all) {
    int count(ConditionRequestFilter f) =>
        all.where((r) => _inFilter(r, f)).length;
    const labels = {
      ConditionRequestFilter.all: 'All',
      ConditionRequestFilter.pending: 'Pending',
      ConditionRequestFilter.accepted: 'Accepted',
      ConditionRequestFilter.linked: 'Linked',
      ConditionRequestFilter.rejected: 'Rejected',
    };
    // One line of chips. On a narrow screen the line scrolls sideways
    // instead of squeezing or wrapping. Styled by the app's chip theme.
    return SingleChildScrollView(
      key: const ValueKey('condition_request_filter'),
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final entry in labels.entries)
            Padding(
              padding: EdgeInsetsDirectional.only(
                end: entry.key == labels.keys.last ? 0 : 8,
              ),
              child: ChoiceChip(
            key: ValueKey('condition_request_filter_${entry.key.name}'),
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            label: Text('${entry.value} (${count(entry.key)})', maxLines: 1),
            selected: _filter == entry.key,
            onSelected: (_) => setState(() {
              _filter = entry.key;
              _aiShown.clear();
            }),
              ),
            ),
        ],
      ),
    );
  }

  /// The AI check's result: summary, suggestion, similar conditions and an
  /// official link. Older checks only stored a flag.
  Widget _aiPanel(Map<String, dynamic> row) {
    final summary = (row['ai_summary'] as String? ?? '').trim();
    final state = row['ai_state'] as String?;
    if (!_aiShown.contains(row['id']) ||
        row['ai_checked_at'] == null ||
        state == 'not_checked') {
      return const SizedBox.shrink();
    }
    final similar = List<String>.from(row['ai_similar'] as List? ?? const []);
    final recommendation = switch (row['ai_recommendation']) {
      'accept' => 'Accept as a new condition',
      'link' => 'Link to an existing condition',
      'reject' => 'Reject',
      'unsure' => 'Not sure, check the source',
      _ => null,
    };
    final sourceUrl = (row['ai_source_url'] as String? ?? '').trim();
    final sourceName = (row['ai_source_name'] as String? ?? '').trim();
    return Container(
      key: ValueKey('condition_ai_panel_${row['id']}'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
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
              const Icon(Icons.auto_awesome, size: 16, color: MaakColors.icon),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  state == 'warning'
                      ? 'AI check: may not be a health condition'
                      : state == 'health'
                      ? 'AI check: a health condition'
                      : 'AI check: could not decide',
                  style: MaakText.caption.copyWith(
                    color: MaakColors.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          if (summary.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(summary, style: MaakText.body.copyWith(color: MaakColors.ink)),
          ],
          if (recommendation != null) ...[
            const SizedBox(height: 8),
            Text('Suggestion: $recommendation', style: MaakText.caption),
          ],
          if (similar.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Similar existing: ${similar.join(', ')}',
              style: MaakText.caption,
            ),
          ],
          if (sourceUrl.isNotEmpty) ...[
            const SizedBox(height: 4),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: ValueKey('condition_ai_source_${row['id']}'),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => _openSource(sourceUrl),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: Text(
                  sourceName.isEmpty ? 'Official source' : sourceName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            'Advice only. You make the decision.',
            style: MaakText.caption.copyWith(fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _card(Map<String, dynamic> row, Map<String, String> names) {
    final id = row['id'] as String;
    final status = row['status'] as String?;
    final checking = _checking.contains(id);
    final decided = status == 'accepted' || status == 'linked' || status == 'rejected';
    final target = names['${row['condition_id']}'];
    final reason = (row['reason'] as String? ?? '').trim();
    return SurfaceCard(
      key: ValueKey('condition_request_$id'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  '${row['submitted_name']}',
                  style: MaakText.cardTitle,
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: ConditionStatusBadge(status),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text('Submitted by ${row['full_name'] ?? 'a member'}', style: MaakText.caption),
          if (status == 'linked' && target != null) ...[
            const SizedBox(height: 6),
            Text('Linked to $target', style: MaakText.body),
          ],
          if (status == 'accepted' && target != null) ...[
            const SizedBox(height: 6),
            Text('Added as $target', style: MaakText.body),
          ],
          if (status == 'rejected' && reason.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Reason: $reason', style: MaakText.body),
          ],
          _aiPanel(row),
          if (status == 'pending' || decided) ...[
            const SizedBox(height: 12),
            // Two short buttons that always fit on one line.
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    key: ValueKey('condition_review_$id'),
                    onPressed: checking ? null : () => _review(row),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        decided ? 'Change decision' : 'Review',
                        maxLines: 1,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    key: ValueKey('condition_ai_$id'),
                    onPressed: checking ? null : () => _check(id),
                    icon: const Icon(Icons.auto_awesome, size: 18),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        checking ? 'Checking...' : 'AI check',
                        maxLines: 1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => BotanicalScaffold(
    appBar: AppBar(title: const Text('Condition review requests')),
    body: ResponsiveBody(
      child: FutureBuilder<(List<Map<String, dynamic>>, Map<String, String>)>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return EmptyState(
              'Could not load requests',
              friendlyError(snapshot.error!),
              retry: _refresh,
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final (all, names) = snapshot.data!;
          final rows = all.where((r) => _inFilter(r, _filter)).toList();
          return RefreshIndicator(
            onRefresh: () async {
              _refresh();
              try {
                await _future;
              } catch (_) {}
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(20),
              children: [
                const Text(
                  'AI checks are advice only. Accept, link or reject each request yourself. You can change a decision later.',
                  style: MaakText.body,
                ),
                const SizedBox(height: 16),
                _filterBar(all),
                const SizedBox(height: 16),
                if (rows.isEmpty)
                  EmptyState(
                    _filter == ConditionRequestFilter.pending
                        ? 'No pending requests'
                        : 'No requests here',
                    'New Other condition names will appear here.',
                  ),
                for (final row in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: _card(row, names),
                  ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

class _ReviewConditionDialog extends StatefulWidget {
  final Map<String, dynamic> request;
  final List<Map<String, dynamic>> options;
  const _ReviewConditionDialog({required this.request, required this.options});
  @override
  State<_ReviewConditionDialog> createState() => _ReviewConditionDialogState();
}

class _ReviewConditionDialogState extends State<_ReviewConditionDialog> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _reason;
  late String _action;
  String? _target;
  bool _busy = false;
  String? _error;

  bool get _changing => widget.request['status'] != 'pending';

  @override
  void initState() {
    super.initState();
    final status = widget.request['status'] as String?;
    // Changing a decision starts from the current one.
    _action = switch (status) {
      'linked' => 'link',
      'rejected' => 'reject',
      _ => 'accept',
    };
    final current = widget.request['condition_id'] as String?;
    _target = status == 'linked' &&
            widget.options.any((c) => c['id'] == current)
        ? current
        : null;
    _name = TextEditingController(
      text: widget.request['submitted_name'] as String,
    );
    _reason = TextEditingController(
      text: status == 'rejected' ? widget.request['reason'] as String? ?? '' : '',
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await SupabaseService.reviewConditionRequest(
        widget.request['id'] as String,
        _action,
        conditionId: _target,
        name: _name.text,
        reason: _reason.text,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: Text(_changing ? 'Change decision' : 'Review condition request'),
      contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
      content: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Submitted name: ${widget.request['submitted_name']}',
                style: MaakText.body.copyWith(color: MaakColors.ink),
              ),
              if (_changing) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Text('Current decision: ', style: MaakText.caption),
                    ConditionStatusBadge(widget.request['status'] as String?),
                  ],
                ),
              ],
              const FieldLabel('Decision', requiredField: true),
              DropdownButtonFormField<String>(
                key: const ValueKey('condition_review_action'),
                initialValue: _action,
                isExpanded: true,
                items: const [
                  DropdownMenuItem(
                    value: 'accept',
                    child: Text('Accept as a new condition'),
                  ),
                  DropdownMenuItem(
                    value: 'link',
                    child: Text('Link to an existing condition'),
                  ),
                  DropdownMenuItem(value: 'reject', child: Text('Reject')),
                ],
                onChanged: _busy ? null : (v) => setState(() => _action = v!),
              ),
              if (_action == 'accept') ...[
                const FieldLabel(
                  'Canonical condition name',
                  requiredField: true,
                ),
                AppTextField(
                  controller: _name,
                  enabled: !_busy,
                  maxLength: 60,
                  validator: validateOtherCondition,
                ),
              ],
              if (_action == 'link') ...[
                // Space and a title, so the two menus read as two steps.
                const FieldLabel('Existing conditions', requiredField: true),
                DropdownButtonFormField<String>(
                  key: const ValueKey('condition_review_target'),
                  initialValue: _target,
                  isExpanded: true,
                  hint: const Text('Choose a condition'),
                  items: widget.options
                      .map(
                        (c) => DropdownMenuItem(
                          value: c['id'] as String,
                          child: Text(c['name'] as String),
                        ),
                      )
                      .toList(),
                  onChanged: _busy ? null : (v) => setState(() => _target = v),
                  validator: (v) => v == null ? 'Select a condition' : null,
                ),
              ],
              if (_action == 'reject') ...[
                const FieldLabel('Rejection reason', requiredField: true),
                AppTextField(
                  controller: _reason,
                  enabled: !_busy,
                  maxLength: 500,
                  maxLines: 3,
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Enter a rejection reason'
                      : null,
                ),
              ],
              if (_changing) ...[
                const SizedBox(height: 8),
                Text(
                  'The earlier decision is undone first: the member loses the condition it gave them.',
                  style: MaakText.caption,
                ),
              ],
              if (_error != null) FieldErrorNotice(_error!),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () => Navigator.pop(context, false),
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Cancel', maxLines: 1),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('condition_review_save'),
                      onPressed: _busy ? null : _save,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _busy ? 'Saving...' : 'Save decision',
                          maxLines: 1,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

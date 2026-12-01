import 'dart:async';

import 'package:flutter/material.dart';

import '../../backend/validation/other_condition_policy.dart';

import '../../backend/services/supabase_service.dart';
import 'app_text_field.dart';
import 'feedback.dart';
import '../theme/app_theme.dart';
import 'ui.dart';

class MultiConditionField extends StatefulWidget {
  final List<String> values;
  final ValueChanged<List<String>> onChanged;
  final bool enabled;
  final TextEditingController? otherController;
  const MultiConditionField({
    super.key,
    required this.values,
    required this.onChanged,
    this.enabled = true,
    this.otherController,
  });
  @override
  State<MultiConditionField> createState() => _MultiConditionFieldState();
}

class _MultiConditionFieldState extends State<MultiConditionField> {
  late Future<List<Map<String, dynamic>>> _future;
  Map<String, List<String>> _optionAliases = {};
  final _fallback = TextEditingController();
  TextEditingController get _other => widget.otherController ?? _fallback;
  List<Map<String, dynamic>> _options = const [];

  // Names an admin already rejected (normalized, lower case) -> answer.
  final Map<String, bool> _rejected = {};
  Timer? _rejectedCheck;

  @override
  void dispose() {
    _rejectedCheck?.cancel();
    _other.removeListener(_onOtherChanged);
    _fallback.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _future = SupabaseService.getConditions().then((rows) {
      _options = rows;
      return rows;
    });
    _other.addListener(_onOtherChanged);
  }

  static String _key(String text) =>
      normalizeOtherCondition(text).toLowerCase();

  bool _isRejected(String? text) => _rejected[_key(text ?? '')] == true;

  /// Asks the server, shortly after typing stops, whether an admin already
  /// rejected this name. Listed names and invalid text are not checked.
  void _onOtherChanged() {
    _rejectedCheck?.cancel();
    final text = _other.text;
    final key = _key(text);
    if (key.isEmpty ||
        _rejected.containsKey(key) ||
        validateOtherCondition(text) != null ||
        listedConditionFor(text, _options) != null) {
      return;
    }
    _rejectedCheck = Timer(const Duration(milliseconds: 400), () async {
      final rejected = await SupabaseService.conditionWasRejected(text);
      if (!mounted) return;
      setState(() {
        _rejected[key] = rejected;
      });
    });
  }

  Future<void> _select(
    List<String> names,
    FormFieldState<List<String>> field,
  ) async {
    final selected = widget.values.toSet();
    var query = '';
    final result = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .72,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  const Text(
                    'Select your conditions',
                    style: TextStyle(fontFamily: 'DMSans', fontSize: 24, fontWeight: FontWeight.w600),
                  ),
                  const Text('Choose all that apply (up to 20).'),
                  TextField(
                    maxLength: 100,
                    onChanged: (v) => update(() => query = v.toLowerCase()),
                    decoration: const InputDecoration(
                      hintText: 'Search conditions...',
                      prefixIcon: Icon(Icons.search),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final name in names.where(
                          (n) =>
                              n.toLowerCase().contains(query) ||
                              (_optionAliases[n] ?? []).any(
                                (alias) => alias.toLowerCase().contains(query),
                              ),
                        ))
                          CheckboxListTile(
                            title: Text(name),
                            value: selected.contains(name),
                            onChanged: (v) => update(() {
                              if (v == true && selected.length < 20) {
                                selected.add(name);
                              } else if (v == false) {
                                selected.remove(name);
                              }
                            }),
                          ),
                      ],
                    ),
                  ),
                  PrimaryButton(
                    'Save selection',
                    onPressed: () => Navigator.pop(context, selected.toList()),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (result != null && mounted) {
      field.didChange(result);
      widget.onChanged(result);
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<List<Map<String, dynamic>>>(
    future: _future,
    builder: (context, snapshot) {
      if (!snapshot.hasData || snapshot.hasError) {
        return FormField<List<String>>(
          validator: (_) => 'Load conditions before continuing.',
          builder: (_) => snapshot.hasError
              ? Column(
                  children: [
                    FieldErrorNotice(friendlyError(snapshot.error!)),
                    TextButton(
                      onPressed: () => setState(
                        () => _future = SupabaseService.getConditions(),
                      ),
                      child: const Text('Reload conditions'),
                    ),
                  ],
                )
              : const LinearProgressIndicator(),
        );
      }
      _optionAliases = {
        for (final row in snapshot.data!)
          row['name'] as String: List<String>.from(
            row['aliases'] as List? ?? [],
          ),
      };
      final active = snapshot.data!.map((r) => r['name'] as String).toList();
      // Existing disabled choices can be retained but cannot be newly added.
      final names = {...active, ...widget.values}.toList();
      return FormField<List<String>>(
        key: ValueKey(widget.values.join('|')),
        initialValue: widget.values,
        validator: (_) => widget.values.isEmpty
            ? 'Select at least one chronic condition'
            : null,
        builder: (field) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (field.hasError) FieldErrorNotice(field.errorText!),
            if (names.isEmpty)
              const FieldErrorNotice(
                'No active conditions. Please contact the administrator.',
              ),
            OutlinedButton.icon(
              onPressed: widget.enabled && names.isNotEmpty
                  ? () => _select(names, field)
                  : null,
              icon: const Icon(Icons.favorite_border),
              label: Text(
                widget.values.isEmpty
                    ? 'Select your conditions'
                    : widget.values.join(', '),
              ),
            ),
            if (widget.values.contains('Other')) ...[
              const FieldLabel('Other condition name', requiredField: true),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _other,
                builder: (context, value, child) {
                  final listedAs = listedConditionFor(
                    value.text,
                    snapshot.data!,
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppTextField(
                        controller: _other,
                        enabled: widget.enabled,
                        maxLength: 60,
                        // A name already listed (or linked earlier as an
                        // alias) is not an error: saving adds that condition.
                        // A name an admin rejected cannot be saved again.
                        validator: (v) =>
                            validateOtherCondition(v) ??
                            (listedConditionFor(v ?? '', snapshot.data!) ==
                                        null &&
                                    _isRejected(v)
                                // Empty: blocks saving and turns the border
                                // red; the red note above explains why.
                                ? ''
                                : null),
                        decoration: const InputDecoration(
                          hintText: 'Type a condition name',
                        ),
                      ),
                      if (listedAs != null)
                        Padding(
                          key: const ValueKey('other_condition_listed_hint'),
                          padding: const EdgeInsets.only(top: 6, bottom: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(Icons.check_circle_outline, size: 18),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  normalizeOtherCondition(value.text)
                                              .toLowerCase() ==
                                          listedAs.toLowerCase()
                                      ? '$listedAs is already in our list. It will be added to your conditions when you save.'
                                      : '"${normalizeOtherCondition(value.text)}" is listed as $listedAs. $listedAs will be added to your conditions when you save.',
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                            ],
                          ),
                        ),
                      // Same layout as the "is listed as" hint, in red.
                      if (listedAs == null && _isRejected(value.text))
                        Padding(
                          key: const ValueKey('other_condition_rejected_hint'),
                          padding: const EdgeInsets.only(top: 6, bottom: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.cancel_outlined,
                                size: 18,
                                color: AppColors.error,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '"${normalizeOtherCondition(value.text)}" was reviewed before and was not approved by an admin. Choose a condition from the list or type a different name.',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: AppColors.error,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
              const Text(
                'Your "Other" condition is pending admin review. If an admin approves it, it will be added to your conditions.',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ],
        ),
      );
    },
  );
}

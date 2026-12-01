import 'package:flutter/material.dart';

import '../../backend/services/supabase_service.dart';
import 'profile.dart' show EditProfilePage;

/// Asks a member to choose their conditions again after an administrator
/// deleted the only one they had (profiles.conditions_update_required,
/// 20261130120000_condition_management.sql). The flag clears itself once
/// they save a real condition.
class ConditionsUpdatePrompt {
  ConditionsUpdatePrompt._();

  /// Shown once per app start, so "Later" is respected until next time.
  static bool _shownThisRun = false;

  /// Test hook.
  static void resetForTest() => _shownThisRun = false;

  static String message(Map prompt) {
    final removed = (prompt['removed_condition_name'] as String? ?? '').trim();
    return removed.isEmpty
        ? 'A condition was removed from Ma\'ak and it was the only one on your profile. Choose your conditions again so we can match you with the right people.'
        : '"$removed" was removed from Ma\'ak and it was the only condition on your profile. Choose your conditions again so we can match you with the right people.';
  }

  /// Checks the flag and, if set, shows the dialog. [load] is a test hook.
  static Future<void> showIfNeeded(
    BuildContext context, {
    required String role,
    Future<Map<String, dynamic>?> Function()? load,
  }) async {
    if (_shownThisRun || role == 'admin') return;
    final prompt = await (load ?? SupabaseService.conditionsUpdatePrompt)();
    if (prompt == null || !context.mounted || _shownThisRun) return;
    _shownThisRun = true;
    final update = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const ValueKey('conditions_update_dialog'),
        title: const Text('Please update your conditions'),
        content: Text(message(prompt)),
        actions: [
          // One line: two short, equal buttons.
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Later', maxLines: 1),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('conditions_update_now'),
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Update conditions', maxLines: 1),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    if (update == true && context.mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute<bool>(builder: (_) => EditProfilePage(role: role)),
      );
    }
  }
}

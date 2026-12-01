import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../validation/password_policy.dart';
import '../validation/form_policy.dart';
import 'push_notification_service.dart';

class AiMatchingDisabled implements Exception {}

class SupabaseService {
  SupabaseService._();
  static final chatRevision = ValueNotifier<int>(0);
  static final profileRevision = ValueNotifier<int>(0);
  static SupabaseClient get client => Supabase.instance.client;
  static Future<Map<String, dynamic>> getAdminAnalytics({
    int? days,
  }) async {
    final result = await client.rpc(
      'admin_get_analytics_dashboard',
      params: {'p_days': days},
    ).timeout(const Duration(seconds: 15));

    return Map<String, dynamic>.from(result as Map);
  }
  static User? get currentUser => client.auth.currentUser;
  static String get userId =>
      currentUser?.id ?? (throw StateError('Log in first'));
  static Future<void> init() => Supabase.initialize(
    url: const String.fromEnvironment(
      'SUPABASE_URL',
      defaultValue: 'https://sldjrjmlvboqqnzpsxsy.supabase.co',
    ),
    publishableKey: const String.fromEnvironment(
      'SUPABASE_PUBLISHABLE_KEY',
      defaultValue: 'sb_publishable_goilsZcRhU8rzLowAmIbaQ_iSFm1ZPS',
    ),
  ).then((_) {});

  static Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) => client.auth.signInWithPassword(
    email: normalizeEmail(email),
    password: password,
  );

  static Future<bool> registrationEmailExists(String email) async {
    final response = await client.functions
        .invoke(
          'check-registration-email',
          body: {'email': normalizeEmail(email)},
        )
        .timeout(const Duration(seconds: 15));
    final data = response.data;
    if (data is! Map || data['exists'] is! bool) {
      throw ArgumentError('Could not check this email. Please try again.');
    }
    return data['exists'] as bool;
  }

  static Future<AuthResponse> signUp({
    required String fullName,
    required String email,
    required String password,
    String? username,
    String role = 'help_seeker',
  }) async {
    final nameError = validateName(fullName);
    if (nameError != null) throw ArgumentError(nameError);
    final emailError = validateEmail(email);
    if (emailError != null) throw ArgumentError(emailError);
    final error = validateNewPassword(password);
    if (error != null) throw ArgumentError(error);
    if (await registrationEmailExists(email)) {
      throw ArgumentError('This email is already registered. Please log in.');
    }
    final response = await client.auth.signUp(
      email: normalizeEmail(email),
      password: password,
      data: {
        'full_name': fullName.trim(),
        'username': username?.trim().toLowerCase(),
        'role': role == 'volunteer' ? 'volunteer' : 'help_seeker',
      },
    );
    if (response.user?.identities?.isEmpty == true) {
      throw ArgumentError('This email is already registered. Please log in.');
    }
    return response;
  }

  static Future<void> verifySignup(String email, String token) async {
    final response = await client.auth.verifyOTP(
      email: normalizeEmail(email),
      token: token.trim(),
      type: OtpType.signup,
    );
    if (response.session == null) throw StateError('Verify your email first');
  }

  static Future<void> resendSignup(String email) => client.auth
      .resend(type: OtpType.signup, email: normalizeEmail(email))
      .then((_) {});
  static String? _recoveryUserId;
  static Future<void> sendPasswordReset(String email) async {
    _recoveryUserId = null;
    await client.auth.resetPasswordForEmail(normalizeEmail(email));
  }

  static Future<void> verifyPasswordResetOtp(String email, String token) async {
    final response = await client.auth.verifyOTP(
      email: normalizeEmail(email),
      token: token.trim(),
      type: OtpType.recovery,
    );
    if (response.session == null || response.user == null) {
      throw StateError('Verification failed');
    }
    _recoveryUserId = response.user!.id;
  }

  static Future<void> setRecoveredPassword(String password) async {
    final error = validateNewPassword(password);
    if (error != null) throw ArgumentError(error);
    if (_recoveryUserId == null || currentUser?.id != _recoveryUserId) {
      throw StateError('Verify your code first');
    }
    await client.auth.updateUser(UserAttributes(password: password));
    _recoveryUserId = null;
  }

  static Future<void> endPasswordRecovery() async {
    _recoveryUserId = null;
    await PushNotificationService.forgetDevice();
    await client.auth.signOut(scope: SignOutScope.local);
  }

  static Future<void> signOut() async {
    _recoveryUserId = null;
    // Stop pushes to this device before the session ends.
    await PushNotificationService.forgetDevice();
    await client.auth.signOut();
  }

  /// Permanently deletes the currently authenticated user's account.
  /// Supports both Help Seekers and Volunteers.
  static Future<void> deleteAccount() async {
    // Ensure the user is signed in before requesting account deletion.
    if (currentUser == null) {
      throw StateError('Please sign in to delete your account.');
    }

    // Call the secure Supabase Edge Function to delete the account.
    // The server verifies the user's identity and performs the deletion.
    final response = await client.functions.invoke(
      'delete-account',
      method: HttpMethod.post,
      body: <String, dynamic>{},
    );

    // Stop the process if the server could not complete the deletion.
    if (response.status < 200 || response.status >= 300) {
      throw StateError('Unable to delete your account. Please try again.');
    }

    // Clear recovery state and remove the local session after success.
    _recoveryUserId = null;
    await client.auth.signOut(scope: SignOutScope.local);
  }

  static Future<String?> getMyRole() async {
    if (currentUser == null) return null;
    final row = await client
        .from('profiles')
        .select('role')
        .eq('id', userId)
        .maybeSingle();
    if (row != null) return row['role'] as String?;
    // Repair only the authenticated user's missing base row on the server.
    return await client.rpc('ensure_maak_profile') as String;
  }

  static Future<String> getMyFullName() async {
    if (currentUser == null) return '';
    final row = await client
        .from('profiles')
        .select('full_name')
        .eq('id', userId)
        .maybeSingle();
    return row?['full_name'] as String? ??
        currentUser?.userMetadata?['full_name'] as String? ??
        '';
  }

  static Future<void> setRole(String role, {required String fullName}) async {
    // Role promotion is blocked by a database trigger. Admins are assigned in SQL.
    await client.from('profiles').upsert({
      'id': userId,
      'role': role,
      'full_name': fullName.trim(),
    });
  }

  static Future<Map<String, dynamic>> loadProfileForEdit({
    required String role,
  }) async {
    final actualRole = await getMyRole();
    if (actualRole != role) {
      throw ArgumentError(
        'Your account role has changed. Sign out and log in again.',
      );
    }
    final profile = await client
        .from('profiles')
        .select('full_name, username')
        .eq('id', userId)
        .single();
    final volunteer = role == 'volunteer';
    final row = await client
        .from(volunteer ? 'volunteer_profiles' : 'help_seeker_profiles')
        .select()
        .eq('user_id', userId)
        .maybeSingle();
    final legacy =
        row?[volunteer ? 'condition_experience' : 'chronic_condition']
            as String?;
    List<String> names = [];
    var setupIncomplete = false;
    try {
      final conditions = await client.rpc('my_maak_conditions') as List;
      names = conditions.map((c) => c['name'] as String).toList();
    } on PostgrestException catch (e) {
      if (!{'PGRST202', '42883', '42P01', 'PGRST205'}.contains(e.code)) rethrow;
      // A missing optional migration must not hide the existing basic profile.
      setupIncomplete = true;
    }
    if (names.isEmpty && legacy != null && legacy.trim().isNotEmpty) {
      names = [legacy];
    }
    List<Map<String, dynamic>> reviews = [];
    try {
      final data = await client
          .from('condition_review_requests')
          .select()
          .eq('user_id', userId)
          .order('created_at', ascending: false)
          .limit(10);
      reviews = List<Map<String, dynamic>>.from(data);
    } on PostgrestException catch (e) {
      if (!{'42P01', 'PGRST205'}.contains(e.code)) rethrow;
      setupIncomplete = true;
    }
    final pending = reviews.where((r) => r['status'] == 'pending').toList();
    final prompt = await conditionsUpdatePrompt();
    return {
      'profile_complete': row != null,
      'setup_incomplete': setupIncomplete,
      'condition_reviews': reviews,
      // An admin deleted the member's only condition: ask them to choose
      // again (20261130120000_condition_management.sql).
      'conditions_prompt': prompt,
      'other_name': pending.isEmpty ? '' : pending.first['submitted_name'],
      'conditions': names,
      'ai_matching_consent': row?['ai_matching_consent'] == true,
      'full_name':
          profile['full_name'] ?? currentUser?.userMetadata?['full_name'] ?? '',
      'username': profile['username'] ?? '',
      'email': currentUser?.email ?? '',
      'condition': legacy,
      'preferred_language': row?['preferred_language'],
      'description': row?['description'],
      'experience': row?['experience_description'],
      'verification_document_url': row?['verification_document_url'],
      'status': row?['status'],
    };
  }

  static Future<void> updateFullName(String fullName) async {
    await client
        .from('profiles')
        .update({'full_name': fullName.trim()})
        .eq('id', userId);
    profileRevision.value++;
  }

  static Future<void> saveProfile({
    required String fullName,
    String? username,
    required String role,
    required String condition,
    List<String>? conditions,
    bool aiConsent = false,
    bool registrationConsent = false,
    String? otherName,
    required String language,
    String? description,
    String? document,
    bool reapply = false,
  }) async {
    if (registrationConsent && !aiConsent) {
      throw ArgumentError(
        'Please agree to AI matching before creating your account.',
      );
    }
    final actualRole = await getMyRole();
    if (actualRole != role) {
      throw ArgumentError('Sign in with the correct account role.');
    }
    // Keep legacy database compatibility without requesting a username.
    final profile = await client
        .from('profiles')
        .select('username')
        .eq('id', userId)
        .maybeSingle();
    final savedUsername =
        username ??
        profile?['username'] as String? ??
        'user_${userId.replaceAll('-', '').substring(7)}';
    final error = validateUsername(savedUsername);
    if (error != null) throw ArgumentError(error);
    if (registrationConsent) {
      await client.rpc(
        'accept_maak_ai_matching',
        params: {'p_version': '2026-11-05'},
      );
    }
    await client.rpc(
      'save_maak_profile_reviewable',
      params: {
        'p_full_name': fullName.trim(),
        'p_username': savedUsername.trim().toLowerCase(),
        'p_role': role,
        'p_conditions': conditions ?? [condition],
        'p_ai_consent': aiConsent,
        'p_other_name': otherName,
        'p_language': language,
        'p_description': description?.trim() ?? '',
        'p_document': document,
        'p_reapply': reapply,
      },
    );
    profileRevision.value++;
  }

  static Future<List<Map<String, dynamic>>> getConditionRequests() async =>
      List<Map<String, dynamic>>.from(
        await client.rpc('admin_condition_requests') as List,
      );
  static Future<void> reviewConditionRequest(
    String id,
    String action, {
    String? conditionId,
    String? name,
    String? reason,
  }) async {
    await client.rpc(
      'review_maak_condition',
      params: {
        'p_request_id': id,
        'p_action': action,
        'p_condition_id': conditionId,
        'p_name': name,
        'p_reason': reason,
      },
    );
  }

  /// The member's "please update your conditions" state, set when an admin
  /// deleted the only condition they had: {removed_condition_name}, or null.
  /// Null too on a database without the column (nothing to prompt).
  static Future<Map<String, dynamic>?> conditionsUpdatePrompt() async {
    try {
      final row = await client
          .from('profiles')
          .select('conditions_update_required,removed_condition_name')
          .eq('id', userId)
          .maybeSingle();
      if (row == null || row['conditions_update_required'] != true) {
        return null;
      }
      return Map<String, dynamic>.from(row);
    } catch (_) {
      return null;
    }
  }

  /// Admin: how many members have a condition, how many have it as their
  /// only one, and how many articles are about it.
  static Future<Map<String, dynamic>> conditionUsage(String id) async =>
      Map<String, dynamic>.from(
        await client.rpc(
              'admin_condition_usage',
              params: {'p_condition_id': id},
            )
            as Map,
      );

  /// Admin: deletes a condition. Members who had it are notified; those left
  /// with none are asked to choose again. Returns {notified, prompted}.
  static Future<Map<String, dynamic>> deleteCondition(String id) async =>
      Map<String, dynamic>.from(
        await client.rpc(
              'admin_delete_maak_condition',
              params: {'p_condition_id': id},
            )
            as Map,
      );

  /// Whether an admin already rejected this "Other" condition name (for
  /// anyone). Only true/false comes back. False when it cannot be checked
  /// (offline, or a database without 20261201090000): the save still checks.
  static Future<bool> conditionWasRejected(String name) async {
    try {
      final result = await client.rpc(
        'maak_condition_was_rejected',
        params: {'p_name': name},
      );
      return result == true;
    } catch (_) {
      return false;
    }
  }

  static Future<String> checkConditionName(String id) async {
    try {
      final response = await client.functions.invoke(
        'review-condition-name',
        body: {'request_id': id},
      );
      if (response.status != 200 || response.data is! Map) {
        return 'AI check could not complete. Manual review is still available.';
      }
      final data = Map<String, dynamic>.from(response.data as Map);
      if (data['state'] == 'health' || data['state'] == 'warning') {
        return data['source_kind'] == 'page'
            ? 'AI check done. The summary and the MedlinePlus page are on the request.'
            : 'AI check done. No MedlinePlus page matched, so a MedlinePlus search link is on the request.';
      }
      return data['notice'] as String? ??
          'AI could not determine the name. Please review it manually.';
    } on FunctionException catch (e) {
      if (e.status == 401) {
        throw ArgumentError(
          'Your session has expired. Sign out and log in again.',
        );
      }
      if (e.status == 403) {
        throw ArgumentError('Only an administrator can check condition names.');
      }
      if (e.status == 409) {
        throw ArgumentError(
          'This request has already changed. Refresh the list.',
        );
      }
      if (e.status == 503) {
        return 'AI is not configured. The administrator needs to add GEMINI_API_KEY to Supabase Secrets. You can review this request manually.';
      }
      if (e.status == 429) {
        return 'Please wait before another AI check. Manual review remains available.';
      }
      if (e.status == 404) {
        return 'The AI check function is not deployed. Deploy review-condition-name; manual review remains available.';
      }
      return 'The AI service is temporarily unavailable. Please review this request manually.';
    } catch (_) {
      return 'Could not reach the AI service. Check your connection or review this request manually.';
    }
  }

  static Future<void> setAiMatchingEnabled(bool enabled) async {
    try {
      await client.rpc(
        'set_maak_ai_matching_enabled',
        params: {'p_enabled': enabled},
      );
    } catch (error, stack) {
      // A saved toggle can outlive a lost HTTP response. Read back before failing.
      bool verified = false;
      try {
        final saved = await client.rpc('has_maak_ai_consent');
        verified = saved is bool && saved == enabled;
      } catch (_) {}
      if (!verified) Error.throwWithStackTrace(error, stack);
    }
    profileRevision.value++;
  }

  static Future<Map<String, dynamic>> getMatches({bool useAi = false}) async {
    try {
      final response = await client.functions.invoke(
        'match-volunteers',
        body: {'use_ai': useAi},
      );
      if (response.data is Map &&
          response.data['error'] == 'ai_matching_disabled') {
        throw AiMatchingDisabled();
      }
      if (response.status != 200 || response.data is! Map) {
        throw StateError('Matching unavailable');
      }
      return Map<String, dynamic>.from(response.data as Map);
    } on AiMatchingDisabled {
      rethrow;
    } on FunctionException catch (error) {
      if (error.details is Map &&
          error.details['error'] == 'ai_matching_disabled') {
        throw AiMatchingDisabled();
      }
      throw ArgumentError('Could not load matches. Please try again.');
    } catch (_) {
      throw ArgumentError(
        'Could not load matches. Check your connection or ask the administrator to finish matching setup.',
      );
    }
  }

  static Future<bool> hasCompletedProfile(String role) async {
    if (role == 'admin') return true;
    final row = await client
        .from(
          role == 'volunteer' ? 'volunteer_profiles' : 'help_seeker_profiles',
        )
        .select('user_id')
        .eq('user_id', userId)
        .maybeSingle();
    return row != null;
  }

  static Future<List<Map<String, dynamic>>> getConditions({
    bool activeOnly = true,
  }) async {
    var query = client.from('chronic_conditions').select();
    if (activeOnly) query = query.eq('is_active', true);
    final rows = await query.order('sort_order').order('name');
    // The hidden "Not specified" placeholder is never listed or chosen.
    return List<Map<String, dynamic>>.from(
      rows,
    ).where((c) => c['is_placeholder'] != true).toList();
  }

  static Future<void> saveCondition({
    String? id,
    required String name,
    bool active = true,
  }) async {
    if (await client.rpc('is_maak_admin') != true) {
      throw ArgumentError(
        'Only an administrator can add or edit conditions. Sign in with your admin account.',
      );
    }
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 80) {
      throw ArgumentError('Enter a condition name of 1–80 characters.');
    }
    final values = {'name': trimmed, 'is_active': active};

    // Same name (ignoring capitals and spaces) already listed: say so plainly.
    String duplicate(String existing) =>
        'A condition named "$existing" already exists. '
        'Use the existing condition or choose a different name.';
    final existing = List<Map<String, dynamic>>.from(
      await client.from('chronic_conditions').select('id,name'),
    ).where(
      (c) =>
          c['id'] != id &&
          (c['name'] ?? '').toString().trim().toLowerCase() ==
              trimmed.toLowerCase(),
    );
    if (existing.isNotEmpty) {
      throw ArgumentError(duplicate(existing.first['name'].toString()));
    }

    try {
      await _writeCondition(id, values);
    } on PostgrestException catch (error) {
      // The database's unique name rule (409 conflict / 23505), e.g. when
      // another admin added the same name a moment ago.
      if (error.code == '23505' ||
          error.code == '409' ||
          error.message.toLowerCase().contains('duplicate key')) {
        throw ArgumentError(duplicate(trimmed));
      }
      rethrow;
    }
  }

  static Future<void> _writeCondition(
    String? id,
    Map<String, Object> values,
  ) async {
    if (id == null) {
      final saved = await client
          .from('chronic_conditions')
          .insert(values)
          .select('id')
          .maybeSingle();

      if (saved == null) {
        throw ArgumentError(
          'The condition could not be added. Check your Admin permissions.',
        );
      }
    } else {
      final saved = await client
          .from('chronic_conditions')
          .update(values)
          .eq('id', id)
          .select('id')
          .maybeSingle();

      if (saved == null) {
        throw ArgumentError(
          'The condition was not updated. Refresh the list and check your Admin permissions.',
        );
      }
    }
  }

  static Future<Map<String, dynamic>?> getMyVolunteerApplication() async =>
      await client
          .from('volunteer_profiles')
          .select()
          .eq('user_id', userId)
          .maybeSingle();
  static Future<String?> getMyVolunteerApplicationStatus() async =>
      (await getMyVolunteerApplication())?['status'] as String?;
  static Future<List<Map<String, dynamic>>> getVolunteerApplications() async {
    final rows = await client.rpc('admin_volunteer_applications');
    return List<Map<String, dynamic>>.from(rows as List);
  }

  /// Asks the server to email a volunteer about their application.
  /// The server resolves the recipient, name and rejection reason itself:
  /// 'pending' goes to the signed-in volunteer; 'approved'/'rejected' need an
  /// admin session and the reviewed volunteer's [volunteerId].
  static Future<void> sendVolunteerEmail({
    required String status,
    String? volunteerId,
  }) async {
    final response = await client.functions.invoke(
      'send-volunteer-email',
      body: {
        'status': status,
        if (volunteerId != null) 'volunteerId': volunteerId,
      },
    );

    if (response.status < 200 || response.status >= 300) {
      throw StateError('Unable to send volunteer email.');
    }
  }

  static Future<void> approveVolunteerApplication(String id) async =>
      await client.rpc(
        'review_volunteer_application',
        params: {'p_user_id': id, 'p_approved': true, 'p_reason': null},
      );
  static Future<void> rejectVolunteerApplication({
    required String userId,
    required String reason,
  }) async {
    final error = validateReason(reason);
    if (error != null) throw ArgumentError(error);
    await client.rpc(
      'review_volunteer_application',
      params: {
        'p_user_id': userId,
        'p_approved': false,
        'p_reason': reason.trim(),
      },
    );
  }

  // Account moderation. Admin RPCs are checked by is_maak_admin() on the server.
  static Future<List<Map<String, dynamic>>> getAccounts() async =>
      List<Map<String, dynamic>>.from(
        await client.rpc('admin_list_accounts') as List,
      );
  static Future<List<Map<String, dynamic>>> getBlockedAccounts() async =>
      List<Map<String, dynamic>>.from(
        await client.rpc('admin_blocked_accounts') as List,
      );
  static Future<List<Map<String, dynamic>>> getModerationHistory(
    String userId,
  ) async => List<Map<String, dynamic>>.from(
    await client.rpc(
          'admin_account_moderation_history',
          params: {'p_user_id': userId},
        )
        as List,
  );

  static Future<void> blockAccount({
    required String userId,
    required String reason,
  }) async {
    final error = validateBlockReason(reason);
    if (error != null) throw ArgumentError(error);
    await client.rpc(
      'admin_block_account',
      params: {'p_user_id': userId, 'p_reason': reason.trim()},
    );
    // Tell the member's open app right away (AccountStatusWatcher).
    unawaited(signalAccountStatusChange(userId));
  }

  static Future<void> reactivateAccount({
    required String userId,
    String? note,
  }) async {
    final error = validateReactivationNote(note);
    if (error != null) throw ArgumentError(error);
    final trimmed = note?.trim() ?? '';
    await client.rpc(
      'admin_reactivate_account',
      params: {'p_user_id': userId, 'p_note': trimmed.isEmpty ? null : trimmed},
    );
    unawaited(signalAccountStatusChange(userId));
  }

  /// Realtime broadcast channel for one member's account status.
  static String accountStatusChannel(String userId) => 'maak-account-$userId';

  /// Sends a Realtime broadcast so that member's open app re-checks its
  /// account status immediately. It is only a hint: the app asks the server
  /// (my_block_status) before changing screens, so a forged message can't
  /// restrict anyone. Needs no database setup. Failures are ignored; the
  /// app's own periodic check is the fallback.
  static Future<void> signalAccountStatusChange(String userId) async {
    final channel = client.channel(accountStatusChannel(userId));
    try {
      // Not subscribed, so this is delivered over HTTPS (no socket needed).
      await channel.sendBroadcastMessage(
        event: 'status',
        payload: <String, dynamic>{},
      );
    } catch (error) {
      debugPrint('Account status broadcast failed: $error');
    } finally {
      await client.removeChannel(channel);
    }
  }

  /// The signed-in user's block, or null when the account is active.
  /// Also null before the blocking migration is installed: without it the
  /// database cannot hold a block, so there is nothing to enforce. Any other
  /// failure is rethrown, so routing never proceeds on an unknown status.
  static Future<Map<String, dynamic>?> getMyBlockStatus() async {
    if (currentUser == null) return null;
    try {
      final status = Map<String, dynamic>.from(
        await client.rpc('my_block_status') as Map,
      );
      return status['blocked'] == true ? status : null;
    } on PostgrestException catch (e) {
      if (!{'PGRST202', '42883'}.contains(e.code)) rethrow;
      return null;
    }
  }

  // Account appeals (20261023). Methods returning null mean the appeals
  // migration is not installed, so the app hides appeal features.
  static bool _isMissingFunction(PostgrestException e) =>
      {'PGRST202', '42883'}.contains(e.code);

  static Future<Map<String, dynamic>?> getMyAppealStatus() async {
    if (currentUser == null) return null;
    try {
      return Map<String, dynamic>.from(
        await client.rpc('my_appeal_status') as Map,
      );
    } on PostgrestException catch (e) {
      if (!_isMissingFunction(e)) rethrow;
      return null;
    }
  }

  static Future<Map<String, dynamic>> submitAppeal(String message) async {
    final error = validateAppealMessage(message);
    if (error != null) throw ArgumentError(error);
    return Map<String, dynamic>.from(
      await client.rpc(
            'submit_my_appeal',
            params: {'p_message': message.trim()},
          )
          as Map,
    );
  }

  static Future<List<Map<String, dynamic>>?> getPendingAppeals() async {
    try {
      return List<Map<String, dynamic>>.from(
        await client.rpc('admin_pending_appeals') as List,
      );
    } on PostgrestException catch (e) {
      if (!_isMissingFunction(e)) rethrow;
      return null;
    }
  }

  static Future<List<Map<String, dynamic>>?> getAccountAppeals(
    String userId,
  ) async {
    try {
      return List<Map<String, dynamic>>.from(
        await client.rpc('admin_account_appeals', params: {'p_user_id': userId})
            as List,
      );
    } on PostgrestException catch (e) {
      if (!_isMissingFunction(e)) rethrow;
      return null;
    }
  }

  static Future<void> decideAppeal({
    required String appealId,
    required bool approve,
    String? note,
  }) async {
    final error = approve
        ? validateApprovalNote(note)
        : validateRejectionNote(note);
    if (error != null) throw ArgumentError(error);
    final trimmed = note?.trim() ?? '';
    await client.rpc(
      'admin_decide_appeal',
      params: {
        'p_appeal_id': appealId,
        'p_approve': approve,
        'p_note': trimmed.isEmpty ? null : trimmed,
      },
    );
  }

  // Admin report management (20261106100000_admin_report_management.sql).
  // Every RPC is admin-only on the server. getReports returns null when the
  // migration is not installed, so the Reports page explains that instead.
  static Future<List<Map<String, dynamic>>?> getReports({
    String? status,
  }) async {
    try {
      return List<Map<String, dynamic>>.from(
        await client.rpc('admin_list_reports', params: {'p_status': status})
            as List,
      );
    } on PostgrestException catch (e) {
      if (!_isMissingFunction(e)) rethrow;
      return null;
    }
  }

  static Future<Map<String, dynamic>> getReportDetails(String reportId) async =>
      Map<String, dynamic>.from(
        await client.rpc(
              'admin_report_details',
              params: {'p_report_id': reportId},
            )
            as Map,
      );

  /// Media of one report (20261107130000_admin_report_media.sql): the reported
  /// item and, for an open report, the ±5 context media. Null when that
  /// migration is not installed.
  static Future<Map<String, dynamic>?> getReportMedia(String reportId) async {
    try {
      return Map<String, dynamic>.from(
        await client.rpc(
              'admin_report_media',
              params: {'p_report_id': reportId},
            )
            as Map,
      );
    } on PostgrestException catch (e) {
      if (!_isMissingFunction(e)) rethrow;
      return null;
    }
  }

  /// A 60-second signed URL for one report media file. Storage signs it only
  /// when the Admin read rule allows that path. Never log or store the URL.
  static Future<String> reportMediaUrl(String path) =>
      client.storage.from('chat-media').createSignedUrl(path, 60);

  static Future<void> dismissReport({
    required String reportId,
    required String reason,
  }) async {
    final error = validateDismissReason(reason);
    if (error != null) throw ArgumentError(error);
    await client.rpc(
      'admin_dismiss_report',
      params: {'p_report_id': reportId, 'p_note': reason.trim()},
    );
  }

  /// Restricts the reported conversation and resolves its open reports.
  /// Returns the server result, including `resolved_reports`.
  static Future<Map<String, dynamic>> endReportedConversation({
    required String reportId,
    required String reason,
  }) async {
    final error = validateEndConversationReason(reason);
    if (error != null) throw ArgumentError(error);
    return Map<String, dynamic>.from(
      await client.rpc(
            'admin_end_reported_conversation',
            params: {'p_report_id': reportId, 'p_reason': reason.trim()},
          )
          as Map,
    );
  }

  // Lift an administrator restriction (20261107110000_admin_lift_restriction.sql).
  // Admin-only on the server; ended chats and account blocks are unaffected.
  static Future<Map<String, dynamic>> liftConversationRestriction({
    required String requestId,
    required String reason,
  }) async {
    final error = validateLiftReason(reason);
    if (error != null) throw ArgumentError(error);
    return Map<String, dynamic>.from(
      await client.rpc(
            'admin_lift_conversation_restriction',
            params: {'p_request_id': requestId, 'p_reason': reason.trim()},
          )
          as Map,
    );
  }

  /// Restriction and lift history, newest first. Null when the lift migration
  /// is not installed yet.
  static Future<List<Map<String, dynamic>>?> getRestrictionHistory(
    String requestId,
  ) async {
    try {
      return List<Map<String, dynamic>>.from(
        await client.rpc(
              'admin_conversation_restriction_history',
              params: {'p_request_id': requestId},
            )
            as List,
      );
    } on PostgrestException catch (e) {
      if (!_isMissingFunction(e)) rethrow;
      return null;
    }
  }

  static Future<String> uploadVerificationDocument({
    required List<int> fileBytes,
    required String fileName,
  }) async {
    if (fileBytes.length > 5 * 1024 * 1024) {
      throw ArgumentError('Choose a document smaller than 5 MB.');
    }
    final ext = fileName.split('.').last.toLowerCase();
    if (!['pdf', 'png', 'jpg', 'jpeg'].contains(ext)) {
      throw ArgumentError('Choose a PDF, PNG or JPG file.');
    }
    final path = '$userId/${DateTime.now().microsecondsSinceEpoch}.$ext';
    await client.storage
        .from('verification-documents')
        .uploadBinary(
          path,
          Uint8List.fromList(fileBytes),
          fileOptions: FileOptions(
            contentType: ext == 'pdf'
                ? 'application/pdf'
                : ext == 'png'
                ? 'image/png'
                : 'image/jpeg',
          ),
        );
    return path;
  }

  static Future<String> verificationLink(String path) async {
    // Existing public URLs are converted to paths in the now-private bucket.
    if (path.startsWith('http')) {
      const marker = '/verification-documents/';
      if (!path.contains(marker)) {
        throw ArgumentError('Invalid document location.');
      }
      path = Uri.decodeComponent(path.split(marker).last.split('?').first);
    }
    return client.storage
        .from('verification-documents')
        .createSignedUrl(path, 120);
  }

  static Stream<List<Map<String, dynamic>>> notificationStream() {
    final id = currentUser?.id;
    if (id == null) return Stream.value(<Map<String, dynamic>>[]);
    return client
        .from('notifications')
        .stream(primaryKey: ['id'])
        .eq('user_id', id)
        .order('created_at', ascending: false)
        .map(
          (rows) => rows
              // Hidden: chat messages (no longer create notifications) and
              // 'session' rows from the removed booking feature. Session
              // scheduling uses 'support_session', which is shown.
              .where((r) => r['kind'] != 'session' && r['kind'] != 'message')
              .toList(),
        );
  }

  static Future<void> markNotificationRead(String id) async => await client
      .from('notifications')
      .update({'is_read': true})
      .eq('user_id', userId)
      .eq('id', id);
  static Future<void> markAllNotificationsRead() async => await client
      .from('notifications')
      .update({'is_read': true})
      .eq('user_id', userId)
      .eq('is_read', false);
  static Future<List<Map<String, dynamic>>> getVolunteers() async =>
      List<Map<String, dynamic>>.from(
        await client.rpc('browse_volunteers') as List,
      );
  static Future<void> requestSupport(String volunteerId) async => await client
      .rpc('request_peer_support', params: {'p_volunteer_id': volunteerId});
  static Future<List<Map<String, dynamic>>> getRequests() async =>
      List<Map<String, dynamic>>.from(
        await client.rpc('my_support_requests') as List,
      );
  static Future<void> decideRequest(String id, bool accepted) async {
    try {
      await client.rpc(
        'decide_support_request',
        params: {'p_request_id': id, 'p_accept': accepted},
      );
    } catch (error, stack) {
      // A committed response can be lost in transit. Confirm the saved decision
      // before reporting failure; never repeat a mutation blindly.
      try {
        final row = await client
            .from('support_requests')
            .select('status,volunteer_id')
            .eq('id', id)
            .maybeSingle();
        if (row?['volunteer_id'] == userId &&
            row?['status'] == (accepted ? 'accepted' : 'declined')) {
          return;
        }
      } catch (_) {
        /* Keep the original failure when verification fails. */
      }
      Error.throwWithStackTrace(error, stack);
    }
  }

  // Realtime wakes the query immediately; polling also catches personal hide
  // changes from another device, which do not change the messages table.
  static Stream<T> _watchChat<T>(
    Future<T> Function() load, {
    String? requestId,
  }) {
    late StreamController<T> controller;
    StreamSubscription<dynamic>? subscription;
    Timer? timer;
    final owner = currentUser?.id;
    bool stopped = false, running = false, queued = false;
    String? previous;
    Future<void> refresh() async {
      if (stopped) return;
      if (currentUser?.id != owner) {
        await controller.close();
        return;
      }
      if (running) {
        queued = true;
        return;
      }
      running = true;
      try {
        do {
          queued = false;
          try {
            final data = await load();
            if (stopped || currentUser?.id != owner) return;
            final fingerprint = jsonEncode(data);
            if (fingerprint != previous) {
              previous = fingerprint;
              controller.add(data);
            }
          } catch (error, stack) {
            if (!stopped) controller.addError(error, stack);
          }
        } while (queued && !stopped);
      } finally {
        running = false;
      }
    }

    void changed() {
      unawaited(refresh());
    }

    controller = StreamController<T>(
      onListen: () {
        var stream = client.from('messages').stream(primaryKey: ['id']);
        final source = requestId == null
            ? stream
            : stream.eq('request_id', requestId);
        subscription = source.listen(
          (_) => changed(),
          onError: (Object _) => changed(),
        );
        chatRevision.addListener(changed);
        timer = Timer.periodic(const Duration(seconds: 3), (_) => changed());
        changed();
      },
      onCancel: () async {
        stopped = true;
        timer?.cancel();
        chatRevision.removeListener(changed);
        await subscription?.cancel();
      },
    );
    return controller.stream;
  }

  static Stream<int> unreadMessageCount() => _watchChat(
    () async =>
        (await client.rpc('my_maak_unread_message_count') as num).toInt(),
  );

  static Future<void> deleteMessage(
    String messageId, {
    required bool forEveryone,
  }) async {
    try {
      await client.rpc(
        'delete_maak_message',
        params: {'p_message_id': messageId, 'p_for_everyone': forEveryone},
      );
    } catch (error, stack) {
      // Confirm an already committed deletion before displaying a response error.
      try {
        if (forEveryone) {
          final row = await client
              .from('messages')
              .select('deleted_at,sender_id')
              .eq('id', messageId)
              .maybeSingle();
          if (row?['deleted_at'] != null && row?['sender_id'] == userId) {
            chatRevision.value++;
            return;
          }
        } else {
          final hidden = await client
              .from('chat_message_hides')
              .select('message_id')
              .eq('user_id', userId)
              .eq('message_id', messageId)
              .maybeSingle();
          if (hidden != null) {
            chatRevision.value++;
            return;
          }
        }
      } catch (_) {
        /* Preserve the original failure. */
      }
      Error.throwWithStackTrace(error, stack);
    }
    chatRevision.value++;
  }

  static Future<void> markMessagesRead(
    String requestId,
    List<String> ids,
  ) async {
    for (var start = 0; start < ids.length; start += 500) {
      await client.rpc(
        'mark_maak_messages_read',
        params: {
          'p_request_id': requestId,
          'p_message_ids': ids.sublist(
            start,
            (start + 500).clamp(0, ids.length),
          ),
        },
      );
    }
  }
    // Report a message (reports table + report_maak_message RPC)
  static Future<void> reportMessage({
    required String messageId,
    required String reason,
    String? description,
  }) async => await client.rpc(
    'report_maak_message',
    params: {
      'p_message_id': messageId,
      'p_reason': reason,
      'p_description': description,
    },
  );

  /// Whether the signed-in member already reported this message. Uses the
  /// reporter's own-rows read policy (reports_read_own).
  static Future<bool> hasReportedMessage(String messageId) async =>
      await client
          .from('reports')
          .select('id')
          .eq('message_id', messageId)
          .eq('reporter_id', userId)
          .maybeSingle() !=
      null;

  static Future<void> cancelRequest(String id) async =>
      await client.rpc('cancel_support_request', params: {'p_request_id': id});

  static Stream<List<Map<String, dynamic>>> messageStream(String requestId) =>
      _watchChat(
        () async => List<Map<String, dynamic>>.from(
          await client.rpc(
                'my_maak_chat_messages',
                params: {'p_request_id': requestId},
              )
              as List,
        ),
        requestId: requestId,
      );
  static Future<void> sendMessage(String requestId, String body) async {
    if (body.trim().isEmpty || body.trim().length > 2000) {
      throw ArgumentError('Use 1–2000 characters.');
    }
    await client.from('messages').insert({
      'request_id': requestId,
      'sender_id': userId,
      'body': body.trim(),
    });
  }

  // Sprint 3 chat lifecycle and reactions.
  static Future<bool> isChatEnded(String requestId) async {
    final row = await client
        .from('support_requests')
        .select('ended_at')
        .eq('id', requestId)
        .single();
    return row['ended_at'] != null;
  }

  static Future<void> endChat(String requestId) async {
    await client.rpc('end_maak_chat', params: {'p_request_id': requestId});
    // The other participant's open chat updates at once (ConversationPage).
    unawaited(signalChatStatusChange(requestId));
  }

  /// Realtime broadcast channel for one conversation's status.
  static String chatStatusChannel(String requestId) => 'maak-chat-$requestId';

  /// support_requests isn't streamed live, so after ending or reopening a
  /// chat, nudge both participants' open chat screens to reload its status.
  /// Only a hint: the screen reads the status from the server.
  static Future<void> signalChatStatusChange(String requestId) =>
      _nudge(chatStatusChannel(requestId));

  // Sends an empty Realtime broadcast over HTTPS (no socket needed).
  // Failures are ignored; screens also re-check on a timer.
  static Future<void> _nudge(String channelName) async {
    final channel = client.channel(channelName);
    try {
      await channel.sendBroadcastMessage(
        event: 'status',
        payload: <String, dynamic>{},
      );
    } catch (error) {
      debugPrint('Status broadcast failed: $error');
    } finally {
      await client.removeChannel(channel);
    }
  }

  // Chat reopen: only the participant who ended the chat may request it.
  // Authorization and notification creation are enforced by Supabase RPCs.
  static Future<void> requestChatReopen(String requestId) async {
    await client.rpc(
      'request_maak_chat_reopen',
      params: {'p_request_id': requestId},
    );
  }

  // The recipient decides whether to reopen the conversation.
  static Future<void> decideChatReopen(
    String requestId, {
    required bool accept,
  }) async {
    await client.rpc(
      'decide_maak_chat_reopen',
      params: {'p_request_id': requestId, 'p_accept': accept},
    );
    if (accept) unawaited(signalChatStatusChange(requestId));
  }

  static Stream<List<Map<String, dynamic>>> chatReopenRequestsStream(
    String requestId,
  ) => client
      .from('chat_reopen_requests')
      .stream(primaryKey: ['id'])
      .eq('request_id', requestId);

  static Future<Map<String, dynamic>?> pendingChatReopenRequest(
    String requestId,
  ) async => await client
      .from('chat_reopen_requests')
      .select('id,request_id,requested_by,recipient_id,status,created_at')
      .eq('request_id', requestId)
      .eq('status', 'pending')
      .maybeSingle();

  static Stream<List<Map<String, dynamic>>> chatStatusStream(
    String requestId,
  ) => client
      .from('support_requests')
      .stream(primaryKey: ['id'])
      .eq('id', requestId);

  static Stream<List<Map<String, dynamic>>> chatReactionsStream(
    String requestId,
  ) => client
      .from('message_reactions')
      .stream(primaryKey: ['message_id', 'user_id'])
      .eq('request_id', requestId);

  static Future<void> toggleChatReaction(
    String requestId,
    String messageId,
    String emoji,
  ) async {
    await client.rpc(
      'toggle_maak_reaction',
      params: {
        'p_request_id': requestId,
        'p_message_id': messageId,
        'p_emoji': emoji,
      },
    );
  }

  static Future<List<Map<String, dynamic>>> getResources() async =>
      List<Map<String, dynamic>>.from(
        await client
            .from('resources')
            .select()
            .order('created_at', ascending: false),
      );

  // Compatibility for screens from the original project.
  static Future<void> submitHelpSeekerRegistration({
    required String chronicCondition,
    required String preferredLanguage,
    String? description,
  }) async {
    await client.from('help_seeker_profiles').upsert({
      'user_id': userId,
      'chronic_condition': chronicCondition,
      'preferred_language': preferredLanguage,
      'description': description,
    });
  }

  static Future<void> updateHelpSeekerProfile({
    required String chronicCondition,
    required String preferredLanguage,
    String? description,
  }) => submitHelpSeekerRegistration(
    chronicCondition: chronicCondition,
    preferredLanguage: preferredLanguage,
    description: description,
  );
  static Future<void> updateVolunteerProfile({
    required String conditionExperience,
    required String preferredLanguage,
    required String experienceDescription,
  }) async {
    await client
        .from('volunteer_profiles')
        .update({
          'condition_experience': conditionExperience,
          'preferred_language': preferredLanguage,
          'experience_description': experienceDescription,
        })
        .eq('user_id', userId);
  }

  static Future<void> submitVolunteerRegistration({
    required String conditionExperience,
    required String preferredLanguage,
    required String experienceDescription,
    String? verificationDocumentUrl,
  }) async {
    await client.from('volunteer_profiles').insert({
      'user_id': userId,
      'condition_experience': conditionExperience,
      'preferred_language': preferredLanguage,
      'experience_description': experienceDescription,
      'verification_document_url': verificationDocumentUrl,
      'status': 'pending_review',
    });
  }

  static Future<void> resubmitVolunteerApplication({
    required String conditionExperience,
    required String preferredLanguage,
    required String experienceDescription,
    String? verificationDocumentUrl,
  }) async {
    final data = await loadProfileForEdit(role: 'volunteer');
    await saveProfile(
      fullName: data['full_name'] as String,
      username: data['username'] as String,
      role: 'volunteer',
      condition: conditionExperience,
      language: preferredLanguage,
      description: experienceDescription,
      document: verificationDocumentUrl,
      reapply: true,
    );
  }

  // === ADDED BY RAZAN: session scheduling =====================================
  // Backed by supabase/migrations/20261121100000_session_scheduling.sql.
  // Screens: lib/frontend/redesign/sessions.dart.

  /// Volunteer: add an available time slot.
  static Future<void> addTimeSlot(DateTime start, DateTime end) async =>
      await client.rpc(
        'add_maak_time_slot',
        params: {
          'p_starts_at': start.toUtc().toIso8601String(),
          'p_ends_at': end.toUtc().toIso8601String(),
        },
      );

  /// Volunteer: remove a slot that has no pending or accepted booking.
  static Future<void> removeTimeSlot(String slotId) async =>
      await client.rpc('remove_maak_time_slot', params: {'p_slot_id': slotId});

  /// Volunteer: my upcoming slots (with who holds each one, if anyone).
  static Future<List<Map<String, dynamic>>> getMyTimeSlots() async =>
      List<Map<String, dynamic>>.from(
        await client.rpc('my_maak_time_slots') as List,
      );

  /// Help Seeker: a volunteer's open (not yet requested) future slots.
  static Future<List<Map<String, dynamic>>> getAvailableSlots(
    String volunteerId,
  ) async => List<Map<String, dynamic>>.from(
    await client.rpc(
          'volunteer_available_slots',
          params: {'p_volunteer_id': volunteerId},
        )
        as List,
  );

  /// Help Seeker: request a session at an open slot.
  static Future<void> requestSession(String slotId) async =>
      await client.rpc('request_maak_session', params: {'p_slot_id': slotId});

  /// Volunteer: accept or reject a pending session request.
  static Future<void> decideSession(String bookingId, bool accept) async =>
      await client.rpc(
        'decide_maak_session',
        params: {'p_booking_id': bookingId, 'p_accept': accept},
      );

  /// Help Seeker or Volunteer: cancel a pending or accepted session.
  static Future<void> cancelSession(String bookingId) async => await client.rpc(
    'cancel_maak_session',
    params: {'p_booking_id': bookingId},
  );

  /// Help Seeker or Volunteer: move a session to another open slot.
  static Future<void> rescheduleSession(
    String bookingId,
    String newSlotId,
  ) async => await client.rpc(
    'reschedule_maak_session',
    params: {'p_booking_id': bookingId, 'p_new_slot_id': newSlotId},
  );

  /// Both roles: my sessions, newest first.
  static Future<List<Map<String, dynamic>>> getMySessions() async =>
      List<Map<String, dynamic>>.from(
        await client.rpc('my_maak_sessions') as List,
      );
  // === END ADDED BY RAZAN =====================================================
}

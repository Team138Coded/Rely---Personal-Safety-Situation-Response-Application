import 'dart:convert';

import 'package:relyapp/utils/validators.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ContactsService {
  static const _kCachePrefix = 'rely_contacts_cache_';

  SupabaseClient? get _client {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  /// Gets all emergency contacts for the current user, with local offline cache fallback.
  Future<List<Map<String, dynamic>>> getContacts() async {
    final client = _client;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      return _loadCachedContacts(user?.id ?? 'guest');
    }

    try {
      final result = await client
          .from('emergency_contacts')
          .select()
          .eq('user_id', user.id)
          .order('is_primary', ascending: false)
          .order('created_at', ascending: true);

      final mapped = _mapResults(result);
      await _cacheContacts(user.id, mapped);
      return mapped;
    } catch (_) {
      return _loadCachedContacts(user.id);
    }
  }

  /// Adds a new emergency contact.
  Future<Map<String, dynamic>> addContact({
    required String name,
    required String phoneNumber,
    required String alertType,
    bool isPrimary = false,
  }) async {
    final trimmedName = name.trim();
    final trimmedPhone = phoneNumber.trim();

    if (trimmedName.isEmpty) {
      throw Exception('Please enter a contact name');
    }
    final phoneError = AppValidators.validatePhoneNumber(trimmedPhone);
    if (phoneError != null) throw Exception(phoneError);

    final client = _client;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      throw Exception('User not authenticated');
    }

    if (isPrimary) {
      await _clearPrimaryFlag(client, user.id);
    }

    final result = await client
        .from('emergency_contacts')
        .insert({
          'user_id': user.id,
          'name': trimmedName,
          'phone_number': trimmedPhone,
          'alert_type': alertType,
          'is_primary': isPrimary,
        })
        .select();

    final mapped = _mapResult(result.isNotEmpty ? result.first : {});
    await getContacts(); // Refresh local cache
    return mapped;
  }

  /// Edits an existing emergency contact.
  Future<Map<String, dynamic>> editContact({
    required String contactId,
    required String name,
    required String phoneNumber,
    required String alertType,
    bool isPrimary = false,
  }) async {
    final trimmedName = name.trim();
    final trimmedPhone = phoneNumber.trim();

    if (trimmedName.isEmpty) {
      throw Exception('Please enter a contact name');
    }
    final phoneError = AppValidators.validatePhoneNumber(trimmedPhone);
    if (phoneError != null) throw Exception(phoneError);

    final client = _client;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      throw Exception('User not authenticated');
    }

    if (isPrimary) {
      await _clearPrimaryFlag(client, user.id);
    }

    final result = await client
        .from('emergency_contacts')
        .update({
          'name': trimmedName,
          'phone_number': trimmedPhone,
          'alert_type': alertType,
          'is_primary': isPrimary,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', contactId)
        .eq('user_id', user.id)
        .select();

    final mapped = _mapResult(result.isNotEmpty ? result.first : {});
    await getContacts(); // Refresh local cache
    return mapped;
  }

  /// Removes an emergency contact.
  Future<void> removeContact({required String contactId}) async {
    final client = _client;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      throw Exception('User not authenticated');
    }

    await client
        .from('emergency_contacts')
        .delete()
        .eq('id', contactId)
        .eq('user_id', user.id);
    await getContacts();
  }

  Future<void> _clearPrimaryFlag(SupabaseClient client, String userId) async {
    try {
      await client
          .from('emergency_contacts')
          .update({'is_primary': false})
          .eq('user_id', userId);
    } catch (_) {}
  }

  List<Map<String, dynamic>> _mapResults(dynamic results) {
    if (results is List) {
      return results
          .whereType<Map>()
          .map(_mapResult)
          .where((m) => m.isNotEmpty)
          .toList();
    }
    return [];
  }

  Map<String, dynamic> _mapResult(dynamic result) {
    if (result is Map) {
      return {
        'id': (result['id'] ?? '').toString(),
        'user_id': (result['user_id'] ?? '').toString(),
        'name': (result['name'] ?? '').toString(),
        'phone_number': (result['phone_number'] ?? '').toString(),
        'alert_type': (result['alert_type'] ?? 'both').toString(),
        'is_primary': result['is_primary'] == true,
        'created_at': (result['created_at'] ?? '').toString(),
      };
    }
    return {};
  }

  Future<void> _cacheContacts(
    String userId,
    List<Map<String, dynamic>> contacts,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_kCachePrefix$userId', jsonEncode(contacts));
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>> _loadCachedContacts(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_kCachePrefix$userId');
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      return _mapResults(decoded);
    } catch (_) {
      return [];
    }
  }
}

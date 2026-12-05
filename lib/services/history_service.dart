import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ActivityLogEntry {
  const ActivityLogEntry({
    required this.id,
    required this.category,
    required this.title,
    required this.subtitle,
    required this.status,
    required this.timestamp,
  });

  final String id;
  final String category; // 'sos', 'duress', 'check_in', 'uncertainty'
  final String title;
  final String subtitle;
  final String status;
  final DateTime timestamp;

  Map<String, dynamic> toJson() => {
        'id': id,
        'category': category,
        'title': title,
        'subtitle': subtitle,
        'status': status,
        'timestamp': timestamp.toIso8601String(),
      };

  factory ActivityLogEntry.fromJson(Map<String, dynamic> json) {
    return ActivityLogEntry(
      id: (json['id'] ?? '').toString(),
      category: (json['category'] ?? 'uncertainty').toString(),
      title: (json['title'] ?? '').toString(),
      subtitle: (json['subtitle'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      timestamp: DateTime.tryParse((json['timestamp'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

/// Aggregates safety logs across Supabase tables and local activity cache.
class HistoryService {
  static const _kLocalLogsKey = 'rely_local_activity_logs';

  SupabaseClient? get _client {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  Future<void> recordLocal({
    required String category,
    required String title,
    required String subtitle,
    required String status,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final existing = await getLocalLogs();
      final entry = ActivityLogEntry(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        category: category,
        title: title,
        subtitle: subtitle,
        status: status,
        timestamp: DateTime.now(),
      );
      final updated = [entry, ...existing].take(40).toList();
      await prefs.setString(
        _kLocalLogsKey,
        jsonEncode(updated.map((e) => e.toJson()).toList()),
      );
    } catch (_) {
      // Non-blocking log persistence.
    }
  }

  Future<List<ActivityLogEntry>> getLocalLogs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kLocalLogsKey);
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((m) => ActivityLogEntry.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<ActivityLogEntry>> getCombinedHistory() async {
    final entries = <ActivityLogEntry>[];
    entries.addAll(await getLocalLogs());

    final client = _client;
    final user = client?.auth.currentUser;
    if (client != null && user != null) {
      try {
        final checkIns = await client
            .from('check_ins')
            .select()
            .eq('user_id', user.id)
            .order('created_at', ascending: false)
            .limit(20);
        for (final row in checkIns) {
          final note = (row['note'] as String?)?.trim();
          entries.add(
            ActivityLogEntry(
              id: 'ci_${row['id']}',
              category: 'check_in',
              title: (note != null && note.isNotEmpty)
                  ? 'Check-In: $note'
                  : 'Safety Check-In (${row['duration']}s)',
              subtitle: 'Duration: ${row['duration']}s',
              status: (row['status'] ?? 'active').toString(),
              timestamp:
                  DateTime.tryParse((row['created_at'] ?? '').toString()) ??
                      DateTime.now(),
            ),
          );
        }
      } catch (_) {}

      try {
        final events = await client
            .from('emergency_events')
            .select()
            .eq('user_id', user.id)
            .order('created_at', ascending: false)
            .limit(20);
        for (final row in events) {
          final type = (row['event_type'] ?? 'sos').toString();
          entries.add(
            ActivityLogEntry(
              id: 'ev_${row['id']}',
              category: type == 'duress' ? 'duress' : 'sos',
              title: type == 'duress'
                  ? 'Silent Duress Alert'
                  : 'Emergency SOS Dispatch',
              subtitle:
                  'Target: ${row['phone_number']} (${row['location_latitude']}, ${row['location_longitude']})',
              status: (row['status'] ?? 'sent').toString(),
              timestamp:
                  DateTime.tryParse((row['created_at'] ?? '').toString()) ??
                      DateTime.now(),
            ),
          );
        }
      } catch (_) {}
    }

    entries.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return entries;
  }

  Future<void> clearLocalLogs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kLocalLogsKey);
    } catch (_) {}
  }
}

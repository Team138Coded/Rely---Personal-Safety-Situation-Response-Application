import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:relyapp/services/history_service.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final HistoryService _historyService = HistoryService();
  List<ActivityLogEntry> _entries = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final items = await _historyService.getCombinedHistory();
    if (!mounted) return;
    setState(() {
      _entries = items;
      _loading = false;
    });
  }

  IconData _iconForCategory(String category) {
    switch (category) {
      case 'sos':
        return Icons.emergency;
      case 'duress':
        return Icons.lock_person;
      case 'check_in':
        return Icons.timer;
      default:
        return Icons.call_made;
    }
  }

  Color _colorForCategory(String category) {
    switch (category) {
      case 'sos':
      case 'duress':
        return const Color(0xFFFF1E00);
      case 'check_in':
        return Colors.orangeAccent;
      default:
        return Colors.lightBlueAccent;
    }
  }

  String _formatTime(DateTime dt) {
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')} $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF161616),
        foregroundColor: Colors.white,
        title: Text(
          'History & Logs',
          style: GoogleFonts.montserrat(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Clear Local Logs',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: () async {
              await _historyService.clearLocalLogs();
              await _load();
            },
          ),
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFFFF1E00)),
            )
          : _entries.isEmpty
              ? Center(
                  child: Text(
                    'No safety activity logged yet.',
                    style: GoogleFonts.montserrat(color: Colors.white60),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  color: const Color(0xFFFF1E00),
                  child: ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _entries.length,
                    itemBuilder: (context, index) {
                      final e = _entries[index];
                      final color = _colorForCategory(e.category);
                      return Card(
                        color: const Color(0xFF161616),
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: color.withValues(alpha: 0.18),
                            child: Icon(
                              _iconForCategory(e.category),
                              color: color,
                            ),
                          ),
                          title: Text(
                            e.title,
                            style: GoogleFonts.montserrat(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                          subtitle: Text(
                            '${e.subtitle}\n${_formatTime(e.timestamp)} • ${e.status.toUpperCase()}',
                            style: GoogleFonts.montserrat(
                              color: Colors.white60,
                              fontSize: 12,
                            ),
                          ),
                          isThreeLine: true,
                        ),
                      );
                    },
                  ),
                ),
    );
  }
}

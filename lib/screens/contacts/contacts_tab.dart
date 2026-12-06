import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:relyapp/services/contacts_service.dart';
import 'package:relyapp/services/emergency_service.dart';
import 'package:relyapp/utils/validators.dart';

class ContactsTab extends StatefulWidget {
  const ContactsTab({super.key});

  @override
  State<ContactsTab> createState() => _ContactsTabState();
}

class _ContactsTabState extends State<ContactsTab> {
  final ContactsService _contactsService = ContactsService();
  final EmergencyService _emergencyService = EmergencyService();

  List<Map<String, dynamic>> _contacts = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadContacts();
  }

  Future<void> _loadContacts() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await _contactsService.getContacts();
      if (!mounted) return;
      setState(() {
        _contacts = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _openContactDialog({Map<String, dynamic>? existing}) async {
    final formKey = GlobalKey<FormState>();
    final nameCtrl =
        TextEditingController(text: existing?['name']?.toString() ?? '');
    final phoneCtrl = TextEditingController(
        text: existing?['phone_number']?.toString() ?? '');
    var alertType = existing?['alert_type']?.toString() ?? 'both';
    var isPrimary = existing?['is_primary'] == true;
    var saving = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF161616),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(
            existing == null ? 'Add Emergency Contact' : 'Edit Contact',
            style: GoogleFonts.montserrat(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
          content: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameCtrl,
                    style: GoogleFonts.montserrat(color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Full Name',
                      hintText: 'e.g. Mom, Sarah',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Please enter a name'
                        : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    style: GoogleFonts.montserrat(color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Phone Number',
                      hintText: '0300-1234567',
                      border: OutlineInputBorder(),
                    ),
                    validator: AppValidators.validatePhoneNumber,
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: alertType,
                    dropdownColor: const Color(0xFF202024),
                    style: GoogleFonts.montserrat(color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Alert Channel',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'both', child: Text('Call + SMS')),
                      DropdownMenuItem(value: 'sms', child: Text('SMS Only')),
                      DropdownMenuItem(value: 'call', child: Text('Call Only')),
                    ],
                    onChanged: (val) {
                      if (val != null) setDialogState(() => alertType = val);
                    },
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Primary Contact',
                      style: GoogleFonts.montserrat(
                        color: Colors.white,
                        fontSize: 14,
                      ),
                    ),
                    activeThumbColor: const Color(0xFFFF1E00),
                    value: isPrimary,
                    onChanged: (v) => setDialogState(() => isPrimary = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setDialogState(() => saving = true);
                      try {
                        if (existing == null) {
                          await _contactsService.addContact(
                            name: nameCtrl.text,
                            phoneNumber: phoneCtrl.text,
                            alertType: alertType,
                            isPrimary: isPrimary,
                          );
                        } else {
                          await _contactsService.editContact(
                            contactId: existing['id'].toString(),
                            name: nameCtrl.text,
                            phoneNumber: phoneCtrl.text,
                            alertType: alertType,
                            isPrimary: isPrimary,
                          );
                        }
                        if (!dialogContext.mounted) return;
                        Navigator.of(dialogContext).pop();
                        await _loadContacts();
                      } catch (e) {
                        setDialogState(() => saving = false);
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              e.toString().replaceFirst('Exception: ', ''),
                            ),
                          ),
                        );
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFF1E00),
                foregroundColor: Colors.white,
              ),
              child: Text(saving ? 'Saving...' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteContact(Map<String, dynamic> contact) async {
    try {
      await _contactsService.removeContact(contactId: contact['id'].toString());
      await _loadContacts();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Emergency Contacts',
                      style: GoogleFonts.montserrat(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Alerted automatically during SOS & Check-In',
                      style: GoogleFonts.montserrat(
                        color: Colors.white60,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: () => _openContactDialog(),
                icon: const Icon(Icons.person_add, size: 18),
                label: const Text('Add'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFF1E00),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  visualDensity: VisualDensity.compact,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(
                  child: CircularProgressIndicator(color: Color(0xFFFF1E00)),
                )
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _error!,
                          style: GoogleFonts.montserrat(color: Colors.white70),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : _contacts.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.group_add_outlined,
                                  size: 56,
                                  color: Colors.white38,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'No emergency contacts yet',
                                  style: GoogleFonts.montserrat(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Add trusted friends or family to receive live location alerts when SOS is triggered.',
                                  style: GoogleFonts.montserrat(
                                    color: Colors.white60,
                                    fontSize: 13,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _loadContacts,
                          color: const Color(0xFFFF1E00),
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                            itemCount: _contacts.length,
                            itemBuilder: (context, index) {
                              final c = _contacts[index];
                              final name = c['name'].toString();
                              final phone = c['phone_number'].toString();
                              final alertType =
                                  c['alert_type'].toString().toUpperCase();
                              final isPrimary = c['is_primary'] == true;

                              return Card(
                                color: const Color(0xFF161616),
                                margin: const EdgeInsets.only(bottom: 10),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  side: BorderSide(
                                    color: isPrimary
                                        ? const Color(0xFFFF1E00)
                                        : Colors.white10,
                                  ),
                                ),
                                child: ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 8,
                                  ),
                                  leading: CircleAvatar(
                                    backgroundColor: isPrimary
                                        ? const Color(0xFFFF1E00)
                                        : const Color(0xFF242426),
                                    child: Text(
                                      name.isNotEmpty
                                          ? name[0].toUpperCase()
                                          : '?',
                                      style: GoogleFonts.montserrat(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  title: Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          name,
                                          style: GoogleFonts.montserrat(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w700,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if (isPrimary) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFFF1E00),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            'PRIMARY',
                                            style: GoogleFonts.montserrat(
                                              color: Colors.white,
                                              fontSize: 9,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  subtitle: Text(
                                    '$phone • $alertType',
                                    style: GoogleFonts.montserrat(
                                      color: Colors.white70,
                                      fontSize: 13,
                                    ),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'Call',
                                        icon: const Icon(
                                          Icons.call,
                                          color: Colors.greenAccent,
                                          size: 20,
                                        ),
                                        onPressed: () => _emergencyService
                                            .callPhoneNumber(phone),
                                      ),
                                      IconButton(
                                        tooltip: 'Edit',
                                        icon: const Icon(
                                          Icons.edit_outlined,
                                          color: Colors.white70,
                                          size: 20,
                                        ),
                                        onPressed: () =>
                                            _openContactDialog(existing: c),
                                      ),
                                      IconButton(
                                        tooltip: 'Delete',
                                        icon: const Icon(
                                          Icons.delete_outline,
                                          color: Color(0xFFFF5940),
                                          size: 20,
                                        ),
                                        onPressed: () => _deleteContact(c),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
        ),
      ],
    );
  }
}

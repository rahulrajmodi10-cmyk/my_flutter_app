import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../models/booking.dart';
import '../models/guest.dart';
import '../providers/auth_provider.dart';
import '../providers/rooms_provider.dart';
import '../services/id_scan_service.dart';

class BookingFormScreen extends ConsumerStatefulWidget {
  final String? preselectedRoomId;
  const BookingFormScreen({super.key, this.preselectedRoomId});

  @override
  ConsumerState<BookingFormScreen> createState() => _BookingFormScreenState();
}

class _BookingFormScreenState extends ConsumerState<BookingFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phone = TextEditingController();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _gstin = TextEditingController();
  final _stateCode = TextEditingController();
  final _rate = TextEditingController();
  final _advance = TextEditingController(text: '0');
  final _adults = TextEditingController(text: '2');
  final _children = TextEditingController(text: '0');
  String? _roomId;
  DateTime _checkIn = DateTime.now();
  DateTime _checkOut = DateTime.now().add(const Duration(days: 1));
  String _source = 'walk-in';
  bool _busy = false;
  bool _consent = false;
  bool _checkInNow = false;
  bool _ratePrefilled = false;
  Guest? _foundGuest;
  ParsedId? _scannedId;

  @override
  void initState() {
    super.initState();
    _roomId = widget.preselectedRoomId;
    final now = DateTime.now();
    _checkInNow = _checkIn.year == now.year &&
        _checkIn.month == now.month &&
        _checkIn.day == now.day;
  }

  @override
  void dispose() {
    _phone.dispose();
    _name.dispose();
    _email.dispose();
    _gstin.dispose();
    _stateCode.dispose();
    _rate.dispose();
    _advance.dispose();
    _adults.dispose();
    _children.dispose();
    super.dispose();
  }

  /// Digits only, dropping a +91 country code or leading 0, so
  /// '+91 98XXX' / '0 98XXX' / '98XXX' all match the same stored guest.
  static String _normalizePhone(String raw) {
    var digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 12 && digits.startsWith('91')) {
      digits = digits.substring(2);
    } else if (digits.length == 11 && digits.startsWith('0')) {
      digits = digits.substring(1);
    }
    return digits;
  }

  Future<void> _pickDate(bool isCheckIn) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isCheckIn ? _checkIn : _checkOut,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    if (isCheckIn) {
      setState(() {
        _checkIn = picked;
        if (!_checkOut.isAfter(_checkIn)) {
          _checkOut = _checkIn.add(const Duration(days: 1));
        }
      });
    } else if (!picked.isAfter(_checkIn)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Check-out must be after check-in')),
      );
    } else {
      setState(() => _checkOut = picked);
    }
  }

  Future<void> _findGuest() async {
    final db = ref.read(dbProvider);
    try {
      final g = await db.findGuestByPhone(_normalizePhone(_phone.text));
      if (!mounted) return;
      setState(() {
        _foundGuest = g;
        _name.text = g.name;
        _email.text = g.email ?? '';
        _gstin.text = g.gstin ?? '';
        _stateCode.text = g.stateCode ?? '';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Existing guest found — details prefilled')),
      );
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() => _foundGuest = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.toString().contains('not found')
                ? 'No guest with this phone — a new guest will be created'
                : 'Guest lookup failed: $e',
          ),
        ),
      );
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_roomId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select a room first')),
      );
      return;
    }
    if (!_checkOut.isAfter(_checkIn)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Check-out must be after check-in')),
      );
      return;
    }
    if (!_consent) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please confirm the guest consent below')),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final db = ref.read(dbProvider);
      final phone = _normalizePhone(_phone.text);
      final email = _email.text.trim().isEmpty ? null : _email.text.trim();
      final gstin =
          _gstin.text.trim().isEmpty ? null : _gstin.text.trim().toUpperCase();
      final stateCode = _stateCode.text.trim();

      // Friendly pre-check; the DB exclusion constraint still guards races.
      if (await db.roomBookedFor(_roomId!, _checkIn, _checkOut)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('That room is already booked for these dates')),
          );
        }
        return;
      }

      // Resolve the guest from the CURRENT phone (never a stale Find result,
      // and re-lookup here prevents duplicates after a failed first submit).
      Guest? guest =
          (_foundGuest != null && _foundGuest!.phone == phone) ? _foundGuest : null;
      if (guest == null) {
        try {
          guest = await db.findGuestByPhone(phone);
        } on Exception catch (e) {
          if (!e.toString().contains('not found')) rethrow;
        }
      }
      final bool isNewGuest;
      if (guest == null) {
        guest = await db.createGuest(Guest(
          id: '',
          name: _name.text.trim(),
          phone: phone,
          email: email,
          stateCode: stateCode,
          gstin: gstin,
          idType: _scannedId?.type,
          idNumberMasked: _scannedId?.masked,
          consentAt: DateTime.now(),
        ));
        isNewGuest = true;
      } else {
        isNewGuest = false;
        await db.updateGuestDetails(
          guest.id,
          name: _name.text.trim(),
          email: email,
          gstin: gstin,
          stateCode: stateCode,
        );
      }

      final booking = await db.createBooking(Booking(
        id: '',
        guestId: guest.id,
        roomId: _roomId!,
        checkIn: _checkIn,
        checkOut: _checkOut,
        adults: int.tryParse(_adults.text) ?? 2,
        children: int.tryParse(_children.text) ?? 0,
        rate: double.tryParse(_rate.text) ?? 0,
        advance: double.tryParse(_advance.text) ?? 0,
        source: _source,
        status: 'booked',
      ));
      if (_checkInNow) {
        // Opens the folio (+posts any advance) and marks room occupied —
        // without this the folio/check-out flow was unreachable.
        await db.checkIn(booking.id, _roomId!, advance: booking.advance);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _checkInNow
                  ? 'Checked in — folio opened${isNewGuest ? ' (new guest created)' : ''}'
                  : 'Booking created${isNewGuest ? ' (new guest created)' : ''}',
            ),
          ),
        );
        context.go('/rooms');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Booking failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final board = ref.watch(roomBoardProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('New booking')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            board.when(
              data: (rooms) {
                // Prefill the rate when a room was preselected from the board.
                if (!_ratePrefilled && _roomId != null && _rate.text.isEmpty) {
                  _ratePrefilled = true;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted) return;
                    final m = rooms.where((r) => r.room.id == _roomId);
                    if (m.isNotEmpty) {
                      _rate.text = m.first.price.toStringAsFixed(2);
                    }
                  });
                }
                return DropdownButtonFormField<String>(
                initialValue: _roomId,
                decoration: const InputDecoration(labelText: 'Room', border: OutlineInputBorder()),
                items: rooms
                    .where((r) => r.room.isAvailable || r.room.id == _roomId)
                    .map((r) => DropdownMenuItem(
                          value: r.room.id,
                          child: Text('${r.room.number} — ${r.category.name} (₹${r.price.toStringAsFixed(0)})'),
                        ))
                    .toList(),
                onChanged: (v) {
                  setState(() {
                    _roomId = v;
                    final r = rooms.firstWhere((e) => e.room.id == v);
                    _rate.text = r.price.toStringAsFixed(0);
                  });
                },
                validator: (v) => v == null ? 'Select a room' : null,
                );
              },
              loading: () => const LinearProgressIndicator(),
              error: (e, _) => Text('Error: $e'),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickDate(true),
                  icon: const Icon(Icons.login),
                  label: Text('In: ${DateFormat('dd-MM-yyyy').format(_checkIn)}'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickDate(false),
                  icon: const Icon(Icons.logout),
                  label: Text('Out: ${DateFormat('dd-MM-yyyy').format(_checkOut)}'),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: _phone,
                  decoration: const InputDecoration(labelText: 'Guest phone', border: OutlineInputBorder()),
                  keyboardType: TextInputType.phone,
                  validator: (v) => _normalizePhone(v ?? '').length == 10
                      ? null
                      : 'Enter a 10-digit phone number',
                  onChanged: (_) {
                    // Editing the phone invalidates any earlier Find result.
                    if (_foundGuest != null) setState(() => _foundGuest = null);
                  },
                  onFieldSubmitted: (_) => _findGuest(),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(onPressed: _findGuest, child: const Text('Find')),
              TextButton(
                onPressed: () async {
                  final parsed = await context.push<ParsedId>('/scan-id');
                  if (!mounted || parsed == null) return;
                  setState(() {
                    _scannedId = parsed;
                    if (parsed.name != null && _name.text.trim().isEmpty) {
                      _name.text = parsed.name!;
                    }
                  });
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                          'ID captured: ${parsed.type.toUpperCase()} ${parsed.masked}'),
                    ),
                  );
                },
                child: const Text('Scan ID'),
              ),
            ]),
            const SizedBox(height: 12),
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Guest name', border: OutlineInputBorder()),
              validator: (v) => v == null || v.trim().isEmpty ? 'Name required' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _email,
              decoration: const InputDecoration(labelText: 'Email (optional)', border: OutlineInputBorder()),
              keyboardType: TextInputType.emailAddress,
              validator: (v) {
                final t = (v ?? '').trim();
                if (t.isEmpty) return null;
                return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)
                    ? null
                    : 'Enter a valid email';
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _gstin,
              decoration: const InputDecoration(labelText: 'Guest GSTIN (B2B, optional)', border: OutlineInputBorder()),
              validator: (v) {
                final t = (v ?? '').trim().toUpperCase();
                if (t.isEmpty) return null;
                return RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$')
                        .hasMatch(t)
                    ? null
                    : 'Invalid GSTIN';
              },
            ),
            const SizedBox(height: 12),
            // Guest state decides CGST/SGST vs IGST on the invoice — it must
            // be collected here; previously it was never asked anywhere and
            // every guest silently defaulted to intra-state.
            TextFormField(
              controller: _stateCode,
              decoration: const InputDecoration(
                  labelText: 'Guest state code (2 digits, e.g. 22 = Chhattisgarh)',
                  border: OutlineInputBorder()),
              keyboardType: TextInputType.number,
              validator: (v) => RegExp(r'^\d{2}$').hasMatch((v ?? '').trim())
                  ? null
                  : 'State code required (2 digits) — needed for GST',
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: _rate,
                  decoration: const InputDecoration(labelText: 'Rate / night (₹)', border: OutlineInputBorder()),
                  keyboardType: TextInputType.number,
                  validator: (v) {
                    final n = double.tryParse(v ?? '');
                    return (n == null || n <= 0) ? 'Rate must be greater than 0' : null;
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextFormField(
                  controller: _advance,
                  decoration: const InputDecoration(labelText: 'Advance (₹)', border: OutlineInputBorder()),
                  keyboardType: TextInputType.number,
                  validator: (v) {
                    final t = (v ?? '').trim();
                    if (t.isEmpty) return null;
                    final n = double.tryParse(t);
                    return (n == null || n < 0) ? 'Enter 0 or a positive amount' : null;
                  },
                ),
              ),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: _adults,
                  decoration: const InputDecoration(labelText: 'Adults', border: OutlineInputBorder()),
                  keyboardType: TextInputType.number,
                  validator: (v) {
                    final n = int.tryParse((v ?? '').trim());
                    return (n == null || n < 1 || n > 20) ? '1–20' : null;
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextFormField(
                  controller: _children,
                  decoration: const InputDecoration(labelText: 'Children', border: OutlineInputBorder()),
                  keyboardType: TextInputType.number,
                  validator: (v) {
                    final n = int.tryParse((v ?? '').trim());
                    return (n == null || n < 0 || n > 20) ? '0–20' : null;
                  },
                ),
              ),
            ]),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _source,
              decoration: const InputDecoration(labelText: 'Source', border: OutlineInputBorder()),
              items: const ['walk-in', 'phone', 'whatsapp', 'ota', 'website']
                  .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                  .toList(),
              onChanged: (v) => setState(() => _source = v!),
            ),
            const SizedBox(height: 12),
            CheckboxListTile(
              value: _checkInNow,
              onChanged: (v) => setState(() => _checkInNow = v ?? false),
              title: const Text('Check in now'),
              subtitle: const Text('Opens the folio, posts any advance, marks the room occupied'),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
            ),
            CheckboxListTile(
              value: _consent,
              onChanged: (v) => setState(() => _consent = v ?? false),
              title: const Text('Guest consent'),
              subtitle: const Text('Guest agrees to ID details being stored (masked) for check-in compliance'),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _busy ? null : _submit,
              child: _busy ? const CircularProgressIndicator() : const Text('Create booking'),
            ),
          ],
        ),
      ),
    );
  }
}

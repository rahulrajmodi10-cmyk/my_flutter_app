import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../models/booking.dart';
import '../models/guest.dart';
import '../providers/auth_provider.dart';
import '../providers/rooms_provider.dart';
import '../services/id_scan_service.dart';
import '../utils/gstin_validator.dart';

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
  final _rate = TextEditingController();
  final _advance = TextEditingController(text: '0');
  final _adults = TextEditingController(text: '2');
  final _children = TextEditingController(text: '0');
  final _idNumberMasked = TextEditingController();
  String? _roomId;
  DateTime _checkIn = DateTime.now();
  DateTime _checkOut = DateTime.now().add(const Duration(days: 1));
  String _source = 'walk-in';
  String? _guestState;
  bool _busy = false;
  bool _consent = false;
  bool _checkInNow = false;
  Guest? _foundGuest;
  String? _idType;
  String? _idImagePath;
  XFile? _photoFile;
  /// Set once the rate has been auto-filled, so we never overwrite a rate the
  /// user typed by hand.
  bool _rateAutoFilled = false;

  static const _idTypes = <String, String>{
    'aadhaar': 'Aadhaar',
    'pan': 'PAN',
    'voter': 'Voter ID',
    'passport': 'Passport',
    'dl': 'Driving Licence',
    'other': 'Other',
  };

  // Indian state codes (GST) for the guest-state dropdown.
  static const _states = {
    '01': 'Jammu & Kashmir', '02': 'Himachal Pradesh', '03': 'Punjab',
    '04': 'Chandigarh', '05': 'Uttarakhand', '06': 'Haryana', '07': 'Delhi',
    '08': 'Rajasthan', '09': 'Uttar Pradesh', '10': 'Bihar', '11': 'Sikkim',
    '12': 'Arunachal Pradesh', '13': 'Nagaland', '14': 'Manipur', '15': 'Mizoram',
    '16': 'Tripura', '17': 'Meghalaya', '18': 'Assam', '19': 'West Bengal',
    '20': 'Jharkhand', '21': 'Odisha', '22': 'Chhattisgarh', '23': 'Madhya Pradesh',
    '24': 'Gujarat', '26': 'Dadra & Nagar Haveli', '27': 'Maharashtra',
    '28': 'Andhra Pradesh (old)', '29': 'Karnataka', '30': 'Goa',
    '31': 'Lakshadweep', '32': 'Kerala', '33': 'Tamil Nadu', '34': 'Puducherry',
    '35': 'Andaman & Nicobar', '36': 'Telangana', '37': 'Andhra Pradesh',
  };

  @override
  void initState() {
    super.initState();
    _roomId = widget.preselectedRoomId;
    final now = DateTime.now();
    _checkInNow = _checkIn.year == now.year &&
        _checkIn.month == now.month &&
        _checkIn.day == now.day;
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

  @override
  void dispose() {
    _phone.dispose();
    _name.dispose();
    _email.dispose();
    _gstin.dispose();
    _rate.dispose();
    _advance.dispose();
    _adults.dispose();
    _children.dispose();
    _idNumberMasked.dispose();
    super.dispose();
  }

  /// Fill the rate from the selected room's category price (once).
  void _syncRateWithRoom(List<RoomWithCategory> rooms, String? roomId) {
    if (_rateAutoFilled || roomId == null) return;
    final match = rooms.where((e) => e.room.id == roomId).firstOrNull;
    if (match == null) return;
    _rateAutoFilled = true;
    _rate.text = match.price.toStringAsFixed(0);
  }

  /// Scan an ID and apply the parsed (masked) result to the form.
  Future<void> _scanId() async {
    final parsed = await context.push<ParsedId>('/scan-id');
    if (parsed == null || !mounted) return;
    setState(() {
      _idType = parsed.type;
      _idNumberMasked.text = parsed.masked;
      _idImagePath = parsed.imagePath;
      if (parsed.name != null && _name.text.trim().isEmpty) {
        _name.text = parsed.name!;
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${parsed.type.toUpperCase()} applied — number stored masked')),
    );
  }

  /// Capture a guest photo for the booking.
  Future<void> _capturePhoto() async {
    try {
      final picker = ImagePicker();
      // The camera is only available on mobile; on web / desktop the picker
      // falls back to the file / gallery picker.
      final source = (kIsWeb || defaultTargetPlatform == TargetPlatform.windows ||
              defaultTargetPlatform == TargetPlatform.linux ||
              defaultTargetPlatform == TargetPlatform.macOS)
          ? ImageSource.gallery
          : ImageSource.camera;
      final img = await picker.pickImage(
        source: source,
        imageQuality: 80,
        maxWidth: 1200,
      );
      if (img == null) return;
      if (!mounted) return;
      setState(() => _photoFile = img);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Guest photo attached')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not capture photo: $e')),
        );
      }
    }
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
        _guestState = g.stateCode;
        _idType = g.idType;
        _idNumberMasked.text = g.idNumberMasked ?? '';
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
    if (!_formKey.currentState!.validate() || _roomId == null) return;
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

      // Resolve the guest from the CURRENT phone (never a stale Find result;
      // re-lookup here also prevents duplicates after a failed first submit).
      Guest? guest =
          (_foundGuest != null && _foundGuest!.phone == phone) ? _foundGuest : null;
      if (guest == null) {
        try {
          guest = await db.findGuestByPhone(phone);
        } on Exception catch (e) {
          if (!e.toString().contains('not found')) rethrow;
        }
      }

      // Upload the guest photo and ID image to their private buckets first.
      String? photoUrl;
      String? idImageUrl;
      if (_photoFile != null) {
        final bytes = await _photoFile!.readAsBytes();
        photoUrl = await db.uploadPrivate(
          'guest-photos',
          'guest-${DateTime.now().millisecondsSinceEpoch}.jpg',
          bytes,
        );
      }
      if (_idImagePath != null) {
        final bytes = await XFile(_idImagePath!).readAsBytes();
        idImageUrl = await db.uploadPrivate(
          'id-docs',
          'id-${DateTime.now().millisecondsSinceEpoch}.jpg',
          bytes,
        );
      }

      final bool isNewGuest;
      if (guest == null) {
        guest = await db.createGuest(Guest(
          id: '',
          name: _name.text.trim(),
          phone: phone,
          email: _email.text.trim().isEmpty ? null : _email.text.trim(),
          stateCode: _guestState,
          gstin: _gstin.text.trim().isEmpty ? null : _gstin.text.trim().toUpperCase(),
          idType: _idType,
          idNumberMasked:
              _idNumberMasked.text.trim().isEmpty ? null : _idNumberMasked.text.trim(),
          idImageUrl: idImageUrl,
          photoUrl: photoUrl,
          consentAt: DateTime.now(),
        ));
        isNewGuest = true;
      } else {
        isNewGuest = false;
        await db.updateGuestDetails(
          guest.id,
          name: _name.text.trim(),
          email: _email.text.trim().isEmpty ? null : _email.text.trim(),
          gstin: _gstin.text.trim().isEmpty ? null : _gstin.text.trim().toUpperCase(),
          stateCode: _guestState,
        );
      }

      final booking = await db.createBooking(Booking(
        id: '',
        guestId: guest.id,
        roomId: _roomId!,
        checkIn: _checkIn,
        checkOut: _checkOut,
        adults: int.tryParse(_adults.text.trim()) ?? 1,
        children: int.tryParse(_children.text.trim()) ?? 0,
        rate: double.tryParse(_rate.text) ?? 0,
        advance: double.tryParse(_advance.text.trim()) ?? 0,
        source: _source,
        status: 'booked',
      ));
      if (_checkInNow) {
        // Opens the folio (+posts any advance) and marks the room occupied.
        await db.checkInBooking(booking.id);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _checkInNow
                  ? 'Checked in — folio opened'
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
                // Keep the rate in sync when a room was preselected (e.g. the
                // booking was started from the room board).
                _syncRateWithRoom(rooms, _roomId);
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
                      _rateAutoFilled = true;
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
                onPressed: _scanId,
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
            DropdownButtonFormField<String>(
              // Rebuild when Find pre-fills the state from an existing guest.
              key: ValueKey('guest-state-${_guestState ?? ''}'),
              initialValue: _guestState,
              decoration: const InputDecoration(labelText: 'Guest state (GST)', border: OutlineInputBorder()),
              items: _states.entries
                  .map((e) => DropdownMenuItem(value: e.key, child: Text('${e.key} — ${e.value}')))
                  .toList(),
              onChanged: (v) => setState(() => _guestState = v),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _gstin,
              decoration: const InputDecoration(labelText: 'Guest GSTIN (B2B, optional)', border: OutlineInputBorder()),
              textCapitalization: TextCapitalization.characters,
              validator: (v) {
                final value = (v ?? '').trim();
                if (value.isEmpty) return null;
                return GstinValidator.describeProblem(value);
              },
            ),
            const SizedBox(height: 16),
            // --- ID verification (scanned or entered manually) ---
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _idType,
                  decoration: const InputDecoration(labelText: 'ID type', border: OutlineInputBorder()),
                  items: _idTypes.entries
                      .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                      .toList(),
                  onChanged: (v) => setState(() => _idType = v),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextFormField(
                  controller: _idNumberMasked,
                  decoration: const InputDecoration(
                    labelText: 'ID number (masked)',
                    helperText: 'Only the last 4 digits are stored',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _capturePhoto,
              icon: const Icon(Icons.photo_camera),
              label: Text(_photoFile == null ? 'Capture guest photo' : 'Photo captured ✓'),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: _adults,
                  decoration: const InputDecoration(labelText: 'Adults', border: OutlineInputBorder()),
                  keyboardType: TextInputType.number,
                  validator: (v) {
                    final n = int.tryParse((v ?? '').trim());
                    if (n == null || n < 1) return 'Min 1';
                    return null;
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
                    if (n == null || n < 0) return 'Min 0';
                    return null;
                  },
                ),
              ),
              const SizedBox(width: 8),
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
            ]),
            const SizedBox(height: 12),
            TextFormField(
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

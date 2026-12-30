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
import '../providers/time_format_provider.dart';
import '../services/id_scan_service.dart';
import '../theme/app_theme.dart';
import '../utils/gstin_validator.dart';
import '../utils/payment_method.dart';
import '../utils/time_format.dart';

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
  DateTime? _actualCheckInAt;
  DateTime? _actualCheckOutAt;
  String _source = 'walk-in';
  String? _guestState;
  bool _busy = false;
  bool _consent = false;
  bool _checkInNow = false;
  String _checkInPaymentMethod = 'cash';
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
    '01': 'Jammu & Kashmir',
    '02': 'Himachal Pradesh',
    '03': 'Punjab',
    '04': 'Chandigarh',
    '05': 'Uttarakhand',
    '06': 'Haryana',
    '07': 'Delhi',
    '08': 'Rajasthan',
    '09': 'Uttar Pradesh',
    '10': 'Bihar',
    '11': 'Sikkim',
    '12': 'Arunachal Pradesh',
    '13': 'Nagaland',
    '14': 'Manipur',
    '15': 'Mizoram',
    '16': 'Tripura',
    '17': 'Meghalaya',
    '18': 'Assam',
    '19': 'West Bengal',
    '20': 'Jharkhand',
    '21': 'Odisha',
    '22': 'Chhattisgarh',
    '23': 'Madhya Pradesh',
    '24': 'Gujarat',
    '26': 'Dadra & Nagar Haveli',
    '27': 'Maharashtra',
    '28': 'Andhra Pradesh (old)',
    '29': 'Karnataka',
    '30': 'Goa',
    '31': 'Lakshadweep',
    '32': 'Kerala',
    '33': 'Tamil Nadu',
    '34': 'Puducherry',
    '35': 'Andaman & Nicobar',
    '36': 'Telangana',
    '37': 'Andhra Pradesh',
  };

  @override
  void initState() {
    super.initState();
    _roomId = widget.preselectedRoomId;
    final now = DateTime.now();
    _checkInNow =
        _checkIn.year == now.year &&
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
    final parsed = await context.push<ParsedId>('/dashboard/scan-id');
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
      SnackBar(
        content: Text(
          '${parsed.type.toUpperCase()} applied — number stored masked',
        ),
      ),
    );
  }

  /// Capture a guest photo for the booking.
  Future<void> _capturePhoto() async {
    try {
      final picker = ImagePicker();
      // The camera is only available on mobile; on web / desktop the picker
      // falls back to the file / gallery picker.
      final source =
          (kIsWeb ||
              defaultTargetPlatform == TargetPlatform.windows ||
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
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Guest photo attached')));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not capture photo: $e')));
      }
    }
  }

  Future<void> _pickDate(bool isCheckIn) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isCheckIn ? _checkIn : _checkOut,
      firstDate: DateTime(2020),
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

  Future<void> _pickActualDateTime(bool isCheckIn) async {
    final base = isCheckIn ? (_actualCheckInAt ?? _checkIn) : (_actualCheckOutAt ?? _checkOut);
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime(base.year, base.month, base.day),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (time == null || !mounted) return;
    final dt = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    setState(() {
      if (isCheckIn) {
        _actualCheckInAt = dt;
      } else {
        _actualCheckOutAt = dt;
      }
    });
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
        const SnackBar(
          content: Text('Existing guest found — details prefilled'),
        ),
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
      final conflict = await db.roomBookingConflict(
        _roomId!,
        _checkIn,
        _checkOut,
      );
      if (conflict != null) {
        final from = DateTime.tryParse('${conflict['check_in'] ?? ''}');
        final to = DateTime.tryParse('${conflict['check_out'] ?? ''}');
        final range = from != null && to != null
            ? ' (${DateFormat('d MMM').format(from)} – ${DateFormat('d MMM').format(to)})'
            : '';
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Room already booked$range. Open Bookings to view or cancel it.',
              ),
            ),
          );
        }
        return;
      }

      // Resolve the guest from the CURRENT phone + name. A different person
      // sharing a phone number gets their own guest record instead of
      // renaming the first guest (which made rooms 101/102 show the same
      // name and rewrote that guest's past bookings).
      final typedName = _name.text.trim();
      Guest? guest =
          _foundGuest != null &&
              _foundGuest!.phone == phone &&
              _foundGuest!.name.trim().toLowerCase() == typedName.toLowerCase()
          ? _foundGuest
          : null;
      guest ??= await db.findGuestMatching(phone, typedName);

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
        guest = await db.createGuest(
          Guest(
            id: '',
            name: _name.text.trim(),
            phone: phone,
            email: _email.text.trim().isEmpty ? null : _email.text.trim(),
            stateCode: _guestState,
            gstin: _gstin.text.trim().isEmpty
                ? null
                : _gstin.text.trim().toUpperCase(),
            idType: _idType,
            idNumberMasked: _idNumberMasked.text.trim().isEmpty
                ? null
                : _idNumberMasked.text.trim(),
            idImageUrl: idImageUrl,
            photoUrl: photoUrl,
            consentAt: DateTime.now(),
          ),
        );
        isNewGuest = true;
      } else {
        isNewGuest = false;
        await db.updateGuestDetails(
          guest.id,
          name: guest.name,
          email: _email.text.trim().isEmpty ? null : _email.text.trim(),
          gstin: _gstin.text.trim().isEmpty
              ? null
              : _gstin.text.trim().toUpperCase(),
          stateCode: _guestState,
        );
      }

      final booking = await db.createBooking(
        Booking(
          id: '',
          guestId: guest.id,
          roomId: _roomId!,
          checkIn: _checkIn,
          checkOut: _checkOut,
          actualCheckInAt: _checkInNow ? (_actualCheckInAt ?? DateTime.now()) : _actualCheckInAt,
          actualCheckOutAt: _actualCheckOutAt,
          adults: int.tryParse(_adults.text.trim()) ?? 1,
          children: int.tryParse(_children.text.trim()) ?? 0,
          rate: double.tryParse(_rate.text) ?? 0,
          advance: double.tryParse(_advance.text.trim()) ?? 0,
          source: _source,
          status: 'booked',
        ),
      );
      if (_checkInNow) {
        // Opens the folio (+posts any advance with the chosen method)
        // and marks the room occupied.
        await db.checkInBooking(
          booking.id,
          actualCheckInAt: _actualCheckInAt ?? DateTime.now(),
          amountAtCheckIn: double.tryParse(_advance.text.trim()) ?? 0,
          paymentMethod: _checkInPaymentMethod,
        );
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
        context.go('/dashboard/rooms');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Booking failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final board = ref.watch(roomBoardProvider);
    final use24 = ref.watch(timeFormatProvider).asData?.value ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('New booking')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            _FormSection(
              title: 'Stay details',
              icon: Icons.event_available_rounded,
              children: [
                board.when(
                  data: (rooms) {
                    // Keep the rate in sync when a room was preselected (e.g.
                    // the booking was started from the room board).
                    _syncRateWithRoom(rooms, _roomId);
                    return DropdownButtonFormField<String>(
                      initialValue: _roomId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Room',
                        prefixIcon: Icon(Icons.meeting_room_outlined),
                      ),
                      items: rooms
                          .where(
                            (r) => r.room.isAvailable || r.room.id == _roomId,
                          )
                          .map(
                            (r) => DropdownMenuItem(
                              value: r.room.id,
                              child: Text(
                                '${r.room.number} — ${r.category.name} (₹${r.price.toStringAsFixed(0)})',
                              ),
                            ),
                          )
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
                  loading: () => const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: LinearProgressIndicator(),
                  ),
                  error: (e, _) => Text(
                    'Error: $e',
                    style: const TextStyle(color: AppColors.danger),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _DateField(
                        label: 'Check-in',
                        icon: Icons.login_rounded,
                        date: _checkIn,
                        onTap: () => _pickDate(true),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _DateField(
                        label: 'Check-out',
                        icon: Icons.logout_rounded,
                        date: _checkOut,
                        onTap: () => _pickDate(false),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _source,
                  decoration: const InputDecoration(
                    labelText: 'Booking source',
                    prefixIcon: Icon(Icons.travel_explore_rounded),
                  ),
                  items:
                      const ['walk-in', 'phone', 'whatsapp', 'ota', 'website']
                          .map(
                            (s) => DropdownMenuItem(
                              value: s,
                              child: Text(s[0].toUpperCase() + s.substring(1)),
                            ),
                          )
                          .toList(),
                  onChanged: (v) => setState(() => _source = v!),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _FormSection(
              title: 'Guest details',
              icon: Icons.person_outline_rounded,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _phone,
                        decoration: InputDecoration(
                          labelText: 'Guest phone',
                          prefixIcon: const Icon(Icons.phone_outlined),
                          suffixIcon: IconButton(
                            tooltip: 'Find existing guest',
                            onPressed: _findGuest,
                            icon: const Icon(Icons.search_rounded),
                          ),
                        ),
                        keyboardType: TextInputType.phone,
                        validator: (v) => _normalizePhone(v ?? '').length == 10
                            ? null
                            : 'Enter a 10-digit phone number',
                        onChanged: (_) {
                          // Editing the phone invalidates any earlier Find result.
                          if (_foundGuest != null) {
                            setState(() => _foundGuest = null);
                          }
                        },
                        onFieldSubmitted: (_) => _findGuest(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _scanId,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 54),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      child: const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.document_scanner_outlined, size: 20),
                          SizedBox(height: 2),
                          Text('Scan ID', style: TextStyle(fontSize: 11)),
                        ],
                      ),
                    ),
                  ],
                ),
                if (_foundGuest != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.success.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppColors.success.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.verified_user_outlined,
                          size: 16,
                          color: AppColors.success,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Existing guest: ${_foundGuest!.name}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.success,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(
                    labelText: 'Guest name',
                    prefixIcon: Icon(Icons.badge_outlined),
                  ),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? 'Name required' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _email,
                  decoration: const InputDecoration(
                    labelText: 'Email (optional)',
                    prefixIcon: Icon(Icons.mail_outline_rounded),
                  ),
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
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Guest state (GST)',
                    prefixIcon: Icon(Icons.map_outlined),
                  ),
                  items: _states.entries
                      .map(
                        (e) => DropdownMenuItem(
                          value: e.key,
                          child: Text('${e.key} — ${e.value}'),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => _guestState = v),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _gstin,
                  decoration: const InputDecoration(
                    labelText: 'Guest GSTIN (B2B, optional)',
                    prefixIcon: Icon(Icons.receipt_long_outlined),
                  ),
                  textCapitalization: TextCapitalization.characters,
                  validator: (v) {
                    final value = (v ?? '').trim();
                    if (value.isEmpty) return null;
                    return GstinValidator.describeProblem(value);
                  },
                ),
              ],
            ),
            const SizedBox(height: 14),
            _FormSection(
              title: 'Identity & photo',
              icon: Icons.verified_outlined,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _idType,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'ID type',
                          prefixIcon: Icon(Icons.credit_card_outlined),
                        ),
                        items: _idTypes.entries
                            .map(
                              (e) => DropdownMenuItem(
                                value: e.key,
                                child: Text(e.value),
                              ),
                            )
                            .toList(),
                        onChanged: (v) => setState(() => _idType = v),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _idNumberMasked,
                        decoration: const InputDecoration(
                          labelText: 'ID number (masked)',
                          helperText: 'Only the last 4 digits are stored',
                          helperMaxLines: 2,
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _capturePhoto,
                  icon: Icon(
                    _photoFile == null
                        ? Icons.photo_camera_outlined
                        : Icons.check_circle_outline_rounded,
                  ),
                  label: Text(
                    _photoFile == null
                        ? 'Capture guest photo'
                        : 'Photo captured ✓',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _FormSection(
              title: 'Occupancy & pricing',
              icon: Icons.people_outline_rounded,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _adults,
                        decoration: const InputDecoration(labelText: 'Adults'),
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
                        decoration: const InputDecoration(
                          labelText: 'Children',
                        ),
                        keyboardType: TextInputType.number,
                        validator: (v) {
                          final n = int.tryParse((v ?? '').trim());
                          if (n == null || n < 0) return 'Min 0';
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _rate,
                        decoration: const InputDecoration(
                          labelText: 'Rate / night (₹)',
                          prefixText: '₹ ',
                        ),
                        keyboardType: TextInputType.number,
                        validator: (v) {
                          final n = double.tryParse(v ?? '');
                          return (n == null || n <= 0)
                              ? 'Rate must be greater than 0'
                              : null;
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        controller: _advance,
                        decoration: const InputDecoration(
                          labelText: 'Advance (₹)',
                          prefixText: '₹ ',
                        ),
                        keyboardType: TextInputType.number,
                        validator: (v) {
                          final t = (v ?? '').trim();
                          if (t.isEmpty) return null;
                          final n = double.tryParse(t);
                          return (n == null || n < 0)
                              ? 'Enter 0 or a positive amount'
                              : null;
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    CheckboxListTile(
                      value: _checkInNow,
                      onChanged: (v) =>
                          setState(() => _checkInNow = v ?? false),
                      title: const Text(
                        'Check in now',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: const Text(
                        'Opens the folio, posts any advance, marks the room occupied',
                      ),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    if (_checkInNow) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Payment method at check-in',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.navy,
                              ),
                            ),
                            const SizedBox(height: 6),
                            SegmentedButton<String>(
                              segments: [
                                ButtonSegment(
                                  value: 'cash',
                                  label: Text(PaymentMethod.label('cash')),
                                  icon: Icon(PaymentMethod.icon('cash'), size: 18),
                                ),
                                ButtonSegment(
                                  value: 'upi',
                                  label: Text(PaymentMethod.label('upi')),
                                  icon: Icon(PaymentMethod.icon('upi'), size: 18),
                                ),
                              ],
                              selected: {_checkInPaymentMethod},
                              onSelectionChanged: (s) => setState(
                                () => _checkInPaymentMethod = s.first,
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Advance amount above is posted as the first receipt on the folio.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const Divider(height: 1, indent: 16, endIndent: 16),
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                      leading: const Icon(Icons.schedule_rounded, color: AppColors.navy),
                      title: const Text('Actual check-in time (optional)', style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(_actualCheckInAt == null ? 'Use now / set backdate-time for late entry' : TimeFormat.format(_actualCheckInAt!, use24: use24)),
                      trailing: TextButton(onPressed: () => _pickActualDateTime(true), child: Text(_actualCheckInAt == null ? 'Set' : 'Change')),
                      onTap: () => _pickActualDateTime(true),
                    ),
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                      leading: const Icon(Icons.history_toggle_off_rounded, color: AppColors.navy),
                      title: const Text('Actual check-out time (optional)', style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(_actualCheckOutAt == null ? 'Set if entering after guest already left' : TimeFormat.format(_actualCheckOutAt!, use24: use24)),
                      trailing: TextButton(onPressed: () => _pickActualDateTime(false), child: Text(_actualCheckOutAt == null ? 'Set' : 'Change')),
                      onTap: () => _pickActualDateTime(false),
                    ),
                    const Divider(height: 1, indent: 16, endIndent: 16),
                    CheckboxListTile(
                      value: _consent,
                      onChanged: (v) => setState(() => _consent = v ?? false),
                      title: const Text(
                        'Guest consent',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: const Text(
                        'Guest agrees to ID details being stored (masked) for check-in compliance',
                      ),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Create booking'),
            ),
          ],
        ),
      ),
    );
  }
}

class _FormSection extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Widget> children;

  const _FormSection({
    required this.title,
    required this.icon,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: AppColors.goldSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 17, color: AppColors.navy),
                ),
                const SizedBox(width: 10),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _DateField extends StatelessWidget {
  final String label;
  final IconData icon;
  final DateTime date;
  final VoidCallback onTap;

  const _DateField({
    required this.label,
    required this.icon,
    required this.date,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.cream.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: AppColors.navy),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    DateFormat('dd MMM yyyy').format(date),
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.expand_more_rounded,
              size: 18,
              color: AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}

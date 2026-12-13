import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../models/booking.dart';
import '../models/guest.dart';
import '../providers/auth_provider.dart';
import '../providers/rooms_provider.dart';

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
  String? _roomId;
  DateTime _checkIn = DateTime.now();
  DateTime _checkOut = DateTime.now().add(const Duration(days: 1));
  String _source = 'walk-in';
  bool _busy = false;
  Guest? _foundGuest;

  @override
  void initState() {
    super.initState();
    _roomId = widget.preselectedRoomId;
  }

  Future<void> _pickDate(bool isCheckIn) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isCheckIn ? _checkIn : _checkOut,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null) return;
    setState(() {
      if (isCheckIn) {
        _checkIn = picked;
        if (!_checkOut.isAfter(_checkIn)) {
          _checkOut = _checkIn.add(const Duration(days: 1));
        }
      } else {
        _checkOut = picked;
      }
    });
  }

  Future<void> _findGuest() async {
    final db = ref.read(dbProvider);
    try {
      final g = await db.findGuestByPhone(_phone.text.trim());
      setState(() {
        _foundGuest = g;
        _name.text = g.name;
        _email.text = g.email ?? '';
        _gstin.text = g.gstin ?? '';
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Existing guest found — details prefilled')),
        );
      }
    } catch (_) {
      setState(() => _foundGuest = null);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _roomId == null) return;
    setState(() => _busy = true);
    try {
      final db = ref.read(dbProvider);
      var guest = _foundGuest;
      guest ??= await db.createGuest(Guest(
        id: '',
        name: _name.text.trim(),
        phone: _phone.text.trim(),
        email: _email.text.trim().isEmpty ? null : _email.text.trim(),
        gstin: _gstin.text.trim().isEmpty ? null : _gstin.text.trim(),
        consentAt: DateTime.now(),
      ));
      final booking = await db.createBooking(Booking(
        id: '',
        guestId: guest.id,
        roomId: _roomId!,
        checkIn: _checkIn,
        checkOut: _checkOut,
        adults: 2,
        children: 0,
        rate: double.parse(_rate.text),
        advance: double.parse(_advance.text),
        source: _source,
        status: 'booked',
      ));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Booking created: room ${booking.roomId}')),
        );
        context.go('/rooms');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Booking failed (double booking?): $e')),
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
              data: (rooms) => DropdownButtonFormField<String>(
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
              ),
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
                  validator: (v) => v == null || v.trim().length < 10 ? 'Valid phone required' : null,
                  onFieldSubmitted: (_) => _findGuest(),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(onPressed: _findGuest, child: const Text('Find')),
              TextButton(
                onPressed: () => context.push('/scan-id'),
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
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _gstin,
              decoration: const InputDecoration(labelText: 'Guest GSTIN (B2B, optional)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: _rate,
                  decoration: const InputDecoration(labelText: 'Rate / night (₹)', border: OutlineInputBorder()),
                  keyboardType: TextInputType.number,
                  validator: (v) => double.tryParse(v ?? '') == null ? 'Number required' : null,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextFormField(
                  controller: _advance,
                  decoration: const InputDecoration(labelText: 'Advance (₹)', border: OutlineInputBorder()),
                  keyboardType: TextInputType.number,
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

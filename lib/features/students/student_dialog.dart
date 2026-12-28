import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/state.dart';
import '../../core/student_store.dart';
import '../../core/widgets.dart';

/// Registers a student, or changes [student].
Future<void> editStudent(BuildContext context, WidgetRef ref, [Student? student]) async {
  final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _StudentDialog(student));
  if (body == null || !context.mounted) return;
  await act(context, ref, () => ref.read(repoProvider).saveStudent(student?.id, body),
      student == null ? 'Student registered.' : 'Student updated.');
}

/// A date the person picks; the calendar opens on tap.
class DateField extends StatelessWidget {
  const DateField(this.label, this.value, this.onChanged, {super.key, this.first, this.last});
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime> onChanged;
  final DateTime? first, last;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () async {
          final now = DateTime.now();
          final lo = first ?? DateTime(now.year - 1);
          final hi = last ?? DateTime(now.year + 2, 12, 31);
          final start = value ?? now;
          final d = await showDatePicker(
            context: context,
            firstDate: lo,
            lastDate: hi,
            initialDate: start.isBefore(lo) ? lo : (start.isAfter(hi) ? hi : start),
          );
          if (d != null) onChanged(d);
        },
        child: InputDecorator(
          isEmpty: value == null,
          decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.event_rounded)),
          child: value == null ? null : Text(dmy(value!)),
        ),
      );
}

class _StudentDialog extends StatefulWidget {
  const _StudentDialog(this.student);
  final Student? student;
  @override
  State<_StudentDialog> createState() => _StudentDialogState();
}

class _StudentDialogState extends State<_StudentDialog> {
  late final _first = TextEditingController(text: widget.student?.firstName);
  late final _last = TextEditingController(text: widget.student?.lastName);
  late final _class = TextEditingController(text: widget.student?.className);
  late final _guardian = TextEditingController(text: widget.student?.guardianName);
  late final _phone = TextEditingController(text: widget.student?.guardianPhone);
  late final _email = TextEditingController(text: widget.student?.guardianEmail);
  late String? _section = widget.student?.section;
  late String? _residence = widget.student?.residence;
  late DateTime? _born = widget.student?.dateOfBirth;
  late bool _left = widget.student != null && !widget.student!.active;

  List<TextEditingController> get _all => [_first, _last, _class, _guardian, _phone, _email];

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _ok =>
      [_first, _last, _class, _guardian, _phone].every((c) => c.text.trim().isNotEmpty) &&
      _section != null &&
      _residence != null;

  Widget _text(TextEditingController c, String label, int max, [TextInputType? type]) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: c,
          maxLength: max,
          keyboardType: type,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: label, counterText: ''),
        ),
      );

  Widget _pick(String label, String? value, Map<String, String> options, ValueChanged<String?> onChanged) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<String>(
          value: value,
          isExpanded: true,
          decoration: InputDecoration(labelText: label),
          items: [for (final e in options.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: onChanged,
        ),
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.student == null ? 'Register student' : 'Edit ${widget.student!.number}'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(height: 6),
              _text(_first, 'First name *', 80),
              _text(_last, 'Last name *', 80),
              _pick('School *', _section, kSections, (v) => setState(() => _section = v)),
              _text(_class, 'Grade or form, e.g. Form 2 Blue *', 40),
              _pick('Boarder or day scholar *', _residence, kResidences, (v) => setState(() => _residence = v)),
              DateField('Date of birth', _born, (d) => setState(() => _born = d),
                  first: DateTime(DateTime.now().year - 30), last: DateTime.now()),
              const SizedBox(height: 12),
              _text(_guardian, 'Parent or guardian *', 150),
              _text(_phone, 'Parent or guardian phone *', 40, TextInputType.phone),
              _text(_email, 'Parent or guardian email', 150, TextInputType.emailAddress),
              if (widget.student != null)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _left,
                  onChanged: (v) => setState(() => _left = v),
                  title: const Text('Has left the college'),
                  subtitle: const Text('No new charges. What is owing can still be paid.'),
                ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: !_ok
                ? null
                : () => Navigator.pop(context, {
                      'firstName': _first.text.trim(),
                      'lastName': _last.text.trim(),
                      'section': _section,
                      'className': _class.text.trim(),
                      'residence': _residence,
                      if (_born != null) 'dateOfBirth': isoDate(_born!),
                      'guardianName': _guardian.text.trim(),
                      'guardianPhone': _phone.text.trim(),
                      if (_email.text.trim().isNotEmpty) 'guardianEmail': _email.text.trim(),
                      'status': _left ? 'LEFT' : 'ACTIVE',
                    }),
            child: const Text('Save'),
          ),
        ],
      );
}

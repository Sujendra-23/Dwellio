import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'app_store.dart';
import 'domain.dart';
import 'camera_screen.dart';
import 'ui_common.dart';

class RoomForm extends StatefulWidget {
  final AppStore store;
  final RoomSpec? initial;
  final Uint8List? photo;
  const RoomForm({super.key, required this.store, this.initial, this.photo});
  @override
  State<RoomForm> createState() => _RoomFormState();
}

class _RoomFormState extends State<RoomForm> {
  final form = GlobalKey<FormState>();
  late TextEditingController name,
      width,
      length,
      height,
      budget,
      postal,
      notes,
      doorX,
      doorWidth,
      clearance;
  late String type, country, style;
  bool door = false, busy = false, feet = false;
  Uint8List? photo;
  double get factor => feet ? 304.8 : 1000;
  @override
  void initState() {
    super.initState();
    final s =
        widget.initial ??
        RoomSpec(
          name: '',
          country: widget.store.country,
          budget: widget.store.country == 'IN' ? 50000 : 1500,
        );
    name = TextEditingController(text: s.name);
    width = TextEditingController(text: (s.width / 1000).toString());
    length = TextEditingController(text: (s.length / 1000).toString());
    height = TextEditingController(text: (s.height / 1000).toString());
    budget = TextEditingController(text: s.budget.toStringAsFixed(0));
    postal = TextEditingController(text: s.postal);
    notes = TextEditingController(text: s.notes);
    doorX = TextEditingController(text: (s.doorX / 1000).toString());
    doorWidth = TextEditingController(text: (s.doorWidth / 1000).toString());
    clearance = TextEditingController(
      text: (s.doorClearance / 1000).toString(),
    );
    type = s.type;
    country = s.country;
    style = s.style;
    door = s.doorMeasured;
    photo = widget.photo;
  }

  @override
  void dispose() {
    for (final c in [
      name,
      width,
      length,
      height,
      budget,
      postal,
      notes,
      doorX,
      doorWidth,
      clearance,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  double read(TextEditingController c) =>
      double.parse(c.text.replaceAll(',', ''));
  String? positive(String? s) {
    final n = double.tryParse((s ?? '').replaceAll(',', ''));
    return n == null || !n.isFinite || n <= 0
        ? 'Enter a positive number'
        : null;
  }

  Future<void> pick() async {
    try {
      final p = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 2560,
        maxHeight: 2560,
        imageQuality: 90,
        requestFullMetadata: false,
      );
      if (p != null) {
        final bytes = await p.readAsBytes();
        if (mounted) setState(() => photo = bytes);
      }
    } catch (_) {
      if (mounted) {
        await inform(
          context,
          'Could not open photos',
          'Please allow photo access or choose another image.',
        );
      }
    }
  }

  Future<void> camera() async {
    final bytes = await openPage<Uint8List>(
      context,
      const CameraScreen(captureEnabled: true),
    );
    if (bytes != null && mounted) setState(() => photo = bytes);
  }

  Future<void> scan() async {
    if (!isIOS) {
      await inform(
        context,
        'Use measured dimensions',
        'Automatic room scanning currently uses Apple RoomPlan on supported LiDAR iPhones and iPads. On this device, enter tape-measured dimensions below.',
      );
      return;
    }
    try {
      final result = await const MethodChannel(
        'dwellio/environment',
      ).invokeMapMethod<String, dynamic>('scanRoom');
      if (result == null || !mounted) return;
      setState(() {
        width.text = ((result['width'] as num) / factor).toStringAsFixed(2);
        length.text = ((result['length'] as num) / factor).toStringAsFixed(2);
        height.text = ((result['height'] as num) / factor).toStringAsFixed(2);
        door = false;
        notes.text =
            '${notes.text}\nRoomPlan bounding rectangle estimate. Verify and correct every dimension and doorway.'
                .trim();
      });
    } on PlatformException catch (e) {
      if (mounted) {
        await inform(
          context,
          'Room scan unavailable',
          e.message ?? 'Enter manual measurements instead.',
        );
      }
    } on MissingPluginException {
      if (mounted) {
        await inform(
          context,
          'Room scan unavailable',
          'This device does not support room scanning. Enter manual measurements instead.',
        );
      }
    }
  }

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      var photoId = widget.initial?.photo;
      if (photo != null) photoId = await widget.store.repo.savePhoto(photo!);
      final spec = RoomSpec(
        name: name.text.trim(),
        type: type,
        country: country,
        postal: postal.text.trim(),
        style: style,
        width: read(width) * factor,
        length: read(length) * factor,
        height: read(height) * factor,
        budget: read(budget),
        notes: notes.text.trim(),
        photo: photoId,
        doorMeasured: door,
        doorX: door ? read(doorX) * factor : 0,
        doorWidth: door ? read(doorWidth) * factor : 900,
        doorClearance: door ? read(clearance) * factor : 900,
      );
      spec.validate();
      if (mounted) Navigator.pop(context, spec);
    } catch (error) {
      if (mounted) {
        await inform(context, 'Check your room details', friendlyError(error));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final unit = feet ? 'ft' : 'm';
    return AppPage(
      title: widget.initial == null ? 'New room' : 'Room brief',
      child: Form(
        key: form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            const SectionTitle('Your space'),
            if (photo != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(
                  photo!,
                  height: 190,
                  width: double.infinity,
                  fit: BoxFit.cover,
                ),
              )
            else if (widget.initial?.photo != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.file(
                  widget.store.repo.image(widget.initial!.photo!),
                  height: 190,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const Text(
                    'The original photo is not available on this device.',
                  ),
                ),
              ),
            Wrap(
              spacing: 12,
              children: [
                ActionButton(
                  'Take photo',
                  onPressed: busy ? null : camera,
                  secondary: true,
                ),
                ActionButton(
                  'Choose photo',
                  onPressed: busy ? null : pick,
                  secondary: true,
                ),
              ],
            ),
            const Text(
              'Use your own room photo, or start with a measured layout. Projects stay on this phone. A photo is sent for online AI processing only when you explicitly request a preview.',
            ),
            InputField(
              'Room name',
              name,
              validator: (v) => v == null || v.trim().isEmpty
                  ? 'Give this room a name'
                  : v.length > 120
                  ? 'Use 120 characters or fewer'
                  : null,
            ),
            ChoiceField(
              'Room type',
              value: type,
              choices: roomTypes,
              onChanged: (v) => setState(() => type = v),
            ),
            const SectionTitle('Measurements'),
            if (isIOS)
              ActionButton(
                'Scan with LiDAR',
                secondary: true,
                onPressed: busy ? null : scan,
              ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Use feet'),
              value: feet,
              onChanged: (value) => setState(() {
                final old = factor;
                feet = value;
                for (final c in [
                  width,
                  length,
                  height,
                  doorX,
                  doorWidth,
                  clearance,
                ]) {
                  final n = double.tryParse(c.text);
                  if (n != null) c.text = (n * old / factor).toStringAsFixed(2);
                }
              }),
            ),
            InputField(
              'Width ($unit)',
              width,
              keyboard: const TextInputType.numberWithOptions(decimal: true),
              validator: positive,
            ),
            InputField(
              'Length ($unit)',
              length,
              keyboard: const TextInputType.numberWithOptions(decimal: true),
              validator: positive,
            ),
            InputField(
              'Height ($unit)',
              height,
              keyboard: const TextInputType.numberWithOptions(decimal: true),
              validator: positive,
            ),
            const Text(
              'Enter tape-measured dimensions. A photo alone cannot establish exact room size.',
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Add measured door clearance'),
              subtitle: const Text('Door is on the bottom wall of the plan.'),
              value: door,
              onChanged: (v) => setState(() => door = v),
            ),
            if (door) ...[
              InputField(
                'Door offset ($unit)',
                doorX,
                keyboard: const TextInputType.numberWithOptions(decimal: true),
                validator: (s) {
                  final n = double.tryParse(s ?? '');
                  return n == null || n < 0
                      ? 'Enter zero or a positive distance'
                      : null;
                },
              ),
              InputField(
                'Door width ($unit)',
                doorWidth,
                keyboard: const TextInputType.numberWithOptions(decimal: true),
                validator: positive,
              ),
              InputField(
                'Clear space ($unit)',
                clearance,
                keyboard: const TextInputType.numberWithOptions(decimal: true),
                validator: positive,
              ),
            ],
            const SectionTitle('Style and shopping'),
            ChoiceField(
              'Country',
              value: country == 'IN' ? 'India' : 'United States',
              choices: const ['India', 'United States'],
              onChanged: (v) => setState(() {
                country = v == 'India' ? 'IN' : 'US';
                budget.text = country == 'IN' ? '50000' : '1500';
              }),
            ),
            InputField(
              'Postal code',
              postal,
              keyboard: TextInputType.streetAddress,
            ),
            InputField(
              country == 'IN' ? 'Budget (INR)' : 'Budget (USD)',
              budget,
              keyboard: const TextInputType.numberWithOptions(decimal: true),
              validator: positive,
            ),
            ChoiceField(
              'Style',
              value: style,
              choices: designStyles,
              onChanged: (v) => setState(() => style = v),
            ),
            InputField('Keep / avoid', notes, lines: 3),
            const SizedBox(height: 24),
            ActionButton(
              busy
                  ? 'Saving photo…'
                  : widget.initial == null
                  ? 'Create room'
                  : 'Save brief',
              onPressed: busy ? null : submit,
            ),
          ],
        ),
      ),
    );
  }
}

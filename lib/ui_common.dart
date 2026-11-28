import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

bool get isIOS => defaultTargetPlatform == TargetPlatform.iOS;
Future<T?> openPage<T>(BuildContext context, Widget page) =>
    Navigator.of(context, rootNavigator: true).push<T>(
      isIOS
          ? CupertinoPageRoute(builder: (_) => page)
          : MaterialPageRoute(builder: (_) => page),
    );

class AppPage extends StatelessWidget {
  final String title;
  final Widget child;
  final List<Widget> actions;
  const AppPage({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
  });
  @override
  Widget build(BuildContext context) => isIOS
      ? CupertinoPageScaffold(
          navigationBar: CupertinoNavigationBar(
            middle: Text(title),
            trailing: actions.isEmpty
                ? null
                : Row(mainAxisSize: MainAxisSize.min, children: actions),
          ),
          child: SafeArea(child: child),
        )
      : Scaffold(
          appBar: AppBar(title: Text(title), actions: actions),
          body: SafeArea(child: child),
        );
}

class ActionButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool secondary;
  const ActionButton(
    this.label, {
    super.key,
    this.onPressed,
    this.secondary = false,
  });
  @override
  Widget build(BuildContext context) => isIOS
      ? secondary
            ? CupertinoButton(onPressed: onPressed, child: Text(label))
            : CupertinoButton.filled(
                borderRadius: BorderRadius.circular(14),
                onPressed: onPressed,
                child: Text(label),
              )
      : secondary
      ? TextButton(onPressed: onPressed, child: Text(label))
      : FilledButton(onPressed: onPressed, child: Text(label));
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String message, {
  String action = 'Continue',
  bool destructive = false,
}) async {
  if (isIOS) {
    return await showCupertinoDialog<bool>(
          context: context,
          builder: (c) => CupertinoAlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              CupertinoDialogAction(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel'),
              ),
              CupertinoDialogAction(
                isDestructiveAction: destructive,
                onPressed: () => Navigator.pop(c, true),
                child: Text(action),
              ),
            ],
          ),
        ) ??
        false;
  }
  return await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;
}

Future<void> inform(BuildContext context, String title, String message) async {
  if (!context.mounted) return;
  if (isIOS) {
    await showCupertinoDialog<void>(
      context: context,
      builder: (c) => CupertinoAlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(c),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  } else {
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }
}

class InputField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final TextInputType? keyboard;
  final String? Function(String?)? validator;
  final bool secret;
  final int lines;
  const InputField(
    this.label,
    this.controller, {
    super.key,
    this.keyboard,
    this.validator,
    this.secret = false,
    this.lines = 1,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: isIOS
        ? CupertinoTextFormFieldRow(
            prefix: SizedBox(width: 110, child: Text(label)),
            controller: controller,
            keyboardType: keyboard,
            validator: validator,
            obscureText: secret,
            autocorrect: !secret,
            enableSuggestions: !secret,
            maxLines: lines,
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
            placeholder: label,
          )
        : TextFormField(
            controller: controller,
            keyboardType: keyboard,
            validator: validator,
            obscureText: secret,
            autocorrect: !secret,
            enableSuggestions: !secret,
            maxLines: lines,
            decoration: InputDecoration(
              labelText: label,
              border: const OutlineInputBorder(),
            ),
          ),
  );
}

class ChoiceField extends StatelessWidget {
  final String label, value;
  final List<String> choices;
  final ValueChanged<String> onChanged;
  const ChoiceField(
    this.label, {
    super.key,
    required this.value,
    required this.choices,
    required this.onChanged,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: isIOS
        ? CupertinoListTile(
            title: Text(label),
            additionalInfo: Flexible(child: Text(value)),
            trailing: const CupertinoListTileChevron(),
            onTap: () async {
              final selected = await showCupertinoModalPopup<String>(
                context: context,
                builder: (c) => CupertinoActionSheet(
                  title: Text(label),
                  actions: [
                    for (final option in choices)
                      CupertinoActionSheetAction(
                        onPressed: () => Navigator.pop(c, option),
                        child: Text(option),
                      ),
                  ],
                  cancelButton: CupertinoActionSheetAction(
                    onPressed: () => Navigator.pop(c),
                    child: const Text('Cancel'),
                  ),
                ),
              );
              if (selected != null) onChanged(selected);
            },
          )
        : DropdownButtonFormField<String>(
            key: ValueKey('$label$value'),
            initialValue: value,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: label,
              border: const OutlineInputBorder(),
            ),
            items: choices
                .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                .toList(),
            onChanged: (s) {
              if (s != null) onChanged(s);
            },
          ),
  );
}

class SectionTitle extends StatelessWidget {
  final String text;
  const SectionTitle(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 12),
    child: Text(text, style: Theme.of(context).textTheme.titleLarge),
  );
}

String friendlyError(Object error) => error is FormatException
    ? error.message
    : error.toString().replaceFirst(RegExp(r'^\w+Exception: '), '');

class ViewModeControl extends StatelessWidget {
  final int value;
  final ValueChanged<int> onChanged;
  const ViewModeControl({
    super.key,
    required this.value,
    required this.onChanged,
  });
  @override
  Widget build(BuildContext context) => isIOS
      ? CupertinoSlidingSegmentedControl<int>(
          groupValue: value,
          children: const {
            0: Padding(
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Text('Photo'),
            ),
            1: Padding(
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Text('Plan'),
            ),
            2: Padding(
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Text('3D'),
            ),
          },
          onValueChanged: (v) {
            if (v != null) onChanged(v);
          },
        )
      : SegmentedButton<int>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: 0,
              icon: Icon(Icons.photo_outlined),
              label: Text('Photo'),
            ),
            ButtonSegment(
              value: 1,
              icon: Icon(Icons.grid_view_outlined),
              label: Text('Plan'),
            ),
            ButtonSegment(
              value: 2,
              icon: Icon(Icons.view_in_ar_outlined),
              label: Text('3D'),
            ),
          ],
          selected: {value},
          onSelectionChanged: (v) => onChanged(v.first),
        );
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/accent_color_provider.dart';
import '../../theme/amicus_theme.dart';

String _hex(Color color) => (color.toARGB32() & 0xFFFFFF)
    .toRadixString(16)
    .padLeft(6, '0')
    .toUpperCase();

class AccentColorSetting extends ConsumerWidget {
  const AccentColorSetting({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final accent = ref.watch(accentColorProvider);
    return ListTile(
      leading: const Icon(Icons.palette_outlined),
      title: Text(l10n.accentColorLabel),
      subtitle: Text(
        accent == null ? l10n.appearanceDefaultLabel : '#${_hex(accent)}',
      ),
      trailing: _Swatch(color: Theme.of(context).colorScheme.primary),
      onTap: () async {
        final choice = await showDialog<({Color? color})>(
          context: context,
          builder: (_) => _AccentDialog(initial: accent),
        );
        if (choice == null || !context.mounted) return;
        try {
          await ref.read(accentColorProvider.notifier).setAccent(choice.color);
        } catch (_) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.failedToSaveSettingsError)),
          );
        }
      },
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    child: const SizedBox.square(dimension: 24),
  );
}

class _AccentDialog extends StatefulWidget {
  const _AccentDialog({required this.initial});

  final Color? initial;

  @override
  State<_AccentDialog> createState() => _AccentDialogState();
}

class _AccentDialogState extends State<_AccentDialog> {
  late final _hexInput = TextEditingController(
    text: widget.initial == null ? '' : _hex(widget.initial!),
  );

  Color? get _color {
    final value = int.tryParse(_hexInput.text, radix: 16);
    return value != null && _hexInput.text.length == 6
        ? Color(0xFF000000 | value)
        : null;
  }

  @override
  void dispose() {
    _hexInput.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final selected = _color;
    final preview = AmicusTheme.withAccent(theme, selected).colorScheme.primary;
    final swatches = [
      (const Color(0xFF6354A5), l10n.accentVioletLabel),
      (const Color(0xFF2C64A3), l10n.accentBlueLabel),
      (const Color(0xFF26746A), l10n.accentTealLabel),
      (const Color(0xFF97622C), l10n.accentAmberLabel),
      (const Color(0xFFAE4B68), l10n.accentRoseLabel),
    ];
    return AlertDialog(
      scrollable: true,
      title: Text(l10n.accentColorLabel),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            children: [
              for (final (color, label) in swatches)
                Semantics(
                  selected: color == selected,
                  child: IconButton(
                    tooltip: label,
                    onPressed: () =>
                        setState(() => _hexInput.text = _hex(color)),
                    icon: _Swatch(color: color),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _hexInput,
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
            enableSuggestions: false,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('[0-9a-fA-F]')),
              LengthLimitingTextInputFormatter(6),
            ],
            decoration: InputDecoration(
              labelText: l10n.accentHexLabel,
              prefixText: '#',
              suffixIcon: Center(
                widthFactor: 1,
                child: _Swatch(color: preview),
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        if (widget.initial != null)
          TextButton(
            onPressed: () => Navigator.pop(context, (color: null)),
            child: Text(l10n.appearanceDefaultLabel),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancelButton),
        ),
        FilledButton(
          onPressed: selected == null
              ? null
              : () => Navigator.pop(context, (color: selected)),
          child: Text(l10n.saveButton),
        ),
      ],
    );
  }
}

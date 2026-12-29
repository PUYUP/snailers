import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../i18n/tr.dart';

/// Finds something in a long list. What's typed is passed on a moment after the last letter,
/// or at once with the button of the keyboard; without the spaces around it, and empty once
/// it's cleared.
class SearchBox extends StatefulWidget {
  const SearchBox({
    required this.onChanged,
    required this.hint,
    this.fieldKey,
    this.small = false,
    super.key,
  });

  final ValueChanged<String> onChanged;
  final String hint;
  final Key? fieldKey;

  /// Among other things on a card, instead of above a page's own list.
  final bool small;

  @override
  State<SearchBox> createState() => _SearchBoxState();
}

class _SearchBoxState extends State<SearchBox> {
  final _field = TextEditingController();
  Timer? _wait;
  String _told = '';

  @override
  void dispose() {
    _wait?.cancel();
    _field.dispose();
    super.dispose();
  }

  void _typed(String text) {
    // The cross comes and goes.
    setState(() {});
    _wait?.cancel();
    if (text.trim().isEmpty) return _tell(text);
    _wait = Timer(const Duration(milliseconds: 350), () => _tell(text));
  }

  void _tell(String text) {
    _wait?.cancel();
    final wanted = text.trim();
    if (!mounted || wanted == _told) return;
    _told = wanted;
    widget.onChanged(wanted);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final icon = BoxConstraints(minWidth: widget.small ? 38 : 46, minHeight: 40);
    return TextField(
      key: widget.fieldKey,
      controller: _field,
      textInputAction: TextInputAction.search,
      onChanged: _typed,
      onSubmitted: _tell,
      style: widget.small ? theme.textTheme.bodyMedium : null,
      decoration: InputDecoration(
        isDense: true,
        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: widget.small ? 8 : 12),
        hintText: widget.hint,
        hintStyle: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
        prefixIcon: Icon(Icons.search, size: 20, color: colors.onSurfaceVariant),
        prefixIconConstraints: icon,
        suffixIconConstraints: icon,
        suffixIcon: _field.text.isEmpty
            ? null
            : IconButton(
                tooltip: tr('Clear search'),
                style: IconButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size.square(40),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.close, size: 20),
                onPressed: () {
                  _field.clear();
                  _typed('');
                },
              ),
      ),
    );
  }
}

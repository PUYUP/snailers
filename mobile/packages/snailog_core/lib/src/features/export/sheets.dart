import 'dart:convert';
import 'dart:typed_data';

import 'package:snailog_api/api_v1.dart';

import '../../i18n/tr.dart';
import '../collection/presentation/labels.dart';

/// Rows for a spreadsheet: a CSV file with the names of its columns in the language of the
/// app.
class Sheet {
  Sheet(this.table, List<String> columns) : _columns = columns {
    // Tells Excel that it's UTF-8.
    _text.write('\uFEFF');
    _line([for (final column in columns) _heading(column)]);
  }

  /// Which one, as the server calls it.
  final String table;
  final List<String> _columns;
  final _text = StringBuffer();

  /// How many rows it has.
  int length = 0;

  void add(List<String> row) {
    length++;
    _line([for (final (at, cell) in row.indexed) _said(table, _columns[at], cell)]);
  }

  Uint8List get bytes => utf8.encode(_text.toString());

  void _line(List<String> cells) => _text
    ..write(cells.map(_quoted).join(','))
    ..write('\r\n');

  static String _quoted(String cell) {
    var text = cell;
    // Not to be taken for a formula: some of these words were written by someone else.
    if (_formula.hasMatch(text) && num.tryParse(text) == null) text = "'$text";
    return _special.hasMatch(text) ? '"${text.replaceAll('"', '""')}"' : text;
  }

  static final _formula = RegExp(r'^[=+\-@\t\r]');
  static final _special = RegExp('[",\r\n]');
}

String _capital(String text) =>
    text.isEmpty ? text : text.substring(0, 1).toUpperCase() + text.substring(1);

String _heading(String column) => switch (column) {
  'name' || 'item' => tr('Name'),
  'kind' || 'planned' => tr('Kind'),
  'status' => tr('Status'),
  'left' => tr('In stock'),
  'unit' => tr('Unit'),
  'tags' => tr('Hashtags'),
  'description' || 'notes' || 'caption' => _capital(tr('notes')),
  'visibility' => tr('Who can see it'),
  'buy_again' => tr('On the wishlist'),
  'added' => tr('Added'),
  'design' => tr('Design'),
  'per_unit' => tr('How many on each {unit}', {'unit': tr('unit')}),
  'date' => tr('Date'),
  'units' || 'quantity' => _capital(tr('units')),
  'unit_price' => _capital(tr('unit price')),
  'currency' => _capital(tr('currency')),
  'place' => tr('Where'),
  'link' => tr('Shop link'),
  'reason' => tr('Why'),
  'finished' => tr('Finished'),
  'minutes' => tr('Minutes'),
  'likes' => tr('Likes'),
  'collects' => tr('Collected'),
  'creation' => _capital(tr('creation')),
  'material' => tr('Material'),
  'change' => '+/-',
  'when' || 'began' => tr('When'),
  'ended' => _capital(tr('ended')),
  'file' => tr('Photo'),
  'maker' || 'handle' => tr('Handle'),
  'email' => tr('Email'),
  'bio' => tr('Bio'),
  'id' => 'ID',
  'book' => tr('Digital journal'),
  'page' => _capital(tr('page')),
  'text' => tr('Text'),
  'begins' => tr('Time'),
  'ends' => tr('Until'),
  'reminder' => tr('Remind me'),
  'repeats' => tr('Repeat'),
  'done' => tr('Done'),
  // From a newer server.
  _ => _capital(column.replaceAll('_', ' ')),
};

final _moment = RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$');

/// What a cell says, in words of the app.
String _said(String table, String column, String cell) => switch (column) {
  _ when cell.isEmpty => '',
  'kind' => KindEnum.fromJson(cell).label,
  'status' => StatusEnum.fromJson(cell).label,
  'visibility' => VisibilityEnum.fromJson(cell).label,
  'unit' => tr(cell),
  'buy_again' => cell == 'yes' ? tr('Yes') : tr('No'),
  'reason' when table == 'stock' => switch (cell) {
    'acquired' => tr('Bought'),
    'created' => tr('Added'),
    'used' => tr('Used'),
    'usage_reversed' => tr('Back in stock'),
    'adjusted' => tr('Stock corrected'),
    'lost' => tr('Lost or damaged'),
    _ => cell,
  },
  _ when _moment.hasMatch(cell) => _here(DateTime.parse(cell).toLocal()),
  _ => cell,
};

/// Like 2026-12-29 10:04: a spreadsheet knows that's a time, in any language.
String _here(DateTime at) => at.toIso8601String().substring(0, 16).replaceFirst('T', ' ');

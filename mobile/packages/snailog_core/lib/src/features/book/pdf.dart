import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Size;

/// Writes a PDF whose pages are each one JPEG picture, page by page to [_out] as they come,
/// so a long book never has to be in memory.
class PicturePdf {
  PicturePdf(this._out, {required this.title}) {
    _text('%PDF-1.4\n%');
    _bytes(Uint8List.fromList([0xE2, 0xE3, 0xCF, 0xD3, 0x0A])); // "there's binary in here"
  }

  final void Function(Uint8List bytes) _out;
  final String title;

  /// A5, in points.
  static const width = 419.53;
  static const height = 595.28;

  static const _catalog = 1;
  static const _tree = 2;
  static const _info = 3;

  /// Where each object starts, by its number; the first three are written last.
  final Map<int, int> _starts = {};
  final List<int> _pages = [];
  int _next = 4;
  int _at = 0;

  /// [paper] is the size of the page, in points.
  void addPage(
    Uint8List jpeg, {
    required int pixelWidth,
    required int pixelHeight,
    Size paper = const Size(width, height),
  }) {
    final wide = paper.width.toStringAsFixed(2);
    final high = paper.height.toStringAsFixed(2);
    final (picture, contents, page) = (_next, _next + 1, _next + 2);
    _next += 3;
    _object(
      picture,
      '<< /Type /XObject /Subtype /Image /Width $pixelWidth /Height $pixelHeight '
      '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ${jpeg.length} >>',
      jpeg,
    );
    final draw = ascii.encode('q $wide 0 0 $high 0 0 cm /P Do Q');
    _object(contents, '<< /Length ${draw.length} >>', draw);
    _object(
      page,
      '<< /Type /Page /Parent $_tree 0 R /MediaBox [0 0 $wide $high] '
      '/Resources << /XObject << /P $picture 0 R >> >> /Contents $contents 0 R >>',
    );
    _pages.add(page);
  }

  void finish() {
    _object(_catalog, '<< /Type /Catalog /Pages $_tree 0 R >>');
    _object(
      _tree,
      '<< /Type /Pages /Count ${_pages.length} /Kids [${_pages.map((id) => '$id 0 R').join(' ')}] >>',
    );
    // UTF-16, as names can have any letter.
    final name = [
      0xFEFF,
      ...title.codeUnits,
    ].map((unit) => unit.toRadixString(16).padLeft(4, '0')).join();
    _object(_info, '<< /Title <$name> /Creator (snailog) >>');
    final table = _at;
    _text('xref\n0 $_next\n0000000000 65535 f \n');
    for (var id = 1; id < _next; id++) {
      _text('${_starts[id]!.toString().padLeft(10, '0')} 00000 n \n');
    }
    _text(
      'trailer\n<< /Size $_next /Root $_catalog 0 R /Info $_info 0 R >>\n'
      'startxref\n$table\n%%EOF\n',
    );
  }

  void _object(int id, String dictionary, [Uint8List? stream]) {
    _starts[id] = _at;
    _text('$id 0 obj\n$dictionary\n');
    if (stream != null) {
      _text('stream\n');
      _bytes(stream);
      _text('\nendstream\n');
    }
    _text('endobj\n');
  }

  void _text(String text) => _bytes(ascii.encode(text));

  void _bytes(Uint8List bytes) {
    _at += bytes.length;
    _out(bytes);
  }
}

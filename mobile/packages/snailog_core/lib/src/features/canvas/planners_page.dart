part of 'canvas_page.dart';

/// All planners, and a new one. They're apart from the journals: what's planned is looked at
/// many times a day.
class PlannersPage extends ConsumerStatefulWidget {
  const PlannersPage({this.make = false, super.key});

  /// To a new one right away.
  final bool make;

  @override
  ConsumerState<PlannersPage> createState() => _PlannersPageState();
}

class _PlannersPageState extends ConsumerState<PlannersPage>
    with _Makers, _OnShelf, _Moves, _Bookcase {
  @override
  bool get _forPlanners => true;

  @override
  Widget _pageOf(Book book) => PlannerPage(book.id);

  @override
  Future<Book?> _toNewBook() =>
      Navigator.push<Book>(context, MaterialPageRoute(builder: (_) => _NewPlannerPage(_editor!)));

  @override
  void _opened() {
    if (widget.make) unawaited(_make());
  }

  Future<void> _make() async {
    final book = await _toNewBook();
    if (!mounted) return;
    if (book != null) return _toBook(book);
    // There's nothing to see here for who changed their mind.
    _editor!.shelf.planners.isEmpty ? Navigator.pop(context) : setState(() {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr('Planner')),
      actions: [if (_editor case final editor?) ..._above(editor), const SizedBox(width: 8)],
    ),
    body: _whenOpen(
      (editor) => CustomScrollView(
        slivers: _shelves(
          editor,
          title: tr('My planners'),
          about: editor.shelf.planners.isEmpty
              ? tr('A page for each day, week, month or year, ready to fill in.')
              : tr('Hold a book to change it or throw it away.'),
        ),
      ),
    ),
  );
}

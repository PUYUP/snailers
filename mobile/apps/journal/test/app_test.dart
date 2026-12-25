import 'package:flutter_test/flutter_test.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_journal/main.dart';

void main() {
  test('snailog journal is the journaling app', () {
    expect(journal.module, ModuleEnum.journaling);
    expect(journal.appName, 'snailog journal');
    expect((journal.materialsLabel, journal.toolsLabel), ('Materials', 'Tools'));
  });
}

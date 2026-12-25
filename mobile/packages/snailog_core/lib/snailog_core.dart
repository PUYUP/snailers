/// What every snailog app shares. An app is a `main.dart` that gives [hobbyProvider]
/// its [Hobby] and runs [SnailogApp].
library;

export 'src/app.dart' show SnailogApp;
export 'src/features/modules/hobbies.dart' show Hobby, hobbyProvider;
export 'src/run.dart';

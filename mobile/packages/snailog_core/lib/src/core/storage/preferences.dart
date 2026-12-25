import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Small things this device remembers, read before the first frame (`runSnailog`).
/// Null where there's nowhere to keep them (tests): everything starts at its default.
final preferencesProvider = Provider<SharedPreferences?>((_) => null);

import 'package:flutter/services.dart';

/// How long a text can be, as the server has it. A field stops there, so nobody types what
/// can't be saved.
abstract final class Limits {
  static const name = 200;
  static const design = 120;
  static const unit = 30;
  static const place = 200;
  static const web = 200;
  static const hashtag = 50;
  static const hashtags = 60;
  static const caption = 300;

  /// Descriptions, notes and reasons.
  static const text = 10000;

  static const handle = 30;
  static const person = 150;
  static const bio = 160;

  static const liveStatus = 140;
  static const liveNote = 500;
  static const report = 1000;
}

List<TextInputFormatter> atMost(int length) => [LengthLimitingTextInputFormatter(length)];

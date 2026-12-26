// ignore_for_file: constant_identifier_names (legacy 3.x glyph names)

import 'package:flutter/widgets.dart';
import 'package:remixicon/remixicon.dart';

/// Legacy v3 icon names mapped onto PureLive v6.0's unified Remix linear icon
/// family so no widget depends on the retired `CustomIcons.ttf` font.
abstract final class CustomIcons {
  /// Danmaku off.
  static const IconData danmaku_close = Remix.chat_off_line;

  /// Danmaku on.
  static const IconData danmaku_open = Remix.chat_3_line;

  /// Danmaku settings.
  static const IconData danmaku_setting = Remix.chat_settings_line;

  /// Popular (the 热门 tab).
  static const IconData popular = Remix.fire_line;

  /// Search.
  static const IconData search = Remix.search_line;

  /// QQ.
  static const IconData qq_1 = Remix.qq_line;

  /// Floating window (picture-in-picture).
  static const IconData float_window = Remix.picture_in_picture_2_line;

  /// Cast.
  static const IconData cast = Remix.cast_line;

  /// GitHub.
  static const IconData github_circled = Remix.github_line;

  /// Mail.
  static const IconData mail_squared = Remix.mail_line;

  /// WeChat.
  static const IconData wechat = Remix.wechat_line;

  /// Telegram.
  static const IconData telegram = Remix.telegram_line;

  /// Alipay.
  static const IconData alipay = Remix.alipay_line;
}

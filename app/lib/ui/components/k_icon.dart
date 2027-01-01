import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../theme/kharis_theme.dart';

/// The app's one icon set: Lucide (ISC licence, assets/icons/LICENSE.txt),
/// 24px grid, 2px rounded line, with play, pause and flame filled. Names
/// say what an icon is for; files keep their Lucide names. Never mix in
/// Material or Cupertino icons, so the app keeps one icon style.
abstract final class KIcons {
  static const String _dir = 'assets/icons';

  // ── Navigation ──
  static const String home = '$_dir/house.svg';
  static const String messages = '$_dir/headphones.svg';
  static const String bible = '$_dir/book-plus.svg';
  static const String more = '$_dir/layout-grid.svg';

  // The tabs' icons with their bodies filled in, for the tab that is chosen.
  static const String homeFilled = '$_dir/house-filled.svg';
  static const String messagesFilled = '$_dir/headphones-filled.svg';
  static const String bibleFilled = '$_dir/book-plus-filled.svg';
  static const String giftFilled = '$_dir/gift-filled.svg';
  static const String moreFilled = '$_dir/layout-grid-filled.svg';

  /// [icon] as its tab shows it when chosen. An icon with no filled drawing
  /// stays as it is.
  static String chosen(String icon) => switch (icon) {
    home => homeFilled,
    messages => messagesFilled,
    bible => bibleFilled,
    gift => giftFilled,
    more => moreFilled,
    _ => icon,
  };

  // ── Arrows and actions ──
  static const String chevronRight = '$_dir/chevron-right.svg';
  static const String chevronLeft = '$_dir/chevron-left.svg';

  /// Back to the screen underneath.
  static const String back = '$_dir/arrow-left.svg';
  static const String chevronDown = '$_dir/chevron-down.svg';
  static const String chevronUp = '$_dir/chevron-up.svg';

  static const String close = '$_dir/x.svg';

  /// More options (⋯).
  static const String ellipsis = '$_dir/ellipsis.svg';
  static const String check = '$_dir/check.svg';
  static const String plus = '$_dir/plus.svg';
  static const String minus = '$_dir/minus.svg';
  static const String search = '$_dir/search.svg';
  static const String sort = '$_dir/arrow-down-wide-narrow.svg';

  /// Filter a list.
  static const String filter = '$_dir/sliders-horizontal.svg';
  static const String share = '$_dir/share.svg';
  static const String copy = '$_dir/copy.svg';
  static const String download = '$_dir/download.svg';
  static const String send = '$_dir/send.svg';

  /// Editable: shown beside a value that can be typed.
  static const String pencil = '$_dir/pencil.svg';

  /// Profile photo: take one with the camera.
  static const String camera = '$_dir/camera.svg';

  /// Profile photo: choose one from the library.
  static const String image = '$_dir/image.svg';

  /// Remove (a photo, not an account).
  static const String trash = '$_dir/trash-2.svg';

  /// Sign out: Lucide's log-out mirrored, so the arrow leaves to the left.
  static const String signOut = '$_dir/log-out.svg';

  // ── Media ──
  static const String play = '$_dir/play.svg';
  static const String pause = '$_dir/pause.svg';
  static const String playCircle = '$_dir/circle-play.svg';

  /// Another message: a triangle against a bar. Never for moving within one.
  static const String previousMessage = '$_dir/skip-back.svg';
  static const String nextMessage = '$_dir/skip-forward.svg';

  /// Within the message: Lucide's rotate arrows with 15 inside, the usual
  /// sign for a time skip.
  static const String back15 = '$_dir/skip-back-15.svg';
  static const String forward15 = '$_dir/skip-forward-15.svg';
  static const String repeat = '$_dir/repeat.svg';
  static const String soundwave = '$_dir/audio-lines.svg';
  static const String video = '$_dir/video.svg';
  static const String audio = '$_dir/volume-2.svg';

  /// Sound is on; tap to mute.
  static const String soundOn = '$_dir/volume-2.svg';

  /// Sound is off; tap to unmute.
  static const String soundOff = '$_dir/volume-x.svg';
  static const String mic = '$_dir/mic.svg';

  // ── Reading ──
  static const String bookOpen = '$_dir/book-open.svg';
  static const String scroll = '$_dir/scroll-text.svg';
  static const String pages = '$_dir/files.svg';
  static const String bookmark = '$_dir/bookmark.svg';
  static const String collection = '$_dir/library.svg';
  static const String pen = '$_dir/pen-line.svg';
  static const String note = '$_dir/notebook-pen.svg';
  static const String textSize = '$_dir/a-large-small.svg';

  // ── Church life ──
  static const String calendar = '$_dir/calendar.svg';
  static const String bell = '$_dir/bell.svg';
  static const String pin = '$_dir/map-pin.svg';
  static const String flame = '$_dir/flame.svg';
  static const String trophy = '$_dir/trophy.svg';
  static const String sparkle = '$_dir/sparkles.svg';
  static const String user = '$_dir/user.svg';
  static const String users = '$_dir/users.svg';
  static const String heart = '$_dir/heart.svg';

  /// A liked message: the heart, filled.
  static const String heartFilled = '$_dir/heart-filled.svg';

  // ── Settings ──
  static const String gear = '$_dir/settings.svg';
  static const String lock = '$_dir/lock.svg';
  static const String moon = '$_dir/moon.svg';

  /// The sleep timer is set: the moon, filled.
  static const String moonFilled = '$_dir/moon-filled.svg';
  static const String help = '$_dir/circle-help.svg';

  // ── Giving ──
  /// Tithe.
  static const String gift = '$_dir/gift.svg';

  /// Online giving (card, Apple Pay, Google Pay).
  static const String card = '$_dir/credit-card.svg';

  /// Bank transfer.
  static const String bank = '$_dir/landmark.svg';

  /// Text messages (text giving).
  static const String chat = '$_dir/message-square.svg';

  /// Seed Faith: a seed growing.
  static const String sprout = '$_dir/sprout.svg';

  /// Altar of Sacrifice: a costly gift (2 Samuel 24:24).
  static const String gem = '$_dir/gem.svg';
}

/// Draws one icon from [KIcons] in a theme colour.
class KIcon extends StatelessWidget {
  const KIcon(
    this.asset, {
    super.key,
    this.size = KSize.icon,
    this.color,
    this.semanticLabel,
  });

  /// One of the [KIcons] paths.
  final String asset;
  final double size;

  /// Defaults to the theme's text colour.
  final Color? color;

  /// Leave null for decorative icons; set it when the icon carries meaning alone.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      asset,
      width: size,
      height: size,
      semanticsLabel: semanticLabel,
      excludeFromSemantics: semanticLabel == null,
      colorFilter: ColorFilter.mode(color ?? context.k.text, BlendMode.srcIn),
    );
  }
}

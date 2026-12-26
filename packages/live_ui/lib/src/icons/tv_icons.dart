import 'package:material_ui/material_ui.dart';
import 'package:remixicon/remixicon.dart';

/// The icons of the TV interface by what they are for, unified onto PureLive
/// v6.0's single Remix linear/filled icon family.
abstract final class TvIcons {
  // ---- TV top-level modes (distinct from pane icons: Live != IPTV, Video != Cinema) ----

  /// Live streaming mode (`TvMode.live`, distinct from [menuIptv]).
  static const IconData modeLive = Remix.live_line;

  /// Video mode (`TvMode.video`, distinct from [menuVideo] / [videoCinema]).
  static const IconData modeVideo = Remix.film_line;

  /// Music mode (`TvMode.music`).
  static const IconData modeMusic = Remix.music_2_line;

  // ---- Side menu destinations ----

  /// Follows.
  static const IconData menuFavorites = Remix.heart_3_line;

  /// Recommended rooms.
  static const IconData menuPopular = Remix.fire_line;

  /// Areas.
  static const IconData menuAreas = Remix.shapes_line;

  /// Watch history.
  static const IconData menuHistory = Remix.history_line;

  /// Search.
  static const IconData menuSearch = Remix.search_line;

  /// Network TV (IPTV, distinct from [modeLive]).
  static const IconData menuIptv = Remix.tv_2_line;

  /// Link playback.
  static const IconData menuLink = Remix.links_line;

  /// Cinema / Videos pane (distinct from [modeVideo]).
  static const IconData menuVideo = Remix.clapperboard_line;

  /// Explicit alias for the Cinema pane (`clapperboard_line`).
  static const IconData videoCinema = Remix.clapperboard_line;

  /// Music.
  static const IconData menuMusic = Remix.music_2_line;

  /// Settings.
  static const IconData menuSettings = Remix.settings_5_line;

  /// The followed areas.
  static const IconData menuFollowedAreas = Remix.heart_add_2_line;

  /// The video mode's "我的".
  static const IconData videoMine = Remix.user_3_line;

  /// The video mode's home.
  static const IconData videoHome = Remix.home_4_line;

  /// Music: play next.
  static const IconData musicNext = Remix.play_list_add_line;

  /// Music: the queue.
  static const IconData musicQueue = Remix.play_list_line;

  /// Music: a playlist.
  static const IconData musicPlaylist = Remix.folder_music_line;

  /// Music: now playing.
  static const IconData musicNow = Remix.disc_line;

  /// Music: recommended.
  static const IconData musicDiscover = Remix.compass_3_line;

  /// "稍后再看".
  static const IconData videoLater = Remix.time_line;

  /// "导航栏始终展开".
  static const IconData menuExpand = Remix.side_bar_line;

  /// The icons a side menu entry can take instead of its own, by stored name.
  static const Map<String, IconData> menuChoices = {
    'heart': Remix.heart_3_line,
    'star': Remix.star_line,
    'fire': Remix.fire_line,
    'shapes': Remix.shapes_line,
    'apps': Remix.apps_2_line,
    'compass': Remix.compass_3_line,
    'history': Remix.history_line,
    'time': Remix.time_line,
    'search': Remix.search_line,
    'tv': Remix.tv_2_line,
    'live': Remix.live_line,
    'link': Remix.links_line,
    'film': Remix.film_line,
    'music': Remix.music_2_line,
    'image': Remix.image_line,
    'home': Remix.home_4_line,
    'bookmark': Remix.bookmark_line,
    'game': Remix.gamepad_line,
    'user': Remix.user_3_line,
    'folder': Remix.folder_3_line,
    'rocket': Remix.rocket_line,
    'leaf': Remix.leaf_line,
    'sun': Remix.sun_line,
    'moon': Remix.moon_line,
  };

  /// Showing an entry in menu customization.
  static const IconData menuShown = Remix.eye_line;

  /// A hidden entry in menu customization.
  static const IconData menuHidden = Remix.eye_off_line;

  /// Choosing a custom icon for a menu entry (distinct from [menuShown]).
  static const IconData menuChangeIcon = Remix.palette_line;

  // ---- Wallpaper / Background ----

  /// Colours and gradients.
  static const IconData wallpaperSolid = Remix.palette_line;

  /// Local image picker (distinct from [wallpaperLibrary]).
  static const IconData wallpaperLocal = Remix.folder_image_line;

  /// The library of pictures.
  static const IconData wallpaperLibrary = Remix.gallery_line;

  /// Random pictures.
  static const IconData wallpaperRandom = Remix.shuffle_line;

  /// A video background.
  static const IconData wallpaperVideo = Remix.film_line;

  /// How it fills the screen.
  static const IconData wallpaperFit = Remix.aspect_ratio_line;

  /// The veil.
  static const IconData wallpaperMask = Remix.contrast_drop_2_line;

  /// The blur.
  static const IconData wallpaperBlur = Remix.blur_off_line;

  /// An entry being moved.
  static const IconData menuMoving = Remix.drag_move_2_line;

  // ---- Cards, covers and room actions ----

  /// The cover of a room or area whose picture is loading or failed.
  static const IconData coverPlaceholder = Remix.tv_2_line;

  /// A followed room or area on its cover.
  static const IconData followedMark = Remix.heart_3_fill;

  /// The "录播" chip of a replay.
  static const IconData replay = Remix.video_line;

  /// "All platforms" in a platform tab row.
  static const IconData allPlatforms = Remix.apps_2_line;

  /// Set a room's tags.
  static const IconData tags = Remix.price_tag_3_line;

  /// Delete one entry.
  static const IconData delete = Remix.delete_bin_line;

  /// Clear a whole list (history, recent searches).
  static const IconData clearAll = Remix.delete_bin_6_line;

  /// A tag that is ticked in a multiple choice.
  static const IconData ticked = Remix.check_line;

  /// A follow-the-area heart, not followed.
  static const IconData followArea = Remix.heart_3_line;

  /// A follow-the-area heart, followed.
  static const IconData followedArea = Remix.heart_3_fill;

  /// Scheduled open ("定时打开", distinct from [liveInterruption]).
  static const IconData scheduledOpen = Remix.alarm_line;

  /// Live interruption ("开播插播", distinct from [scheduledOpen]).
  static const IconData liveInterruption = Remix.broadcast_line;

  // ---- Page states ----

  /// The list could not be loaded (network, platform).
  static const IconData loadFailed = Remix.wifi_off_line;

  /// The platform hides its rooms until the user signs in.
  static const IconData needsLogin = Remix.account_circle_line;

  /// No rooms on a platform.
  static const IconData noRooms = Remix.fire_line;

  /// No follows yet.
  static const IconData noFollows = Remix.heart_3_line;

  /// No areas.
  static const IconData noAreas = Remix.layout_grid_line;

  /// No watch history.
  static const IconData noHistory = Remix.history_line;

  /// Nothing found.
  static const IconData noResults = Remix.search_eye_line;

  /// Search before the first word.
  static const IconData searchIntro = Remix.compass_3_line;

  /// No playlists yet (network TV).
  static const IconData noPlaylists = Remix.play_list_add_line;

  /// No platforms switched on.
  static const IconData noPlatforms = Remix.apps_2_line;

  // ---- Settings rows and fields ----

  /// A row that opens a page.
  static const IconData chevron = Remix.arrow_right_s_line;

  /// A row whose value opens a choice.
  static const IconData choice = Remix.arrow_drop_down_line;

  /// The search field.
  static const IconData search = Remix.search_line;

  /// A recent search word.
  static const IconData recentWord = Remix.history_line;

  /// Search for rooms.
  static const IconData searchRooms = Remix.live_line;

  /// Search for streamers.
  static const IconData searchAnchors = Remix.user_search_line;

  /// The order of the results.
  static const IconData sort = Remix.arrow_up_down_line;

  /// What the chosen platforms find (opens the scope panel).
  static const IconData searchScope = Remix.information_line;

  /// Type on a phone (QR code).
  static const IconData phoneInput = Remix.qr_code_line;

  /// Manage the network TV playlists.
  static const IconData manage = Remix.equalizer_line;

  /// The interface mode (phone or TV).
  static const IconData uiMode = Remix.tv_line;

  /// The preferred quality.
  static const IconData quality = Remix.hd_line;

  /// Danmaku on the picture, on.
  static const IconData danmakuOn = Remix.chat_3_line;

  /// Danmaku on the picture, off.
  static const IconData danmakuOff = Remix.chat_off_line;

  /// Grow the focused item.
  static const IconData focusZoom = Remix.zoom_in_line;

  // ---- TV room ----

  /// A room off air.
  static const IconData offAir = Remix.moon_clear_line;

  /// The room list beside the picture.
  static const IconData roomList = Remix.file_list_2_line;
}

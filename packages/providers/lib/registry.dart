part of 'astra_providers.dart';

/// The application supplies network and native resources. Keep a single
/// instance of each provider for lists, favorites, playback and chat.
final class SourceRegistry {
  SourceRegistry(Transport web, CompressedSockets controlSockets, PlaylistRelay relay,
      DateTime Function(String) readDate, {required List<Room> Function() channels,
      required PublicLivePages visitors,
      Future<String> Function(String)? chatIndex,
      CompressedSockets? chatSockets,
      Transport Function(String)? forSite,
      String Function()? language,
      List<String> Function()? twitchLanguages,
      TwitchChatAccess? twitchAccess,
      JdPublicRegistration jdRegistration=const JdPublicRegistration.fromBuild(),
      Iterable<Room> Function()? liveMeObservations,
      bool Function()? youtubeAllChat,
      bool Function()? redPresence,
      bool Function()? refreshDouyuLines,
      bool Function()? bilibiliPreferRaw,
      bool Function()? losslessMusic,
      SongCache? audioCache,
      Map<String,String> Function()? channelHeaders,
      Room Function(Room)? currentChannel,
      List<Programme> Function(Room)? programmes,
      required List<int> Function(Uint8List) unzip})
      : bili = Bilibili(forSite?.call('bilibili') ?? web,preferRaw:bilibiliPreferRaw) {
    final huya = Huya(forSite?.call('huya') ?? web);
    final douyu = Douyu(forSite?.call('douyu') ?? web,refreshLines:refreshDouyuLines);
    final twitch = Twitch(forSite?.call('twitch') ?? web,languages:twitchLanguages,language:language);
    final ks = Kuaishou(forSite?.call('kuaishou') ?? web);
    final dy = Douyin(forSite?.call('douyin') ?? web);
    final cc = NeteaseCC(web);
    final jd = JdLive(web),tiktok = TikTokLive(web,visitor:visitors is TikTokDirectory ? visitors as TikTokDirectory : null);
    final bigo = Bigo(web,relay);
    final ac = AcFun(web);
    final yy = YyLive(forSite?.call('yy') ?? web);
    final kugou = KugouLive(web);
    final six = SixRooms(web);
    final look = LookLive(web);
    final baidu = BaiduLive(web,visitor:visitors is BaiduDirectory ? visitors as BaiduDirectory : null);
    final seventeen = SeventeenLive(web);
    final fm = MissEvan(web);
    final nico = Niconico(web,controlSockets,relay,readDate);
    final youtube = YouTubeLive(web);
    final chzzk = Chzzk(web);
    final fc = Fc2Live(web,controlSockets), steam = SteamBroadcast(web);
    final soop = Soop(forSite?.call('soop') ?? web,language:language), panda = PandaLive(web), kila = Kilakila(web);
    final kick = Kick(web),picarto = Picarto(web),showroom = Showroom(web),twit = TwitCasting(web);
    final red = Xiaohongshu(forSite?.call('xiaohongshu') ?? web, visitor:visitors);
    all = List<Source>.unmodifiable([
      ReplayArchive(web,jd:jd,douyu:douyu,audioCache:audioCache,biliClient:bili.http,lossless:losslessMusic,publicVideos:visitors is GuestVideos ? visitors as GuestVideos : null),
      bili, douyu, huya,
      dy, ks, cc,
      twitch, soop, yy, ac,
      picarto, twit, fm,
      Inke(web), kila, red,
      nico,
      WeiboLive(web), showroom, chzzk,
      kick, LiveMe(web,observed:liveMeObservations), tiktok, youtube,
      bigo, panda, fc,
      steam, jd, kugou,
      baidu, six, look,
      seventeen, PlaylistSource(channels,defaults:channelHeaders,currentChannel:currentChannel,programmes:programmes),
      const DirectSource(),
    ]);
    // Generic room chat can opt into its own HTTP handshake settings.
    // Keep playback control, FC2, SOOP and YY on their existing transport.
    final sockets=chatSockets??controlSockets;
    final chats = <String,LiveChat>{
      bili.id: BiliChat(bili, sockets),
      douyu.id: DouyuChat(sockets,web:web,roomGifts:douyu.roomGifts),
      huya.id: HuyaChat(huya, sockets),
      twitch.id: TwitchChat(sockets,site:twitch,access:twitchAccess),
      ks.id: KuaishouChat(ks),
      dy.id: DouyinChat(dy,sockets),
      red.id: RedChat(visitors,presence:redPresence),
      kick.id: KickChat(kick,sockets),
      chzzk.id: ChzzkChat(chzzk,sockets),
      soop.id: SoopChat(soop,controlSockets),
      panda.id: PandaRoomChat(panda,sockets),
      steam.id: SteamMessages(steam),
      fc.id: FcComments(fc),
      cc.id: CcChat(cc,sockets),
      jd.id: JdLiveMessages(jd,visitors,sockets,jdRegistration),
      tiktok.id: PageComments(tiktok,visitors),
      bigo.id: BigoMessages(bigo,sockets),
      ac.id: AcMessages(ac,sockets,unzip),
      yy.id: YyChat(yy,controlSockets),
      kugou.id: KugouChat(kugou,sockets,unzip),
      six.id: SixComments(six,sockets),
      look.id: LookChat(look,sockets),
      baidu.id: BaiduMessages(baidu,unzip),
      seventeen.id: SeventeenChat(seventeen,sockets,unzip),
      fm.id: FmMessages(fm,sockets),
      nico.id: NicoMessages(nico),
      youtube.id: YouTubeMessages(youtube,all:youtubeAllChat),
      kila.id: KilaRoomChat(kila,sockets),
      showroom.id: ShowroomChat(showroom,sockets),
      twit.id: TwitChat(twit,sockets),
      picarto.id: PicartoChat(picarto,sockets),
    };
    if (chatIndex != null) {
      for (final site in [bili.id,dy.id,douyu.id,huya.id,ks.id,soop.id,red.id]) {
        chats[site] = _IllustratedChat(site,chats[site]!,chatIndex);
      }
    }
    chat = Map.unmodifiable(chats);
  }

  final Bilibili bili;
  late final List<Source> all;
  late final Map<String,LiveChat> chat;
}

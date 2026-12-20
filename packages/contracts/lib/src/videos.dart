part of '../astra_contracts.dart';

/// A catalogue card stores only ordinary metadata, never temporary playback URLs.
final class VideoListing {
  VideoListing(this.site,this.id,{required this.title,this.author='',this.authorId='',this.cover,
      this.published,this.length=Duration.zero});
  final String site,id,title,author,authorId;
  final Uri? cover;
  final DateTime? published;
  final Duration length;
  String get key => site+':'+id;
  Room get media => Room(RoomId('replay',key),name:author.isEmpty?videoSites[site]!:author,
      title:title,userId:authorId,cover:cover,started:published,status:Broadcast.replay);
}

const videoSites = {
  'bilibili':'哔哩哔哩','huya':'虎牙','douyu':'斗鱼','kuaishou':'快手','douyin':'抖音精选',
  'xiaohongshu':'小红书','youtube':'YouTube','tiktok':'TikTok','kwai':'Kwai','instagram':'Instagram',
};

final class VideoBatch {
  const VideoBatch(this.items,{this.next,this.section,this.sections=const {}});
  final List<VideoListing> items;
  final String? next;
  final String? section;
  final Map<String,String> sections;
}

abstract interface class VideoDirectory {
  Future<VideoBatch> videos(String site,String section,{String? cursor,bool refresh=false});
}

/// UI surfaces can page independently even with one provider registry.
abstract interface class ScopedVideoDirectory implements VideoDirectory {
  VideoDirectory openVideoDirectory();
}

/// A bounded container check. Only public media selected for playback is read.
abstract interface class PublicVideoProbe {
  Future<bool> publicMp4Header(Uri url,{required Map<String,String> headers});
}

abstract interface class DouyuVideoPages {
  Future<Json> publicCategoryVideos({required int navId,required int namespace,required int offset});
}

abstract interface class GuestVideos {
  Future<Json> videoPage(String site,String identity);
}

/// Match a public item route, not an account page, feed, CDN URL or an
/// embedded link in a tracking parameter. Rebuild the page from the pair
/// for playback. Never attach the original query to a visit or favourite.
({String site,String id})? publicVideoTarget(Uri url) {
  if (url.userInfo.isNotEmpty || url.hasPort ||
      !const {'http','https'}.contains(url.scheme) || url.path.length>240) return null;
  final site=switch(url.host) {
    'douyin.com' || 'www.douyin.com'=>'douyin',
    'kuaishou.com' || 'www.kuaishou.com'=>'kuaishou',
    'xiaohongshu.com' || 'www.xiaohongshu.com'=>'xiaohongshu',
    'instagram.com' || 'www.instagram.com'=>'instagram',
    'tiktok.com' || 'm.tiktok.com' || 'www.tiktok.com'=>'tiktok',
    'youtube.com' || 'm.youtube.com' || 'www.youtube.com'=>'youtube',
    _=>'',
  };
  if (site.isEmpty) return null;
  final path=url.path.endsWith('/')?url.path.substring(0,url.path.length-1):url.path;
  final parts=path.split('/');
  if (parts.first.isNotEmpty || parts.last.isEmpty) return null;
  final String id;
  if (site=='tiktok') {
    if (parts.length!=4 || !parts[1].startsWith('@') || parts[2]!='video') return null;
    id=parts[1].substring(1)+'~'+parts[3];
  } else {
    if (parts.length!=3) return null;
    id=parts[2];
  }
  final canonical=publicVideoPage(site,id);
  if (canonical==null) return null;
  // YouTube /watch is also a live entry point. Only explicit Shorts go
  // straight to the archive player.
  final expected=site=='youtube'?'/shorts/'+id:canonical.path;
  if (path!=(expected.endsWith('/')?expected.substring(0,expected.length-1):expected)) return null;
  return (site:site,id:id);
}

Uri? publicVideoPage(String site,String id) {
  final index = id.isEmpty;
  final opaque = RegExp(r'^[A-Za-z0-9_-]{1,96}$').hasMatch(id);
  final number = RegExp(r'^[1-9][0-9]{0,22}$').hasMatch(id);
  switch (site) {
    case 'bilibili':
      if (index || RegExp(r'^BV[0-9A-Za-z]{10}$').hasMatch(id)) {
        return Uri.https('www.bilibili.com',index?'/v/popular/all':'/video/'+id);
      }
    case 'huya':
      if (index || number) return Uri.https('www.huya.com',index?'/video/g/all':'/video/play/'+id+'.html');
    case 'douyu':
      if (index || RegExp(r'^[A-Za-z0-9]{1,64}$').hasMatch(id)) {
        return Uri.https('v.douyu.com',index?'/':'/show/'+id);
      }
    case 'youtube':
      if (index) return Uri.https('www.youtube.com','/gaming');
      if (opaque && id.length == 11) return Uri.https('www.youtube.com','/watch',{'v':id});
    case 'kuaishou':
      if (index || opaque) return Uri.https('www.kuaishou.com',index?'/brilliant':'/short-video/'+id);
    case 'douyin':
      if (index || number) return Uri.https('www.douyin.com',index?'/jingxuan':'/video/'+id);
    case 'xiaohongshu':
      if (index || RegExp(r'^[a-fA-F0-9]{24}$').hasMatch(id)) {
        return Uri.https('www.xiaohongshu.com',index?'/explore':'/explore/'+id);
      }
    case 'instagram':
      if (index || opaque) return Uri.https('www.instagram.com',index?'/explore/':'/reel/'+id+'/');
    case 'tiktok':
      if (index) return Uri.https('www.tiktok.com','/explore');
      final parts = RegExp(r'^([A-Za-z0-9_][A-Za-z0-9._]{0,23})~([1-9][0-9]{0,21})$').firstMatch(id);
      if (parts != null && !parts[1]!.endsWith('.')) {
        return Uri.https('www.tiktok.com','/@'+parts[1]!+'/video/'+parts[2]!);
      }
    case 'kwai':
      if (index) return Uri.https('www.kwai.com','/discover');
  }
  return null;
}

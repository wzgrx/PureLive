part of 'astra_providers.dart';

extension _PublicVideoHtml on ReplayArchive {
  Future<Json> _publicVideo(String site,String identity) async {
    final address = publicVideoPage(site,identity);
    if (address == null) throw const Failure(Problem.malformed,'视频编号无效');
    final pages = publicVideos;
    if (pages!=null) {
      try {
        return await pages.videoPage(site,identity);
      } on Failure catch (e) {
        if (e.kind!=Problem.unsupported) rethrow;
      }
    }
    final html = await http.read(address,headers:_videoHeaders(site),maxBytes:6291456);
    String unescape(String value) => value.replaceAll('&amp;','&').replaceAll('&#38;','&');
    final tags = RegExp(r'''<(?:a|meta|link)\b[^<>]{0,4096}>''',caseSensitive:false);
    final attributes = RegExp(r'''([\w:-]+)\s*=\s*(?:"([^"<>]*)"|'([^'<>]*)')''');
    final cards = <String,Json>{};
    String? media;
    final live = <String,RegExp>{
      'douyu':RegExp(r'^/show/([A-Za-z0-9]{1,64})/?$'),
      'douyin':RegExp(r'^/video/([0-9]{1,23})/?$'),
      'kuaishou':RegExp(r'^/short-video/([\w-]{1,96})/?$'),
      'xiaohongshu':RegExp(r'^/explore/([a-fA-F0-9]{24})/?$'),
      'instagram':RegExp(r'^/reel/([\w-]{1,96})/?$'),
      'tiktok':RegExp(r'^/@([a-zA-Z0-9_.-]{1,24})/video/([1-9]\d{0,21})/?$'),
    }[site];
    if (live==null) throw const Failure(Problem.unsupported,'此平台无网页目录');
    for (final tag in tags.allMatches(html).take(1600)) {
      final visible = tag[0]!;
      final values = {for (final pair in attributes.allMatches(visible))
          pair[1]!.toLowerCase():unescape(pair[2]??pair[3]??'')};
      if (identity.isNotEmpty) {
        if (values['rel']=='canonical' || values['property']=='og:url') {
          final declared = _webUrl(values['href']??values['content']);
          if (declared!=null && (declared.host!=address.host ||
              declared.path.replaceFirst(RegExp(r'/$'),'')!=address.path.replaceFirst(RegExp(r'/$'),''))) {
            throw const Failure(Problem.unavailable,'视频已变化，请刷新目录');
          }
        }
        if (const {'og:video','og:video:secure_url'}.contains(values['property'])) {
          media = values['content'];
        }
        continue;
      }
      if (!visible.toLowerCase().startsWith('<a ') || values['href']==null) continue;
      final ref = Uri.tryParse(values['href']!);
      if (ref==null) continue;
      final url=address.resolveUri(ref);
      if (url.host!=address.host || url.userInfo.isNotEmpty || url.scheme!='https' || url.port!=443) continue;
      final match = live.firstMatch(url.path);
      if (match==null) continue;
      final key = site=='tiktok'?match[1]!+'~'+match[2]!:match[1]!;
      if (publicVideoPage(site,key)==null) continue;
      final excerpt = html.substring(tag.end,min(html.length,tag.end+800)).split('</a>').first;
      if (site=='xiaohongshu' && !RegExp(r'video|play',caseSensitive:false).hasMatch(excerpt)) continue;
      final title = _cleanTitle(values['title']??values['aria-label']??excerpt.replaceAll(RegExp(r'<[^>]*>'),' '));
      final picture = RegExp(r'''<img\b[^<>]*?\bsrc=["']([^"']{1,512})["']''',caseSensitive:false).firstMatch(excerpt);
      if (cards.containsKey(key) && title.isEmpty) continue;
      cards[key] = {'id':key,'title':title,if(picture!=null)'cover':unescape(picture[1]!)};
      if (cards.length>=144) break;
    }
    if (cards.isEmpty && media==null) {
      if (RegExp(r'登录后查看|登录后观看|sign in to continue|log in to (?:watch|continue)',caseSensitive:false).hasMatch(html)) {
        throw const Failure(Problem.login,'平台要求登录后查看，请在官网打开');
      }
      throw const Failure(Problem.unavailable,'平台未提供可直接读取的公开内容，请在官网查看');
    }
    return {'site':site,'identity':identity,'rows':cards.values.toList(),'media':media};
  }
}

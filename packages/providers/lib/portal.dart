part of 'astra_providers.dart';

const _publicHosts = <String,List<String>>{
  'douyin':['douyinvod.com','douyin.com','douyincdn.com','bytevcloud.com'],
  'kuaishou':['kwaicdn.com','kuaishou.com','ksapisrv.com','gifshow.com','yximgs.com'],
  'xiaohongshu':['xhscdn.com','xiaohongshu.com'],
  'instagram':['cdninstagram.com','fbcdn.net'],
  'tiktok':['tiktokcdn.com','tiktokv.com','tiktokcdn-us.com','tiktokcdn-eu.com','byteoversea.com'],
};

extension _VideoPortals on ReplayArchive {
  Future<VideoBatch> _listedVideos(String site,String section,int page) async {
    if (page>1 || section.isNotEmpty) {
      final previous = _snapshots[site];
      if (previous!=null) return _slice(previous,section,page);
    }
    final ticket = _videoRequests[site];
    final response = await _publicVideo(site,'');
    if (response['site']!=site || response['rows'] is! List) {
      throw const Failure(Problem.unavailable,'视频目录暂不可用，请在官网查看');
    }
    final rows = <String,VideoListing>{};
    for (final item in _rows(response['rows']).take(144)) {
      final id = _str(item['id']);
      if (id.isEmpty || publicVideoPage(site,id)==null) continue;
      final title = _cleanTitle(item['title']);
      final cover = _webUrl(item['cover']);
      rows[id] = VideoListing(site,id,title:title.isEmpty ? videoSites[site]!+' · '+id : title,
          author:_cleanTitle(item['author']),length:_duration(item['length']),
          cover:cover!=null && cover.scheme=='https' && cover.port==443 &&
              ProxyEndpoint.external(cover) ? cover : null);
    }
    final sections = <String,({String label,List<VideoListing> items})>{
      '':(label:switch(site){'douyin'=>'精选','instagram'||'tiktok'=>'探索',_=>'热门'},items:rows.values.toList()),
    };
    // Topics are labels from cards already shown in this page, not extra
    // requests for categories that the site never published.
    final topics = <String,List<VideoListing>>{};
    for (final row in rows.values) {
      for (final tag in RegExp(r'#[^\s#，。,.!?！？]{1,28}').allMatches(row.title).take(6).map((m)=>m[0]!).toSet()) {
        (topics[tag]??=[]).add(row);
      }
    }
    for (final tag in topics.entries.where((e)=>e.value.length>=2).take(32)) {
      sections[_identity(tag.key)] = (label:tag.key,items:tag.value);
    }
    if (ticket == _videoRequests[site]) _snapshots[site] = sections;
    return _slice(sections,section,page);
  }
}

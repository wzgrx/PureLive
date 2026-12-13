part of '../astra_presentation.dart';

typedef _SettingItem=({String id,String label,String tags});
typedef _SettingHit=({int score,_SettingsArea area,Widget row});

String _searchKey(String value)=>value.toLowerCase().replaceAll(RegExp(r'[\s_·/—-]+'),'');

/// Search targets use stable control keys, including aliases from prior
/// versions. Resolving a result never changes the setting.
const _recordTargets=<String,String>{
  'search.rec_default_quality':'default_quality',
  'search.rec_pinyin_folder':'recorder_folder_naming_strategy',
  'search.rec_danmaku':'recorder_record_danmaku',
  'search.rec_directory':'recordSavePath',
  'search.rec_size_limit':'enableCacheLimit',
  'search.rec_size_cap':'maxCacheMB',
  'search.rec_used_space':'used',
  'search.rec_clear_all':'clear',
  'search.rec_prefer_best_stream':'recorder_prefer_best_stream',
  'search.rec_rw_timeout':'recorder_rw_timeout',
  'search.rec_queue_size':'recorder_thread_queue_size',
  'search.rec_segment_duration':'segmentTime',
  'search.rec_max_tasks':'maxTaskCount',
  'search.rec_auto_reconnect':'autoReconnect',
  'search.rec_max_retries':'max_retry_count',
  'search.rec_retry_delay':'retry_delay',
  'search.rec_enable_polling':'enable_polling',
  'search.rec_check_interval':'live_check_interval',
  'search.rec_enable_backoff':'enable_backoff',
  'search.rec_max_check_interval':'max_check_interval',
  'search.rec_auto_start_boot':'auto_start_on_boot',
  'setting.record_danmaku_gifts':'recordDanmakuGifts',
};
const _recordAliases=<String,String>{
  'default_quality':'默认录制画质',
  'recorder_folder_naming_strategy':'使用拼音命名主播文件夹',
  'segmentTime':'分段录制 临时分段时长',
  'maxTaskCount':'最大同时录制任务数',
  'recordSavePath':'保存位置 录制目录',
  'enableCacheLimit':'超过上限时自动清理旧录制',
  'maxCacheMB':'录制总容量上限',
  'used':'已发现的录制文件',
  'clear':'清理已完成的录制',
  'recorder_record_danmaku':'同时保存弹幕',
  'recorder_prefer_best_stream':'录制时优先选流',
  'live_check_interval':'开播检查间隔',
  'max_check_interval':'最长等待时间',
  'retry_delay':'重试等待时间 重试间隔',
  'enable_backoff':'连续失败后逐步延长等待',
  'auto_start_on_boot':'启动应用时继续等待和中断的任务',
};
const _recordExtras=<_SettingItem>[
  (id:'remuxMP4',label:'完成后尝试转封装为 MP4',tags:'保存MP4 封装格式 转换 remux'),
  (id:'clipLimitMB',label:'单个文件上限',tags:'录制大小限制 单文件大小 限制分段'),
];

extension _DeepSettings on _ClientState {
  List<_SettingHit> _findSettings(BuildContext ctx,String query) {
    final hits=<_SettingHit>[];
    final full=_searchKey(query);
    if(full.isEmpty) return hits;
    final words=query.split(RegExp(r'\s+')).map(_searchKey).where((v)=>v.isNotEmpty).toSet();
    void add(_SettingsArea area,String path,IconData icon,_SettingItem item,VoidCallback open) {
      final label=ClientWords.of(ctx,item.label);
      final titles={_searchKey(item.label),_searchKey(label)};
      final aliases={...item.tags.split(' ').map(_searchKey),_searchKey(item.id)};
      final group=_searchKey(path+' '+area.title+' '+ClientWords.of(ctx,path));
      final corpus={...titles,...aliases,group,_searchKey(item.tags)};
      final score=titles.contains(full)?0:aliases.contains(full) && full.length>=3?1:
          titles.any((s)=>s.contains(full))?2:
          aliases.any((s)=>s.contains(full))?3:
          words.every((word)=>corpus.any((entry)=>entry.contains(word)))?4:-1;
      if(score<0) return;
      hits.add((score:score,area:area,row:ListTile(
        key:ValueKey('setting.'+item.id),leading:Icon(icon),title:Text(label),
        subtitle:Text(ClientWords.of(ctx,path)),trailing:const Icon(Icons.chevron_right),
        selected:score<=1,selectedTileColor:Theme.of(ctx).colorScheme.primaryContainer,
        selectedColor:Theme.of(ctx).colorScheme.onPrimaryContainer,
        onTap:() { FocusScope.of(ctx).unfocus(); open(); },
      )));
    }
    if(s.recorder.owner) {
      for(final extra in _recordExtras) {
        add(_SettingsArea.capture,'录制设置',Icons.fiber_manual_record_outlined,extra,
            ()=>_openRecordOptions(ctx,s,target:extra.id));
      }
      for(final address in lookupDirectory) {
        final control=_recordTargets[address.id];
        if(control==null) continue;
        if(s.recorder.storage==null && const {'recordSavePath','recorder_folder_naming_strategy',
            'maxCacheMB','enableCacheLimit','used','clear'}.contains(control)) continue;
        add(_SettingsArea.capture,address.path,Icons.fiber_manual_record_outlined,
            (id:address.id,label:address.title,tags:[...address.terms,control,address.group,?_recordAliases[control]].join(' ')),
            ()=>_openRecordOptions(ctx,s,target:control));
      }
    }
    return hits;
  }
}

/// Mount the selected control even when it is below the first viewport.
/// Scrolling is one-shot so editing a switch does not reset a user's scroll.
class _SettingTarget extends StatefulWidget {
  const _SettingTarget({required super.key,required this.child,this.hint});
  final Widget child;
  final String? hint;
  @override
  State<_SettingTarget> createState()=>_SettingTargetState();
}

class _SettingTargetState extends State<_SettingTarget> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if(mounted) Scrollable.ensureVisible(context,alignment:.28);
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette=Theme.of(context).colorScheme;
    return Semantics(container:true,child:Material(
      color:palette.primaryContainer.withValues(alpha:.45),
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14),
        side:BorderSide(color:palette.primary)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        widget.child,
        if(widget.hint case final text?) Padding(padding:const EdgeInsets.fromLTRB(16,0,16,12),
            child:Text(text,style:Theme.of(context).textTheme.bodySmall)),
      ])));
  }
}

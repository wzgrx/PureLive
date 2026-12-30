import 'media_icons.dart';
import 'record_selection.dart';
import 'visual_elements.dart';
import 'words.dart';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'television_index.dart';
import 'utilities.dart' show previewLogDetail;
import 'rotation_options.dart';

typedef _Map = Map<String, dynamic>;
final _atlas = jsonDecode(tvAtlasData) as _Map;
const _fg = Color(0xfff3f6ff),
    _hint = Color(0xffb8c3d8),
    _active = Color(0xffb5ceff);
const _icons = {
  'heart_3': AstraIcons.heart,
  'previous': AstraIcons.previous,
  'next': AstraIcons.next,
  'episodes': AstraIcons.episodes,
  'captions': AstraIcons.captions,
  'discussion': AstraIcons.discussion,
  'fullscreen': AstraIcons.full,
  'rewind': AstraIcons.rewind,
  'seekAhead': AstraIcons.seekAhead,
  'quality': AstraIcons.quality,
  'line': AstraIcons.line,
  'dan': AstraIcons.dan,
  'play_fill': AstraIcons.play,
  'pause_fill': AstraIcons.playActive,
  'equalizer': AstraIcons.adjust,
  'fire': AstraIcons.hot,
  'apps_2': AstraIcons.area,
  'pushpin_2': Icons.push_pin_outlined,
  'link': Icons.link,
  'search': AstraIcons.search,
  'history': AstraIcons.recent,
  'film': Icons.live_tv,
  'layout_grid': AstraIcons.grid,
  'settings_3': AstraIcons.prefs,
  'edit': Icons.edit_outlined,
  'price_tag_3': Icons.label_outline,
  'check': Icons.check,
  'star': Icons.star_outline,
  'shapes': AstraIcons.area,
  'play_circle': Icons.play_circle_outline,
  'subtitles': AstraIcons.dan,
  'sync': Icons.sync,
  'information': Icons.info_outline,
};
Rect _bounds(_Map n) {
  final b = (n['b'] as List).cast<num>();
  return Rect.fromLTWH(
    b[0].toDouble(),
    b[1].toDouble(),
    b[2].toDouble(),
    b[3].toDouble(),
  );
}

/// Isolated drafts. Hosts persist accepted values or open a destination.
class TelevisionHub extends StatefulWidget {
  const TelevisionHub({
    super.key,
    required this.target,
    required this.stage,
    required this.profile,
    required this.onBack,
    required this.onOpen,
    this.image,
    this.avatar,
    this.reaction,
    this.onChanged,
    this.onFocus,
    this.restore,
    this.rewindSecond = 60,
    this.samplePart=1,
    this.sampleSecond=197,
    this.appointmentValue,
    this.appointmentEnabled=true,
    this.room,
    this.code,
    this.video,
  });
  final String target, stage, profile;
  final ImageProvider Function(int)? image, avatar;
  final ImageProvider? Function(String)? reaction;
  final Widget? code, video;
  final ValueChanged<String> onOpen;
  final void Function(String, Object?)? onChanged;
  final ValueChanged<int>? onFocus;
  final int? restore;
  final int rewindSecond,samplePart,sampleSecond;
  final String? appointmentValue;
  final bool appointmentEnabled;
  final int? room;
  final VoidCallback onBack;
  @override
  State<TelevisionHub> createState() => _TelevisionHubState();
}

class _TelevisionHubState extends State<TelevisionHub> {
  final focus = FocusNode(debugLabel: 'PureLive TV');
  late _Map page;
  late List<_Map> nodes, buttons;
  late int index;
  int? _lastMenuRow;
  int? moving;
  bool paused = false;
  int _sampleTrack=0,_elapsedSong=73,_songStep=10,_songDir=0,_songLast=-200;
  final _musicTime=Stopwatch()..start();
  static const _samples=[
    ('夏日海岸 · 北辰',263,2),('云朵的形状 · 云上乐团',252,1),
    ('沿河慢行 · 日落放映社',228,6),('在路上 · 林间的风',196,3),
    ('城市晚风 · 东岸街道',248,8),('入夜 · 蓝调放映厅',231,10),
  ];
  String _songClock(int sec)=> (sec~/60).toString().padLeft(2,'0')+':'+
      (sec%60).toString().padLeft(2,'0');
  void _updateSample() {
    final sample=_samples[_sampleTrack];
    for (final n in nodes) {
      final box=_bounds(n);
      if(n['k']=='img') n['pic']=sample.$3;
      if(n['k']=='text' && (box.top==119 || box.top==587)) n['t']=sample.$1;
      if(n['k']=='progress') {
        n['t']=_songClock(_elapsedSong);
        n['value']=_songClock(sample.$2);
      }
      if(n['action']=='暂停') {
        n['t']=paused?'播放':'暂停';
        n['icon']=paused?'play_fill':'pause_fill';
      }
      if(n['tone']=='accent' && n['k']=='slab') {
        n['b']=[194,659,1009*_elapsedSong/sample.$2,4];
      }
    }
  }
  void _musicPosition(int direction) {
    final now=_musicTime.elapsedMilliseconds;
    _songStep=_songDir==direction && now-_songLast<200?(_songStep+5).clamp(10,60):10;
    _songLast=now;
    _songDir=direction;
    setState((){
      final length=_samples[_sampleTrack].$2;
      _elapsedSong=(_elapsedSong+direction*_songStep).clamp(0,length);
      if(_elapsedSong==length && !paused) {
        _sampleTrack=(_sampleTrack+1)%_samples.length;
        _elapsedSong=0;
      }
      _updateSample();
    });
    widget.onChanged?.call('歌曲进度',_elapsedSong);
  }
  bool _musicCommand(String action) {
    if (seq!=240 && seq!=239) return false;
    if (action=='上一首' || action=='下一首') {
      setState((){
        if (action!='上一首' || _elapsedSong<=5) {
          _sampleTrack=(_sampleTrack+(action=='上一首'?-1:1))%_samples.length;
        }
        _elapsedSong=0;
        _songDir=0;
        paused=false;
        _updateSample();
      });
    } else if (action=='歌曲进度'||action=='暂停') {
      setState((){
        paused=!paused;
        if (!paused && _elapsedSong>=_samples[_sampleTrack].$2) _elapsedSong=0;
        _updateSample();
      });
    } else if (action=='喜欢'||action=='歌词') {
      setState((){
        final b=buttons[index];
        final enabled=b['selected']!=true;
        b['selected']=enabled;
        if (action=='喜欢') b['t']=enabled?'已喜欢':'喜欢';
        if (action=='歌词') {
          final status=nodes.firstWhere((n)=>_bounds(n).top==277);
          status['t']=enabled?'暂无歌词':'';
        }
      });
    } else {
      return false;
    }
    widget.onChanged?.call(action,_sampleTrack);
    return true;
  }
  int _rewindSecond = 60;
  void _displaySecond(int second) {
    _rewindSecond = second;
    final lag = 100 - second;
    String two(int n) => n.toString().padLeft(2,'0');
    nodes.firstWhere((e)=>e['k']=='text')['t'] =
        '直播回退 · 缓存 01:40 · 距直播 '+two(lag~/60)+':'+two(lag%60);
    for (final row in buttons) {
      final amount = RegExp(r'^后退 (\d+) 秒$').firstMatch(row['action'] as String);
      final step = int.tryParse(amount?[1]??'')??0;
      row['selected'] = false;
      row['value'] = step>second ? '不足 $step 秒' : '';
    }
  }

  void _rewindSample(int second) {
    setState(() => _displaySecond(second));
    widget.onChanged?.call('定位回看',second);
  }
  String get type => page['type'];
  int get seq => page['num'];
  bool get orderable => type == 'order' || type == 'platform';
  bool get sortable => orderable && buttons[index]['action'] != '保存顺序';
  String _lastVolume='100%';
  void reset() {
    _lastVolume='100%';
    _lastMenuRow=null;
    _tvPlaylist=0;
    _releaseIndex=0;
    _areaParent=null;
    _areaPlatform=null;
    _videoParent=null;
    _videoLanguage='trackZh';
    page = _atlas['pages'][widget.target + '@' + widget.stage];
    final scene = page[widget.profile == 'tvwide' ? 'wide' : 'normal'];
    nodes = [for (final n in scene['nodes']) _Map.of(n)];
    if (widget.room != null &&
        (widget.target == 'tv.route.LivePlay' ||
            widget.target == 'ui.tv.controls')) {
      final i = widget.room!;
      final info = _atlas['rooms'][i];
      for (final n in nodes) {
        if (n['k'] == 'img') n['pic'] = i;
        if (n['t'] == '山野阿澈 · 雪山之上') n['t'] = info[1];
        if (n['t'] is String && n['t'].startsWith('山野阿澈　·'))
          n['t'] = info[2] + '　·　斗鱼　　' + info[3] + '人正在观看';
      }
    }
    if (seq==200) {
      nodes.firstWhere((n)=>n['action']=='继续播放')['value']='P3 · 03:17';
      nodes.firstWhere((n)=>n['action']=='播放')['t']='从头播放';
      nodes.firstWhere((n)=>n['action']=='选择分集')['value']='共 7 集';
    }
    if (seq==212) {
      final part=widget.samplePart.clamp(1,7),at=widget.sampleSecond.clamp(0,726);
      _partHeading(part);
      nodes.firstWhere((n)=>n['k']=='progress').addAll({'episode':part,'elapsed':at,'t':_songClock(at)});
      _videoLine(nodes);
    }
    if (seq==131) _prepareChatSample();
    buttons = nodes.where((n) => n.containsKey('action')).toList();
    if (seq==213) {
      buttons.removeWhere((row) {
        if (!const {'需登录','需大会员','平台未开放此画质'}.contains(row['value'])) return false;
        row['lockedTier']=true;
        row['tone']='sub';
        row.remove('index');
        return true;
      });
      for (final (i,row) in buttons.indexed) { row['index']=i; }
    }
    if (seq == 159 || seq == 161 || seq == 162 || seq == 163) {
      final value=widget.appointmentValue??(seq==159?'08:00':'19:30');
      final delay=!value.contains(':');
      final caption=delay?'倒计时 $value 分钟':'每天 $value';
      final title=nodes.where((n)=>n['k']=='text' && n['t']==page['title']).firstOrNull;
      if(seq==159 || seq==161) {
        if(title!=null) title['t']=(seq==161?'修改':'设置')+(delay?'倒计时打开':'每日打开时间');
        final key=delay?'分钟数':'每天时间（24 小时）';
        buttons.first.addAll({'t':key,'action':key,'value':value});
      } else if(seq==162) {
        if(title!=null) title['t']=caption+(widget.appointmentEnabled?' · 已启用':' · 已暂停');
        final key=widget.appointmentEnabled?'暂停任务':'启用任务';
        buttons[1].addAll({'t':key,'action':key});
      } else if(title!=null) {
        title['t']='取消'+caption+'的定时任务？';
      }
    }
    if (seq == 138) _displaySecond(widget.rewindSecond.clamp(0,100));
    if (seq == 139) buttons.first['value']=widget.rewindSecond.clamp(0,100).toString();
    index =
        widget.restore != null &&
            widget.restore! >= 0 &&
            widget.restore! < buttons.length
        ? widget.restore!
        : scene['initial'];
    moving = null;
    paused = false;
    _sampleTrack=0;
    _elapsedSong=73;
    _songDir=0;
  }

  @override
  void initState() {
    super.initState();
    reset();
  }

  @override
  void didUpdateWidget(covariant TelevisionHub old) {
    super.didUpdateWidget(old);
    if (widget.target != old.target ||
        widget.stage != old.stage ||
        widget.profile != old.profile ||
        widget.appointmentEnabled != old.appointmentEnabled ||
        widget.appointmentValue != old.appointmentValue)
      reset();
  }

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  void select(int i) {
    if (type=='settings' && i>=6) _lastMenuRow=i;
    setState(() {
      index=i;
      if (seq==131 && !_holdChat && i>=0 && i<buttons.length &&
          buttons[i]['action'].toString().startsWith('message:')) _holdSample(true);
    });
    if (_videoParent==null && _areaParent==null) widget.onFocus?.call(i);
  }

  void move(bool vert, int direction) {
    if (buttons.isEmpty) {
      widget.onOpen(vert ? (direction > 0 ? '下一房间' : '上一房间') : '房间列表');
      return;
    }
    if (seq==42) {
      final count=(page['history'] as List).length;
      final detail=index>=count;
      if (vert) {
        select((index+direction).clamp(detail?count:0,(detail?buttons.length:count)-1).toInt());
      } else if (detail && direction<0) {
        select(_releaseIndex);
      } else if (!detail && direction>0) {
        invokeCurrent();
      }
      return;
    }
    if (type=='settings' && buttons.length>6) {
      if (index<6 && vert) {
        select((index+direction).clamp(0,5).toInt());
        return;
      }
      if (index<6 && !vert) {
        if (direction>0) {
          if (buttons[index]['selected']==true) {
            select((_lastMenuRow??6).clamp(6,buttons.length-1).toInt());
          } else {
            invokeCurrent();
          }
        }
        return;
      }
      if (index>=6 && vert && (index==6 && direction<0 || index==buttons.length-1 && direction>0)) return;
    }
    if (moving != null) {
      if (!vert) return;
      final next = index + direction;
      if (next < 0 ||
          next >= buttons.length ||
          buttons[next]['action'] == '保存顺序' ||
          (seq == 81 && next < 4))
        return;
      setState(() {
        for (final key in ['icon', 't', 'hint', 'value', 'action']) {
          if (type == 'order' && key == 'value') continue;
          final old = buttons[index][key];
          buttons[index][key] = buttons[next][key];
          buttons[next][key] = old;
        }
      });
      select(next);
      return;
    }
    final p = _bounds(buttons[index]).center;
    double best = double.infinity;
    int? next;
    for (int j = 0; j < buttons.length; j++) {
      final v = _bounds(buttons[j]).center - p;
      final d = (vert ? v.dy : v.dx) * direction;
      final c = (vert ? v.dx : v.dy).abs();
      if (d <= 1) continue;
      final score = d + c * 2.5 + (c > d ? 100 : 0);
      if (score < best) {
        best = score;
        next = j;
      }
    }
    if (next != null) {
      select(next);
    } else if (seq == 1 && vert && index < 10) {
      select((index + direction + 10) % 10);
    } else if (seq == 1 && !vert && direction > 0 && index < 10) {
      select(10);
    } else if (widget.target == 'tv.route.LivePlay' && widget.stage != 'lock') {
      widget.onOpen(vert ? (direction == 1 ? '下一房间' : '上一房间') : '房间列表');
    }
  }

  void back() {
    if (_areaParent!=null) { _leavePlatforms(); return; }
    if (_videoParent!=null) {
      _videoPanel('closeText');
      return;
    }
    if (moving != null) {
      final origin = moving!;
      while (index != origin) {
        final before = index;
        move(true, index < origin ? 1 : -1);
        if (index == before) break;
      }
      setState(() => moving = null);
      return;
    }
    if (type=='settings' && index>=6) {
      _lastMenuRow=index;
      select(math.max(0,buttons.take(6).toList().indexWhere((row)=>row['selected']==true)));
      return;
    }
    if (seq == 1 && index >= 10) {
      select(0);
      return;
    }
    widget.onBack();
  }

  void change(_Map b, String field, dynamic v) {
    setState(() => b[field] = v);
    widget.onChanged?.call(b['action'], v);
  }

  bool valid(String k, String u) {
    final n = int.tryParse(u);
    if (k == '播放秒数') return n != null && n >= 5 && n <= 86400;
    if (k == '分钟数') return n != null && n >= 1 && n <= 525600;
    if (k == '位置秒数') return n != null && n >= 0 && n <= 100;
    if (['保留数量', '倒计时秒数', '间隔分钟'].contains(k)) return n != null && n > 0;
    if (k == '每天时间' || k=='每天时间（24 小时）' || k == '时分')
      return RegExp(r'^(?:[01]?[0-9]|2[0-3]):?[0-5][0-9]$').hasMatch(
          u.replaceAll('：',':').replaceAll('∶',':'));
    if (k == '本地日期')
      return DateTime.tryParse(u)?.toIso8601String().split('T').first == u;
    if (k == '标签名称') return u.characters.length <= 15 && u.isNotEmpty;
    if (k == '视频地址' || k == '直播间链接') {
      final uri = Uri.tryParse(u);
      return uri != null &&
          ['https', 'http'].contains(uri.scheme) &&
          uri.host.isNotEmpty;
    }
    return u.isNotEmpty;
  }

  Future<void> edit(_Map n) async {
    final String key = n['action'], initial = n['value'];
    final placeholder = RegExp('^(输入|填写|主播、|粘贴)').hasMatch(initial);
    var value = placeholder ? '' : initial;
    final form = GlobalKey<FormState>();
    final next = await showDialog<String>(
      context: context,
      builder: (c) {
        void save() {
          if (form.currentState!.validate()) Navigator.pop(c, value.trim());
        }

        return AlertDialog(
          title: Text(key),
          content: SizedBox(
            width: 512,
            child: Form(
              key: form,
              child: TextFormField(
                autofocus: true,
                initialValue: value,
                decoration: InputDecoration(
                  hintText: placeholder ? initial : null,
                ),
                maxLength: key == '标签名称' ? 15 : 2048,
                validator: (t) =>
                    valid(key, t?.trim() ?? '') ? null : '请核对内容和允许范围',
                onChanged: (v) => value = v,
                onFieldSubmitted: (_) => save(),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const AstraText('取消'),
            ),
            FilledButton(onPressed: save, child: const AstraText('确定')),
          ],
        );
      },
    );
    if (!mounted) return;
    focus.requestFocus();
    if (next != null) change(n, 'value', next);
  }

  void adjust(_Map n, int sign) {
    final String v = n['value'];
    final m = RegExp(r'^(-?\d+(?:\.\d+)?)(%|dB)?$').firstMatch(v);
    if (m == null) return;
    final unit = m.group(2) ?? '',
        scale = (m[1]!.contains('.')
            ? 0.5
            : unit == '%'
            ? 5
            : 1);
    if (n['action']=='模糊程度') {
      change(n,'value',(num.parse(m[1]!) + sign*2).clamp(0,48).toString());
      return;
    }
    final value = (num.parse(m[1]!) + sign * scale).clamp(
      unit == 'dB' ? -12 : 0,
      unit == 'dB'
          ? 12
          : unit == '%'
          ? 100
          : 240,
    );
    if(seq==144 && unit=='%') {
      if(value>0) _lastVolume=value.toString()+'%';
      change(buttons[1],'value',value==0?'开':'关');
    }
    change(n, 'value', value.toString() + unit);
  }

  ({List<_Map> nodes,List<_Map> buttons,int index})? _videoParent;
  String _videoLanguage='trackZh';

  void _partHeading(int episode) {
    // Only two sample parts supply a count. The others show just the clock.
    final count=episode==1?1248:episode==3?372:0;
    nodes[2].addAll({'b':[56,39,864,60],'t':'夏日海岸 · 第 '+episode.toString()+' 集','partHeading':true});
    nodes[3].addAll({'b':[934,42,301,52],'t':count>0?'在线 '+count.toString()+'　·　12:28':'12:28'});
  }

  void _videoLine(List<_Map> scene) {
    final at=scene.firstWhere((row)=>row['k']=='progress')['elapsed'] as int? ?? 197;
    final lines=_videoLanguage=='trackEn'
        ?const ['First light on the coast.','A breeze follows us along the shore.','The lighthouse comes into view.']
        :const ['清晨，海岸渐渐亮起来。','沿着海岸走，风从远处吹来。','远处的灯塔已经清晰可见。'];
    scene.firstWhere((row)=>row['tone']=='videoCaption')['t']=lines[at<60?0:at<=197?1:2];
  }

  void _videoPanel(String action) {
    final player=_videoParent??=(nodes:nodes,buttons:buttons,index:index);
    if (action=='closeText') {
      setState((){
        nodes=player.nodes;
        buttons=player.buttons;
        index=player.index;
        _videoParent=null;
      });
      widget.onFocus?.call(index);
      return;
    }
    final sub=player.buttons.firstWhere((n)=>n['action']=='字幕');
    final dan=player.buttons.firstWhere((n)=>n['action']=='弹幕');
    if (action=='videoCaptions') sub['selected']=sub['selected']!=true;
    if (action=='videoDan') dan['selected']=dan['selected']!=true;
    if (action=='trackZh'||action=='trackEn') {
      sub['selected']=true;
      _videoLanguage=action;
    }
    final enabled=sub['selected']==true;
    _videoLine(player.nodes);
    final overlay=<_Map>[],options=<_Map>[];
    for (final n in player.nodes) {
      if (n['k']=='img' || n['k']=='shade') overlay.add(n);
      if (n['tone']=='videoCaption' || n['tone']=='videoComment') {
        final title=n['tone']=='videoCaption';
        n['hidden']=title ? !enabled : dan['selected']!=true;
        overlay.add({...n,'b':title ? [40,536,780,60] : [356,122,430,43]});
      }
    }
    for (final src in page['textPanel'] as List) {
      final n=_Map.of(src);
      final key=n['action'];
      if (n['tone']=='trackHint'||key=='trackZh'||key=='trackEn') {
        if (!enabled) continue;
        if (key!=null) {
          n['selected']=key==_videoLanguage;
          n['value']=key==_videoLanguage?'已选择':'';
        }
      }
      if (key=='closeText' && !enabled) n['b']=[879,303,382,64];
      if (key=='videoCaptions' || key=='videoDan') {
        n['selected']=key=='videoCaptions'?enabled:dan['selected']==true;
        n['value']=n['selected']==true?'开':'关';
      }
      if (key!=null) {
        n['index']=options.length;
        options.add(n);
      }
      overlay.add(n);
    }
    setState((){
      nodes=overlay;
      buttons=options;
      index=options.indexWhere((n)=>n['action']==action).clamp(0,options.length-1);
    });
    if (action=='videoCaptions') widget.onChanged?.call('字幕',enabled);
    if (action=='videoDan') widget.onChanged?.call('弹幕',dan['selected']);
    if (action=='trackZh'||action=='trackEn') widget.onChanged?.call('字幕轨',_videoLanguage);
  }

  ({List<_Map> nodes,List<_Map> buttons,int index})? _areaParent;
  String? _areaPlatform;

  void _platformDialog() {
    final panel=page['areaPanel'] as _Map;
    final overlay=[for (final row in panel['nodes'] as List) _Map.of(row)];
    final entries=overlay.where((n)=>n['action']!=null).toList();
    final selected=entries.indexWhere((n)=>n['t']==_areaPlatform);
    if (selected>=0) entries[selected]['selected']=true;
    _areaParent=(nodes:nodes,buttons:buttons,index:index);
    setState(() {
      nodes=overlay;
      buttons=entries;
      index=selected<0?0:selected;
    });
  }

  void _leavePlatforms([String? name]) {
    final parent=_areaParent;
    if (parent==null) return;
    setState(() {
      nodes=parent.nodes;
      buttons=parent.buttons;
      index=parent.index;
      _areaParent=null;
    });
    if (name=='网络电视') {
      widget.onOpen('ui.tv.iptv');
    } else if (name!=null) {
      _filterAreas(name);
    } else {
      widget.onFocus?.call(index);
    }
  }

  void _filterAreas(String name) {
    final choices=page['areaPanel']['examples'][name];
    if (choices is! List || choices.isEmpty) return;
    final source=page[widget.profile=='tvwide'?'wide':'normal'];
    final fresh=<_Map>[];
    final controls=<_Map>[];
    var shown=0;
    for (final original in source['nodes'] as List) {
      final n=_Map.of(original);
      if (n['k']=='tile') {
        if (shown>=choices.length) continue;
        n['t']=choices[shown++];
        n['hint']=name;
      } else if (n['k']=='chip') {
        n['selected']=n['action']==name;
      } else if (n['t']=='直播分区') {
        n['t']='直播分区 · '+name;
      }
      if (n['action']!=null) {
        n['index']=controls.length;
        controls.add(n);
      }
      fresh.add(n);
    }
    var chosen=controls.indexWhere((n)=>n['action']==name);
    if (chosen<0) {
      chosen=controls.indexWhere((n)=>n['action']=='全部平台');
      controls[chosen]['selected']=true;
    }
    setState((){
      _areaPlatform=name;
      nodes=fresh;
      buttons=controls;
      index=chosen;
    });
    widget.onFocus?.call(index);
    widget.onChanged?.call('分区平台',name);
  }

  int _tvPlaylist=0;
  Future<void> _chooseTvPlaylist() async {
    const names=['热门频道（内置）','家庭电视','本地频道'];
    final previous=buttons;
    final pick=await showDialog<int>(context:context,builder:(ctx)=>SimpleDialog(
      title:Text(ClientWords.of(ctx,'IPTV 播放列表')),children:[
        for (final option in names.indexed) ListTile(
          autofocus:_tvPlaylist==option.$1,selected:_tvPlaylist==option.$1,
          title:Text(option.$2),trailing:_tvPlaylist==option.$1?const Icon(Icons.check):null,
          onTap:(){if (ModalRoute.of(ctx)?.isCurrent==true) Navigator.pop(ctx,option.$1);}),
        SimpleDialogOption(onPressed:()=>Navigator.pop(ctx),child:Text(ClientWords.of(ctx,'取消'))),
      ]));
    if (!mounted || pick==null || pick==_tvPlaylist || !identical(buttons,previous)) return;
    setState((){
      _tvPlaylist=pick;
      nodes.first['t']='网络电视 · '+names[pick];
      int position=0;
      for (final row in buttons) {
        if (row['k']=='chip') row['selected']=row['action']=='热门频道';
        if (!row['action'].toString().startsWith('channel:')) continue;
        final picture=(position+(seq==55?6:0)+4*pick)%12;
        row['t']=['频道','家庭频道','本地频道'][pick]+' '+(position+(seq==55?45:1)).toString();
        row['pic']=picture;
        row['action']='channel:'+picture.toString();
        position++;
      }
    });
    widget.onChanged?.call('playlist',names[pick]);
  }

  Future<void> _feedMenu(String action) async {
    final id = action.split(':').last;
    final row = buttons.where((r) => r['action']=='playlist:'+id).firstOrNull;
    if (row == null) return;
    final name = row['t'] as String;
    final remote = id != '2';
    String word(String key) => ClientWords.of(context,key);
    try {
      final next = await showDialog<String>(context:context,builder:(ctx) =>
        StatefulBuilder(builder:(ctx,refresh) {
          Widget option(String key,String title,{bool first=false}) => ListTile(
            autofocus:first,title:Text(word(title)),onTap:()=>Navigator.pop(ctx,key));
          return SimpleDialog(title:Text(name),children:[
            option('popular','在热门页显示',first:true),
            option('edit','管理频道'),
            if(remote) ...[
              option('sync','立即同步'),
              SwitchListTile(title:Text(word('自动同步')),value:row['feedAuto']==true,
                  onChanged:(v)=>refresh(()=>row['feedAuto']=v)),
              option('copy','复制地址'),
            ],
            option('remove','移除'),
            option('back','取消'),
          ]);
        }));
      if(!mounted || !buttons.any((b)=>identical(b,row)) || next==null || next=='back')return;
      if(next=='remove') {
        final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
          title:Text(name),content:Text(word('移除此列表和其中的频道，保留其他列表。')),actions:[
            TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,false),child:Text(word('取消'))),
            TextButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(word('移除'))),
          ]));
        if(!mounted || ok!=true)return;
      }
      if(next=='edit') {
        widget.onOpen('ui.tv.iptv');
        return;
      }
      final message=switch(next) {
        'sync'=>'仅更新示例状态，未访问网络。',
        'copy'=>'预览保留原剪贴板内容。',
        'popular'=>word('热门')+' · '+name,
        _=>'仅演示确认步骤，保留示例数据。',
      };
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content:Text(message)));
    } finally {
      if(mounted && ModalRoute.of(context)?.isCurrent==true)focus.requestFocus();
    }
  }

  int _releaseIndex=0;
  bool _releasePreview(String command) {
    if (seq==41 && command=='检查更新') {
      setState(()=>nodes[2]['t']='上次检查结果 · 5.8.0 · 5152　　仅展示离线归档');
      return true;
    }
    if (seq!=42) return false;
    final records=(page['history'] as List).cast<_Map>();
    final item=records.indexWhere((r)=>r['version']==command);
    if (item>=0) {
      setState((){
        _releaseIndex=item;
        final panel=nodes.indexWhere((n)=>n['k']=='panel');
        nodes[panel+1]['t']='v'+command+'  ·  '+records[item]['date'].toString();
        nodes[panel+2]['t']=records[item]['summary'];
        for (int i=0;i<records.length;i++){buttons[i]['selected']=i==item;}
      });
      select(records.length);
      return true;
    }
    if(command!='更新说明' && command!='下载文件') return false;
    final record=records[_releaseIndex];
    final files=command=='下载文件';
    showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:Text(ClientWords.of(ctx,command)+' · '+record['version'].toString()),
      content:Text(files?(record['files'] as List).join('\n\n'):record['summary'].toString()),
      actions:[TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx),child:const AstraText('关闭'))],
    )).whenComplete((){
      if (mounted && ModalRoute.of(context)?.isCurrent==true) focus.requestFocus();
    });
    return true;
  }

  static const _sampleText='[赞][赞][赞]  [鼓掌][鼓掌]';
  bool _holdChat=false;
  bool _nameGift=false;
  List<_Map> _incomingChat=[];
  Iterable<_Map> get _messages=>nodes.where((n)=>n['action']?.toString().startsWith('message:')==true);

  void _prepareChatSample() {
    _holdChat=false;
    _nameGift=false;
    _incomingChat=[];
    final chips=nodes.where((n)=>n['k']=='chip');
    for (final (i,chip) in chips.indexed) {
      chip['b']=[762+i*245,112,237,52];
      chip['selected']=false;
    }
    for (final (i,item) in _messages.indexed) {
      item['b']=[762,179+i*77,482,69];
      if (i==1) item['hint']=_sampleText;
    }
    if (_messages.isNotEmpty) _messages.last.addAll({'t':'Lv.26  山野阿澈','hint':'送出 礼物 708 ×3','giftDemo':true});
    final count=nodes.where((n)=>n.containsKey('action')).length;
    nodes.add({'k':'item','b':[762,574,482,58],'t':'关闭','action':'关闭','index':count});
    nodes.add({'k':'text','b':[258,128,422,60],'t':_sampleText,'sz':30,'tone':'sampleEmotes'});
  }

  Widget _sampleEmotes(double size)=>Semantics(label:_sampleText,child:ExcludeSemantics(
    child:Row(mainAxisSize:MainAxisSize.min,children:[
      for (var i=0;i<3;i++) StudioReaction(widget.reaction,'thumb','[赞]',size:size),
      SizedBox(width:size*.5),
      for (var i=0;i<2;i++) StudioReaction(widget.reaction,'applause','[掌声]',size:size),
    ])));

  void _holdSample(bool hold) {
    _holdChat=hold;
    if (!hold && _incomingChat.isNotEmpty) {
      final content=[..._incomingChat,for(final n in _messages)
        <String,dynamic>{'t':n['t'],'hint':n['hint'],'giftDemo':n['giftDemo'],'removed':n['removed']}];
      for (final (i,item) in _messages.indexed) {
        item.remove('giftDemo');
        item.remove('removed');
        item.addAll(content[i]);
      }
      _incomingChat=[];
    }
    for (final n in nodes) {
      if (n['action']=='回到最新') n['t']=_incomingChat.isEmpty?'回到最新':'3 条新消息';
      if (n['action']=='暂停滚动') n.addAll({'selected':hold,'t':hold?'继续滚动':'暂停滚动'});
      if (n['k']=='text' && n['t'].toString().startsWith('弹幕列表')) {
        n['t']=hold?'弹幕列表 · 已暂停滚动':'弹幕列表';
      }
    }
  }

  Future<void> _chatSampleDetail(_Map row) async {
    if (row['removed']==true) return;
    setState(()=>_holdSample(true));
    final result=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(row['t'] as String),content:Text(row['hint'] as String),
      actions:[
        if (row['giftDemo']==true)
          TextButton(onPressed:()=>Navigator.pop(ctx,'gift'),child:Text(_nameGift?'重置礼物示例':'模拟补全礼物名称')),
        if (_incomingChat.isEmpty)
          TextButton(onPressed:()=>Navigator.pop(ctx,'arrivals'),child:const Text('模拟收到 3 条新消息')),
        TextButton(onPressed:()=>Navigator.pop(ctx,'withdraw'),child:const Text('模拟撤回')),
        TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx),child:const AstraText('关闭')),
      ]));
    if (!mounted || seq!=131 || !_holdChat || !nodes.contains(row)) return;
    focus.requestFocus();
    setState((){
      if (result=='gift') {
        _nameGift=!_nameGift;
        row['hint']=_nameGift?'送出 星光 ×3':'送出 礼物 708 ×3';
      } else if (result=='withdraw') {
        row.addAll({'t':'消息已移除','hint':'','giftDemo':false,'removed':true});
      } else if (result=='arrivals') {
        _incomingChat=[
          {'t':'溪流','hint':'收到，谢谢！'},
          {'t':'山间听风','hint':'好像看见灯塔了'},
          {'t':'小满','hint':'那片云散开了'},
        ];
      }
      _holdSample(true);
    });
  }

  void invokeCurrent() {
    if (buttons.isEmpty) {
      widget.onOpen('显示控制栏');
      return;
    }
    final b = buttons[index];
    final String a = b['action'];
    if(seq==264 && a=='跳过这个构建') {
      widget.onChanged?.call('skippedUpdateVersion',true);
      back();
      return;
    }
    if(seq==144) {
      if(a=='完成') {back();return;}
      if(a=='恢复全局默认') {change(buttons[2],'value','0dB');return;}
      if(a=='静音') change(buttons[0],'value',b['value']=='开'?_lastVolume:'0%');
      if(a=='音量增益' || a=='播放器音量') return;
    }
    if (seq==131) {
      if (a.startsWith('message:')) {
        _chatSampleDetail(b);
        return;
      }
      if (a=='回到最新' || a=='暂停滚动') {
        setState(()=>_holdSample(a=='暂停滚动' && !_holdChat));
        if (!_holdChat) select(0);
        return;
      }
    }
    if (seq==38 && a=='刷新' &&
        buttons.any((node)=>node['action']=='启用本地日志' && node['value']=='开')) {
      previewLogDetail(context,0,tv:true).whenComplete((){
        if (mounted && ModalRoute.of(context)?.isCurrent==true) focus.requestFocus();
      });
      return;
    }
    if (_releasePreview(a)) return;
    if (seq==49) {
      if (_areaParent!=null) {
        _leavePlatforms(a.startsWith('sectionSite:')?a.substring('sectionSite:'.length):null);
        return;
      }
      if (a=='全部平台') { _platformDialog(); return; }
      if (page['areaPanel']['examples'][a]!=null) { _filterAreas(a); return; }
    }
    if (a=='导入旧版录制') {
      previewOlderRecordings(context).whenComplete((){
        if (mounted && ModalRoute.of(context)?.isCurrent==true) focus.requestFocus();
      });
      return;
    }
    if (_musicCommand(a)) return;
    if (seq==212 && (a=='字幕' || _videoParent!=null)) {
      _videoPanel(a);
      return;
    }
    if (seq==212 && a=='弹幕') {
      const tone='videoComment';
      setState((){
        b['selected']=b['selected']!=true;
        nodes.firstWhere((row)=>row['tone']==tone)['hidden']=b['selected']!=true;
      });
      widget.onChanged?.call(a,b['selected']);
      return;
    }
    if (seq==212 && (a.endsWith('10 秒')||a=='上一集'||a=='下一集')) {
      final bar=nodes.firstWhere((row)=>row['k']=='progress');
      setState((){
        final at=bar['elapsed'] as int? ?? 197;
        final next=a.endsWith('集')?0:(at+(a.startsWith('后退')?-10:10)).clamp(0,726);
        if(a.endsWith('集')) {
          final before=bar['episode'] as int? ?? 1;
          final episode=(before+(a=='上一集'?-1:1)).clamp(1,7);
          if (episode==before) return;
          bar['episode']=episode;
          _partHeading(episode);
        }
        bar['t']=_songClock(next);
        bar['elapsed']=next;
        _videoLine(nodes);
      });
      widget.onChanged?.call(a,bar['elapsed']);
      widget.onChanged?.call('视频分集',bar['episode']);
      return;
    }
    final v = b['value'];
    if (seq == 263 && a == '切换声音') {
      setState(() {
        for (final cell in buttons.take(2)) {
          final title = cell['t'] as String;
          cell['t'] = title.endsWith(' · 有声')
              ? title.replaceFirst(' · 有声', '')
              : title + ' · 有声';
        }
      });
      widget.onChanged?.call(
        'sound',
        buttons.first['t'].endsWith('有声') ? 0 : 1,
      );
      return;
    }
    if ((seq==54 || seq==55) && a=='播放列表') { _chooseTvPlaylist(); return; }
    if (a.startsWith('feedMenu:')) { _feedMenu(a); return; }
    if (a.startsWith('playlist:')) {
      setState(() {
        for (final row in buttons.where((r)=>r['action'].toString().startsWith('playlist:'))) {
          row['selected']=identical(row,b);
          row['value']=identical(row,b)?'当前列表':'切换';
        }
      });
      widget.onChanged?.call('playlist', b['t']);
      return;
    }
    if ((seq==86 || seq==97) && a=='适配方式') {
      const fits=['覆盖','完整显示','拉伸','按宽度','按高度','原始尺寸','仅缩小'];
      change(b,'value',fits[(fits.indexOf(v.toString())+1)%fits.length]);
      return;
    }
    if ((seq==159 || seq==161) && a=='保存') {
      final key=buttons.first['action'] as String;
      var text=buttons.first['value'].toString().trim();
      if (!valid(key,text)) { edit(buttons.first); return; }
      if(key!='分钟数') {
        text=text.replaceAll(RegExp(r'[:：∶]'),'').padLeft(4,'0');
        text=text.substring(0,2)+':'+text.substring(2);
      }
      widget.onChanged?.call('确认定时打开',text);
      widget.onOpen(a);
      return;
    }
    if (seq == 138) {
      if (a == '自定义位置') {
        widget.onOpen(a);
      } else if (a == '返回直播') {
        _rewindSample(100);
        back();
      } else if (a == '缓存起点') {
        _rewindSample(0);
      } else {
        final raw=RegExp(r'^后退 (\d+) 秒$').firstMatch(a);
        final step=int.tryParse(raw?[1]??'')??0;
        if (step>0 && _rewindSecond>=step) _rewindSample(_rewindSecond-step);
      }
      return;
    }
    if (seq == 139 && a == '跳转') {
      final second = int.tryParse(buttons.first['value'].toString());
      if (second!=null && second>=0 && second<=100) {
        widget.onChanged?.call('定位回看',second);
        back();
      } else {
        edit(buttons.first);
      }
      return;
    }
    if (seq == 265) {
      widget.onChanged?.call(a, b['value'] ?? '');
      return;
    }
    if (['取消', '保留', '继续观看', '关闭', '返回', '知道了', '稍后', '结束分享'].contains(a)) {
      back();
      return;
    }
    if (type == 'form' && v != null) {
      edit(b);
      return;
    }
    if (a == '暂停' || a == '播放') {
      setState(() {
        paused = !paused;
        b['t'] = paused ? '播放' : '暂停';
        if (seq==212) b['icon']=paused?'play_fill':'pause_fill';
      });
      widget.onChanged?.call('paused', paused);
      return;
    }
    if (moving != null) {
      setState(() => moving = null);
      widget.onChanged?.call('order', buttons.map((b) => b['t']).toList());
      return;
    }
    if (type == 'order' && sortable) {
      setState(() => moving = index);
      return;
    }
    if (type == 'platform' && (v == '已显示' || v == '已隐藏')) {
      change(b, 'value', v == '已显示' ? '已隐藏' : '已显示');
      return;
    }
    if (v == '开' || v == '关') {
      if (a == '弹幕中包含礼物和醒目留言' &&
          buttons.any((n) => n['action'] == '同时保存弹幕' && n['value'] == '关')) {
        select(buttons.indexWhere((n) => n['action'] == '同时保存弹幕'));
        return;
      }
      change(b, 'value', v == '开' ? '关' : '开');
      return;
    }
    if (v == '已选' || v == '未选') {
      change(b, 'value', v == '已选' ? '未选' : '已选');
      return;
    }
    if (type == 'check' && (a == '清空选择' || a == '全部平台')) {
      setState(() {
        for (final item in buttons) {
          if (item['value'] != null) item['value'] = a == '清空选择' ? '未选' : '已选';
        }
      });
      widget.onChanged?.call(
        'selected',
        buttons
            .where((i) => i['value'] == '已选')
            .map((i) => i['action'])
            .toList(),
      );
      return;
    }
    if (a.startsWith('select:') || a == '全选' || a == '反选') {
      setState(() {
        for (final item in buttons.where(
          (i) => i['action'].toString().startsWith('select:'),
        )) {
          if (type == 'one') {
            item['selected'] = identical(item, b);
          } else if (a == '全选' || a == '反选' || identical(item, b)) {
            item['selected'] = a == '全选' || item['selected'] != true;
          }
          item['value'] = item['selected'] == true ? '✓' : '○';
        }
        final total = buttons.where((r) => r['value'] == '✓').length;
        for (final label in nodes.where(
          (n) => n['t']?.startsWith('已选择 ') == true,
        )) {
          label['t'] = '已选择 $total 项　　 确定键选择　　 返回键关闭';
        }
      });
      widget.onChanged?.call(
        'selection',
        buttons
            .where((r) => r['value'] == '✓')
            .map((r) => r['action'])
            .toList(),
      );
      if (type == 'one') widget.onOpen(a);
      return;
    }
    if (type == 'choice' || type == 'matrix' || type == 'colors') {
      setState(() {
        for (final e in buttons) {
          e['selected'] = identical(e, b);
          if (type == 'choice') e['value'] = e['selected'] ? '✓' : '';
        }
      });
      widget.onChanged?.call(widget.target, a);
    }
    if (type == 'form' && !['手机输入', '批量选择', '清空备注'].contains(a)) {
      for (final f in buttons.where((x) => x['icon'] == 'edit')) {
        if (!valid(f['action'], f['value']) ||
            RegExp('^(输入|填写|主播、|粘贴)').hasMatch(f['value'])) {
          select(buttons.indexOf(f));
          edit(f);
          return;
        }
      }
    }
    widget.onOpen(a);
  }

  KeyEventResult handle(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent)
      return [
            LogicalKeyboardKey.goBack,
            LogicalKeyboardKey.escape,
            LogicalKeyboardKey.browserBack, LogicalKeyboardKey.gameButtonB,
          ].contains(event.logicalKey)
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    final k = event.logicalKey;
    const horizontal = [
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
    ];
    const vertical = [LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.arrowDown];
    if (horizontal.contains(k) || vertical.contains(k)) {
      final sign = k == horizontal.last || k == vertical.last ? 1 : -1;
      if (seq==240 && buttons[index]['action']=='歌曲进度' && horizontal.contains(k)) {
        _musicPosition(sign);
      } else if (buttons.isNotEmpty &&
          horizontal.contains(k) &&
          buttons[index]['icon'] != 'edit' &&
          RegExp(r'^-?\d+(\.\d+)?(%|dB)?$')
              .hasMatch(buttons[index]['value'] ?? '')) {
        adjust(buttons[index], sign);
      } else {
        move(vertical.contains(k), sign);
      }
      return KeyEventResult.handled;
    }
    if ([
      LogicalKeyboardKey.escape,
      LogicalKeyboardKey.goBack,
      LogicalKeyboardKey.browserBack, LogicalKeyboardKey.gameButtonB,
    ].contains(k)) {
      if (event is KeyDownEvent && !event.synthesized) back();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.contextMenu && buttons.isNotEmpty &&
        buttons[index]['action'].toString().startsWith('playlist:')) {
      if (event is KeyDownEvent) _feedMenu(buttons[index]['action'] as String);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.contextMenu &&
        sortable &&
        (seq != 81 || index >= 4)) {
      setState(() => moving = index);
      return KeyEventResult.handled;
    }
    if ([
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.select,
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.numpadEnter,
    ].contains(k)) {
      if (event is KeyDownEvent) invokeCurrent();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Color swatch(String hex) =>
      Color(int.parse('ff' + hex.substring(1), radix: 16));
  Widget label(
    String t, {
    double size = 20,
    Color color = _fg,
    bool bold = false,
    int lines = 1,
    TextAlign? align,
  }) => Text(
    t,
    maxLines: lines,
    textAlign: align,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      color: color,
      fontSize: size,
      fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
      height: 1.34,
    ),
  );
  Widget pict(int i, {bool face = false}) {
    final img = face ? widget.avatar : widget.image;
    return img == null
        ? const ColoredBox(color: Color(0xff203044))
        : Image(image: img(i), fit: BoxFit.cover);
  }

  Widget render(_Map n, bool hot) {
    final String k = n['k'],
        t = n['t'] ?? '',
        sub = n['hint'] ?? '',
        val = n['value'] ?? '',
        tone = n['tone'] ?? '';
    final selected = n['selected'] == true;
    final bool menuAction=n['action']!=null && (type=='settings' || seq==70 || seq==101);
    final double size = menuAction ? 19.0 : (n['sz'] as num?)?.toDouble() ?? 21;
    final int p = n['pic'] ?? 0;
    final color = hot
        ? _fg
        : switch (tone) {
            'sub' || 'tip' || 'trackHint' => _hint,
            'accent' => _active,
            'danger' => const Color(0xffffadae),
            _ => _fg,
          };
    switch (k) {
      case 'text':
        if(n['hidden']==true) return const SizedBox.shrink();
        if (tone=='sampleEmotes') {
          if (!_messages.any((m)=>m['hint']==_sampleText)) return const SizedBox.shrink();
          return Align(alignment:Alignment.centerLeft,child:_sampleEmotes(36));
        }
        if(tone=='videoCaption') return Center(child:DecoratedBox(
          decoration:BoxDecoration(color:const Color(0xba05070b),borderRadius:BorderRadius.circular(8)),
          child:Padding(padding:const EdgeInsets.symmetric(horizontal:13,vertical:6),
            child:Text(t,maxLines:1,overflow:TextOverflow.ellipsis,
              style:TextStyle(fontSize:size,height:1.25,fontWeight:FontWeight.w500,color:Colors.white)))));
        if(tone=='videoComment')return Align(alignment:Alignment.centerLeft,child:Text(t,
          style:TextStyle(fontSize:size,color:Colors.white,
            shadows:const [Shadow(color:Colors.black87,blurRadius:4)])));
        return Align(
          alignment: switch (tone) {
            'tip' || 'center' => Alignment.center,
            'right' => Alignment.centerRight,
            _ => Alignment.centerLeft,
          },
          child: label(
            t,
            size: size,
            color: color,
            bold: size >= 27,
            lines: n['partHeading']==true?1:6,
            align: tone == 'tip' || tone == 'center' ? TextAlign.center : null,
          ),
        );
      case 'veil':
        return const ColoredBox(color: Color(0xbf040811));
      case 'shade':
        return const CustomPaint(painter: _TvScrim());
      case 'panel':
      case 'slab':
        return DecoratedBox(
          decoration: BoxDecoration(
            color: k == 'panel'
                ? const Color(0xff171c27)
                : tone=='accent'?_active:const Color(0xff202836),
            borderRadius: BorderRadius.circular(21),
          ),
        );
      case 'img':
        return widget.video != null && _bounds(n).width == 1280
            ? widget.video!
            : pict(p);
      case 'qr':
        return widget.code ??
            CustomPaint(
              painter: _PreviewCode((_atlas['qr'] as List).cast<String>()),
            );
      case 'progress':
        final meter=Row(children:[
          label(t),const SizedBox(width:15),
          Expanded(child:LinearProgressIndicator(
            value:seq==240?_elapsedSong/_samples[_sampleTrack].$2:seq==212?(n['elapsed'] as int? ?? 197)/726:.27,
            color:_active,backgroundColor:Colors.white38)),
          const SizedBox(width:15),label(val,color:_active),
        ]);
        if(seq!=240)return meter;
        return Semantics(label:'歌曲进度',value:t+' / '+val,focused:hot,
          onIncrease:()=>_musicPosition(1),onDecrease:()=>_musicPosition(-1),
          child:GestureDetector(onTap:(){focus.requestFocus();select(n['index']);},
            child:Container(padding:const EdgeInsets.symmetric(horizontal:18),
              decoration:BoxDecoration(color:hot?const Color(0xff2a487a):Colors.transparent,
                borderRadius:BorderRadius.circular(12),
                border:Border.all(color:hot?_fg:Colors.transparent,width:2)),child:meter)));
    }
    final tile = k == 'tile' || k == 'painting';
    final icon = seq==212 && selected && n['icon']=='captions'?AstraIcons.captionsActive:
        seq==212 && selected && n['icon']=='dan'?AstraIcons.danActive:_icons[n['icon']];
    final base = hot
        ? const Color(0xff2a487a)
        : selected
        ? const Color(0xff253e66)
        : const Color(0xff1c222f);
    Widget stamp(String s) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(7),
        color: const Color(0xdc080e19),
      ),
      child: label(s, size: 16),
    );
    final body = tile
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    pict(p),
                    if (seq==197 && sub.contains('已看 40%'))
                      const Positioned(bottom:0,left:0,right:0,child:LinearProgressIndicator(
                        value:.4,minHeight:4,color:_active,backgroundColor:Colors.black45)),
                    if (val.isNotEmpty)
                      Positioned(right: 10, bottom: 9, child: stamp(val)),
                    if (k == 'painting' && t.isNotEmpty)
                      Positioned(left: 12, bottom: 11, child: stamp(t)),
                  ],
                ),
              ),
              if (k == 'tile')
                SizedBox(
                  height: 77,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 15),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        label(t, bold: true),
                        if (seq == 254 &&
                            p == 0 &&
                            hot &&
                            !MediaQuery.disableAnimationsOf(context))
                          ClipRect(
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0, end: 1),
                              duration: const Duration(seconds: 8),
                              curve: const Interval(.13, .94),
                              builder: (_, value, child) => SizedBox(
                                height: 24,
                                width: double.infinity,
                                child: OverflowBox(
                                  alignment: Alignment(value * 2 - 1, 0),
                                  maxWidth: double.infinity,
                                  child: child,
                                ),
                              ),
                              child: Text(
                                sub,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.visible,
                                style: const TextStyle(
                                  fontSize: 17,
                                  color: _hint,
                                  height: 1.34,
                                ),
                              ),
                            ),
                          )
                        else
                          label(sub, color: _hint, size: 17),
                      ],
                    ),
                  ),
                ),
            ],
          )
        : Padding(
            padding: EdgeInsets.symmetric(
              horizontal: k == 'chip'
                  ? 7
                  : k == 'color'
                  ? 12
                  : 20,
            ),
            child: Row(
              children: [
                if (icon != null) ...[
                  AstraNavGlyph(icon, size: 22, color: color,selected:selected),
                  SizedBox(width:seq==212?5:seq==239||seq==240?7:15),
                ],
                if (k == 'color') ...[
                  Container(
                    width: 49,
                    height: 44,
                    decoration: BoxDecoration(
                      color: swatch(tone),
                      borderRadius: BorderRadius.circular(9),
                      gradient: val.isEmpty
                          ? null
                          : LinearGradient(colors: [swatch(tone), swatch(val)]),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                if (n.containsKey('pic')) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(k == 'person' ? 24 : 9),
                    child: SizedBox(
                      width: k == 'person' ? 48 : 60,
                      height: 46,
                      child: pict(p, face: k == 'person'),
                    ),
                  ),
                  const SizedBox(width: 15),
                ],
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: k == 'chip'
                        ? CrossAxisAlignment.center
                        : CrossAxisAlignment.start,
                    children: [
                      label(seq==212 && t.endsWith('10 秒')?'10 秒':t, color: color, size: size, bold: hot),
                      if (seq==131 && sub==_sampleText)
                        _sampleEmotes(20)
                      else if (sub.isNotEmpty)
                        label(sub, color: hot ? _fg : _hint, size: 17),
                    ],
                  ),
                ),
                if (k == 'color' && selected)
                  const Icon(Icons.check, color: _fg),
                if (val.isNotEmpty && k != 'color') ...[
                  const SizedBox(width: 15),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: _bounds(n).width * .64,
                    ),
                    child: label(
                      val,
                      color: hot
                          ? _fg
                          : ['开', '✓', '已选'].contains(val)
                          ? const Color(0xff98edcf)
                          : _active,
                      size: k == 'item' ? size : 18,
                    ),
                  ),
                ],
              ],
            ),
          );
    if (n['lockedTier']==true) {
      return Semantics(button:true,enabled:false,excludeSemantics:true,label:t+' '+val,
          child:Container(decoration:BoxDecoration(color:base,borderRadius:BorderRadius.circular(13)),child:body));
    }
    void activateIndex() {
      focus.requestFocus();
      select(n['index']);
      invokeCurrent();
    }

    return Semantics(
      button: true,
      selected: selected,
      focused: hot,
      label: sub.isEmpty ? t : t + ' ' + sub,
      onTap: activateIndex,
      child: GestureDetector(
        key: ValueKey('tv-' + n['index'].toString()),
        onTap: activateIndex,
        onLongPress: n['action'].toString().startsWith('playlist:')
            ? () { select(n['index']); _feedMenu(n['action'] as String); }
            : orderable
            ? () {
                select(n['index']);
                if (sortable && (seq != 81 || index >= 4))
                  setState(() => moving = index);
              }
            : null,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: base,
            borderRadius: BorderRadius.circular(13),
          ),
          foregroundDecoration: hot
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    width: 3,
                    color: moving != null ? const Color(0xffffda78) : _fg,
                  ),
                )
              : null,
          child: body,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) back();
      },
      child: Focus(
        focusNode: focus,
        autofocus: true,
        onKeyEvent: handle,
        child: ColoredBox(
          color: const Color(0xff0d1017),
          child: SizedBox.expand(
            child: FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: 1280,
                height: 720,
                child: Stack(
                  children: [
                    for (final n in nodes)
                      Positioned.fromRect(
                        rect: _bounds(n),
                        child: render(n, n['index'] == index),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Draw the two bands independently so the picture stays clear in the middle
// even on a software-rendered desktop surface.
class _TvScrim extends CustomPainter {
  const _TvScrim();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..isAntiAlias = false;
    final rows = size.height.ceil();
    for (int row = 0; row < rows; row++) {
      final t = row / rows;
      if (t > .26 && t < .50) continue;
      final opacity = t <= .26
          ? 170 * (1 - t / .26)
          : 235 * ((t - .50) / .4).clamp(0, 1);
      paint.color = Color.fromARGB(opacity.round(), 3, 6, 16);
      canvas.drawRect(Rect.fromLTWH(0, row.toDouble(), size.width, 1), paint);
    }
  }

  @override
  bool shouldRepaint(_TvScrim old) => false;
}

class _PreviewCode extends CustomPainter {
  const _PreviewCode(this.rows);
  final List<String> rows;
  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / (rows.length + 8);
    final brush = Paint()
      ..color = Colors.white
      ..isAntiAlias = false;
    canvas.drawRect(Offset.zero & size, brush);
    brush.color = Colors.black;
    for (final (y, row) in rows.indexed) {
      for (int x = 0; x < row.length; x++) {
        if (row[x] == '1')
          canvas.drawRect(
            Rect.fromLTWH((x + 4) * unit, (y + 4) * unit, unit, unit),
            brush,
          );
      }
    }
  }

  @override
  bool shouldRepaint(_PreviewCode old) => old.rows != rows;
}

/// Optional in-memory navigation for previews. No system, account or media
/// side effects. Back restores the last focused control of each scene.
class TelevisionWalkthrough extends StatefulWidget {
  const TelevisionWalkthrough({
    super.key,
    required this.target,
    required this.profile,
    this.stage = 'main',
    this.image,
    this.avatar,
    this.reaction,
    this.onExit,
    this.onEvent,
  });
  final String target, profile, stage;
  final ImageProvider Function(int)? image, avatar;
  final ImageProvider? Function(String)? reaction;
  final VoidCallback? onExit;
  final ValueChanged<String>? onEvent;
  @override
  State<TelevisionWalkthrough> createState() => _TelevisionWalkthroughState();
}

class _TelevisionWalkthroughState extends State<TelevisionWalkthrough> {
  late String page = widget.target + '@' + widget.stage;
  final trail = <(String, int?)>[];
  int? index, room;
  int rewindSecond = 60;
  int samplePart=1,sampleSecond=197;
  String? appointmentValue, appointmentDraft;
  bool appointmentEnabled=true;
  void back() {
    if (page == 'tv.route.LivePlay@main' || page == 'ui.tv.controls@main') {
      setState(() {
        page = 'tv.route.LivePlay@clean';
        index = null;
      });
      return;
    }
    if (trail.isEmpty) {
      if (widget.onExit != null) {
        widget.onExit!();
        return;
      }
      if (page != 'ui.tv.exit@main') openPage('ui.tv.exit@main');
      return;
    }
    setState(() {
      final previous = trail.removeLast();
      page = previous.$1;
      index = previous.$2;
    });
    widget.onEvent?.call(page);
  }

  void openPage(String next) {
    if (next == page || next.isEmpty) return;
    setState(() {
      trail.add((page, index));
      index = null;
      page = next;
    });
    widget.onEvent?.call(page);
  }

  Future<void> _previewGroupRotation() async {
    final before=page;
    final result=await showRoomRotationOptions(context,count:2);
    if(!mounted || before!=page || result==null) return;
    widget.onEvent?.call('关联房间轮播 · '+result.seconds.toString()+' 秒');
    openPage('tv.route.LivePlay@main');
  }

  void action(String name) {
    if(name=='关联房间轮播') { _previewGroupRotation();return; }
    if (name == 'ui.tv.iptv') {
      openPage('ui.tv.iptv@main');
      return;
    }
    if (name.startsWith('room:')) {
      room = int.tryParse(name.split(':').last);
      rewindSecond=60;
    }
    if (name == '显示控制栏') {
      setState(() {
        page = 'tv.route.LivePlay@main';
        index = null;
      });
      return;
    }
    final num = _atlas['pages'][page]['num'];
    if ((num==158 || num==160) && (name=='每天'||name=='倒计时')) {
      final before=appointmentValue;
      final edit=num==160;
      appointmentDraft=edit && before!=null && (name=='每天')==before.contains(':')
          ? before:name=='每天'?'08:00':'30';
    }
    if((num==159 || num==161) && name=='保存') {
      openPage('ui.tv.appointment-actions@main');
      return;
    }
    if(num==162 && (name=='暂停任务' || name=='启用任务')) {
      setState(()=>appointmentEnabled=!appointmentEnabled);
      return;
    }
    if(num==163 && name=='取消定时') {
      appointmentEnabled=true;
      appointmentDraft=null;
      appointmentValue=null;
      openPage('ui.tv.automation@main');
      return;
    }
    final String stem = name.split(':').first;
    final routes = _atlas['routes'] as _Map;
    final String? route = routes[num.toString() + '|' + stem] ?? routes[stem];
    if (route != null && route.isNotEmpty) {
      if (route=='ui.tv.video-player@main') {
        samplePart=num==200?3:1;
        sampleSecond=num==200 && name=='播放'?0:197;
      }
      openPage(route);
      return;
    }
    if (name == '退出全屏') {
      back();
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(name + ' · 仅在本次预览中操作'),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => TelevisionHub(
    key: ValueKey(page),
    target: page.split('@').first,
    stage: page.split('@').last,
    profile: widget.profile,
    restore: index,
    room: room,
    rewindSecond: rewindSecond,
    samplePart:samplePart,sampleSecond:sampleSecond,
    appointmentValue: page=='ui.tv.appointment-time@main' || page=='ui.tv.edit-time@main'
        ? appointmentDraft??appointmentValue : appointmentValue,
    appointmentEnabled: appointmentEnabled,
    onChanged: (key,value) {
      if(key=='确认定时打开' && value is String) {
        if(page=='ui.tv.appointment-time@main') appointmentEnabled=true;
        appointmentValue=value;
        appointmentDraft=null;
      }
      if (key=='定位回看' && value is int) rewindSecond=value;
      if (key=='视频分集' && value is int) samplePart=value;
      if (page=='ui.tv.video-player@main' && value is int &&
          const {'上一集','下一集','后退 10 秒','快进 10 秒'}.contains(key)) sampleSecond=value;
    },
    onFocus: (v) => index = v,
    image: widget.image,
    avatar: widget.avatar,
    reaction: widget.reaction,
    onOpen: action,
    onBack: back,
  );
}

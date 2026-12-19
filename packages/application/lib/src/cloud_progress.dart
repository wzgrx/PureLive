import 'dart:async';

import 'package:astra_contracts/astra_contracts.dart';

/// Consent is a local preference per account and media type. Reading cloud
/// history never grants permission to publish a playback position.
final class CloudHistoryChoice {
  CloudHistoryChoice._(this._api,this._revision,this._store,this.music,this.owner,this._before);

  final OnDemandSource _api;
  final int _revision;
  final Library _store;
  final bool music;
  final String owner;
  final Object? _before;

  static String _key(bool music)=>music?'media.sendSong.v1':'media.sendPosition.v1';
  static final _uid=RegExp(r'^[1-9]\d{0,19}$');
  static Map<String,int> _choices(Object? raw) {
    if (raw==null) return {};
    if (raw is! Json || raw.length>256) throw const Failure(Problem.malformed,'同步设置读取失败');
    final result=<String,int>{};
    for (final pair in raw.entries) {
      final stamp=pair.value;
      if (!_uid.hasMatch(pair.key) || stamp is! int || stamp<=0) {
        throw const Failure(Problem.malformed,'同步设置读取失败');
      }
      result[pair.key]=stamp;
    }
    return result;
  }

  static Future<CloudHistoryChoice> open(OnDemandSource api,Library store,{required bool music}) async {
    final revision=api.viewerGeneration;
    final owner=api is MusicFolderIdentity?await (api as MusicFolderIdentity).musicOwner():null;
    if (revision!=api.viewerGeneration) throw const Failure(Problem.cancelled,'账号已切换，请重新打开');
    if (owner==null || !_uid.hasMatch(owner)) throw const Failure(Problem.login,'请先登录哔哩哔哩账号');
    final raw=store.preference(_key(music));
    _choices(raw);
    return CloudHistoryChoice._(api,revision,store,music,owner,raw);
  }

  bool get enabled=>_choices(_before).containsKey(owner);
  bool get current=>_api.viewerGeneration==_revision;

  void setEnabled(bool value) {
    if (!current) throw const Failure(Problem.cancelled,'账号已切换，请重新打开');
    if (enabled==value) return;
    final key=_key(music),next=_choices(_before);
    if (value) {
      if (next.length>=256) throw const Failure(Problem.unavailable,'同步设置保存失败');
      next[owner]=DateTime.now().microsecondsSinceEpoch;
    } else {
      next.remove(owner);
    }
    if (!replacePreferenceGroup(_store,{key:_before},{key:next})) {
      throw const Failure(Problem.cancelled,'同步设置已更改，请重新打开');
    }
  }
}

/// A visit owns one reporter, even across quality changes and decoder retries.
/// Disabling and re-enabling creates a new grant only for a subsequent visit.
final class CloudPlayback {
  CloudPlayback._(this._store,this._target,this._music,this._grants);
  final Library _store;
  final CloudProgressTarget _target;
  final bool _music;
  final Map<String,int> _grants;
  final _elapsed=Stopwatch()..start();
  int _sent=-1,_lastAttempt=0;
  bool _writing=false,_inactive=false;
  int? _pending;

  static CloudPlayback? begin(Library store,CloudProgressTarget? target,{required bool music}) {
    if (target==null) return null;
    try {
      final selected=CloudHistoryChoice._choices(store.preference(CloudHistoryChoice._key(music)));
      return selected.isEmpty?null:CloudPlayback._(store,target,music,selected);
    } catch (_) {
      return null;
    }
  }

  bool matches(CloudProgressTarget? next)=>next!=null &&
      identical(next.channel,_target.channel) && identical(next.binding,_target.binding) &&
      next.viewer==_target.viewer && next.aid==_target.aid &&
      next.cid==_target.cid && next.episode==_target.episode;

  bool _allowed(String owner) {
    if (_inactive || !_grants.containsKey(owner)) return false;
    final raw=_store.preference(CloudHistoryChoice._key(_music));
    final keep=CloudHistoryChoice._choices(raw)[owner]==_grants[owner];
    if (!keep) _inactive=true;
    return keep;
  }

  void sample(int milliseconds,{bool flush=false}) {
    if (_inactive || milliseconds<0 || milliseconds>604800000) return;
    final now=_elapsed.elapsedMilliseconds;
    if (_music) {
      if (_sent>=0 || milliseconds<=0) return;
    } else if (!flush && now-_lastAttempt<15000) {
      return;
    }
    final seconds=_music?0:milliseconds~/1000;
    // A pause, seek or exit replaces an earlier queued checkpoint. If the
    // viewer returned to the in-flight position, discard the obsolete one.
    if (_writing) {
      if (flush && !_music) {
        _pending=seconds>0 && seconds!=_sent?seconds:null;
        _lastAttempt=now;
      }
      return;
    }
    if (_sent==seconds || !_music && seconds<1) return;
    _lastAttempt=now;
    unawaited(_write(seconds));
  }

  Future<void> _write(int seconds) async {
    _writing=true;
    _sent=seconds;
    try {
      await _target.channel.submitPosition(_target,seconds,_allowed);
    } catch (_) {
      // Never retry an uncertain write, or let a failed report stop playback.
      _inactive=true;
    } finally {
      _writing=false;
      final last=_pending;
      _pending=null;
      if (!_inactive && last!=null && last!=_sent) unawaited(_write(last));
    }
  }
}

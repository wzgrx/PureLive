enum ReplayInput { picture,slider,remote }

/// Position preview shared by touch, mouse and remote input. Only take()
/// supplies a destination to the decoder. Cancelling has no media side effects.
final class ReplayScrub {
  ReplayInput? input;
  int _start=0,_end=0,_limit=0,_direction=0,_steps=0;
  int get direction=>_direction;
  int? get target=>input==null?null:_end;
  int get offset=>_end-_start;
  int get stride=>const [10,20,30,60][((_steps-1)~/4).clamp(0,3)];

  void begin(ReplayInput mode,int current,int duration) {
    clear();
    if (duration<=0) return;
    input=mode;
    _limit=duration;
    _start=_end=current.clamp(0,duration);
  }

  void moveTo(int value) {
    if (input!=null) _end=value.clamp(0,_limit);
  }

  void picture(double displacement,double width) {
    if (input!=ReplayInput.picture || !displacement.isFinite || !width.isFinite || width<=0) return;
    final fraction=(displacement/width).clamp(-1.0,1.0);
    moveTo(_start+(fraction*_limit.clamp(0,120000)).round());
  }

  void step(int sign) {
    if (input!=ReplayInput.remote || sign.abs()!=1) return;
    if (_direction!=sign) {
      _direction=sign;
      _steps=0;
    }
    _steps++;
    moveTo(_end+sign*stride*1000);
  }

  int? take() {
    final result=_end==_start?null:target;
    clear();
    return result;
  }

  void clear() {
    input=null;
    _direction=0;
    _steps=0;
    _start=_end=_limit=0;
  }
}

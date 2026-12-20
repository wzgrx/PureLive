part of '../astra_presentation.dart';

/// Opt-in, developer-only measurements. The 120 Hz reference and field names
/// keep archived traces comparable. No timings are written to the app journal.
abstract final class FrameDiagnostics {
  static const enabled=bool.fromEnvironment('PL_FRAME_LOG');
  static const _budgetUs=8334;
  static const _intervalUs=2000000;
  static bool _installed=false;
  static final _build=<int>[],_raster=<int>[];
  static int _slow=0,_start=0;

  static void install() {
    if (!enabled || _installed) return;
    WidgetsBinding.instance.addTimingsCallback(_accept);
    _installed=true;
  }

  static String _ms(int us)=>(us/1000).toStringAsFixed(1);

  static void _accept(List<ui.FrameTiming> batch) {
    for (final frame in batch) {
      final vsync=frame.timestampInMicroseconds(ui.FramePhase.vsyncStart);
      final build=frame.buildDuration.inMicroseconds;
      final raster=frame.rasterDuration.inMicroseconds;
      final total=frame.totalSpan.inMicroseconds;
      if (_build.isEmpty) _start=vsync;
      _build.add(build);
      _raster.add(raster);
      if (total>_budgetUs) {
        _slow++;
        debugPrint('frame-jank build='+_ms(build)+' raster='+_ms(raster)+
            ' total='+_ms(total)+' vsync='+vsync.toString());
      }
      final finish=frame.timestampInMicroseconds(ui.FramePhase.rasterFinish);
      // Bound the sample even if an embedder returns a discontinuous clock.
      if (finish-_start<_intervalUs && finish>=_start && _build.length<1024) continue;
      _build.sort();
      _raster.sort();
      final p90=_build.length*9~/10;
      debugPrint('frame-stats frames='+_build.length.toString()+' janky='+_slow.toString()+
          ' build_p90='+_ms(_build[p90])+' raster_p90='+_ms(_raster[p90])+
          ' build_max='+_ms(_build.last)+' raster_max='+_ms(_raster.last)+
          ' vsync_start='+_start.toString()+' vsync_end='+vsync.toString());
      _slow=0;
      _build.clear();
      _raster.clear();
    }
  }
}

/// One anonymous counter set per canvas. Numeric measurements only, never a
/// reference to a message, picture, account or room. No timer or extra paints.
final class _FlightTrace {
  static int _next=0;
  final int _surface=++_next;
  int? _start;
  int _last=0,_ticks=0,_paints=0,_queued=0,_work=0,_stall=0,_age=0;
  int _fixed=0,_visible=0,_skipped=0,_corrected=0,_late=0;
  double _gap=double.infinity;

  void tick(int elapsedUs,int queued,int fps) {
    final vsync=WidgetsBinding.instance.currentSystemFrameTimeStamp.inMicroseconds;
    if (_start!=null && (vsync<_last || vsync-_start!>=FrameDiagnostics._intervalUs)) flush();
    _start??=vsync;
    _last=vsync;
    _ticks++;
    _stall=math.max(_stall,elapsedUs);
    _queued=math.max(_queued,queued);
    if (elapsedUs*fps>1500000) _late++;
  }

  // Use the same padded edges and the same canvas pass as the renderer.
  // Pointer hit testing also computes positions and must not count as paint.
  void spacing(double leading,double raw,double previous) {
    if (!previous.isFinite) return;
    _gap=math.min(_gap,leading-previous);
    if (leading-raw>.01) _corrected++;
  }

  void flush() {
    final start=_start;
    if (start==null) return;
    debugPrint('flight-stats surface='+_surface.toString()+
        ' vsync_start='+start.toString()+' vsync_end='+_last.toString()+
        ' ticks='+_ticks.toString()+' paints='+_paints.toString()+
        ' delayed='+_late.toString()+' step_max='+FrameDiagnostics._ms(_stall)+
        ' layout_max='+FrameDiagnostics._ms(_work)+' wait_max='+FrameDiagnostics._ms(_age)+
        ' pending_max='+_queued.toString()+' expired_pre_layout='+_skipped.toString()+
        ' rolling_max='+_visible.toString()+' fixed_max='+_fixed.toString()+
        ' corrected='+_corrected.toString()+' min_gap='+(_gap.isFinite?_gap.toStringAsFixed(2):'na'));
    _start=null;
    _ticks=_paints=_queued=_work=_stall=_age=0;
    _fixed=_visible=_skipped=_corrected=_late=0;
    _gap=double.infinity;
  }
}

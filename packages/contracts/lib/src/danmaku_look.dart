part of '../astra_contracts.dart';

/// Preserve the portable field names used by the saved look, while applying
/// speed and font size through the same keys the current player reads.
final class DanmakuLook {
  DanmakuLook._(this._items);
  static const saved='savedDanmakuTemplate';
  static const _fields={
    'area':'danmakuArea','top':'danmakuTopArea','bottom':'danmakuBottomArea',
    'speed':'danmakuSpeed','fontSize':'danmakuFontSize','fontWeight':'danmakuFontWeight',
    'fontBorder':'danmakuFontBorder','opacity':'danmakuOpacity','stroke':'enableDanmakuStroke',
    'noEmojiMode':'noEmojiMode','fps':'danmakuFps','autoFps':'danmakuAutoFps',
  };
  static const _styles={
    '精简':(.2,118,16,1.5,.92),'舒适':(.35,105,17,1.5,.9),
    '密集':(.55,138,15,1.2,.88),
  };
  static const presets={..._styles,'恢复默认':(1.0,120,16,1.5,1.0)};
  static const tvPresets={..._styles,'恢复默认':(1.0,_tvSpeedDefault,_tvFontDefault,1.5,1.0)};
  final Map<String,Object> _items;

  static const _television={'danmakuFontSize':'tvFont','danmakuSpeed':'tvSpeed'};

  static double readMetric(Library store,String key,{bool tv=false}) {
    final rule=preferenceRules[key]!;
    // Earlier TV versions wrote decimal strings, while a restored backup
    // supplies numbers. Only inherit an explicitly stored common setting.
    final overrideKey=tv?_television[key]:null;
    final overrideRule=_tvDanmakuRules[overrideKey];
    final value=(overrideKey==null?null:overrideRule?.read(store.preference(overrideKey)))??
        rule.read(store.preference(rule.client??key))??overrideRule?.fallback??rule.fallback;
    return (value as num).toDouble();
  }

  static DanmakuLook capture(Library store,{bool tv=false}) {
    final items=<String,Object>{};
    for(final entry in _fields.entries) {
      final rule=preferenceRules[entry.value]!;
      items[entry.key]=_television.containsKey(entry.value)
          ?readMetric(store,entry.value,tv:tv)
          :rule.normalize(store.preference(rule.client??entry.value));
    }
    return DanmakuLook._(items);
  }

  void save(Library store) => store.setPreference(saved,jsonEncode({'version':2,..._items}));

  DanmakuLook preset(String label,{bool tv=false}) {
    final (area,speed,size,border,opacity)=(tv?tvPresets:presets)[label]!;
    return DanmakuLook._({
      ..._items,'area':area,'speed':speed.toDouble(),'fontSize':size.toDouble(),
      'fontWeight':500,'fontBorder':border,'opacity':opacity,
      'top':0.0,'bottom':0.0,'stroke':true,'autoFps':true,
    });
  }

  DanmakuLook? restore(Object? raw) {
    if (raw is! String || raw.isEmpty || raw.length>8192) return null;
    try {
      final values=jsonDecode(raw);
      if (values is! Json || values.containsKey('version') && !const [1,2].contains(values['version'])) return null;
      final next=Map<String,Object>.of(_items);
      for(final entry in _fields.entries) {
        if (!values.containsKey(entry.key) &&
            const {'fontWeight','stroke','noEmojiMode','autoFps','fps'}.contains(entry.key)) continue;
        final value=values[entry.key];
        final rule=preferenceRules[entry.value]!;
        if (rule.kind==PreferenceKind.flag) {
          if (value is! bool) return null;
        } else if (value is! num || !value.isFinite || value<rule.low! || value>rule.high! ||
            rule.kind==PreferenceKind.integer && value!=value.roundToDouble()) {
          return null;
        }
        next[entry.key]=rule.normalize(value);
      }
      return DanmakuLook._(next);
    } on FormatException {
      return null;
    }
  }

  void apply(Library store,{bool tv=false}) {
    final patch=<String,Object>{};
    for(final entry in _fields.entries) {
      final overrideKey=tv?_television[entry.value]:null;
      if (overrideKey!=null) {
        patch[overrideKey]=_items[entry.key]!;
      } else {
        patch[preferenceRules[entry.value]!.client??entry.value]=_items[entry.key]!;
      }
    }
    if (store is PreferenceBatch) {
      (store as PreferenceBatch).setPreferences(patch);
    } else {
      patch.forEach(store.setPreference);
    }
  }
}

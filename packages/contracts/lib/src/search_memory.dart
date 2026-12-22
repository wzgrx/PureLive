part of '../astra_contracts.dart';

final class SearchMemory {
  SearchMemory(this.store);
  final Library store;
  static const recentKey='search.history',scopeKey='search.allExcluded';
  static List<String> clean(Object? raw,{required bool scope}) {
    if(raw is! List) return [];
    final found=<String>{};
    return [
      for(final item in raw.whereType<String>().take(512).map((s)=>s.trim()))
        if(item.isNotEmpty && item.length<=200 &&
            (scope?RegExp(r'^[a-zA-Z0-9_-]{1,40}$').hasMatch(item):
                !SharedText.searchAddress(item) &&
                !RegExp(r'[\x00-\x1f\x7f]|www\.|https?%3a|[?&]\w+=',caseSensitive:false).hasMatch(item)) &&
            found.add(item.toLowerCase()) && found.length<=(scope?100:20))
          scope?item.toLowerCase():item,
    ];
  }
  List<String> get history=>clean(store.preference(recentKey),scope:false);
  Set<String> get excluded=>clean(store.preference(scopeKey),scope:true).toSet();
  void remember(String word) {
    // A stored empty list means the user cleared their history. Ignoring a
    // link must not create that marker and block a later opt-in import.
    final next=clean([word],scope:false);
    if(next.isEmpty) return;
    final raw=store.preference(recentKey);
    final previous=clean(raw,scope:false);
    if(previous.firstOrNull==next.single) return;
    final updated=clean([...next,...previous],scope:false);
    if(!replacePreferenceGroup(store,{recentKey:raw},{recentKey:updated})) {
      throw StateError('Search history changed');
    }
  }

  bool forget([String? word,List<String>? shown]) {
    final raw=store.preference(recentKey);
    final saved=clean(raw,scope:false);
    if(word==null) {
      if(shown!=null && jsonEncode(saved)!=jsonEncode(shown)) return false;
      saved.clear();
    } else if(!saved.remove(word)) {
      return true;
    }
    return replacePreferenceGroup(store,{recentKey:raw},{recentKey:saved});
  }

  bool omit(Set<String> ids,{Set<String>? expected}) {
    final raw=store.preference(scopeKey);
    final current=clean(raw,scope:true).toSet();
    if(expected!=null && (current.length!=expected.length || !current.containsAll(expected))) {
      return false;
    }
    return replacePreferenceGroup(store,{scopeKey:raw},{scopeKey:ids.toList()..sort()});
  }
}

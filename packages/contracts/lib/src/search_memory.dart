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
  void remember(String word)=>store.setPreference(recentKey,clean([word,...history],scope:false));
  void forget([String? word])=>store.setPreference(recentKey,
      word==null?const <String>[]:history.where((v)=>v!=word).toList());
  void omit(Set<String> ids)=>store.setPreference(scopeKey,ids.toList()..sort());
}

part of '../astra_contracts.dart';

abstract interface class TagLibrary {
  void assignTags(Set<String> ids,{required Set<String> add,required Set<String> remove,
      required Map<String,String> created,Iterable<Room> follow=const []});
  /// Persist the directory and all dependent settings in the same transaction
  /// as the room assignments. A missing next name deletes one label only.
  void commitTag({required String? previous,required String? next,
      required Json settings,Set<String> add=const {},Set<String> remove=const {}});
}

final class TagDirectory {
  static const key='room.tags.v1';
  static Map<String,String> read(Object? stored) {
    final result=<String,String>{};
    if(stored is List) {
      for(final entry in stored.whereType<Json>().take(10000)) {
        final name=entry['name'],description=entry['description'];
        if(name is! String || name.trim().isEmpty || name.length>80 || name.contains('\u0000')) continue;
        result.putIfAbsent(name.trim(),()=>description is String && description.length<=500?description:'');
      }
    }
    return result;
  }

  static List<Json> encode(Map<String,String> entries)=>[
    for(final row in entries.entries) {'name':row.key,'description':row.value},
  ];
}

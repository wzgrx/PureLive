part of 'astra_providers.dart';

/// Accept a single published subject, never videos in a recommendation
/// list or arbitrary links elsewhere in the document. The browser sends
/// only a projection of these fields. The HTTP path reads the same fields
/// from the original structured data without evaluating page code.
abstract class _ShareSubjects {
  _ShareSubjects(this.source);
  final Uri source;
  bool _invalid=false;

  void url(Object? raw,{required bool author,bool canonical=false});

  bool inspect(htmlDom.Document document) {
    final head=document.head;
    if (head==null) return false;
    for (final element in head.querySelectorAll('link[rel],meta[property],meta[name]')) {
      final attrs=element.attributes;
      final link=element.localName=='link';
      final rel=(attrs['rel']??'').trim().toLowerCase().split(RegExp(r'\s+'));
      final author=link && rel.contains('author');
      final canonical=link && rel.contains('canonical');
      final label=(attrs['property']??attrs['name']??'').trim().toLowerCase();
      final raw=link?(author || canonical?attrs['href']:null):
          const {'og:url','twitter:url'}.contains(label)?attrs['content']:null;
      url(raw,author:author,canonical:canonical);
    }
    var size=0,blocks=0;
    // The body can include recommendation cards. Only a subject tied
    // explicitly to this document qualifies outside its metadata header.
    for (final section in [head,?document.body]) {
      for (final element in section.querySelectorAll('script[type]')) {
        final mime=element.attributes['type']?.split(';').first.trim().toLowerCase();
        if (mime!='application/ld+json') continue;
        final text=element.text;
        size+=text.length;
        if (++blocks>16 || size>131072) return false;
        structured(text,requireSubject:!identical(section,head));
      }
    }
    return !_invalid;
  }

  static bool _type(Json item,String kind) {
    final type=item['@type'];
    bool matches(Object? name)=>name==kind || name=='https://schema.org/'+kind ||
        name=='http://schema.org/'+kind;
    return matches(type) || type is List && type.length<=8 && type.any(matches);
  }

  void _references(Object? value,{required bool author}) {
    if (value is String) {
      url(value,author:author);
    } else if (value is Json) {
      url(value['url'],author:author);
      url(value['@id'],author:author);
    }
  }

  // A graph often describes the main video and its author in separate
  // nodes. Resolve only explicit references within this document. Do not
  // fetch @id URLs or follow references between independent script blocks.
  final _subjects=<String,Json?>{};
  String? _fragment(Object? raw) {
    if (raw is! String || raw.length>8192 || !raw.contains('#') ||
        _badShareEscape.hasMatch(raw) || raw.contains(RegExp(r'[\x00-\x20\x7f\\]'))) return null;
    final ref=Uri.tryParse(raw);
    if (ref==null || ref.fragment.isEmpty || ref.fragment.length>256) return null;
    if (source.resolveUri(ref).removeFragment()!=source) return null;
    return ref.fragment;
  }

  Json? _subject(Object? value) {
    final key=_fragment(value is Json?value['@id']:value);
    if (key==null || !_subjects.containsKey(key)) return null;
    final node=_subjects[key];
    if (node==null) _invalid=true;
    return node;
  }

  void _author(Object? value) {
    _references(value,author:true);
    final linked=_subject(value);
    if (linked!=null && _type(linked,'Person')) _references(linked,author:true);
  }

  void _entity(Json entity) {
    if (!_type(entity,'VideoObject') && !_type(entity,'BroadcastEvent') &&
        !_type(entity,'LiveBlogPosting')) return;
    _references(entity,author:false);
    for (final by in [entity['author'],entity['creator']]) {
      if (by is List) {
        if (by.length>8) { _invalid=true;return; }
        for (final person in by) { _author(person); }
      } else {
        _author(by);
      }
    }
  }

  void _page(Json item) {
    final main=item['mainEntity'];
    if (_type(item,'ProfilePage')) {
      _references(item,author:true);
      if (main is Json && _type(main,'Person')) _references(main,author:true);
      final person=_subject(main);
      if (person!=null && _type(person,'Person')) _references(person,author:true);
    } else if (_type(item,'WebPage')) {
      _references(item,author:false);
      if (main is Json) _entity(main);
      final broadcast=_subject(main);
      if (broadcast!=null) _entity(broadcast);
    }
  }

  bool _thisDocument(Object? raw) {
    final value=raw is Json?raw['@id']??raw['url']:raw;
    if (value is! String || value.isEmpty || value.length>8192 ||
        value.startsWith('#') || _badShareEscape.hasMatch(value)) return false;
    final link=Uri.tryParse(value);
    return link!=null && source.resolveUri(link).removeFragment()==source;
  }

  void structured(String content,{bool requireSubject=false}) {
    if (content.length>65536) { _invalid=true;return; }
    final Object? root;
    try {
      root=jsonDecode(content);
    } on FormatException {
      return;
    }
    if (root is List) {
      // A collection is not itself the page subject. Even in the head,
      // require a page URL on each candidate, as for body recommendations.
      if (root.length>64) { _invalid=true;return; }
      for (final item in root.whereType<Json>()) {
        _structuredItem(item,requireSubject:true);
      }
    } else if (root is Json) {
      _structuredItem(root,requireSubject:requireSubject);
    }
  }

  void _structuredItem(Json root,{required bool requireSubject}) {
    final schema=root['@context'];
    if (schema is! String || !RegExp(r'^https?://schema\.org/?$').hasMatch(schema)) return;
    _subjects.clear();
    final graph=root['@graph'];
    if (graph is List) {
      if (graph.length>64) { _invalid=true;return; }
      for (final item in graph.whereType<Json>()) {
        final key=_fragment(item['@id']);
        // Duplicate targets are ambiguous only if the page uses them.
        if (key!=null) _subjects[key]=_subjects.containsKey(key)?null:item;
      }
    }
    if (requireSubject) {
      // Never promote an unrelated broadcast card merely because it is
      // the only card visible in a recommendation list. A standalone
      // Person must also be the stated subject of this exact document.
      void subject(Json item) {
        final page=_type(item,'WebPage') || _type(item,'ProfilePage');
        if (page && (_thisDocument(item['url']) || _thisDocument(item['@id']))) _page(item);
        if (!_thisDocument(item['mainEntityOfPage'])) return;
        if (_type(item,'Person')) _references(item,author:true);
        _entity(item);
      }
      subject(root);
      if (graph is List) {
        for (final item in graph.whereType<Json>()) { subject(item); }
      }
      return;
    }
    _page(root);
    _entity(root);
    // A typed root already identifies the subject. Other graph entries
    // can describe related videos or their own owner pages.
    if (graph is! List || _type(root,'WebPage') || _type(root,'ProfilePage') ||
        _type(root,'VideoObject') || _type(root,'BroadcastEvent') || _type(root,'LiveBlogPosting')) return;
    final pages=graph.whereType<Json>().where((item)=>
        _type(item,'WebPage') || _type(item,'ProfilePage')).toList();
    if (pages.length<=1) {
      if (pages.isNotEmpty) _page(pages.single);
      return;
    }
    // With multiple page nodes, only a unique reference to this page
    // can select the subject. Do not pick the first recommended profile.
    final here=pages.where((item)=>_fragment(item['@id'])!=null ||
        item['url']==source.toString() || item['@id']==source.toString()).singleOrNull;
    if (here!=null) _page(here);
  }

}

final class _KilaDeclarations extends _ShareSubjects {
  _KilaDeclarations(super.source);
  final ids=<String>{},authors=<String>{};
  int _count=0;

  @override
  void url(Object? raw,{required bool author,bool canonical=false}) {
    if (raw is! String || raw.trim().isEmpty) return;
    if (++_count>128 || raw.length>8192) {
      _invalid=true;
      return;
    }
    final value=raw.trim();
    if (_badShareEscape.hasMatch(value) || value.contains(RegExp(r'[\x00-\x20\x7f\\]'))) return;
    final ref=Uri.tryParse(value);
    if (ref==null) return;
    final target=source.resolveUri(ref);
    if (!KilaLink.validRouteSpelling(target,value)) return;
    final id=KilaLink.parse(target)?.code;
    if (id==null) return;
    if (author && Kilakila._numberId.hasMatch(id)) authors.add(id);
    if (!author || canonical) ids.add(id);
  }

  ({Uri page,String? owner})? result() {
    if (_invalid || ids.length>1 || authors.length>1) return null;
    final canonical=ids.singleOrNull,owner=authors.singleOrNull;
    if (canonical!=null && Kilakila._numberId.hasMatch(canonical) &&
        owner!=null && owner!=canonical) return null;
    final code=canonical??owner;
    final page=code==null?null:RoomId('kilakila',code).publicPage;
    return page==null?null:(page:page,owner:owner);
  }
}

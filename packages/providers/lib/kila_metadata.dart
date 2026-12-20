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

  // URL is sometimes a singleton array or a JSON-LD node reference.
  // Do not pick the first of several addresses or inspect arbitrary fields.
  static String? _identityUrl(Object? raw) {
    final ref=raw is List?raw.singleOrNull:raw;
    if (ref is String) return ref;
    if (ref is Json && ref.length==1 && ref['@id'] is String) return ref['@id'] as String;
    return null;
  }

  void _references(Object? value,{required bool author}) {
    if (value is String) {
      url(value,author:author);
    } else if (value is Json) {
      final raw=value['url'];
      final address=_identityUrl(raw);
      if (raw!=null && address==null) { _invalid=true; return; }
      url(address,author:author);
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

  void _entity(Json entity,{bool primary=false}) {
    if (!_type(entity,'VideoObject') && !_type(entity,'BroadcastEvent') &&
        !_type(entity,'LiveBlogPosting')) return;
    // A direct page reference cannot overrule an entity that explicitly
    // belongs to a different document.
    final container=entity['mainEntityOfPage'];
    if (container!=null && !_pageClaim(container)) {
      if (primary) _invalid=true;
      return;
    }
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

  bool _pageHere(Json page) {
    // A local node name does not turn an explicitly different page into
    // this document. A full URL always has to agree with this address.
    return _thisDocument(page);
  }

  static bool _referenceOnly(Json node)=>node.entries.every((field)=>
      field.key=='@type' || field.key=='@id' || field.value==null);

  void _page(Json item) {
    final profile=_type(item,'ProfilePage');
    if (!profile && !_type(item,'WebPage')) return;
    final raw=item['mainEntity'];
    // Schema publishers may wrap a single reference in an array. A page
    // with several primary subjects isn't a unique room or author.
    if (raw is List && raw.length>1) { _invalid=true;return; }
    final main=raw is List?raw.singleOrNull:raw;
    final here=_pageHere(item);
    final linked=_subject(main);
    _references(item,author:profile);
    if (profile) {
      if (main is Json && _type(main,'Person')) _references(main,author:true);
      if (linked!=null && _type(linked,'Person')) _references(linked,author:true);
    } else {
      // A typed reference and the expanded node are one subject. An
      // independently defined inline node still needs its own checks.
      if (main is Json && (linked==null || !_referenceOnly(main))) _entity(main,primary:here);
      if (linked!=null) _entity(linked,primary:here);
    }
    if (here && linked==null && (main is String || main is Json && main['@type']==null)) {
      // Some pages give a public room URL directly as mainEntity. This
      // is an identity link only, never a video source or a fetch target.
      _references(main,author:profile);
    }
  }

  bool _pageClaim(Object? declaration) {
    // mainEntityOfPage is the inverse of mainEntity. Require the same
    // single subject on both edges, including JSON-LD array notation.
    final value=declaration is List?declaration.singleOrNull:declaration;
    final direct=_thisDocument(value);
    if (!direct && value is Json && value['url']!=null) return false;
    // Even an absolute URL can name a graph node with a contradictory URL.
    final node=_subject(value);
    if (node==null) return direct;
    if (!_type(node,'WebPage') && !_type(node,'ProfilePage')) return false;
    return _pageHere(node) || direct && node['url']==null;
  }

  bool _thisDocument(Object? raw) {
    if (raw is Json && raw['url']!=null && raw['@id']!=null) {
      final id=raw['@id'];
      if (id is! String || (_fragment(id)==null && !_documentUrl(id))) return false;
    }
    if (raw is Json) {
      return _documentUrl(raw['url']==null?raw['@id']:_identityUrl(raw['url']));
    }
    return _documentUrl(_identityUrl(raw));
  }

  bool _documentUrl(Object? value) {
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
      // A top-level JSON-LD array can declare the page, its video and
      // the author in separate entries. A bare array grants no inherited
      // context. Only schema.org entries share this script's fragment index.
      final nodes=<Json>[];
      for (final item in root.whereType<Json>()) {
        if (item.containsKey('@graph')) {
          _structuredItem(item,requireSubject:true);
        } else if (_schemaContext(item)) {
          nodes.add(item);
        }
      }
      if (nodes.isNotEmpty) {
        _structuredItem({'@context':'https://schema.org','@graph':nodes},requireSubject:true);
      }
    } else if (root is Json) {
      _structuredItem(root,requireSubject:requireSubject);
    }
  }

  static bool _schemaContext(Json item) {
    final context=item['@context'];
    final schema=context is List?context.singleOrNull:context;
    return schema is String && RegExp(r'^https?://schema\.org/?$').hasMatch(schema);
  }

  void _structuredItem(Json root,{required bool requireSubject}) {
    if (!_schemaContext(root)) return;
    _subjects.clear();
    final raw=root['@graph'];
    final entries=raw is List?raw:raw is Json?<Json>[raw]:null;
    if (entries!=null && entries.length>64) { _invalid=true;return; }
    final graph=entries?.whereType<Json>().where((item)=>
        !item.containsKey('@context') || _schemaContext(item)).toList();
    if (graph!=null) {
      for (final item in graph) {
        final key=_fragment(item['@id']);
        // Duplicate targets are ambiguous only if the page uses them.
        if (key!=null) _subjects[key]=_subjects.containsKey(key)?null:item;
      }
    }
    // An explicitly bound entity can stand alone in a graph. Treat such
    // nodes the same in a metadata header and in the body of the page.
    void subject(Json item) {
      final page=_type(item,'WebPage') || _type(item,'ProfilePage');
      if (page && _pageHere(item)) _page(item);
      if (!_pageClaim(item['mainEntityOfPage'])) return;
      if (_type(item,'Person')) _references(item,author:true);
      _entity(item,primary:true);
    }
    if (requireSubject) {
      subject(root);
      if (graph!=null) {
        for (final item in graph) { subject(item); }
      }
      return;
    }
    _page(root);
    _entity(root);
    // A typed root already identifies the subject. Other graph entries
    // can describe related videos or their own owner pages.
    if (graph==null || _type(root,'WebPage') || _type(root,'ProfilePage') ||
        _type(root,'VideoObject') || _type(root,'BroadcastEvent') || _type(root,'LiveBlogPosting')) return;
    final pages=graph.where((item)=>
        _type(item,'WebPage') || _type(item,'ProfilePage')).toList();
    final here=pages.where(_pageHere).toList();
    if (here.length>1) { _invalid=true;return; }
    if (here.isNotEmpty) {
      _page(here.single);
    } else if (pages.length==1 && !graph.any(
        (row)=>_pageClaim(row['mainEntityOfPage']))) {
      // Preserve a standalone head declaration of a canonical landing
      // page when no graph item names the original document explicitly.
      _page(pages.single);
    }
    for (final item in graph) {
      if (!_type(item,'WebPage') && !_type(item,'ProfilePage')) subject(item);
    }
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
    // A profile URL and a show URL can name the same broadcast.
    // Keep both claims so _ownerOf verifies them against the room card.
    if (Kilakila._numberId.hasMatch(id)) {
      authors.add(id);
    } else if (!author || canonical) {
      ids.add(id);
    }
  }

  ({Uri page,String? owner})? result() {
    if (_invalid || ids.length>1 || authors.length>1) return null;
    final canonical=ids.singleOrNull,owner=authors.singleOrNull;
    final code=canonical??owner;
    final page=code==null?null:RoomId('kilakila',code).publicPage;
    return page==null?null:(page:page,owner:owner);
  }
}

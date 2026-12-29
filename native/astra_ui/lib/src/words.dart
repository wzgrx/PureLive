import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';

/// Existing profiles store the self-name. The language shown in the system
/// picker and the tag used by content providers resolve from the same list.
enum ClientLanguage {
  simplified('简体中文','zh',Locale('zh','CN')),
  traditional('繁體中文','zh_Hant',Locale.fromSubtags(languageCode:'zh',scriptCode:'Hant',countryCode:'TW')),
  english('English','en',Locale('en','US')),
  japanese('日本語','ja',Locale('ja','JP')),
  korean('한국어','ko',Locale('ko','KR')),
  spanish('Español','es',Locale('es')),
  french('Français','fr',Locale('fr')),
  german('Deutsch','de',Locale('de')),
  portuguese('Português','pt',Locale('pt','BR')),
  russian('Русский','ru',Locale('ru')),
  italian('Italiano','it',Locale('it')),
  vietnamese('Tiếng Việt','vi',Locale('vi')),
  thai('ไทย','th',Locale('th')),
  indonesian('Bahasa Indonesia','id',Locale('id')),
  turkish('Türkçe','tr',Locale('tr'));

  const ClientLanguage(this.title,this.code,this.locale);
  final String title,code;
  final Locale locale;
  String get requestTag=>this==traditional?'zh-TW':locale.toLanguageTag();

  static ClientLanguage? selected(Object? stored) {
    if (stored is! String) return null;
    final name=stored.trim();
    if (name=='繁体中文') return traditional;
    for (final item in values) {
      if (item.title==name || item.code==name || item.requestTag==name) return item;
    }
    // Restored profiles may hold a platform tag instead of a self-name.
    final parts=name.toLowerCase().replaceAll('_','-').split('-');
    if (parts.first=='zh') {
      if (parts.contains('hans')) return simplified;
      if (parts.contains('hant') || parts.any(const {'hk','tw','mo'}.contains)) return traditional;
      return simplified;
    }
    final language=parts.first=='in'?'id':parts.first;
    return values.where((item)=>item.locale.languageCode==language).firstOrNull;
  }

  static ClientLanguage? match(Locale locale) {
    if (locale.languageCode=='zh') {
      if (locale.scriptCode=='Hans') return simplified;
      return locale.scriptCode=='Hant' || const {'TW','HK','MO'}.contains(locale.countryCode)
          ?traditional:simplified;
    }
    return values.where((item)=>item.locale.languageCode==locale.languageCode).firstOrNull;
  }

  static ClientLanguage resolve(Object? saved,Iterable<Locale> locales) {
    final chosen=selected(saved);
    if (chosen!=null) return chosen;
    for (final locale in locales) {
      final item=match(locale);
      if (item!=null) return item;
    }
    return simplified;
  }
}

final class _WordsDelegate extends LocalizationsDelegate<ClientWords> {
  const _WordsDelegate();
  @override
  bool isSupported(Locale locale)=>ClientLanguage.match(locale)!=null;
  @override
  Future<ClientWords> load(Locale locale) {
    final lang=ClientLanguage.match(locale);
    if (lang==null || lang==ClientLanguage.simplified) {
      return SynchronousFuture(const ClientWords._({}));
    }
    return _read(lang.code);
  }

  Future<ClientWords> _read(String code) async {
    try {
      final raw=await rootBundle.loadString('packages/purelive_astra_ui/assets/languages/'+code+'.json');
      return ClientWords._(Map<String,String>.from(jsonDecode(raw) as Map));
    } catch (_) {
      return const ClientWords._({});
    }
  }

  @override
  bool shouldReload(_WordsDelegate old)=>false;
}

final class ClientWords {
  const ClientWords._(this._labels);
  final Map<String,String> _labels;
  static const LocalizationsDelegate<ClientWords> delegate=_WordsDelegate();

  /// Breadcrumbs contain independent catalogue entries in display order.
  static String path(BuildContext context,String source) => source.split(' › ')
      .map((part)=>of(context,part)).join(' › ');

  static final _slot=RegExp(r'[{]([a-zA-Z][a-zA-Z0-9_]*)[}]');

  // Look up application labels only. Names, chat, titles and paths arrive
  // separately as values. Never interpret their braces as another template.
  static String of(BuildContext context,String source,{String? role,
      Map<String,Object> args=const {}}) {
    final labels=Localizations.of<ClientWords>(context,ClientWords)?._labels;
    final scoped=role==null?null:labels?[role+'/'+source];
    final text=scoped??labels?[source]??source;
    if (args.isEmpty) return text;
    return text.replaceAllMapped(_slot,(match)=>args[match[1]]?.toString()??match[0]!);
  }
}

/// Retains the Chinese label for search and the untranslated design catalogue.
/// Building via Text preserves inherited typography and accessibility settings.
class AstraText extends Text {
  const AstraText(super.data,{super.key,super.style,super.strutStyle,
    super.textAlign,super.textDirection,super.locale,super.softWrap,super.overflow,
    super.textScaler,super.maxLines,super.semanticsLabel,super.textWidthBasis,
    super.textHeightBehavior,super.selectionColor,this.role,this.args=const {}});
  final Map<String,Object> args;
  final String? role;
  @override
  Widget build(BuildContext context) {
    final value=ClientWords.of(context,data!,role:role,args:args);
    if (value==data) return super.build(context);
    return Text(value,style:style,strutStyle:strutStyle,textAlign:textAlign,
      textDirection:textDirection,locale:locale,softWrap:softWrap,overflow:overflow,
      textScaler:textScaler,maxLines:maxLines,
      semanticsLabel:semanticsLabel==data?value:semanticsLabel,
      textWidthBasis:textWidthBasis,textHeightBehavior:textHeightBehavior,
      selectionColor:selectionColor);
  }
}

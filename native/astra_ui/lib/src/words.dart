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
    if (stored=='繁体中文') return traditional;
    for (final item in values) {
      if (item.title==stored || item.code==stored || item.requestTag==stored) return item;
    }
    return null;
  }

  static ClientLanguage? match(Locale locale) {
    if (locale.languageCode=='zh') {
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

  // Call only for application labels, never titles, messages or user input.
  static String of(BuildContext context,String source,{String? role}) {
    final words=Localizations.of<ClientWords>(context,ClientWords);
    if (words==null) return source;
    if (role!=null) {
      final text=words._labels[role+'/'+source];
      if (text!=null) return text;
    }
    return words._labels[source]??source;
  }
}

/// Retains the Chinese label for search and the untranslated design catalogue.
/// Building via Text preserves inherited typography and accessibility settings.
class AstraText extends Text {
  const AstraText(super.data,{super.key,super.style,super.strutStyle,
    super.textAlign,super.textDirection,super.locale,super.softWrap,super.overflow,
    super.textScaler,super.maxLines,super.semanticsLabel,super.textWidthBasis,
    super.textHeightBehavior,super.selectionColor,this.role});
  final String? role;
  @override
  Widget build(BuildContext context) {
    final value=ClientWords.of(context,data!,role:role);
    if (value==data) return super.build(context);
    return Text(value,style:style,strutStyle:strutStyle,textAlign:textAlign,
      textDirection:textDirection,locale:locale,softWrap:softWrap,overflow:overflow,
      textScaler:textScaler,maxLines:maxLines,semanticsLabel:semanticsLabel,
      textWidthBasis:textWidthBasis,textHeightBehavior:textHeightBehavior,
      selectionColor:selectionColor);
  }
}

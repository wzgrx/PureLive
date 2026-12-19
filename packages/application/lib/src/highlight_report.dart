import 'package:astra_contracts/astra_contracts.dart';

enum HighlightTier {
  below50('不足 50 元'), from50('50 至不足 100 元'), from100('100 至不足 500 元'),
  from500('500 至不足 1,000 元'), from1000('1,000 至不足 2,000 元'),
  from2000('2,000 元及以上'), other('其他币种或单位'), missing('无明确金额');
  const HighlightTier(this.title);
  final String title;
}

/// Exact amounts in millionths of the *original* unit. Neither currency
/// conversions nor a viewer's message text take part in this calculation.
final class HighlightPrice {
  const HighlightPrice._(this.unit,this.micros);
  final String unit;
  final BigInt micros;
  static final _base=BigInt.from(1000000);
  static final _prefix=RegExp(r'^([^\d.,\s+\-]{1,12})\s*(\d(?:[\d., ]*\d)?)$');
  static final _suffix=RegExp(r'^(\d(?:[\d., ]*\d)?)\s*([^\d.,\s+\-]{1,12})$');
  static final _grouped=RegExp(r'^\d{1,3}([., ])\d{3}(?:\1\d{3})*$');
  static final _digits=RegExp(r'^\d+$');

  static HighlightPrice? _parse(String value) {
    if (value.isEmpty || value.length>64) return null;
    final text=value.replaceAll(RegExp(r'[\u00a0\u202f]'),' ').trim();
    final before=_prefix.firstMatch(text);
    final after=before==null?_suffix.firstMatch(text):null;
    if (before==null && after==null) return null;
    final unit=before?[1]??after![2]!;
    final digits=before?[2]??after![1]!;
    if (RegExp(r'[\x00-\x1f/:;?<>=]').hasMatch(unit)) return null;
    var integer=digits,fraction='';
    final last=digits.lastIndexOf(RegExp('[.,]'));
    if (last>=0 && digits.length-last-1<=2) {
      integer=digits.substring(0,last);
      fraction=digits.substring(last+1);
      if (integer.contains(digits[last]) || !_digits.hasMatch(fraction)) return null;
    }
    if (!_digits.hasMatch(integer)) {
      if (!_grouped.hasMatch(integer)) return null;
      integer=integer.replaceAll(RegExp(r'[., ]'),'');
    }
    if (integer.length>15) return null;
    final num=BigInt.parse(integer+fraction.padRight(6,'0'));
    if (num<=BigInt.zero) return null;
    // A bare yen sign may indicate either yen or yuan. It stays separate
    // from positively identified CNY prices and never enters the CNY tiers.
    return HighlightPrice._(switch(unit) {
      '元' || 'CNY' || 'RMB' || 'CN¥'=>'CNY',
      'US\$'=>'USD','NT\$'=>'TWD','HK\$'=>'HKD','JP¥'=>'JPY',
      _=>unit,
    },num);
  }

  static HighlightPrice? read(ChatEvent event) {
    if (event.priceLabel.isNotEmpty) return _parse(event.priceLabel);
    final minor=event.paidMinor;
    if (minor!=null && minor>0) return HighlightPrice._('CNY',BigInt.from(minor)*BigInt.from(10000));
    final gift=event.gift;
    final amount=gift?.total;
    if (gift!=null && amount!=null && amount>0 && gift.currency.trim().isNotEmpty) {
      final unit=gift.currency.trim();
      if (unit=='元' || unit=='分') {
        return HighlightPrice._('CNY',BigInt.from(amount)*(unit=='元'?_base:BigInt.from(10000)));
      }
      return HighlightPrice._(unit,BigInt.from(amount)*_base);
    }
    if (event.kind!=ChatKind.highlight || event.amount<=0) return null;
    return HighlightPrice._('CNY',BigInt.from(event.amount)*_base);
  }

  HighlightTier get tier {
    if (unit!='CNY') return HighlightTier.other;
    final whole=micros~/_base;
    if (whole>=BigInt.from(2000)) return HighlightTier.from2000;
    if (whole>=BigInt.from(1000)) return HighlightTier.from1000;
    if (whole>=BigInt.from(500)) return HighlightTier.from500;
    if (whole>=BigInt.from(100)) return HighlightTier.from100;
    if (whole>=BigInt.from(50)) return HighlightTier.from50;
    return HighlightTier.below50;
  }

  String get display {
    final whole=(micros~/_base).toString();
    var tail=(micros%_base).toString().padLeft(6,'0').replaceFirst(RegExp(r'0+$'),'');
    if (tail.length==1) tail+='0';
    final value=whole+(tail.isEmpty?'':'.'+tail);
    return switch(unit) {
      'CNY'=>'¥'+value+' 元',
      '¥' || '￥' || '\$'=>unit+value+'（原符号）',
      _=>value+' '+unit,
    };
  }
}

final class HighlightRow {
  HighlightRow(this.key,this.event,this.current,this.read):price=HighlightPrice.read(event);
  final String key;
  final ChatEvent event;
  final bool current,read;
  final HighlightPrice? price;
  HighlightTier get tier=>price?.tier??HighlightTier.missing;
  String get caption=>price?.display??(event.priceLabel.isNotEmpty?event.priceLabel:'—');
}

final class HighlightAmounts {
  final _totals=<String,BigInt>{};
  void _add(HighlightPrice value) {
    _totals.update(value.unit,(n)=>n+value.micros,ifAbsent:()=>value.micros);
  }
  Iterable<HighlightPrice> get totals sync* {
    final order=_totals.keys.toList()..sort((a,b)=>a==b?0:a=='CNY'?-1:b=='CNY'?1:a.compareTo(b));
    for (final key in order) {
      yield HighlightPrice._(key,_totals[key]!);
    }
  }
  BigInt get _largest=>_totals.values.fold(BigInt.zero,(a,b)=>a>b?a:b);
}

final class HighlightSender {
  HighlightSender(this.name);
  final String name;
  final prices=HighlightAmounts();
  int count=0;
}

/// One bounded snapshot. Each unit gets its own subtotal, including in
/// the sender list. A sender id takes precedence over a mutable nickname.
final class HighlightReport {
  HighlightReport(Iterable<HighlightRow> rows) {
    final senders=<(bool,String),HighlightSender>{};
    for (final row in rows) {
      count++;
      if (row.current) active++;
      if (!row.read) unread++;
      if (row.event.membership) members++;
      final uid=row.event.senderId.trim(),name=row.event.author.trim();
      final sender=uid.isEmpty && name.isEmpty?null:senders.putIfAbsent(
          (uid.isNotEmpty,uid.isNotEmpty?uid:name),()=>HighlightSender(name.isEmpty?'匿名用户':name));
      if (sender!=null) sender.count++;
      final amount=row.price;
      if (amount==null) {
        unpriced++;
      } else {
        prices._add(amount);
        sender?.prices._add(amount);
      }
    }
    senderCount=senders.length;
    final sorted=senders.values.toList()..sort((a,b){
      // Match the earlier ranking: compare the largest single-unit subtotal,
      // then message count and name. Never add unlike currencies together.
      final score=b.prices._largest.compareTo(a.prices._largest);
      if (score!=0) return score;
      final byCount=b.count.compareTo(a.count);
      return byCount==0?a.name.compareTo(b.name):byCount;
    });
    top=List.unmodifiable(sorted.take(5));
  }
  final prices=HighlightAmounts();
  int count=0,active=0,members=0,unread=0,unpriced=0;
  late final int senderCount;
  late final List<HighlightSender> top;
}

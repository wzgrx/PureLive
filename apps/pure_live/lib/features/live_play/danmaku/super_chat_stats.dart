import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:live_core/live_core.dart';
import 'package:pure_live/features/live_play/logic/membership_cards.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/shared/danmaku/gift_words.dart';

/// Category filter for the session super-chat watch history.
enum SuperChatCategoryFilter {
  /// Show all retained messages (paid super chats and membership/guard cards).
  all,

  /// Show only paid super chats (excluding membership/guard cards).
  superChatOnly,

  /// Show only membership/guard/subscription cards.
  membershipOnly,
}

/// Stable price-tier and category bucket identifiers for [SuperChatTierBucket].
abstract final class SuperChatTierIds {
  /// Paid super chats worth `>= 2000` CNY.
  static const String yuan2000 = 'yuan_2000';

  /// Paid super chats worth `1000 .. <2000` CNY.
  static const String yuan1000 = 'yuan_1000';

  /// Paid super chats worth `500 .. <1000` CNY.
  static const String yuan500 = 'yuan_500';

  /// Paid super chats worth `100 .. <500` CNY.
  static const String yuan100 = 'yuan_100';

  /// Paid super chats worth `50 .. <100` CNY.
  static const String yuan50 = 'yuan_50';

  /// Paid super chats worth `< 50` CNY.
  static const String yuanUnder50 = 'yuan_under_50';

  /// Paid super chats priced in non-CNY currencies or platform tokens.
  static const String otherCurrency = 'other_currency';

  /// Membership, guard, and subscription cards.
  static const String membership = 'membership';

  /// Display order for non-empty tier buckets.
  static const List<String> order = [
    yuan2000,
    yuan1000,
    yuan500,
    yuan100,
    yuan50,
    yuanUnder50,
    otherCurrency,
    membership,
  ];
}

/// Aggregated total for one currency or platform unit, never mixing currencies.
@immutable
final class SuperChatCurrencyTotal {
  /// Creates a per-currency total.
  const new({
    required this.key,
    required this.label,
    required this.amount,
    required this.count,
    required this.formatted,
  });

  /// Canonical grouping key (e.g. `unit:cny`, `unit:goldSeed`, `text:$`).
  final String key;

  /// Display currency symbol or unit label (e.g. `¥`, `$`, `NT$`, `치즈`).
  final String label;

  /// Summed numeric amount strictly within this single currency/unit.
  final double amount;

  /// Number of messages contributing to this total.
  final int count;

  /// Formatted display string (e.g. `¥1,280`, `$15.50`, `3,000 치즈`).
  final String formatted;

  @override
  bool operator ==(Object other) =>
      other is SuperChatCurrencyTotal &&
      other.key == key &&
      other.label == label &&
      other.amount == amount &&
      other.count == count &&
      other.formatted == formatted;

  @override
  int get hashCode => Object.hash(key, label, amount, count, formatted);
}

/// Aggregated count (and optional CNY subtotal) for one price tier or category.
@immutable
final class SuperChatTierBucket {
  /// Creates a tier bucket.
  const new({required this.id, required this.count, this.yuanAmount});

  /// Stable tier identifier (one of [SuperChatTierIds]).
  final String id;

  /// Number of messages in this bucket.
  final int count;

  /// Total CNY amount for yuan tiers; null for non-CNY or mixed-currency buckets.
  final double? yuanAmount;

  @override
  bool operator ==(Object other) =>
      other is SuperChatTierBucket && other.id == id && other.count == count && other.yuanAmount == yuanAmount;

  @override
  int get hashCode => Object.hash(id, count, yuanAmount);
}

/// Summary of one top sender in the session watch history.
@immutable
final class SuperChatSenderSummary {
  /// Creates a sender summary.
  const new({required this.userName, required this.count, required this.currencyTotals, required this.rankScore});

  /// Trimmed sender display name.
  final String userName;

  /// Total messages/memberships sent by this viewer in the session.
  final int count;

  /// Per-currency totals contributed by this sender (never mixed).
  final List<SuperChatCurrencyTotal> currencyTotals;

  /// Sort score used only for ranking top senders (never shown as mixed money).
  final double rankScore;

  @override
  bool operator ==(Object other) =>
      other is SuperChatSenderSummary &&
      other.userName == userName &&
      other.count == count &&
      other.rankScore == rankScore &&
      listEquals(other.currencyTotals, currencyTotals);

  @override
  int get hashCode => Object.hash(userName, count, rankScore, Object.hashAll(currencyTotals));
}

/// Complete watch-history statistics for one live-room viewing session.
@immutable
final class SuperChatStats {
  /// Creates a session statistics snapshot.
  const new({
    required this.totalCount,
    required this.activeCount,
    required this.expiredCount,
    required this.superChatCount,
    required this.membershipCount,
    required this.uniqueSenders,
    required this.capped,
    required this.currencyTotals,
    required this.tierBuckets,
    required this.topSenders,
  });

  /// Empty statistics snapshot.
  static const SuperChatStats empty = SuperChatStats(
    totalCount: 0,
    activeCount: 0,
    expiredCount: 0,
    superChatCount: 0,
    membershipCount: 0,
    uniqueSenders: 0,
    capped: false,
    currencyTotals: [],
    tierBuckets: [],
    topSenders: [],
  );

  /// Total deduplicated session cards (active + expired).
  final int totalCount;

  /// Number of cards still active.
  final int activeCount;

  /// Number of expired historical cards.
  final int expiredCount;

  /// Number of paid super chats (excluding membership/guard cards).
  final int superChatCount;

  /// Number of membership/guard/subscription cards.
  final int membershipCount;

  /// Distinct non-empty sender names in the session.
  final int uniqueSenders;

  /// Whether the session history reached [LiveRoomController.superChatHistoryLimit].
  final bool capped;

  /// Totals grouped strictly by currency/unit (never mixed across currencies).
  final List<SuperChatCurrencyTotal> currencyTotals;

  /// Non-empty price-tier and membership buckets in display order.
  final List<SuperChatTierBucket> tierBuckets;

  /// Top 5 senders sorted by highest contribution, then count, then name.
  final List<SuperChatSenderSummary> topSenders;

  /// Whether no messages have been recorded yet.
  bool get isEmpty => totalCount == 0;

  /// Whether the session contains both paid super chats and memberships.
  bool get hasBothCategories => superChatCount > 0 && membershipCount > 0;
}

/// Returns the tier bucket identifier (one of [SuperChatTierIds]) for [card].
String superChatTierId(LiveSuperChatMessage card) {
  if (isMembershipCard(card)) return SuperChatTierIds.membership;
  final yuan = _cnyAmount(card);
  if (yuan == null) return SuperChatTierIds.otherCurrency;
  return switch (yuan) {
    >= 2000 => SuperChatTierIds.yuan2000,
    >= 1000 => SuperChatTierIds.yuan1000,
    >= 500 => SuperChatTierIds.yuan500,
    >= 100 => SuperChatTierIds.yuan100,
    >= 50 => SuperChatTierIds.yuan50,
    _ => SuperChatTierIds.yuanUnder50,
  };
}

/// Formats a CNY amount (such as a tier bucket subtotal) as `¥1,280` or `¥12.50`.
String formatSuperChatYuan(double amount) => '¥${_formatDecimal(amount)}';

/// Filters [items] by [filter] and an optional [tierId] bucket.
List<LiveSuperChatMessage> filterSuperChats(
  List<LiveSuperChatMessage> items,
  SuperChatCategoryFilter filter, {
  String? tierId,
}) {
  if (filter == SuperChatCategoryFilter.all && tierId == null) return items;
  return [
    for (final item in items)
      if (_matchesCategory(item, filter) && (tierId == null || superChatTierId(item) == tierId)) item,
  ];
}

/// Computes session watch-history statistics across [history] and [active],
/// deduplicating shared events via [LiveSuperChatMessage.isSameEventAs].
SuperChatStats computeSuperChatStats(
  List<LiveSuperChatMessage> history,
  List<LiveSuperChatMessage> active, {
  int historyLimit = LiveRoomController.superChatHistoryLimit,
}) {
  final all = <LiveSuperChatMessage>[];
  for (final card in history) {
    if (!all.any(card.isSameEventAs)) all.add(card);
  }
  for (final card in active) {
    if (!all.any(card.isSameEventAs)) all.add(card);
  }
  if (all.isEmpty) return SuperChatStats.empty;

  var activeCount = 0;
  var superChatCount = 0;
  var membershipCount = 0;
  final globalCurrencies = <String, _CurrencyAcc>{};
  final tierCounts = <String, int>{};
  final tierYuan = <String, double>{};
  final senders = <String, _SenderAcc>{};

  for (final card in all) {
    if (active.any(card.isSameEventAs)) activeCount++;
    if (isMembershipCard(card)) {
      membershipCount++;
    } else {
      superChatCount++;
    }
    final parsed = _parseCurrency(card);
    if (parsed != null) {
      globalCurrencies.putIfAbsent(parsed.key, () => _CurrencyAcc(parsed)).add(parsed.amount);
    }
    final tier = superChatTierId(card);
    tierCounts.update(tier, (count) => count + 1, ifAbsent: () => 1);
    final yuan = _cnyAmount(card);
    if (yuan != null && tier != SuperChatTierIds.membership) {
      tierYuan.update(tier, (sum) => sum + yuan, ifAbsent: () => yuan);
    }
    final senderName = card.userName.trim();
    if (senderName.isNotEmpty) {
      final sender = senders.putIfAbsent(senderName, () => _SenderAcc(senderName));
      sender.count++;
      if (parsed != null) {
        sender.currencies.putIfAbsent(parsed.key, () => _CurrencyAcc(parsed)).add(parsed.amount);
      }
    }
  }

  final disambiguateCny = globalCurrencies.containsKey(_cnyKey) && globalCurrencies.containsKey('text:¥');
  final currencyTotals = _finalizeCurrencies(globalCurrencies, disambiguateCny: disambiguateCny);

  final tierBuckets = <SuperChatTierBucket>[
    for (final id in SuperChatTierIds.order)
      if ((tierCounts[id] ?? 0) > 0) SuperChatTierBucket(id: id, count: tierCounts[id]!, yuanAmount: tierYuan[id]),
  ];

  final topSenders = [for (final sender in senders.values) _finalizeSender(sender, disambiguateCny: disambiguateCny)]
    ..sort(_compareSenders);

  return SuperChatStats(
    totalCount: all.length,
    activeCount: activeCount,
    expiredCount: all.length - activeCount,
    superChatCount: superChatCount,
    membershipCount: membershipCount,
    uniqueSenders: senders.length,
    capped: history.length >= historyLimit,
    currencyTotals: List.unmodifiable(currencyTotals),
    tierBuckets: List.unmodifiable(tierBuckets),
    topSenders: List.unmodifiable(topSenders.take(5)),
  );
}

bool _matchesCategory(LiveSuperChatMessage item, SuperChatCategoryFilter filter) => switch (filter) {
  SuperChatCategoryFilter.all => true,
  SuperChatCategoryFilter.superChatOnly => !isMembershipCard(item),
  SuperChatCategoryFilter.membershipOnly => isMembershipCard(item),
};

const String _cnyKey = 'unit:cny';

double? _cnyAmount(LiveSuperChatMessage card) {
  if (card.priceText.trim().isNotEmpty) return null;
  if (card.price <= 0) return null;
  return switch (card.unit) {
    LiveGiftUnit.yuan => card.price.toDouble(),
    LiveGiftUnit.fen => card.price / 100.0,
    _ => null,
  };
}

final RegExp _amountPattern = RegExp(r"\d(?:[\d.,'\u00a0\u202f]|\s(?=\d))*");
final RegExp _decimalTail = RegExp(r'([.,])(\d{1,2})$');
final RegExp _asciiCurrencyCode = RegExp(r'^[A-Za-z]{2,5}$');

final class _ParsedPrice {
  const new({
    required this.key,
    required this.label,
    required this.amount,
    required this.isPrefix,
    required this.spaceSeparated,
    this.unit,
  });

  final String key;
  final String label;
  final double amount;
  final bool isPrefix;
  final bool spaceSeparated;
  final LiveGiftUnit? unit;
}

_ParsedPrice? _parseCurrency(LiveSuperChatMessage card) {
  final text = card.priceText.trim();
  if (text.isNotEmpty) {
    final match = _amountPattern.firstMatch(text);
    if (match == null) return null;
    final amount = _parseDecimal(match.group(0)!);
    if (amount <= 0) return null;
    final rawPrefix = text.substring(0, match.start).replaceAll(RegExp(r'[\u00a0\u202f]'), ' ').trim();
    final rawSuffix = text.substring(match.end).replaceAll(RegExp(r'[\u00a0\u202f]'), ' ').trim();
    final hasPrefix = rawPrefix.isNotEmpty;
    var token = hasPrefix ? rawPrefix : rawSuffix;
    if (token == '￥') token = '¥';
    if (token.isEmpty) {
      return _priceFromUnit(card.unit, amount);
    }
    // Keep platform-native CNY (`unit:cny`) separate from `priceText` `¥`
    // (such as YouTube JPY) unless the card explicitly carries yuan/fen unit.
    if (token == '¥' && (card.unit == LiveGiftUnit.yuan || card.unit == LiveGiftUnit.fen)) {
      return _ParsedPrice(key: _cnyKey, label: '¥', amount: amount, isPrefix: true, spaceSeparated: false);
    }
    final spaced = !hasPrefix || _asciiCurrencyCode.hasMatch(token);
    return _ParsedPrice(key: 'text:$token', label: token, amount: amount, isPrefix: hasPrefix, spaceSeparated: spaced);
  }
  if (card.price <= 0) return null;
  final amount = card.unit == LiveGiftUnit.fen ? card.price / 100.0 : card.price.toDouble();
  return _priceFromUnit(card.unit, amount);
}

_ParsedPrice _priceFromUnit(LiveGiftUnit unit, double amount) => switch (unit) {
  LiveGiftUnit.yuan ||
  LiveGiftUnit.fen => _ParsedPrice(key: _cnyKey, label: '¥', amount: amount, isPrefix: true, spaceSeparated: false),
  LiveGiftUnit.other || LiveGiftUnit.silverSeed || LiveGiftUnit.banana => _ParsedPrice(
    key: 'unit:${unit.name}',
    label: '',
    amount: amount,
    isPrefix: false,
    spaceSeparated: false,
    unit: unit,
  ),
  _ => _ParsedPrice(
    key: 'unit:${unit.name}',
    label: unit.name,
    amount: amount,
    isPrefix: false,
    spaceSeparated: true,
    unit: unit,
  ),
};

double _parseDecimal(String raw) {
  final compact = raw.replaceAll(RegExp(r"[\s'\u00a0\u202f]"), '');
  final tail = _decimalTail.firstMatch(compact);
  if (tail != null) {
    final sep = tail.group(1)!;
    final before = compact.substring(0, tail.start);
    // Treat the trailing separator as a decimal point when it does not repeat
    // earlier as a thousands separator (e.g. `5.00`, `1,234.50`, `2,50`).
    if (!before.contains(sep)) {
      final whole = before.replaceAll(RegExp('[.,]'), '');
      final normalized = '${whole.isEmpty ? '0' : whole}.${tail.group(2)!}';
      return double.tryParse(normalized) ?? 0;
    }
  }
  return double.tryParse(compact.replaceAll(RegExp('[.,]'), '')) ?? 0;
}

final class _CurrencyAcc {
  new(this.template);

  final _ParsedPrice template;
  double amount = 0;
  int count = 0;

  void add(double value) {
    amount += value;
    count++;
  }
}

final class _SenderAcc {
  new(this.userName);

  final String userName;
  int count = 0;
  final Map<String, _CurrencyAcc> currencies = {};
}

List<SuperChatCurrencyTotal> _finalizeCurrencies(Map<String, _CurrencyAcc> map, {required bool disambiguateCny}) {
  final list = [for (final acc in map.values) _formatCurrency(acc, disambiguateCny: disambiguateCny)]
    ..sort(_compareCurrencies);
  return list;
}

SuperChatCurrencyTotal _formatCurrency(_CurrencyAcc acc, {required bool disambiguateCny}) {
  final p = acc.template;
  if (p.unit != null) {
    final rounded = acc.amount.round();
    final formatted = giftUnitText(p.unit!, rounded) ?? _formatDecimal(acc.amount);
    final label = p.label.isEmpty ? formatted : p.label;
    return SuperChatCurrencyTotal(key: p.key, label: label, amount: acc.amount, count: acc.count, formatted: formatted);
  }
  final label = p.key == _cnyKey && disambiguateCny ? 'CN¥' : p.label;
  final numText = _formatDecimal(acc.amount);
  final formatted = label.isEmpty
      ? numText
      : p.isPrefix
      ? (p.spaceSeparated ? '$label $numText' : '$label$numText')
      : '$numText $label';
  return SuperChatCurrencyTotal(key: p.key, label: label, amount: acc.amount, count: acc.count, formatted: formatted);
}

SuperChatSenderSummary _finalizeSender(_SenderAcc acc, {required bool disambiguateCny}) {
  final totals = _finalizeCurrencies(acc.currencies, disambiguateCny: disambiguateCny);
  var score = 0.0;
  for (final total in totals) {
    score = math.max(score, total.amount);
  }
  return SuperChatSenderSummary(
    userName: acc.userName,
    count: acc.count,
    currencyTotals: List.unmodifiable(totals),
    rankScore: score,
  );
}

int _compareCurrencies(SuperChatCurrencyTotal a, SuperChatCurrencyTotal b) {
  final byCount = b.count.compareTo(a.count);
  if (byCount != 0) return byCount;
  final byAmount = b.amount.compareTo(a.amount);
  if (byAmount != 0) return byAmount;
  return a.key.compareTo(b.key);
}

int _compareSenders(SuperChatSenderSummary a, SuperChatSenderSummary b) {
  final byScore = b.rankScore.compareTo(a.rankScore);
  if (byScore != 0) return byScore;
  final byCount = b.count.compareTo(a.count);
  if (byCount != 0) return byCount;
  return a.userName.compareTo(b.userName);
}

String _formatDecimal(double value) {
  final cents = (value * 100).round();
  final whole = cents ~/ 100;
  final frac = (cents % 100).abs();
  final grouped = _groupThousands(whole);
  if (frac == 0) return grouped;
  return '$grouped.${frac.toString().padLeft(2, '0')}';
}

String _groupThousands(int value) {
  final negative = value < 0;
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final remaining = digits.length - i;
    if (i > 0 && remaining % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return negative ? '-$buffer' : '$buffer';
}

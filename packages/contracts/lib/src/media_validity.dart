part of '../astra_contracts.dart';

/// A provider's estimate for opening another connection to the same line.
/// This is independent of MediaLease, which owns a running control channel.
/// Only dates travel with the transient line. Nothing here goes to storage.
final class MediaValidity {
  const MediaValidity(this.refreshAt, {this.invalidAt, this.mayDisconnect = false});

  final DateTime refreshAt;
  final DateTime? invalidAt;
  final bool mayDisconnect;

  bool due(DateTime now) => !now.isBefore(refreshAt);
  bool expired(DateTime now) => invalidAt?.isAfter(now) == false;
}

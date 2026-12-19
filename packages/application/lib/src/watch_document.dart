import 'dart:convert';
import 'dart:isolate';

import 'package:astra_contracts/astra_contracts.dart';

/// Only the field projection, translated labels and public platform names
/// cross this boundary. No database, widget context or original room objects.
final class WatchDocument {
  const WatchDocument(this.rows,this.labels,this.platforms);

  final List<Json> rows;
  final Map<String,String> labels,platforms;

  String _timestamp(String iso) {
    final date=DateTime.parse(iso).toLocal();
    final offset=date.timeZoneOffset.inMinutes;
    String two(int n)=>n.toString().padLeft(2,'0');
    final local=date.toIso8601String().split('.').first.replaceFirst('T',' ');
    return local+' UTC'+(offset<0?'-':'+')+two(offset.abs()~/60)+':'+two(offset.abs()%60);
  }

  String line(Json row) {
    final site=row['platform'] as String;
    final reason=labels[row['reason']];
    return [
      _timestamp(row['at'] as String),
      platforms[site]??site,
      labels['room']!+' #'+row['room'].toString(),
      labels[row['kind']]!,
      ?reason,
      for (final key in const ['name','title','roomId','douyinId'])
        if (row[key] case final String value) labels[key]!+' '+value,
    ].join('  ·  ');
  }

  String _writeText() {
    final out=StringBuffer()
      ..writeln(labels['heading'])
      ..writeln(labels['meaning'])
      ..writeln(labels['numbering'])
      ..writeln();
    for (final row in rows) {
      out.writeln(line(row));
    }
    return out.toString();
  }

  String preview({required bool text})=>text
      ?rows.map(line).join('\n')
      :const JsonEncoder.withIndent('  ').convert({'version':1,'events':rows});

  Future<String> write({required bool text})=>Isolate.run(
      ()=>text?_writeText():jsonEncode({'version':1,'events':rows}));
}

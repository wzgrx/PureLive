// PR330 preserves the existing typed borrowing and generic-list copying contract.
// Aliasing regressions are distinct from dangling-memory claims.
import 'dart:typed_data';

import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_danmaku/src/codec/protobuf.dart';
import 'package:test/test.dart';

void main() {
  test('BinaryReader respects a nonzero byteOffset and readBytes still owns its copy', () {
    final backing = Uint8List.fromList([99, 98, 0x12, 0x34, 0x56, 0x78, 97]);
    final view = Uint8List.sublistView(backing, 2, 6);
    final reader = BinaryReader(view);
    expect(reader.readShort(), 0x1234);
    final copy = reader.readBytes(2);
    view[2] = 0;
    expect(copy, [0x56, 0x78]);
    expect(reader.position, 4);
  });

  test('typed Uint8List protobuf input keeps the premerge borrowed-byte semantics', () {
    final input = (ProtoWriter()..string(1, 'original')).toBytes();
    final parsed = ProtoMessage.decode(input);
    input[input.length - 1] = 'X'.codeUnitAt(0);
    expect(parsed.string(1), 'originaX');
  });

  test('typed protobuf child bytes keep the premerge parent alias semantics', () {
    final input = (ProtoWriter()..bytes(1, (ProtoWriter()..string(2, 'original')).toBytes())).toBytes();
    final parent = ProtoMessage.decode(input);
    final child = parent.message(1)!;
    final field = child.bytes(2)!;
    field[field.length - 1] = 'X'.codeUnitAt(0);
    expect(parent.message(1)!.string(2), 'originaX');
  });

  test('generic List protobuf input still owns a defensive copy', () {
    final input = (ProtoWriter()..string(1, 'original')).toBytes().toList();
    final parsed = ProtoMessage.decode(input);
    input[input.length - 1] = 'X'.codeUnitAt(0);
    expect(parsed.string(1), 'original');
  });

  test('three singular protobuf messages retain ordered merge and subview offsets', () {
    final encoded =
        (ProtoWriter()
              ..bytes(1, (ProtoWriter()..integer(2, 1)).toBytes())
              ..bytes(1, (ProtoWriter()..integer(3, 9)).toBytes())
              ..bytes(1, (ProtoWriter()..integer(2, 7)).toBytes()))
            .toBytes();
    final wrapped = Uint8List.fromList([99, ...encoded, 98]);
    final message = ProtoMessage.decode(Uint8List.sublistView(wrapped, 1, 1 + encoded.length)).message(1)!;
    expect(message.integer(2), 7);
    expect(message.integer(3), 9);
  });
}

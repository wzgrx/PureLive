import 'dart:math' as math;
import 'dart:typed_data';

/// Compact sliding byte buffer avoiding repeated full-array reallocations during streaming parse.
final class SlidingByteBuffer {
  Uint8List _buffer = Uint8List(0);
  int _readOffset = 0;
  int _writeOffset = 0;

  /// Number of unread bytes currently buffered.
  int get length => _writeOffset - _readOffset;

  /// Appends [data] to the buffer, compacting or doubling capacity as needed.
  void append(Uint8List data) {
    if (data.isEmpty) return;
    final needed = length + data.length;
    if (_buffer.length - _writeOffset < data.length) {
      if (_readOffset > 0 && _buffer.length >= needed) {
        _buffer.setRange(0, length, _buffer, _readOffset);
        _writeOffset = length;
        _readOffset = 0;
      } else {
        var nextCapacity = math.max<int>(256, _buffer.length * 2);
        while (nextCapacity < needed) {
          nextCapacity *= 2;
        }
        final next = Uint8List(nextCapacity);
        if (length > 0) next.setRange(0, length, _buffer, _readOffset);
        _writeOffset = length;
        _readOffset = 0;
        _buffer = next;
      }
    }
    _buffer.setRange(_writeOffset, _writeOffset + data.length, data);
    _writeOffset += data.length;
  }

  /// Returns a zero-copy view over the next [count] bytes without advancing the read offset.
  Uint8List peek(int count) => Uint8List.sublistView(_buffer, _readOffset, _readOffset + count);

  /// Copies the next [count] bytes and advances the read offset.
  Uint8List take(int count) {
    final slice = Uint8List.fromList(Uint8List.sublistView(_buffer, _readOffset, _readOffset + count));
    consume(count);
    return slice;
  }

  /// Advances the read offset by [count] bytes.
  void consume(int count) {
    _readOffset += count;
    if (_readOffset >= _writeOffset) {
      _readOffset = 0;
      _writeOffset = 0;
    }
  }

  /// Resets unread offsets to empty without reallocating backing memory.
  void clear() {
    _readOffset = 0;
    _writeOffset = 0;
  }
}

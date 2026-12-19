import 'dart:convert';
import 'dart:typed_data';

/// Growable big-endian byte writer.
class ByteWriter {
  Uint8List _buf = Uint8List(256);
  int length = 0;

  void _ensure(int n) {
    if (length + n <= _buf.length) return;
    var cap = _buf.length * 2;
    while (cap < length + n) {
      cap *= 2;
    }
    final nb = Uint8List(cap)..setRange(0, length, _buf);
    _buf = nb;
  }

  void u8(int v) {
    _ensure(1);
    _buf[length++] = v & 0xff;
  }

  void i8(int v) => u8(v & 0xff);

  void u16(int v) {
    if (v < 0 || v > 0xffff) throw RangeError('u16 out of range: $v');
    _ensure(2);
    _buf[length++] = (v >> 8) & 0xff;
    _buf[length++] = v & 0xff;
  }

  void i16(int v) {
    if (v < -32768 || v > 32767) throw RangeError('i16 out of range: $v');
    u16(v & 0xffff);
  }

  void u32(int v) {
    _ensure(4);
    _buf[length++] = (v >> 24) & 0xff;
    _buf[length++] = (v >> 16) & 0xff;
    _buf[length++] = (v >> 8) & 0xff;
    _buf[length++] = v & 0xff;
  }

  void i32(int v) => u32(v & 0xffffffff);

  void u64(int v) {
    u32((v >> 32) & 0xffffffff);
    u32(v & 0xffffffff);
  }

  void fixed(double v) => i32((v * 65536).round());

  void tag(String t) {
    final s = t.padRight(4);
    for (var i = 0; i < 4; i++) {
      u8(s.codeUnitAt(i));
    }
  }

  void bytes(List<int> b) {
    _ensure(b.length);
    _buf.setRange(length, length + b.length, b);
    length += b.length;
  }

  void ascii(String s) => bytes(latin1.encode(s));

  void pad4() {
    while (length % 4 != 0) {
      u8(0);
    }
  }

  void setU16(int offset, int v) {
    if (v < 0 || v > 0xffff) throw OffsetOverflow(v);
    _buf[offset] = (v >> 8) & 0xff;
    _buf[offset + 1] = v & 0xff;
  }

  void setU32(int offset, int v) {
    _buf[offset] = (v >> 24) & 0xff;
    _buf[offset + 1] = (v >> 16) & 0xff;
    _buf[offset + 2] = (v >> 8) & 0xff;
    _buf[offset + 3] = v & 0xff;
  }

  Uint8List toBytes() => Uint8List.sublistView(_buf, 0, length);
}

class OffsetOverflow implements Exception {
  final int value;
  OffsetOverflow(this.value);
  @override
  String toString() => 'Offset overflow ($value)';
}

int calcChecksum(Uint8List data) {
  var sum = 0;
  final n = data.length;
  for (var i = 0; i < n; i += 4) {
    final b0 = data[i];
    final b1 = i + 1 < n ? data[i + 1] : 0;
    final b2 = i + 2 < n ? data[i + 2] : 0;
    final b3 = i + 3 < n ? data[i + 3] : 0;
    sum = (sum + ((b0 << 24) | (b1 << 16) | (b2 << 8) | b3)) & 0xffffffff;
  }
  return sum;
}

import 'dart:typed_data';

import 'package:xxh3/xxh3.dart';

/// Hash of the content of the file at a library path.
typedef ContentHash = Future<String> Function(String path);

/// Size and XXH3-64 hash (16 lowercase hex digits) of a content.
final class ContentDigest {
  const ContentDigest(this.size, this.hash);

  /// Digest of [content], read chunk by chunk.
  static Future<ContentDigest> of(Stream<List<int>> content) async {
    final digester = ContentDigester();
    await content.forEach(digester.add);
    return digester.digest;
  }

  final int size;
  final String hash;

  @override
  bool operator ==(Object other) =>
      other is ContentDigest && other.size == size && other.hash == hash;

  @override
  int get hashCode => Object.hash(size, hash);
}

/// Computes a [ContentDigest] from the chunks given to [add], in order.
final class ContentDigester {
  final _state = xxh3Stream();
  var _size = 0;

  void add(List<int> chunk) {
    _state.update(chunk is Uint8List ? chunk : Uint8List.fromList(chunk));
    _size += chunk.length;
  }

  /// Digest of the chunks added so far.
  ContentDigest get digest =>
      ContentDigest(_size, _state.digestString().padLeft(16, '0'));
}

/// XXH3-64 hash of [content] (SPEC §7.1), computed chunk by chunk, as 16
/// lowercase hex digits.
Future<String> xxh3Hash(Stream<List<int>> content) async =>
    (await ContentDigest.of(content)).hash;

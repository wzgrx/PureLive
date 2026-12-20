part of 'astra_speech.dart';

/// Only bilingual, shared-vocabulary models. SentencePiece ids are *not*
/// Marian embedding indices. Look up the emitted pieces in vocab.json.
final class _Marian {
  _Marian(this.runtime, Map<String, String> paths) {
    Map<String, dynamic> json(String key) =>
        jsonDecode(File(paths[key]!).readAsStringSync()) as Map<String, dynamic>;
    final cfg = json('config.json');
    final size = cfg['vocab_size'] as int;
    pad = cfg['pad_token_id'] as int;
    eos = cfg['eos_token_id'] as int;
    limit = math.min(128, cfg['max_position_embeddings'] as int);
    final raw = json('vocab.json');
    if (cfg['model_type'] != 'marian' || cfg['decoder_start_token_id'] != pad ||
        size < 4 || size > 262144 || raw.length != size || limit < 4 ||
        raw['<pad>'] != pad || raw['</s>'] != eos || raw['<unk>'] is! int) {
      throw const FormatException('Unsupported Marian configuration');
    }
    pieces = List.filled(size, '');
    vocab = raw.cast<String, int>();
    vocab.forEach((key, id) {
      if (key.isEmpty || id < 0 || id >= size || pieces[id].isNotEmpty) {
        throw const FormatException('Invalid Marian vocabulary');
      }
      pieces[id] = key;
    });
    source = SentencePieceTokenizer.fromModelFileSync(paths['source.spm']!);
    final target = SentencePieceTokenizer.fromModelFileSync(paths['target.spm']!);
    for (final tokenizer in [source, target]) {
      final dictionary = tokenizer.getVocab(withAddedTokens: false);
      if (dictionary.isEmpty ||
          dictionary.keys.where(vocab.containsKey).length < dictionary.length * .90) {
        throw const FormatException('Incompatible SentencePiece vocabulary');
      }
    }
    runtime.load(paths);
  }

  final _MarianOrt runtime;
  late final int pad, eos, limit;
  late final List<String> pieces;
  late final Map<String, int> vocab;
  late final SentencePieceTokenizer source;

  Future<(String, int, int)> translate(
    String text, int maxTokens, bool Function() cancelled, {bool probe = false}
  ) async {
    if (text.length > 2000 || maxTokens < 1) return ('', 0, 0);
    final unknown = vocab['<unk>']!;
    final ids = source.tokenize(text).map((piece) {
      final id = vocab[piece] ?? unknown;
      return id == pad || id == eos ? unknown : id;
    }).toList();
    if (ids.isEmpty || ids.length >= limit || (!probe && ids.every((id) => id == unknown))) {
      return ('', 0, 0);
    }
    ids.add(eos);
    final encoder = _Frame(runtime);
    try {
      final mask = encoder.ints(List.filled(ids.length, 1));
      final hidden = encoder.run(runtime.encoder, {
        'input_ids': encoder.ints(ids),
        if (runtime.encoderNames.contains('attention_mask')) 'attention_mask': mask,
      }, 'last_hidden_state');
      final output = [pad];
      final names = runtime.decoderNames;
      final end = math.min(limit, maxTokens + 1);
      while (output.length <= end) {
        await Future<void>.delayed(Duration.zero);
        if (cancelled()) break;
        final step = _Frame(runtime);
        try {
          final tokenKey = names.contains('input_ids') ? 'input_ids' : 'decoder_input_ids';
          final logits = step.run(runtime.decoder, {
            tokenKey: step.ints(output),
            'encoder_hidden_states': hidden,
            if (names.contains('encoder_attention_mask')) 'encoder_attention_mask': mask,
            if (names.contains('decoder_attention_mask'))
              'decoder_attention_mask': step.ints(List.filled(output.length, 1)),
          }, 'logits');
          final next = step.bestToken(logits, pieces.length, output.length, pad);
          if (probe) return ('', ids.length, 1);
          if (next == eos) {
            final result = output.skip(1).map((i) => pieces[i]).join().replaceAll('▁', ' ').trim();
            return (result, ids.length, output.length);
          }
          if (next == unknown) break;
          output.add(next);
        } finally {
          step.close();
        }
      }
      // Never publish a cut-off partial sentence as a committed translation.
      return ('', ids.length, 0);
    } finally {
      encoder.close();
    }
  }
}

void _runMarian(List<Object> init) async {
  final output = init[0] as SendPort;
  final input = ReceivePort();
  _MarianOrt? runtime;
  try {
    runtime = _MarianOrt();
    final model = _Marian(runtime, init[1] as Map<String, String>);
    final probe = await model.translate('A あ 가', 1, () => false, probe: true);
    if (probe.$3 != 1) throw const FormatException('Invalid tokenizer');
    final done = Completer<void>();
    var closing = false;
    var busy = false;
    input.listen((dynamic message) async {
      if (closing) return;
      if (message == null || busy) {
        closing = true;
        if (!busy) done.complete();
        return;
      }
      busy = true;
      try {
        final (text, limit) = message as (String, int);
        final result = await model.translate(text, limit, () => closing);
        if (!closing) output.send(result);
      } catch (_) {
        closing = true;
        output.send(false);
      } finally {
        busy = false;
        if (closing) done.complete();
      }
    });
    output.send(input.sendPort);
    await done.future;
  } catch (_) {
    output.send(false);
  } finally {
    input.close();
    runtime?.close();
  }
}

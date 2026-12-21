"""Offline-only Companion inference. Each model path is supplied by the operator."""
from __future__ import annotations

from collections import defaultdict
import os
from pathlib import Path
import re

os.environ["HF_HUB_OFFLINE"] = "1"
os.environ["TRANSFORMERS_OFFLINE"] = "1"
os.environ["TOKENIZERS_PARALLELISM"] = "false"


def language(value):
    if not isinstance(value, str) or not re.fullmatch(r"[a-zA-Z]{2,3}(?:-[a-zA-Z0-9]{2,8})*|auto", value):
        raise ValueError("语言代码无效")
    raw = value.lower()
    if raw in ("zh-tw", "zh-hk", "zh-hant"):
        return "zh-hant"
    return raw.split("-")[0]


def directory(path, required):
    root = Path(path).expanduser().resolve(strict=True)
    if not root.is_dir() or not all((root / leaf).is_file() for leaf in required):
        raise ValueError(f"模型目录缺少必要文件 {root.name}")
    return root


class Engine:
    def __init__(self, whisper_path, translations, device, threads):
        import ctranslate2
        from faster_whisper import WhisperModel
        from transformers import MarianTokenizer
        from langdetect import DetectorFactory

        DetectorFactory.seed = 0
        self.device = device
        self.pairs = {}
        self.models = []
        precision = "int8" if device == "cpu" else "float16"
        root = directory(whisper_path, ("model.bin", "config.json", "tokenizer.json"))
        self.whisper = WhisperModel(str(root), device=device, compute_type=precision,
                                    cpu_threads=threads, num_workers=1, local_files_only=True)
        self.models.append("asr/" + root.name)
        for key, model_dir, tokenizer_dir in translations:
            src, _, dst = key.partition(":")
            pair = language(src), language(dst)
            if pair in self.pairs or pair[0] == pair[1] or "auto" in pair:
                raise ValueError(f"翻译模型语言对无效或重复 {key}")
            model = directory(model_dir, ("model.bin", "config.json"))
            vocab = directory(tokenizer_dir, ("source.spm", "target.spm", "vocab.json"))
            tokenizer = MarianTokenizer.from_pretrained(str(vocab), local_files_only=True)
            translator = ctranslate2.Translator(str(model), device=device, compute_type=precision,
                                                inter_threads=1, intra_threads=threads)
            self.pairs[pair] = tokenizer, translator
            self.models.append(f"mt/{key}/{model.name}")

    def source_for(self, text, target):
        from langdetect import detect, LangDetectException
        sources = [src for src, dst in self.pairs if dst == target]
        try:
            detected = language(detect(text))
            if detected in sources or detected == target:
                return detected
        except LangDetectException:
            pass
        if len(sources) == 1:
            return sources[0]
        raise ValueError("无法确定原文语种，请明确选择主机已安装的语种")

    def translate(self, items, source, target, glossary):
        # Preserve the client's resolved room > streamer > global precedence.
        # Longest literal match wins. Never treat user terms as regex syntax.
        if not glossary:
            return self._batch(items, source, target)
        matcher = re.compile("|".join(re.escape(k) for k in sorted(glossary, key=len, reverse=True)))
        pieces, output = [], []
        for item in items:
            text = item["text"]
            src = source if source != "auto" else self.source_for(text, target)
            row = dict(id=item["id"], detected_language=src, parts=[])
            output.append(row)
            pos = 0
            for match in matcher.finditer(text):
                self._piece(row, pieces, text[pos:match.start()])
                row["parts"].append(glossary[match.group()])
                pos = match.end()
            self._piece(row, pieces, text[pos:])
            if len(pieces) > 128 or sum(map(len, row["parts"])) > 8192:
                raise ValueError("术语替换过多")
        for src in {part[0]["detected_language"] for part in pieces}:
            selected = [part for part in pieces if part[0]["detected_language"] == src]
            batch = [dict(id=str(i), text=part[2]) for i, part in enumerate(selected)]
            for (row, index, _), translated in zip(selected, self._batch(batch, src, target), strict=True):
                row["parts"][index] = translated["text"]
        for row in output:
            row["text"] = "".join(row.pop("parts"))
        return output

    @staticmethod
    def _piece(row, pieces, fragment):
        if not fragment.strip() or not any(ch.isalnum() for ch in fragment):
            row["parts"].append(fragment)
            return
        parts = row["parts"]
        parts.append(fragment[:len(fragment)-len(fragment.lstrip())])
        pieces.append((row, len(parts), fragment.strip()))
        parts.extend(["", fragment[len(fragment.rstrip()):]])

    def _batch(self, items, source, target):
        groups = defaultdict(list)
        output = [None] * len(items)
        for i, item in enumerate(items):
            text = item["text"]
            src = self.source_for(text, target) if source == "auto" else source
            if src == target:
                output[i] = dict(id=item["id"], text=text, detected_language=src)
            elif (src, target) not in self.pairs:
                raise ValueError("主机未安装此语言对")
            else:
                groups[src, target].append(i)
        for pair, indexes in groups.items():
            tokenizer, model = self.pairs[pair]
            tokens = [tokenizer.convert_ids_to_tokens(tokenizer.encode(items[i]["text"]))
                      for i in indexes]
            if any(len(row) > 512 for row in tokens):
                raise ValueError("单条文本超出翻译模型长度")
            results = model.translate_batch(tokens, beam_size=2, max_batch_size=16, max_input_length=512,
                                            max_decoding_length=512)
            for i, result in zip(indexes, results, strict=True):
                hypothesis = result.hypotheses[0]
                if len(hypothesis) >= 512:
                    raise ValueError("单条译文超出翻译模型长度")
                text = tokenizer.decode(tokenizer.convert_tokens_to_ids(hypothesis),
                                        skip_special_tokens=True).strip()
                if not text:
                    raise ValueError("翻译模型没有返回文字")
                output[i] = dict(id=items[i]["id"], text=text, detected_language=pair[0])
        return output

    def prepare_speech(self):
        """Run once on the inference worker, while the first utterance arrives."""
        import numpy as np
        from faster_whisper.vad import get_speech_timestamps

        silence = np.zeros(8000, dtype=np.float32)
        get_speech_timestamps(silence)
        # VAD would skip the entire sample. Drive the lazy decoder explicitly,
        # with a bounded token count and no path to a client or transcript.
        segments, _ = self.whisper.transcribe(
            silence, language="en", beam_size=1, temperature=0.0,
            condition_on_previous_text=False, vad_filter=False, max_new_tokens=2,
        )
        next(iter(segments), None)

    def transcribe(self, pcm, source):
        import numpy as np

        audio = np.frombuffer(pcm, dtype="<i2").astype(np.float32) / 32768.0
        if not len(audio) or np.max(np.abs(audio)) < 0.002:
            return []
        lang = None if source == "auto" else source.split("-")[0]
        segments, info = self.whisper.transcribe(
            audio, beam_size=1, language=lang, condition_on_previous_text=False,
            vad_filter=True, vad_parameters=dict(min_silence_duration_ms=420),
        )
        cues = []
        duration = len(pcm) * 1_000_000 // 32000
        for segment in segments:
            text = segment.text.strip()
            start = max(0, round(segment.start * 1_000_000))
            end = min(duration, round(segment.end * 1_000_000))
            if not text or end - start < 1000:
                continue
            cues.append(dict(text=text, start_us=start, end_us=end, language=info.language,
                             no_speech_prob=float(segment.no_speech_prob),
                             avg_logprob=float(segment.avg_logprob),
                             compression_ratio=float(segment.compression_ratio)))
        return cues

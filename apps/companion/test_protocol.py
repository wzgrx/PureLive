"""Transport and timing fixtures. No model weights, microphones or external hosts."""
import asyncio
from contextlib import redirect_stderr
from io import StringIO
from pathlib import Path
import threading
import tempfile
import unittest

from aiohttp import WSMsgType
from aiohttp.test_utils import TestClient, TestServer

from pairing import Pairing
from server import application, Audio, SECOND, speech_boundary


class FixtureEngine:
    device = "cpu"
    models = ["asr/fixture", "mt/ja:zh/fixture"]
    pairs = {("ja", "zh"): None}

    def __init__(self):
        self.audio = []

    def transcribe(self, pcm, source):
        self.audio.append(pcm)
        return [dict(text="おはよう", language="ja", start_us=0,
                     end_us=len(pcm) * 1_000_000 // SECOND)]

    def translate(self, items, source, target, glossary):
        return [dict(id=row["id"], text=glossary[row["text"]]) for row in items]


class CompanionProtocol(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        root = tempfile.TemporaryDirectory()
        self.addCleanup(root.cleanup)
        self.time = 0
        self.auth = Pairing(Path(root.name) / "devices.json", clock=lambda: self.time)
        self.engine = FixtureEngine()
        self.client = TestClient(TestServer(application(self.engine, self.auth)))
        await self.client.start_server()
        self.addAsyncCleanup(self.client.close)

    async def test_single_use_expiry_and_persistence(self):
        pin, qr = self.auth.begin()
        self.time = 121
        self.assertIsNone(self.auth.exchange(pin))
        self.assertIsNone(self.auth.exchange(qr))
        pin, qr = self.auth.begin()
        for _ in range(5):
            self.assertIsNone(self.auth.exchange("invalid"))
        self.assertIsNone(self.auth.exchange(qr))
        pin, qr = self.auth.begin()
        res = await self.client.post("/v1/pair", json={"code": qr})
        self.assertEqual(res.status, 200)
        token = (await res.json())["token"]
        self.assertNotIn(token, self.auth.path.read_text(encoding="utf-8"))
        self.assertIsNone(self.auth.exchange(pin))
        self.assertIsNone(self.auth.exchange(qr))
        self.assertTrue(Pairing(self.auth.path).accepts("Bearer " + token))
        self.auth.revoke_all()
        self.assertFalse(Pairing(self.auth.path).accepts("Bearer " + token))

    async def test_translation_does_not_queue_behind_next_speech_window(self):
        pin, _ = self.auth.begin()
        headers = {"Authorization": "Bearer " + self.auth.exchange(pin)}
        entered, release = threading.Event(), threading.Event()

        def busy(pcm, source):
            entered.set()
            release.wait(5)
            raise RuntimeError("private native diagnostic")

        self.engine.transcribe = busy
        ws = await self.client.ws_connect("/v1/speech", headers=headers)
        try:
            await ws.send_json(dict(type="session.start", mode="chunkedAsr",
                                    encoding="pcmS16le", sample_rate=16000, channels=1))
            await ws.send_bytes(bytes(SECOND))
            await ws.send_json(dict(type="input.commit"))
            self.assertTrue(await asyncio.to_thread(entered.wait, 2))
            request = dict(items=[dict(id="a", text="猫")], source_language="ja",
                           target_language="zh", context=dict(glossary={"猫": "小猫"}))
            res = await asyncio.wait_for(self.client.post(
                "/v1/translate", headers=headers, json=request), 2)
            self.assertEqual((await res.json())["translations"], [dict(id="a", text="小猫")])
        finally:
            release.set()
        error = await ws.receive_json(timeout=2)
        self.assertEqual((error["type"], error["code"]), ("error", "model_unavailable"))
        self.assertNotIn("private", str(error))
        await ws.close()

        def unavailable(*args):
            raise RuntimeError("private native diagnostic")

        self.engine.translate = unavailable
        res = await self.client.post("/v1/translate", headers=headers, json=request)
        self.assertEqual(res.status, 503)
        self.assertEqual(await res.json(), {"code": "model_unavailable"})

    async def test_batch_and_recording_end(self):
        self.assertEqual((await self.client.get("/v1/models")).status, 401)
        pin, _ = self.auth.begin()
        token = self.auth.exchange(pin)
        headers = {"Authorization": "Bearer " + token}
        request = dict(items=[dict(id="a", text="猫")], source_language="ja",
                       target_language="zh-CN", context=dict(glossary={"猫": "小猫"}))
        res = await self.client.post("/v1/translate", headers=headers, json=request)
        self.assertEqual((await res.json())["translations"], [dict(id="a", text="小猫")])
        ws = await self.client.ws_connect("/v1/speech", headers=headers)
        await ws.send_json(dict(type="session.start", mode="chunkedAsr", recording=True,
                                encoding="pcmS16le", sample_rate=16000, channels=1))
        await ws.send_json(dict(type="input.clock", start_us=92000000))
        await ws.send_bytes(bytes(SECOND))
        self.assertEqual(await ws.receive_json(), dict(type="input.ack", received_bytes=SECOND))
        await ws.send_json(dict(type="input.commit"))
        cue = await ws.receive_json()
        self.assertEqual((cue["type"], cue["start_us"], cue["end_us"]), ("final", 92000000, 93000000))
        self.assertEqual(await ws.receive_json(), dict(type="session.done", received_bytes=SECOND))
        await ws.close()

    async def test_pause_cut_preserves_samples_and_flushes_tail_before_seek(self):
        pin, _ = self.auth.begin()
        headers = {"Authorization": "Bearer " + self.auth.exchange(pin)}
        ws = await self.client.ws_connect("/v1/speech", headers=headers)
        await ws.send_json(dict(type="session.start", mode="streamingAsr",
                                encoding="pcmS16le", sample_rate=16000, channels=1))
        voiced = b"\x00\x20" * (SECOND // 2)
        pcm = voiced * 2 + bytes(SECOND // 2) + voiced * 2
        self.assertEqual(speech_boundary(voiced * 4), 4 * SECOND)
        self.assertEqual(speech_boundary(bytes(4 * SECOND)), 4 * SECOND)
        await ws.send_json(dict(type="input.clock", start_us=7_000_000))
        for pos in range(0, len(pcm), 7778):
            await ws.send_bytes(pcm[pos:pos + 7778])
        first = await ws.receive_json(timeout=3)
        self.assertEqual(first["start_us"], 7_000_000)
        self.assertTrue(9_000_000 < first["end_us"] < 9_500_000)
        await ws.send_json(dict(type="input.clock", start_us=31_000_000))
        tail = await ws.receive_json(timeout=3)
        self.assertEqual((tail["start_us"], tail["end_us"]), (first["end_us"], 11_500_000))
        await ws.send_bytes(voiced)
        await ws.send_json(dict(type="input.commit"))
        after = await ws.receive_json(timeout=3)
        self.assertEqual((after["start_us"], after["end_us"]), (31_000_000, 32_000_000))
        self.assertEqual(b"".join(self.engine.audio), pcm + voiced)
        await ws.close()

    async def test_ready_live_pauses_restore_time_and_keep_the_next_clock(self):
        # The prior encoder pass was slow. Two complete short utterances are
        # waiting, followed by a seek which must stay outside this batch.
        audio = Audio(self.engine, None, None)
        audio.start(dict(encoding="pcmS16le", mode="streamingAsr", channels=1, sample_rate=16000))
        audio.origin = 6_000_000
        audio.clock_bytes = SECOND
        audio.pcm.extend(b"a" * SECOND)
        seek = dict(type="input.clock", start_us=9_600_000)
        for record in (dict(type="input.clock", after_pause=True, start_us=8_250_000),
                       b"b" * (SECOND // 2), b"c" * (SECOND // 2), dict(type="input.commit"),
                       dict(type="input.clock", after_pause=True, start_us=9_375_000),
                       b"d" * (SECOND // 8), dict(type="input.commit"), seek):
            size = len(record)
            audio.pending.append((record, size))
            audio.pending_bytes += size
        self.assertEqual(audio._join_ready_pauses(), (9_375_000, SECOND // 8))
        self.assertEqual(audio.pcm, b"a" * SECOND + bytes(SECOND // 4) +
                         b"b" * (SECOND // 2) + b"c" * (SECOND // 2) +
                         bytes(SECOND // 8) + b"d" * (SECOND // 8))
        self.assertEqual(list(audio.pending), [(seek, len(seek))])
        self.assertEqual(audio.pending_bytes, len(seek))

    def test_live_batch_leaves_incomplete_or_unrelated_input_untouched(self):
        for start, data, commit in ((900000, 2, True), (2100000, 2, True),
                                    (1100000, 1, True), (1100000, 2, False),
                                    (1100000, 9 * SECOND, True)):
            audio = Audio(self.engine, None, None)
            audio.pcm.extend(bytes(SECOND))
            audio.pending.append((dict(type="input.clock", after_pause=True, start_us=start), 1))
            audio.pending.append((bytes(data), data))
            if commit:
                audio.pending.append((dict(type="input.commit"), 1))
            before = list(audio.pending)
            self.assertIsNone(audio._join_ready_pauses())
            self.assertEqual(list(audio.pending), before)
            self.assertEqual(audio.pcm, bytes(SECOND))

    async def test_cuda_warmup_is_once_per_worker_and_failure_preserves_real_audio(self):
        calls = []
        original = self.engine.transcribe

        def prepare():
            calls.append(("warm", threading.get_ident()))
            raise RuntimeError("warmup only")

        def transcribe(pcm, source):
            calls.append(("audio", threading.get_ident()))
            return original(pcm, source)

        self.engine.device = "cuda"
        self.engine.prepare_speech = prepare
        self.engine.transcribe = transcribe
        pin, _ = self.auth.begin()
        headers = {"Authorization": "Bearer " + self.auth.exchange(pin)}
        with redirect_stderr(StringIO()) as errors:
            for recording in (True, False, False):
                async with self.client.ws_connect("/v1/speech", headers=headers) as ws:
                    await ws.send_json(dict(type="session.start", mode="chunkedAsr", recording=recording,
                                            encoding="pcmS16le", sample_rate=16000, channels=1))
                    await ws.send_bytes(bytes(3200))
                    await ws.send_json(dict(type="input.commit"))
                    cue = await ws.receive_json(timeout=3)
                    self.assertEqual((cue["type"], cue["start_us"], cue["end_us"]), ("final", 0, 100000))
        self.assertIn("语音预热失败", errors.getvalue())
        self.assertEqual([name for name, _ in calls], ["audio", "warm", "audio", "audio"])
        self.assertEqual(len({thread for _, thread in calls}), 1)
        self.assertNotEqual(calls[0][1], threading.get_ident())
        self.assertEqual(self.engine.audio, [bytes(3200)] * 3)

    async def test_busy_live_host_stops_consuming_on_end_or_overload(self):
        pin, _ = self.auth.begin()
        headers = {"Authorization": "Bearer " + self.auth.exchange(pin)}
        chunk = bytes(4 * SECOND)
        for overload in (False, True):
            entered, release, finished = threading.Event(), threading.Event(), threading.Event()
            calls = []

            def busy(pcm, source):
                calls.append(len(pcm))
                entered.set()
                release.wait(5)
                finished.set()
                return []

            self.engine.transcribe = busy
            ws = await self.client.ws_connect("/v1/speech", headers=headers)
            try:
                await ws.send_json(dict(type="session.start", mode="chunkedAsr",
                                        encoding="pcmS16le", sample_rate=16000, channels=1))
                await ws.send_bytes(chunk)
                self.assertTrue(await asyncio.to_thread(entered.wait, 2))
                await ws.send_bytes(chunk)
                if overload:
                    for _ in range(3):
                        await ws.send_bytes(chunk)
                    self.assertEqual((await ws.receive_json(timeout=2))["code"], "busy")
                else:
                    await ws.send_json(dict(type="session.end"))
                # Closing must not wait for native inference or dispatch the queue.
                self.assertEqual((await ws.receive(timeout=2)).type, WSMsgType.CLOSE)
                self.assertFalse(finished.is_set())
            finally:
                release.set()
                await ws.close()
            self.assertTrue(await asyncio.to_thread(finished.wait, 2))
            self.assertEqual(calls, [len(chunk)])

    async def test_live_silence_does_not_close_the_session(self):
        pin, _ = self.auth.begin()
        headers = {"Authorization": "Bearer " + self.auth.exchange(pin)}
        ws = await self.client.ws_connect("/v1/speech", headers=headers)
        await ws.send_json(dict(type="session.start", mode="streamingAsr",
                                encoding="pcmS16le", sample_rate=16000, channels=1))
        for clock in (500000, 6000000):
            await ws.send_json(dict(type="input.clock", start_us=clock))
            await ws.send_bytes(bytes(3200))
            await ws.send_json(dict(type="input.commit"))
            self.assertEqual((await ws.receive_json())["start_us"], clock)
        await ws.close()

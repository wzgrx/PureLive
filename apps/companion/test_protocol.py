"""Transport and timing fixtures. No model weights, microphones or external hosts."""
from pathlib import Path
import tempfile
import unittest

from aiohttp.test_utils import TestClient, TestServer

from pairing import Pairing
from server import application, SECOND


class FixtureEngine:
    device = "cpu"
    models = ["asr/fixture", "mt/ja:zh/fixture"]
    pairs = {("ja", "zh"): None}

    def transcribe(self, pcm, source):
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
        self.client = TestClient(TestServer(application(FixtureEngine(), self.auth)))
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

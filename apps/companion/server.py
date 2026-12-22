"""PureLive Translate Companion. Start from a terminal on the model host."""
from __future__ import annotations

import argparse
import asyncio
from collections import deque
from concurrent.futures import ThreadPoolExecutor
import ipaddress
import json
from pathlib import Path
import re
import ssl
import struct
import sys
import threading
from urllib.parse import urlencode

from aiohttp import web, WSMsgType

from engine import Engine, language
from pairing import Pairing

VERSION = "1.0"
RATE = 16000
SECOND = RATE * 2
GROUP = "_purelive-tr._tcp.local."


class ModelUnavailable(Exception):
    """Failure inside the native model, independent of the transport."""


class Scheduler:
    """Bound queued work even when a caller disconnects mid-inference."""
    def __init__(self):
        # Serial per model. A new Whisper window must not hold the previous
        # caption's translation behind seconds of unrelated recognition.
        self.speech = ThreadPoolExecutor(max_workers=1, thread_name_prefix="speech")
        self.text = ThreadPoolExecutor(max_workers=1, thread_name_prefix="translation")
        self.pending = set()
        self._speech_prepared = False

    def shutdown(self):
        for worker in (self.speech, self.text):
            worker.shutdown(wait=False, cancel_futures=True)

    def _submit(self, worker, operation, *args):
        if len(self.pending) >= 8:
            raise web.HTTPTooManyRequests()
        future = asyncio.get_running_loop().run_in_executor(worker, operation, *args)
        self.pending.add(future)
        def retire(done):
            self.pending.discard(done)
            if not done.cancelled():
                done.exception()  # Also observe native failures after a peer has left.

        future.add_done_callback(retire)
        return future

    async def run(self, worker, operation, *args):
        # Do not release capacity until a running native operation actually ends.
        future = self._submit(worker, operation, *args)
        try:
            return await asyncio.shield(future)
        except ValueError:
            raise
        except Exception as exc:
            raise ModelUnavailable from exc

    def prepare_live_speech(self, engine):
        if engine.device != "cuda" or self._speech_prepared or self.pending:
            return
        # Submit once before the first live PCM. Keep reading the socket while
        # the same serial worker initializes. Real inference can always retry.
        future = self._submit(self.speech, engine.prepare_speech)
        self._speech_prepared = True

        def report(done):
            if not done.cancelled() and done.exception() is not None:
                print("语音预热失败，将直接处理实际音频。", file=sys.stderr)

        future.add_done_callback(report)


# Use a pause near the end of a full window, rather than cutting through
# a word. A hard deadline still applies to continuous speech/noisy audio.
_BLOCK = struct.Struct(f"<{RATE // 50}h")  # 20 ms of mono PCM16
_PAUSE_BLOCKS = 10
_QUIET_PEAK = 384


def speech_boundary(pcm):
    """Choose a non-overlapping cut; keep 100 ms of lead-in for the next word."""
    end = len(pcm)
    search = min(end // 2, 3 * SECOND)
    quiet = 0
    for pos in range(end - _BLOCK.size, end - search - 1, -_BLOCK.size):
        samples = _BLOCK.unpack_from(pcm, pos)
        if max(samples) > _QUIET_PEAK or min(samples) < -_QUIET_PEAK:
            quiet = 0
            continue
        quiet += 1
        if quiet == _PAUSE_BLOCKS:
            if pos + quiet * _BLOCK.size == end:
                return end
            return pos + quiet // 2 * _BLOCK.size
    return end


class Audio:
    def __init__(self, engine, scheduler, ws):
        self.engine = engine
        self.scheduler = scheduler
        self.ws = ws
        self.pcm = bytearray()
        self.origin = self.clock_bytes = self.consumed = self.next_ack = self.sequence = 0
        self.started = self.recording = False
        self.pending_bytes = 0
        self.pending = deque()

    async def run(self):
        # A recording must never lose data. Read it serially with the original
        # byte acknowledgements and socket backpressure, even for large uploads.
        async for msg in self.ws:
            if msg.type == WSMsgType.TEXT:
                if not await self.control(json.loads(msg.data)):
                    return
            elif msg.type == WSMsgType.BINARY:
                await self.push(msg.data)
            else:
                return
            if self.started and not self.recording:
                await self._live()
                return

    async def _live(self):
        # Keep reading during inference so a live close/session.end can
        # discard obsolete work. Bound both tiny controls and queued audio.
        ready = asyncio.Event()
        self.results = asyncio.Queue(maxsize=2)

        async def receive():
            async for msg in self.ws:
                if msg.type == WSMsgType.BINARY:
                    value = msg.data
                elif msg.type == WSMsgType.TEXT:
                    value = json.loads(msg.data)
                    if not isinstance(value, dict):
                        raise ValueError
                    if value.get("type") == "session.end":
                        return
                else:
                    return
                size = len(msg.data)
                self.pending_bytes += size
                if len(self.pending) >= 1024 or self.pending_bytes > 12 * SECOND:
                    raise web.HTTPTooManyRequests()
                self.pending.append((value, size))
                ready.set()

        async def consume():
            while True:
                if not self.pending:
                    ready.clear()
                    await ready.wait()
                value = self._take_pending()
                if isinstance(value, bytes):
                    await self.push(value)
                elif not await self.control(value):
                    return

        async def publish():
            # Avoid replacing the first caption before translation/rendering
            # when Whisper returns several segments together. Keep recognizing
            # the next audio window during this short display interval.
            while True:
                events, offset = await self.results.get()
                gap = min(1.5, 3 / max(1, len(events) - 1))
                for index, event in enumerate(events):
                    if index:
                        await asyncio.sleep(gap)
                    await self._send(event, offset)

        tasks = [asyncio.create_task(fn()) for fn in (receive, consume, publish)]
        try:
            done, _ = await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
            for task in done:
                task.result()
        finally:
            for task in tasks:
                task.cancel()
            await asyncio.gather(*tasks, return_exceptions=True)

    def _take_pending(self):
        value, size = self.pending.popleft()
        self.pending_bytes -= size
        return value

    def _join_ready_pauses(self):
        """Catch up without waiting for more audio or crossing a clock reset."""
        # The client normally commits every utterance before a full window.
        # On slower hosts several completed utterances can already be waiting
        # behind one encoder pass. Only consume entire clock/PCM/commit groups.
        begin = self.origin + self.clock_bytes * 1_000_000 // SECOND
        last = None
        while self.pcm and self.pending:
            clock = self.pending[0][0]
            if (not isinstance(clock, dict) or clock.get("type") != "input.clock"
                    or clock.get("after_pause") is not True):
                break
            start = clock.get("start_us")
            if type(start) is not int or not 0 <= start < 2**63:
                break
            # Restore the omitted silence to the nearest sample so Whisper's
            # segment timestamps remain on the original media timeline.
            at = ((start - begin) * RATE + 500_000) // 1_000_000 * 2
            gap = at - len(self.pcm)
            if not 0 <= gap <= SECOND:
                break
            length = 0
            records = iter(self.pending)
            next(records)
            for count, (value, _) in enumerate(records, 2):
                if isinstance(value, bytes):
                    if not value or len(value) % 2 or at + length + len(value) > 10 * SECOND:
                        return last
                    length += len(value)
                elif value.get("type") == "input.commit" and length:
                    self._take_pending()  # clock
                    self.pcm.extend(bytes(gap))
                    for _ in range(count - 2):
                        self.pcm.extend(self._take_pending())
                    self._take_pending()  # commit
                    last = start, length
                    break
                else:
                    return last
            else:
                break
        return last

    async def _send(self, event, offset):
        self.sequence += 1
        await self.ws.send_json(dict(event, type="final", native_final=True,
                                     utterance_id=f"u{self.sequence}",
                                     start_us=event["start_us"] + offset,
                                     end_us=event["end_us"] + offset))

    def start(self, msg):
        if (self.started or msg.get("encoding") != "pcmS16le" or
                msg.get("mode") not in ("chunkedAsr", "streamingAsr") or
                msg.get("channels") != 1 or msg.get("sample_rate") != RATE):
            raise ValueError
        self.source = language(msg.get("source_language", "auto"))
        self.recording = msg.get("recording") is True
        self.window = SECOND * (12 if self.recording else 4)
        self.started = True
        self.next_ack = SECOND

    async def flush(self, count=None):
        if not self.pcm:
            return
        raw = bytes(memoryview(self.pcm)[:count])
        del self.pcm[:count]
        # One clock anchor per uninterrupted span. Rounding each chunk
        # independently loses half a microsecond per odd sample count.
        offset = self.origin + self.clock_bytes * 1_000_000 // SECOND
        events = await self.scheduler.run(self.scheduler.speech, self.engine.transcribe,
                                          raw, self.source)
        if self.recording:
            for event in events:
                await self._send(event, offset)
        elif events:
            await self.results.put((events, offset))
        self.clock_bytes += len(raw)
        if not self.recording:
            # Batch the live backlog in the next pass, leaving room to cut
            # at a pause. Return to short windows as soon as the host catches up.
            queued = (self.pending_bytes + SECOND - 1) // SECOND
            self.window = max(4, min(10, queued + 2)) * SECOND

    async def push(self, data):
        if not self.started or not data or len(data) % 2:
            raise ValueError
        offset = 0
        while offset < len(data):
            count = min(self.window - len(self.pcm), len(data) - offset)
            self.pcm.extend(data[offset:offset+count])
            offset += count
            self.consumed += count
            if len(self.pcm) == self.window:
                await self.flush(speech_boundary(self.pcm))
        if self.recording and self.consumed >= self.next_ack:
            await self.ws.send_json(dict(type="input.ack", received_bytes=self.consumed))
            self.next_ack = self.consumed + SECOND

    async def control(self, msg):
        if not isinstance(msg, dict):
            raise ValueError
        kind = msg.get("type")
        if kind == "session.end":
            return False
        if kind == "session.start":
            self.start(msg)
            if not self.recording:
                self.scheduler.prepare_live_speech(self.engine)
        elif not self.started:
            raise ValueError
        elif kind == "input.clock":
            origin = msg.get("start_us")
            if type(origin) is not int or not 0 <= origin < 2**63:
                raise ValueError
            await self.flush()
            self.origin = origin
            self.clock_bytes = 0
        elif kind == "input.commit":
            resume = None if self.recording else self._join_ready_pauses()
            await self.flush()
            if resume is not None:
                self.origin, self.clock_bytes = resume
            if self.recording:
                await self.ws.send_json(dict(type="session.done", received_bytes=self.consumed))
                return False
        else:
            raise ValueError
        return True


def application(engine, pairing):
    scheduler = Scheduler()
    sessions = set()

    @web.middleware
    async def allow(request, handler):
        if request.headers.get("Origin") or request.query_string:
            raise web.HTTPForbidden()
        if request.path not in ("/v1/health", "/v1/pair") and not pairing.accepts(
                request.headers.get("Authorization", "")):
            raise web.HTTPUnauthorized()
        if request.method == "POST" and request.content_type != "application/json":
            raise web.HTTPUnsupportedMediaType()
        try:
            response = await handler(request)
        except (ValueError, UnicodeError):
            raise web.HTTPBadRequest() from None
        if not response.prepared:
            response.headers["Cache-Control"] = "no-store"
        return response

    app = web.Application(middlewares=[allow], client_max_size=128*1024)

    async def pair(request):
        payload = await request.json()
        if not isinstance(payload, dict):
            raise web.HTTPBadRequest()
        token = pairing.exchange(payload.get("code"))
        if not token:
            raise web.HTTPUnauthorized()
        return web.json_response({"token": token, "token_type": "Bearer"})

    async def health(request):
        return web.json_response(dict(ok=True, version=VERSION, accelerator=engine.device,
                                      requires_pairing=True, pairing="one-time-v1"))

    async def models(request):
        return web.json_response({"models": engine.models})

    async def capabilities(request):
        return web.json_response(dict(
            version=VERSION, accelerator=engine.device,
            speech=dict(modes=["streamingAsr", "chunkedAsr"], sample_rates=[RATE],
                        emits_source_text=True, emits_translated_text=False,
                        supports_interim=False, supports_native_final=True,
                        requires_continuous_audio=False, provides_no_speech_prob=True,
                        provides_avg_logprob=True),
            text=dict(supports_batch=True, supports_context_window=False,
                      supports_glossary=True, max_batch_items=16, max_batch_chars=2000,
                      language_pairs=[list(pair) for pair in engine.pairs])))

    async def translate(request):
        body = await request.json()
        if not isinstance(body, dict):
            raise web.HTTPBadRequest()
        source = language(body.get("source_language", "auto"))
        target = language(body.get("target_language"))
        rows = body.get("items")
        if not isinstance(rows, list) or not 1 <= len(rows) <= 16 or target == "auto":
            raise web.HTTPBadRequest()
        ids = set()
        total = 0
        for row in rows:
            if not isinstance(row, dict):
                raise web.HTTPBadRequest()
            key, text = row.get("id"), row.get("text")
            if (not isinstance(key, str) or not key.strip() or len(key) > 512 or key in ids or
                    not isinstance(text, str) or not text.strip()):
                raise web.HTTPBadRequest()
            total += len(text)
            ids.add(key)
        if total > 2000:
            raise web.HTTPBadRequest()
        context = body.get("context", {})
        glossary = context.get("glossary", {}) if isinstance(context, dict) else None
        if (not isinstance(glossary, dict) or len(glossary) > 512 or
                not all(isinstance(v, str) and 0 < len(v.strip()) <= len(v) <= 256 and
                        k.strip() and len(k) <= 128 for k, v in glossary.items())):
            raise web.HTTPBadRequest()
        try:
            translated = await scheduler.run(scheduler.text, engine.translate, rows,
                                             source, target, glossary)
        except ValueError:
            raise web.HTTPUnprocessableEntity(text="当前语种或文本长度与主机模型不匹配") from None
        except ModelUnavailable:
            return web.json_response({"code": "model_unavailable"}, status=503)
        return web.json_response({"translations": translated, "request_id": body.get("request_id")})

    async def speech(request):
        if len(sessions) >= 4:
            raise web.HTTPServiceUnavailable()
        ws = web.WebSocketResponse(heartbeat=25, compress=False, max_msg_size=256*1024)
        sessions.add(ws)
        try:
            await ws.prepare(request)
            await Audio(engine, scheduler, ws).run()
        except (ConnectionError, asyncio.CancelledError):
            raise
        except (ModelUnavailable, web.HTTPTooManyRequests, ValueError) as exc:
            if not ws.prepared:
                raise
            if isinstance(exc, ModelUnavailable):
                code, message = "model_unavailable", "请检查主机语音模型和运行环境"
            elif isinstance(exc, web.HTTPTooManyRequests):
                code, message = "busy", "主机繁忙，请稍后重试"
            else:
                code, message = "invalid_input", "请检查音频格式和语种"
            if not ws.closed:
                await ws.send_json({"type": "error", "code": code, "message": message})
        finally:
            sessions.discard(ws)
            if ws.prepared:
                await ws.close()
        return ws

    async def shutdown(app):
        for ws in tuple(sessions):
            await ws.close(code=1001)
        scheduler.shutdown()

    app.on_shutdown.append(shutdown)
    app.add_routes([web.get("/v1/health", health), web.post("/v1/pair", pair),
                    web.get("/v1/capabilities", capabilities), web.get("/v1/models", models),
                    web.post("/v1/translate", translate), web.get("/v1/speech", speech)])
    return app


def main():
    cli = argparse.ArgumentParser(description="PureLive 局域网翻译主机")
    cli.add_argument("--bind", default="127.0.0.1")
    cli.add_argument("--port", type=int, default=18765)
    cli.add_argument("--cert")
    cli.add_argument("--key")
    cli.add_argument("--advertise", metavar="NAME", help="启用 Bonjour 并发布与证书匹配的 NAME.local")
    cli.add_argument("--pair", action="store_true", help="在本机终端生成一次性配对码")
    cli.add_argument("--revoke-all", action="store_true")
    cli.add_argument("--whisper", metavar="ASR_DIR")
    cli.add_argument("--mt", nargs=3, action="append", metavar=("SRC:DST", "MODEL", "TOKENIZER"))
    cli.add_argument("--device", choices=("cpu", "cuda"), default="cpu")
    cli.add_argument("--threads", type=int, choices=range(1, 17), default=2)
    args = cli.parse_args()
    pairing = Pairing(Path.home() / ".purelive-companion" / "devices.json")
    if args.revoke_all:
        pairing.revoke_all()
        print("已撤销全部设备。请重新启动主机。")
        return
    if not args.whisper or not args.mt:
        cli.error("请指定本地 --whisper 目录和至少一个 --mt 语言对")
    if args.pair and not sys.stdout.isatty():
        cli.error("请在本机交互终端配对")
    ip = ipaddress.IPv4Address(args.bind)
    if not 0 < args.port < 65536:
        cli.error("端口超出范围")
    lan = any(ip in ipaddress.ip_network(net) for net in
              ("192.168.0.0/16", "172.16.0.0/12", "10.0.0.0/8"))
    if not ip.is_loopback and not lan:
        cli.error("请选择本机回环或具体的局域网 IPv4 地址")
    if bool(args.key) != bool(args.cert) or (lan and not args.cert):
        cli.error("局域网模式需要同时配置 --cert 和 --key")
    if args.advertise and (not lan or not re.fullmatch(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", args.advertise)):
        cli.error("仅局域网可发布服务。主机名请使用小写字母、数字与中间短横线")
    ctx = None
    if args.cert:
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.minimum_version = ssl.TLSVersion.TLSv1_2
        ctx.load_cert_chain(args.cert, args.key)
    engine = Engine(args.whisper, args.mt, args.device, args.threads)
    app = application(engine, pairing)
    hostname = args.advertise + ".local" if args.advertise else str(ip)
    endpoint = f"{'https' if ctx else 'http'}://{hostname}:{args.port}"

    def offer():
        pin, ticket = pairing.begin()
        print(f"主机地址 {endpoint}\n一次性配对码 {pin}（120 秒内有效，最多 5 次尝试）")
        if lan:
            import qrcode
            qr = qrcode.QRCode(border=4)
            qr.add_data("purelive-companion://pair?" + urlencode({"endpoint": endpoint}) +
                        "#" + ticket)
            qr.make(fit=True)
            try:
                qr.print_ascii(invert=True)
            except UnicodeEncodeError:
                print("当前终端不支持二维码显示，请手动输入配对码。")

    async def serve():
        runner = web.AppRunner(app, access_log=None, handler_cancellation=True,
                               shutdown_timeout=5)
        await runner.setup()
        publisher = None
        try:
            site = web.TCPSite(runner, host=str(ip), port=args.port, ssl_context=ctx)
            await site.start()
            if args.advertise:
                from zeroconf.asyncio import AsyncServiceInfo, AsyncZeroconf
                publisher = AsyncZeroconf(interfaces=[str(ip)])
                info = AsyncServiceInfo(
                    GROUP, f"{args.advertise}.{GROUP}", port=args.port,
                    server=hostname + ".", addresses=[ip.packed],
                    properties={"name": args.advertise, "ip": str(ip)},
                )
                await publisher.async_register_service(info)
            print(f"PureLive Companion {VERSION}   {endpoint}")
            if args.pair:
                offer()
            if sys.stdin.isatty() and sys.stdout.isatty():
                print("输入 p 并回车可重新配对，Ctrl+C 关闭服务。")
                loop = asyncio.get_running_loop()

                def handle_console():
                    for line in sys.stdin:
                        if line.strip().lower() == "p" and not loop.is_closed():
                            loop.call_soon_threadsafe(offer)

                threading.Thread(target=handle_console, daemon=True).start()
            await asyncio.Event().wait()
        finally:
            try:
                if publisher:
                    await publisher.async_unregister_all_services()
                    await publisher.async_close()
            finally:
                await runner.cleanup()

    try:
        asyncio.run(serve())
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()

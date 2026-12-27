#!/usr/bin/env python3
"""On-demand auto-wake + turn-compacting sliding-window OpenAI-compatible HTTP proxy for pi-tek.

Features:
- Listens on 127.0.0.1:18082 with 0 MB llama-server RAM when idle (~14 MiB Python proxy).
- Serves /health and /v1/models without waking llama-server.
- Auto-detects physical CPU cores (1 logical thread per physical core) to prevent SMT/HT prefill
  regression on legacy AVX1 CPUs while scaling cleanly to modern multicore machines.
- Applies our empirically optimal CPU flags: -fa on -ctk q8_0 -ctv q8_0 -cram 256 -ub 256 -rea off.
- Compacts older multi-turn tool logs via a Turn-Compacting Sliding Window so context stays fast.
- Auto-stops llama-server after 300s (configurable via PI_TEK_IDLE_SEC) -> back to 0 MB model RAM.
"""

from __future__ import annotations

import asyncio
import glob
import json
import os
import re
import shutil
import signal
import subprocess
import time
import urllib.request
from typing import Any, Dict, List, Optional, Tuple

LISTEN_HOST = os.environ.get("PI_TEK_HOST", "127.0.0.1")
LISTEN_PORT = int(os.environ.get("PI_TEK_PROXY_PORT", "18082"))
BACKEND_HOST = "127.0.0.1"
BACKEND_PORT = int(os.environ.get("PI_TEK_BACKEND_PORT", "18083"))
IDLE_TIMEOUT_SEC = float(os.environ.get("PI_TEK_IDLE_SEC", "300"))
BOOT_TIMEOUT_SEC = float(os.environ.get("PI_TEK_BOOT_TIMEOUT", "60"))
MAX_HISTORY_TURNS = int(os.environ.get("PI_TEK_MAX_TURNS", "3"))
CTX_SIZE = int(os.environ.get("PI_TEK_CTX", "8192"))

LLAMA_SERVER = os.environ.get("PI_TEK_LLAMA_SERVER") or shutil.which("llama-server") or os.path.expanduser("~/.local/bin/llama-server")
MODEL_PATH = os.environ.get(
    "PI_TEK_MODEL",
    os.path.expanduser("~/models/pi-tek/LFM3-1.7B-Q4_K_M.gguf"),
)
MODEL_ID = os.environ.get("PI_TEK_MODEL_ID", "lfm3-1.7b-tek")
LLAMA_LOG = os.environ.get("PI_TEK_LLAMA_LOG", "/tmp/pi-tek-proxy-llama.log")

HEALTH_BODY = json.dumps({"status": "ok", "proxy": "pi-tek-ondemand"}).encode("utf-8")
MODELS_BODY = json.dumps({
    "object": "list",
    "data": [{
        "id": MODEL_ID,
        "object": "model",
        "owned_by": "llamacpp",
        "meta": {"n_ctx": CTX_SIZE, "model": os.path.basename(MODEL_PATH)},
    }],
}).encode("utf-8")


def log(msg: str) -> None:
    print(f"[pi-tek-proxy {time.strftime('%H:%M:%S')}] {msg}", flush=True)


def detect_physical_cpus() -> Tuple[List[int], str]:
    """Return one logical CPU id per physical core (avoids HT prefill contention) + hex bitmask."""
    seen_cores = set()
    chosen: List[int] = []
    cpu_dirs = sorted(
        glob.glob("/sys/devices/system/cpu/cpu[0-9]*"),
        key=lambda p: int(os.path.basename(p)[3:]),
    )
    for d in cpu_dirs:
        cid = int(os.path.basename(d)[3:])
        pkg_f = os.path.join(d, "topology", "physical_package_id")
        core_f = os.path.join(d, "topology", "core_id")
        try:
            key = (open(pkg_f).read().strip(), open(core_f).read().strip())
        except Exception:
            key = ("0", str(cid))
        if key not in seen_cores:
            seen_cores.add(key)
            chosen.append(cid)

    if not chosen:
        n = max(1, (os.cpu_count() or 2) // 2)
        chosen = list(range(n))

    env_threads = os.environ.get("PI_TEK_THREADS")
    if env_threads and env_threads.isdigit():
        chosen = chosen[: max(1, int(env_threads))]
    else:
        # Cap default at 8 physical cores so tiny 1.7B models do not suffer OpenMP overhead
        chosen = chosen[:8]

    mask = 0
    for c in chosen:
        if c < 64:
            mask |= (1 << c)
    return chosen, hex(mask)


VOICE_ATTACH_RE = re.compile(
    r"\n*Telegram attachments were saved locally:\n(?:- [^\n]*-voice-[^\n]*\.ogg\n?)+",
    re.IGNORECASE,
)
TG_SUFFIX_RE = re.compile(
    r"\n*Telegram bridge extension is active\.[\s\S]*?(?=\nCurrent date:|$)",
    re.IGNORECASE,
)


def sanitize_telegram_messages(messages: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
    """Strip voice-note .ogg temp path distractors & compact verbose Telegram suffix."""
    cleaned: List[Dict[str, Any]] = []
    for m in messages:
        m = dict(m)
        role = m.get("role")
        content = m.get("content")
        if role == "system" and isinstance(content, str) and "Telegram bridge extension is active" in content:
            m["content"] = TG_SUFFIX_RE.sub(
                "\nTelegram mode active: messages prefixed [telegram]; use `telegram_attach` only if asked to send a file.",
                content,
            )
        elif role == "user":
            if isinstance(content, str):
                new_c = VOICE_ATTACH_RE.sub("", content).strip()
                if new_c:
                    m["content"] = new_c
            elif isinstance(content, list):
                new_parts = []
                for p in content:
                    if isinstance(p, dict) and p.get("type") == "text" and isinstance(p.get("text"), str):
                        t = VOICE_ATTACH_RE.sub("", p["text"]).strip()
                        if t:
                            new_parts.append({**p, "text": t})
                    else:
                        new_parts.append(p)
                if new_parts:
                    m["content"] = new_parts
        cleaned.append(m)
    return cleaned


def trim_messages_sliding_window(messages: List[Dict[str, Any]], max_user_turns: int = MAX_HISTORY_TURNS) -> List[Dict[str, Any]]:
    """Keep system prompt + compacted older (user, final_reply) pairs + full active turn."""
    if not messages:
        return messages
    sys_msgs, rest = [], []
    for m in messages:
        if m.get("role") == "system" and not rest:
            sys_msgs.append(m)
        else:
            rest.append(m)
    user_indices = [i for i, m in enumerate(rest) if m.get("role") == "user"]
    if not user_indices:
        return messages

    turns = []
    for idx, start in enumerate(user_indices):
        end = user_indices[idx + 1] if idx + 1 < len(user_indices) else len(rest)
        turns.append(rest[start:end])

    active_turn = turns[-1]
    clean_older: List[List[Dict[str, Any]]] = []
    for t in turns[:-1]:
        u_msg = t[0]
        final_asst = None
        for m in reversed(t[1:]):
            if m.get("role") == "assistant" and not m.get("tool_calls"):
                c = m.get("content")
                if isinstance(c, str) and c.strip():
                    final_asst = {"role": "assistant", "content": c.strip()[:450]}
                    break
        if final_asst is not None:
            clean_older.append([u_msg, final_asst])

    kept_older = clean_older[-(max(0, max_user_turns - 1)):] if max_user_turns > 1 else []
    out = list(sys_msgs)
    for pair in kept_older:
        out.extend(pair)
    out.extend(active_turn)
    return out


class LlamaManager:
    def __init__(self) -> None:
        self.proc: Optional[subprocess.Popen[bytes]] = None
        self.lock = asyncio.Lock()
        self.in_flight = 0
        self.last_activity = 0.0
        self.phys_cpus, self.cpu_mask = detect_physical_cpus()

    def _is_alive(self) -> bool:
        return self.proc is not None and self.proc.poll() is None

    def _backend_healthy(self) -> bool:
        try:
            with urllib.request.urlopen(f"http://{BACKEND_HOST}:{BACKEND_PORT}/health", timeout=1.0) as r:
                return r.status == 200
        except Exception:
            return False

    async def ensure_running(self) -> None:
        async with self.lock:
            self.last_activity = time.monotonic()
            if self._is_alive() and self._backend_healthy():
                return
            await self._stop_unlocked()
            if not os.path.isfile(MODEL_PATH):
                raise FileNotFoundError(f"Model GGUF not found: {MODEL_PATH}")
            if not os.path.isfile(LLAMA_SERVER):
                raise FileNotFoundError(f"llama-server binary not found: {LLAMA_SERVER}")

            n_t = str(len(self.phys_cpus))
            cpu_list = ",".join(str(c) for c in self.phys_cpus)
            cmd: List[str] = []
            if shutil.which("taskset"):
                cmd += ["taskset", "-c", cpu_list]
            cmd += [
                LLAMA_SERVER,
                "-m", MODEL_PATH,
                "--alias", MODEL_ID,
                "-t", n_t, "--threads-batch", n_t,
                "-c", str(CTX_SIZE),
                "-fa", "on", "-ctk", "q8_0", "-ctv", "q8_0",
                "-cram", "256",
                "-b", "512", "-ub", "256",
                "-np", "1", "--jinja",
                "-rea", "off", "--reasoning-budget", "0", "--no-reasoning-preserve",
                "--temp", "0.1", "--top-k", "50", "--repeat-penalty", "1.1",
                "--host", BACKEND_HOST, "--port", str(BACKEND_PORT),
            ]
            if self.cpu_mask != "0x0":
                cmd += ["--cpu-mask", self.cpu_mask, "--cpu-strict", "1", "--cpu-mask-batch", self.cpu_mask, "--cpu-strict-batch", "1"]

            log(f"Waking llama-server ({os.path.basename(MODEL_PATH)}, cpus={cpu_list}, mask={self.cpu_mask}) on :{BACKEND_PORT}...")
            lf = open(LLAMA_LOG, "wb")
            env = dict(os.environ, OMP_NUM_THREADS=n_t)
            self.proc = subprocess.Popen(cmd, stdout=lf, stderr=lf, env=env, start_new_session=True)
            t0 = time.monotonic()
            while time.monotonic() - t0 < BOOT_TIMEOUT_SEC:
                if self.proc.poll() is not None:
                    raise RuntimeError(f"llama-server exited early rc={self.proc.returncode} (see {LLAMA_LOG})")
                if self._backend_healthy():
                    log(f"llama-server ready in {time.monotonic()-t0:.2f}s (pid={self.proc.pid})")
                    self.last_activity = time.monotonic()
                    return
                await asyncio.sleep(0.2)
            await self._stop_unlocked()
            raise TimeoutError("llama-server boot timeout")

    async def _stop_unlocked(self) -> None:
        if self.proc is None:
            return
        pid = self.proc.pid
        try:
            os.killpg(pid, signal.SIGTERM)
            for _ in range(25):
                if self.proc.poll() is not None:
                    break
                await asyncio.sleep(0.1)
            if self.proc.poll() is None:
                os.killpg(pid, signal.SIGKILL)
        except Exception:
            pass
        self.proc = None
        log(f"Stopped idle llama-server (pid={pid}) -> 0 MB model RAM.")

    async def stop(self) -> None:
        async with self.lock:
            await self._stop_unlocked()

    async def reaper_loop(self) -> None:
        while True:
            await asyncio.sleep(15)
            if self._is_alive() and self.in_flight == 0:
                idle = time.monotonic() - self.last_activity
                if idle >= IDLE_TIMEOUT_SEC:
                    log(f"Idle {idle:.0f}s >= {IDLE_TIMEOUT_SEC:.0f}s, putting llama-server to sleep...")
                    await self.stop()


MANAGER = LlamaManager()


async def read_http_request(reader: asyncio.StreamReader):
    header_bytes = await reader.readuntil(b"\r\n\r\n")
    lines = header_bytes.decode("latin-1").split("\r\n")
    parts = lines[0].split(" ")
    method, path = parts[0], parts[1]
    headers: Dict[str, str] = {}
    for line in lines[1:]:
        if ":" in line:
            k, v = line.split(":", 1)
            headers[k.strip().lower()] = v.strip()

    body = b""
    if headers.get("transfer-encoding", "").lower() == "chunked":
        chunks = []
        while True:
            sz_line = await reader.readline()
            sz = int(sz_line.strip().split(b";")[0], 16)
            if sz == 0:
                await reader.readline()
                break
            chunks.append(await reader.readexactly(sz))
            await reader.readexactly(2)
        body = b"".join(chunks)
    elif "content-length" in headers:
        cl = int(headers["content-length"])
        if cl > 0:
            body = await reader.readexactly(cl)
    return method, path, headers, body


def write_json(writer: asyncio.StreamWriter, status: int, body: bytes) -> None:
    reason = "OK" if status == 200 else "Error"
    resp = (
        f"HTTP/1.1 {status} {reason}\r\n"
        f"Content-Type: application/json\r\n"
        f"Content-Length: {len(body)}\r\n"
        f"Connection: close\r\n\r\n"
    ).encode("latin-1") + body
    writer.write(resp)


async def handle_client(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
    try:
        method, path, headers, body = await asyncio.wait_for(read_http_request(reader), timeout=30.0)
    except Exception:
        writer.close()
        return

    try:
        if method == "GET" and path.split("?")[0] == "/health":
            write_json(writer, 200, HEALTH_BODY)
            await writer.drain()
            return
        if method == "GET" and path.split("?")[0] == "/v1/models":
            write_json(writer, 200, MODELS_BODY)
            await writer.drain()
            return

        if method == "POST" and path.startswith("/v1/chat/completions") and body:
            try:
                payload = json.loads(body.decode("utf-8"))
                msgs = payload.get("messages")
                if isinstance(msgs, list):
                    cleaned = sanitize_telegram_messages(msgs)
                    trimmed = trim_messages_sliding_window(cleaned, MAX_HISTORY_TURNS)
                    if trimmed != msgs:
                        if len(trimmed) < len(msgs):
                            log(f"Sliding-window compacted messages: {len(msgs)} -> {len(trimmed)}")
                        payload["messages"] = trimmed
                        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            except Exception as e:
                log(f"WARN: payload trim skipped: {e}")

        MANAGER.in_flight += 1
        try:
            await MANAGER.ensure_running()
            b_reader, b_writer = await asyncio.open_connection(BACKEND_HOST, BACKEND_PORT)
            try:
                out_hdrs = [
                    f"{method} {path} HTTP/1.1",
                    f"Host: {BACKEND_HOST}:{BACKEND_PORT}",
                    f"Content-Length: {len(body)}",
                    "Connection: close",
                ]
                for k in ("content-type", "accept", "authorization"):
                    if k in headers:
                        out_hdrs.append(f"{k}: {headers[k]}")
                b_writer.write(("\r\n".join(out_hdrs) + "\r\n\r\n").encode("latin-1") + body)
                await b_writer.drain()

                while True:
                    chunk = await b_reader.read(16384)
                    if not chunk:
                        break
                    MANAGER.last_activity = time.monotonic()
                    writer.write(chunk)
                    await writer.drain()
            finally:
                b_writer.close()
                try:
                    await b_writer.wait_closed()
                except Exception:
                    pass
        finally:
            MANAGER.in_flight = max(0, MANAGER.in_flight - 1)
            MANAGER.last_activity = time.monotonic()
    except Exception as e:
        log(f"Proxy error on {method} {path}: {e}")
        try:
            err_body = json.dumps({"error": {"message": str(e), "type": "proxy_error"}}).encode("utf-8")
            write_json(writer, 502, err_body)
            await writer.drain()
        except Exception:
            pass
    finally:
        writer.close()
        try:
            await writer.wait_closed()
        except Exception:
            pass


async def main() -> None:
    server = await asyncio.start_server(handle_client, LISTEN_HOST, LISTEN_PORT)
    reaper = asyncio.create_task(MANAGER.reaper_loop())
    loop = asyncio.get_running_loop()
    stop_ev = asyncio.Event()

    for sig in (signal.SIGINT, signal.SIGTERM):
        loop.add_signal_handler(sig, stop_ev.set)

    log(
        f"Listening on http://{LISTEN_HOST}:{LISTEN_PORT} -> :{BACKEND_PORT} "
        f"(phys_cpus={MANAGER.phys_cpus}, idle={IDLE_TIMEOUT_SEC:.0f}s, window={MAX_HISTORY_TURNS} turns)"
    )
    await stop_ev.wait()
    reaper.cancel()
    server.close()
    await server.wait_closed()
    await MANAGER.stop()


if __name__ == "__main__":
    asyncio.run(main())

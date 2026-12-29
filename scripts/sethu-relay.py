#!/usr/bin/env python3
"""Sethu Relay — a tiny self-hosted TCP splicer for cross-network sync.

Devices connect to the relay and send one preamble line:

    SETHU-RELAY 1 <pairKey> <initiator|acceptor>\n

The relay matches the initiator and acceptor for the same opaque pairKey and
splices their TCP streams byte-for-byte. Sethu's own mutual TLS + pinned
certificates run end-to-end through the splice, so the relay never sees
plaintext. Deploy on any host with a public TCP port (VPS, Fly/Render TCP
service, home server with port forwarding, etc.) and enter host:port in
Settings → Remote Sync on both paired devices.
"""
from __future__ import annotations

import argparse
import asyncio
import contextlib
import logging
import re
import signal
import sys
from typing import Dict, Tuple

PREAMBLE_RE = re.compile(rb"^SETHU-RELAY 1 ([0-9a-f]{64}) (initiator|acceptor)$")

log = logging.getLogger("sethu-relay")


class RelayServer:
    def __init__(self, host: str, port: int, room_timeout: float = 30.0, max_connections: int = 2048):
        self.host = host
        self.port = port
        self.room_timeout = room_timeout
        self.max_connections = max_connections
        self.rooms: Dict[str, Dict[str, Tuple[asyncio.StreamReader, asyncio.StreamWriter]]] = {}
        self._server: asyncio.AbstractServer | None = None
        self._connections = 0
        self._lock = asyncio.Lock()

    async def start(self) -> None:
        self._server = await asyncio.start_server(self.handle_client, self.host, self.port)
        addrs = ", ".join(str(sock.getsockname()) for sock in (self._server.sockets or []))
        log.info("Sethu Relay listening on %s", addrs)

    async def serve_forever(self) -> None:
        if self._server is None:
            await self.start()
        assert self._server is not None
        async with self._server:
            await self._server.serve_forever()

    async def close(self) -> None:
        if self._server is not None:
            self._server.close()
            await self._server.wait_closed()
        # Close any waiting rooms.
        async with self._lock:
            rooms = list(self.rooms.values())
            self.rooms.clear()
        for room in rooms:
            for _reader, writer in room.values():
                writer.close()
                with contextlib.suppress(Exception):
                    await writer.wait_closed()

    async def handle_client(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        self._connections += 1
        if self._connections > self.max_connections:
            writer.close()
            return
        room_key = None
        role = None
        try:
            try:
                line = await asyncio.wait_for(reader.readline(), timeout=10.0)
            except asyncio.TimeoutError:
                return
            if not line.endswith(b"\n") or len(line) > 256:
                return
            match = PREAMBLE_RE.match(line.rstrip(b"\r\n"))
            if not match:
                return
            room_key = match.group(1).decode("ascii")
            role = match.group(2).decode("ascii")
            other_role = "acceptor" if role == "initiator" else "initiator"

            loop = asyncio.get_running_loop()
            partner = None
            waiter: asyncio.Future | None = None
            async with self._lock:
                room = self.rooms.setdefault(room_key, {})
                previous = room.pop(role, None)
                if previous is not None:
                    old_future = previous[2]
                    if not old_future.done():
                        old_future.set_result(None)
                existing = room.get(other_role)
                if existing is not None:
                    room.pop(other_role, None)
                    if not room:
                        self.rooms.pop(room_key, None)
                    partner = (existing[0], existing[1])
                    existing_future = existing[2]
                    if not existing_future.done():
                        existing_future.set_result((reader, writer))
                else:
                    waiter = loop.create_future()
                    room[role] = (reader, writer, waiter)

            if partner is None:
                # Wait for the other side to join (or for this waiter to be
                # replaced by a newer retry / timed out).
                try:
                    partner = await asyncio.wait_for(waiter, timeout=self.room_timeout)
                except asyncio.TimeoutError:
                    partner = None
                if partner is None:
                    async with self._lock:
                        room = self.rooms.get(room_key)
                        if room and room.get(role) is not None and room[role][2] is waiter:
                            room.pop(role, None)
                            if not room:
                                self.rooms.pop(room_key, None)
                    return

            partner_reader, partner_writer = partner
            log.info("Paired room %s… (%s)", room_key[:12], role)
            await self.splice(reader, writer, partner_reader, partner_writer)
        except (ConnectionError, asyncio.IncompleteReadError, asyncio.CancelledError):
            pass
        except Exception as exc:  # pragma: no cover - defensive
            log.debug("Relay client error: %s", exc)
        finally:
            if room_key is not None and role is not None:
                async with self._lock:
                    room = self.rooms.get(room_key)
                    if room and room.get(role) is not None and room[role][0] is reader:
                        entry = room.pop(role, None)
                        if entry is not None and not entry[2].done():
                            entry[2].set_result(None)
                        if not room:
                            self.rooms.pop(room_key, None)
            writer.close()
            with contextlib.suppress(Exception):
                await writer.wait_closed()
            self._connections = max(0, self._connections - 1)

    @staticmethod
    async def splice(
        left_reader: asyncio.StreamReader,
        left_writer: asyncio.StreamWriter,
        right_reader: asyncio.StreamReader,
        right_writer: asyncio.StreamWriter,
    ) -> None:
        async def pipe(src: asyncio.StreamReader, dst: asyncio.StreamWriter) -> None:
            try:
                while True:
                    data = await src.read(65536)
                    if not data:
                        break
                    dst.write(data)
                    await dst.drain()
            except (ConnectionError, asyncio.CancelledError):
                pass
            finally:
                with contextlib.suppress(Exception):
                    if dst.can_write_eof():
                        dst.write_eof()

        tasks = [asyncio.create_task(pipe(left_reader, right_writer)),
                 asyncio.create_task(pipe(right_reader, left_writer))]
        try:
            done, pending = await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
            for task in pending:
                task.cancel()
            await asyncio.gather(*pending, return_exceptions=True)
            for task in done:
                with contextlib.suppress(Exception):
                    task.result()
        finally:
            for writer in (left_writer, right_writer):
                writer.close()


async def _main(args: argparse.Namespace) -> None:
    logging.basicConfig(level=logging.DEBUG if args.verbose else logging.INFO,
                        format="%(asctime)s %(levelname)s %(name)s: %(message)s")
    server = RelayServer(args.host, args.port, room_timeout=args.room_timeout,
                         max_connections=args.max_connections)
    await server.start()
    loop = asyncio.get_running_loop()
    stop = asyncio.Event()
    for sig in (signal.SIGINT, signal.SIGTERM):
        with contextlib.suppress(NotImplementedError):
            loop.add_signal_handler(sig, stop.set)
    await stop.wait()
    await server.close()


def main() -> int:
    parser = argparse.ArgumentParser(description="Sethu Relay (self-hosted cross-network TCP splicer)")
    parser.add_argument("--host", default="0.0.0.0", help="bind address (default 0.0.0.0)")
    parser.add_argument("--port", type=int, default=9443, help="TCP port (default 9443)")
    parser.add_argument("--room-timeout", type=float, default=30.0, help="seconds to wait for peer (default 30)")
    parser.add_argument("--max-connections", type=int, default=2048, help="max concurrent connections")
    parser.add_argument("-v", "--verbose", action="store_true")
    args = parser.parse_args()
    try:
        asyncio.run(_main(args))
    except KeyboardInterrupt:
        return 0
    return 0


if __name__ == "__main__":
    sys.exit(main())

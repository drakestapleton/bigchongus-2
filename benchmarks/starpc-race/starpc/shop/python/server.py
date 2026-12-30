"""Serves the Shop service over loopback TCP, one call per connection."""

from __future__ import annotations

import asyncio
import signal
import sys
from collections.abc import AsyncIterator
from pathlib import Path

# The checkout supplies generated message packages outside the installed wheel.
sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

from shop import shop_pb2
from shop.python.catalog import MAX_ITEM, make_item
from shop.shop_srpc import register_shop
from starpc.server import Server, ServiceRegistry
from starpc.stream import TCPStreamServer


class Catalog:
    """Answers from a table of items that never changes after start."""

    def __init__(self) -> None:
        self._items = {
            item_id: make_item(item_id) for item_id in range(1, MAX_ITEM + 1)
        }

    def _find(self, item_id: int) -> shop_pb2.Item:
        item = self._items.get(item_id)
        if item is None:
            raise LookupError(f"no item {item_id}")
        return item

    async def get_item(self, request: shop_pb2.GetItemRequest) -> shop_pb2.Item:
        return self._find(request.id)

    async def quote(self, request: shop_pb2.QuoteRequest) -> shop_pb2.QuoteReply:
        reply = shop_pb2.QuoteReply(
            customer=request.customer, token_sum=sum(request.token)
        )
        total = 0
        for line in request.lines:
            cents = self._find(line.item_id).price_cents * line.quantity
            reply.lines.add(line=line, cents=cents)
            total += cents
        reply.total_cents = total
        return reply

    async def list_items(
        self, request: shop_pb2.ListItemsRequest
    ) -> AsyncIterator[shop_pb2.Item]:
        first = request.first
        self._find(first)
        items = self._items
        for item_id in range(first, min(first + request.count, MAX_ITEM + 1)):
            yield items[item_id]

    async def add_up(self, requests: AsyncIterator[shop_pb2.Line]) -> shop_pb2.Summary:
        lines = units = total = 0
        async for line in requests:
            quantity = line.quantity
            lines += 1
            units += quantity
            total += self._find(line.item_id).price_cents * quantity
        return shop_pb2.Summary(lines=lines, units=units, total_cents=total)

    async def lookup(
        self, requests: AsyncIterator[shop_pb2.GetItemRequest]
    ) -> AsyncIterator[shop_pb2.Item]:
        async for request in requests:
            yield self._find(request.id)


async def accept_calls(listener: TCPStreamServer, server: Server) -> None:
    """Serve every accepted connection on its own task."""
    calls: set[asyncio.Task[None]] = set()

    def finish(call: asyncio.Task[None]) -> None:
        # A client that drops its connection ends only its own call.
        calls.discard(call)
        if not call.cancelled():
            call.exception()

    while True:
        call = asyncio.create_task(server.serve(await listener.accept()))
        calls.add(call)
        call.add_done_callback(finish)


async def main() -> None:
    registry = ServiceRegistry()
    register_shop(registry, Catalog())
    # The default of 64 would close connections that arrive together in a larger burst.
    async with TCPStreamServer(max_pending_streams=1024) as listener:
        host, port = listener.address
        accepting = asyncio.create_task(accept_calls(listener, Server(registry)))
        loop = asyncio.get_running_loop()
        for sig in (signal.SIGINT, signal.SIGTERM):
            loop.add_signal_handler(sig, accepting.cancel)
        print(f"LISTENING {host}:{port}", flush=True)
        await asyncio.gather(accepting, return_exceptions=True)


if __name__ == "__main__":
    asyncio.run(main())

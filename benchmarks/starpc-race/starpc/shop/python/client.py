"""Checks every Shop method of the server at HOST:PORT."""

from __future__ import annotations

import asyncio
import sys
from collections.abc import AsyncIterator, Awaitable, Iterable
from pathlib import Path
from typing import TypeVar

# The checkout supplies generated message packages outside the installed wheel.
sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

from shop import shop_pb2
from shop.python.catalog import MAX_ITEM, make_item
from shop.shop_srpc import ShopClient
from starpc.call import RemoteCallError
from starpc.client import Client
from starpc.stream import open_tcp_stream

T = TypeVar("T")

# BAD_ID is one past the end of the catalog.
BAD_ID = MAX_ITEM + 1


def check(got: object, want: object) -> None:
    if got != want:
        raise AssertionError(f"got {got!r} want {want!r}")


async def check_refused(method: str, call: Awaitable[object]) -> None:
    try:
        await call
    except RemoteCallError as error:
        print(f"REFUSED {method}: {error}")
    else:
        raise AssertionError(f"{method} accepted an unknown id")


async def each(values: Iterable[T]) -> AsyncIterator[T]:
    for value in values:
        yield value


async def drain(values: AsyncIterator[T]) -> list[T]:
    return [value async for value in values]


async def check_get_item(shop: ShopClient) -> None:
    for item_id in (1, 2, 3, 1234, 10000):
        got = await shop.get_item(shop_pb2.GetItemRequest(id=item_id))
        check(got, make_item(item_id))
    for item_id in (0, BAD_ID):
        request = shop_pb2.GetItemRequest(id=item_id)
        await check_refused("GetItem", shop.get_item(request))


async def check_quote(shop: ShopClient) -> None:
    request = shop_pb2.QuoteRequest(customer="Acme Tools", token=bytes(range(64)))
    want = shop_pb2.QuoteReply(customer="Acme Tools", token_sum=2016)
    for i in range(1, 11):
        line = request.lines.add(item_id=100 * i + 7, quantity=i)
        cents = make_item(line.item_id).price_cents * i
        want.lines.add(line=line, cents=cents)
        want.total_cents += cents
    check(await shop.quote(request), want)

    request.lines.add(item_id=BAD_ID, quantity=1)
    await check_refused("Quote", shop.quote(request))


async def check_list_items(shop: ShopClient) -> None:
    for first, count, want in ((500, 100, 100), (9990, 50, 11), (7, 0, 0)):
        request = shop_pb2.ListItemsRequest(first=first, count=count)
        got = await drain(shop.list_items(request))
        check(got, [make_item(item_id) for item_id in range(first, first + want)])
    request = shop_pb2.ListItemsRequest(first=BAD_ID, count=1)
    await check_refused("ListItems", drain(shop.list_items(request)))


async def check_add_up(shop: ShopClient) -> None:
    lines = [shop_pb2.Line(item_id=37 * i, quantity=i) for i in range(1, 21)]
    want = shop_pb2.Summary(
        lines=20,
        units=210,
        total_cents=sum(
            make_item(line.item_id).price_cents * line.quantity for line in lines
        ),
    )
    check(await shop.add_up(each(lines)), want)

    bad = [shop_pb2.Line(item_id=BAD_ID, quantity=1)]
    await check_refused("AddUp", shop.add_up(each(bad)))


async def check_lookup(shop: ShopClient) -> None:
    requests: asyncio.Queue[shop_pb2.GetItemRequest | None] = asyncio.Queue()

    async def pending() -> AsyncIterator[shop_pb2.GetItemRequest]:
        while (request := await requests.get()) is not None:
            yield request

    replies = shop.lookup(pending())
    for item_id in (1234, 1, 10000, 77):
        requests.put_nowait(shop_pb2.GetItemRequest(id=item_id))
        check(await anext(replies), make_item(item_id))
    requests.put_nowait(None)
    check(await drain(replies), [])

    bad = [shop_pb2.GetItemRequest(id=BAD_ID)]
    await check_refused("Lookup", drain(shop.lookup(each(bad))))


async def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("usage: client.py HOST:PORT")
    host, port = sys.argv[1].rsplit(":", 1)
    shop = ShopClient(Client(lambda: open_tcp_stream(host, int(port))))
    for name, run in (
        ("GetItem", check_get_item),
        ("Quote", check_quote),
        ("ListItems", check_list_items),
        ("AddUp", check_add_up),
        ("Lookup", check_lookup),
    ):
        await run(shop)
        print(f"{name}: PASSED")
    print("All tests passed.")


if __name__ == "__main__":
    asyncio.run(main())

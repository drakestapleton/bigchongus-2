from __future__ import annotations

import contextlib
from collections.abc import AsyncIterable, AsyncIterator
from typing import Protocol

from shop import (
    shop_pb2 as _github_com_aperturerobotics_starpc_shop_shop_pb2,
)

from starpc.call import Call, CallProtocolError
from starpc.client import Client
from starpc.server import ServiceRegistry
from starpc.service import MethodDescriptor, ServiceDescriptor, bidirectional_bytes

SHOP_SERVICE = ServiceDescriptor(
    "shop.Shop",
    (
        MethodDescriptor(
            "GetItem",
            _github_com_aperturerobotics_starpc_shop_shop_pb2.GetItemRequest,
            _github_com_aperturerobotics_starpc_shop_shop_pb2.Item,
            False,
            False,
        ),
        MethodDescriptor(
            "Quote",
            _github_com_aperturerobotics_starpc_shop_shop_pb2.QuoteRequest,
            _github_com_aperturerobotics_starpc_shop_shop_pb2.QuoteReply,
            False,
            False,
        ),
        MethodDescriptor(
            "ListItems",
            _github_com_aperturerobotics_starpc_shop_shop_pb2.ListItemsRequest,
            _github_com_aperturerobotics_starpc_shop_shop_pb2.Item,
            False,
            True,
        ),
        MethodDescriptor(
            "AddUp",
            _github_com_aperturerobotics_starpc_shop_shop_pb2.Line,
            _github_com_aperturerobotics_starpc_shop_shop_pb2.Summary,
            True,
            False,
        ),
        MethodDescriptor(
            "Lookup",
            _github_com_aperturerobotics_starpc_shop_shop_pb2.GetItemRequest,
            _github_com_aperturerobotics_starpc_shop_shop_pb2.Item,
            True,
            True,
        ),
    ),
)


class ShopClient:
    def __init__(self, client: Client, service: str | None = None) -> None:
        self._client = client
        self._service = service or "shop.Shop"

    async def get_item(
        self, request: _github_com_aperturerobotics_starpc_shop_shop_pb2.GetItemRequest
    ) -> _github_com_aperturerobotics_starpc_shop_shop_pb2.Item:
        call = await self._client.open_call(
            self._service, "GetItem", request.SerializeToString(deterministic=True)
        )
        try:
            data = await call.receive()
            if data is None:
                raise CallProtocolError("missing unary response")
            response = _github_com_aperturerobotics_starpc_shop_shop_pb2.Item()
            response.ParseFromString(data)
            if await call.receive() is not None:
                raise CallProtocolError("extra unary response")
            return response
        finally:
            await call.aclose()

    async def quote(
        self, request: _github_com_aperturerobotics_starpc_shop_shop_pb2.QuoteRequest
    ) -> _github_com_aperturerobotics_starpc_shop_shop_pb2.QuoteReply:
        call = await self._client.open_call(
            self._service, "Quote", request.SerializeToString(deterministic=True)
        )
        try:
            data = await call.receive()
            if data is None:
                raise CallProtocolError("missing unary response")
            response = _github_com_aperturerobotics_starpc_shop_shop_pb2.QuoteReply()
            response.ParseFromString(data)
            if await call.receive() is not None:
                raise CallProtocolError("extra unary response")
            return response
        finally:
            await call.aclose()

    async def list_items(
        self,
        request: _github_com_aperturerobotics_starpc_shop_shop_pb2.ListItemsRequest,
    ) -> AsyncIterator[_github_com_aperturerobotics_starpc_shop_shop_pb2.Item]:
        call = await self._client.open_call(
            self._service, "ListItems", request.SerializeToString(deterministic=True)
        )
        try:
            while True:
                data = await call.receive()
                if data is None:
                    return
                response = _github_com_aperturerobotics_starpc_shop_shop_pb2.Item()
                response.ParseFromString(data)
                yield response
        finally:
            await call.aclose()

    async def add_up(
        self,
        requests: AsyncIterable[_github_com_aperturerobotics_starpc_shop_shop_pb2.Line],
    ) -> _github_com_aperturerobotics_starpc_shop_shop_pb2.Summary:
        call = await self._client.open_call(self._service, "AddUp")
        try:
            async for request in requests:
                await call.send(request.SerializeToString(deterministic=True))
            # A failed half-close means the call ended; receive reports its outcome.
            with contextlib.suppress(OSError):
                await call.finish()
            data = await call.receive()
            if data is None:
                raise CallProtocolError("missing client-stream response")
            response = _github_com_aperturerobotics_starpc_shop_shop_pb2.Summary()
            response.ParseFromString(data)
            if await call.receive() is not None:
                raise CallProtocolError("extra client-stream response")
            return response
        finally:
            await call.aclose()

    async def lookup(
        self,
        requests: AsyncIterable[
            _github_com_aperturerobotics_starpc_shop_shop_pb2.GetItemRequest
        ],
    ) -> AsyncIterator[_github_com_aperturerobotics_starpc_shop_shop_pb2.Item]:
        call = await self._client.open_call(self._service, "Lookup")

        async def encoded() -> AsyncIterator[bytes]:
            async for request in requests:
                yield request.SerializeToString(deterministic=True)

        async for data in bidirectional_bytes(call, encoded()):
            response = _github_com_aperturerobotics_starpc_shop_shop_pb2.Item()
            response.ParseFromString(data)
            yield response


class ShopServer(Protocol):
    async def get_item(
        self, request: _github_com_aperturerobotics_starpc_shop_shop_pb2.GetItemRequest
    ) -> _github_com_aperturerobotics_starpc_shop_shop_pb2.Item: ...
    async def quote(
        self, request: _github_com_aperturerobotics_starpc_shop_shop_pb2.QuoteRequest
    ) -> _github_com_aperturerobotics_starpc_shop_shop_pb2.QuoteReply: ...
    def list_items(
        self,
        request: _github_com_aperturerobotics_starpc_shop_shop_pb2.ListItemsRequest,
    ) -> AsyncIterator[_github_com_aperturerobotics_starpc_shop_shop_pb2.Item]: ...
    async def add_up(
        self,
        requests: AsyncIterator[_github_com_aperturerobotics_starpc_shop_shop_pb2.Line],
    ) -> _github_com_aperturerobotics_starpc_shop_shop_pb2.Summary: ...
    def lookup(
        self,
        requests: AsyncIterator[
            _github_com_aperturerobotics_starpc_shop_shop_pb2.GetItemRequest
        ],
    ) -> AsyncIterator[_github_com_aperturerobotics_starpc_shop_shop_pb2.Item]: ...


def register_shop(
    registry: ServiceRegistry, implementation: ShopServer, service: str = "shop.Shop"
) -> None:
    async def get_item_handler(call: Call) -> None:
        first = await call.receive()
        if first is None:
            raise CallProtocolError("missing initial request")
        request = _github_com_aperturerobotics_starpc_shop_shop_pb2.GetItemRequest()
        request.ParseFromString(first)
        response = await implementation.get_item(request)
        await call.send(response.SerializeToString(deterministic=True))

    registry.register(service, "GetItem", get_item_handler)

    async def quote_handler(call: Call) -> None:
        first = await call.receive()
        if first is None:
            raise CallProtocolError("missing initial request")
        request = _github_com_aperturerobotics_starpc_shop_shop_pb2.QuoteRequest()
        request.ParseFromString(first)
        response = await implementation.quote(request)
        await call.send(response.SerializeToString(deterministic=True))

    registry.register(service, "Quote", quote_handler)

    async def list_items_handler(call: Call) -> None:
        first = await call.receive()
        if first is None:
            raise CallProtocolError("missing initial request")
        request = _github_com_aperturerobotics_starpc_shop_shop_pb2.ListItemsRequest()
        request.ParseFromString(first)
        async for response in implementation.list_items(request):
            await call.send(response.SerializeToString(deterministic=True))

    registry.register(service, "ListItems", list_items_handler)

    async def add_up_handler(call: Call) -> None:
        async def requests() -> AsyncIterator[
            _github_com_aperturerobotics_starpc_shop_shop_pb2.Line
        ]:
            while True:
                data = await call.receive()
                if data is None:
                    return
                request = _github_com_aperturerobotics_starpc_shop_shop_pb2.Line()
                request.ParseFromString(data)
                yield request

        response = await implementation.add_up(requests())
        await call.send(response.SerializeToString(deterministic=True))

    registry.register(service, "AddUp", add_up_handler)

    async def lookup_handler(call: Call) -> None:
        async def requests() -> AsyncIterator[
            _github_com_aperturerobotics_starpc_shop_shop_pb2.GetItemRequest
        ]:
            while True:
                data = await call.receive()
                if data is None:
                    return
                request = (
                    _github_com_aperturerobotics_starpc_shop_shop_pb2.GetItemRequest()
                )
                request.ParseFromString(data)
                yield request

        async for response in implementation.lookup(requests()):
            await call.send(response.SerializeToString(deterministic=True))

    registry.register(service, "Lookup", lookup_handler)

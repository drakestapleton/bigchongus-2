from collections.abc import AsyncIterable, AsyncIterator
from typing import Protocol

from shop import (
    shop_pb2 as _github_com_aperturerobotics_starpc_shop_shop_pb2,
)

from starpc.client import Client
from starpc.server import ServiceRegistry
from starpc.service import ServiceDescriptor

SHOP_SERVICE: ServiceDescriptor

class ShopClient:
    def __init__(self, client: Client, service: str | None = None) -> None: ...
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
        requests: AsyncIterable[_github_com_aperturerobotics_starpc_shop_shop_pb2.Line],
    ) -> _github_com_aperturerobotics_starpc_shop_shop_pb2.Summary: ...
    def lookup(
        self,
        requests: AsyncIterable[
            _github_com_aperturerobotics_starpc_shop_shop_pb2.GetItemRequest
        ],
    ) -> AsyncIterator[_github_com_aperturerobotics_starpc_shop_shop_pb2.Item]: ...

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
) -> None: ...

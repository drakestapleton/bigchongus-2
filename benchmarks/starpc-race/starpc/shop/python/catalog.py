"""The catalog rule that the server and the client share."""

from __future__ import annotations

from shop import shop_pb2

# MAX_ITEM is the highest item id; ids start at 1.
MAX_ITEM = 10_000


def make_item(item_id: int) -> shop_pb2.Item:
    """Build the item with the id."""
    return shop_pb2.Item(
        id=item_id,
        name=f"Item {item_id}",
        price_cents=100 + (item_id * 7919) % 99900,
        stock=(item_id * 31) % 201 - 100,
        kind=shop_pb2.Kind.Name(item_id % 3 + 1),
        tags=[f"t{item_id % 10}", f"shelf-{item_id % 100}"],
        weight_kg=item_id * 0.25,
        active=item_id % 2 == 0,
        related=[item_id + 1, item_id + 2, item_id + 300],
    )

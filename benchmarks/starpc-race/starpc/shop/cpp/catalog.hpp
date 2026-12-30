#pragma once

/* The catalog rule that the server and the client share. */

#include "shop/shop.pb.h"

#include <cstdint>
#include <string>

namespace shop {

/* max_item is the highest item id; ids start at 1. */
constexpr uint32_t max_item = 10000;

/* MakeItem builds the item with the id. */
inline Item MakeItem(uint32_t id)
{
	Item item;
	item.set_id(id);
	item.set_name("Item " + std::to_string(id));
	item.set_price_cents(100 + (uint64_t{id} * 7919) % 99900);
	item.set_stock(static_cast<int32_t>((id * 31) % 201) - 100);
	item.set_kind(static_cast<Kind>(id % 3 + 1));
	item.add_tags("t" + std::to_string(id % 10));
	item.add_tags("shelf-" + std::to_string(id % 100));
	item.set_weight_kg(id * 0.25);
	item.set_active(id % 2 == 0);
	item.add_related(id + 1);
	item.add_related(id + 2);
	item.add_related(id + 300);
	return item;
}

} // namespace shop

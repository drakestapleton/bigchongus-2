import type { Item } from '../shop.pb.js'

// MAX_ITEM is the highest item id; ids start at 1.
export const MAX_ITEM = 10_000

// makeItem builds the item with the id.
export function makeItem(id: number) {
  return {
    id,
    name: `Item ${id}`,
    priceCents: BigInt(100 + ((id * 7919) % 99900)),
    stock: ((id * 31) % 201) - 100,
    kind: (id % 3) + 1,
    tags: [`t${id % 10}`, `shelf-${id % 100}`],
    weightKg: id * 0.25,
    active: id % 2 === 0,
    related: [id + 1, id + 2, id + 300],
  } satisfies Item
}

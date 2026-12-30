//! Generated Shop messages and service, with the catalog rule they share.

#[allow(dead_code)]
mod gen {
    include!("../../shop.pb.rs");
    include!("../../shop_srpc.pb.rs");
}

pub use gen::*;

/// The highest item id; ids start at 1.
pub const MAX_ITEM: u32 = 10_000;

/// Builds the item with the id.
pub fn make_item(id: u32) -> Item {
    Item {
        id,
        name: format!("Item {id}"),
        price_cents: 100 + (u64::from(id) * 7919) % 99_900,
        stock: ((id * 31) % 201) as i32 - 100,
        kind: (id % 3 + 1) as i32,
        tags: vec![format!("t{}", id % 10), format!("shelf-{}", id % 100)],
        weight_kg: f64::from(id) * 0.25,
        active: id % 2 == 0,
        related: vec![id + 1, id + 2, id + 300],
    }
}

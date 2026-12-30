//! Checks every Shop method of the server at HOST:PORT.

use std::sync::Arc;

use async_trait::async_trait;
use shop::{
    make_item, GetItemRequest, Item, Line, ListItemsRequest, QuoteReply, QuoteRequest, QuotedLine,
    ShopClient, ShopClientImpl, Summary, MAX_ITEM, SHOP_SERVICE_ID,
};
use starpc::client::{Client, OpenStream, PacketReceiver, SrpcClient};
use starpc::rpc::PacketWriter;
use starpc::transport::create_packet_channel;
use starpc::{Error, Result, Stream, StreamExt};
use tokio::net::TcpStream;

/// One past the end of the catalog.
const BAD_ID: u32 = MAX_ITEM + 1;

/// Opens a new TCP connection per call.
struct Opener {
    addr: String,
}

#[async_trait]
impl OpenStream for Opener {
    async fn open_stream(&self) -> Result<(Arc<dyn PacketWriter>, PacketReceiver)> {
        let socket = TcpStream::connect(&self.addr).await?;
        socket.set_nodelay(true)?;
        let (read, write) = tokio::io::split(socket);
        Ok(create_packet_channel(read, write))
    }
}

fn check<T: PartialEq + std::fmt::Debug>(got: T, want: T) -> Result<()> {
    if got == want {
        return Ok(());
    }
    Err(Error::remote(format!("got {got:?} want {want:?}")))
}

/// Requires a failed call that is not merely the end of a stream.
fn check_refused<T>(method: &str, result: Result<T>) -> Result<()> {
    match result {
        Ok(_) | Err(Error::StreamClosed) => {
            Err(Error::remote(format!("{method} accepted an unknown id")))
        }
        Err(error) => {
            println!("REFUSED {method}: {error}");
            Ok(())
        }
    }
}

async fn test_get_item(shop: &dyn ShopClient) -> Result<()> {
    for id in [1, 2, 3, 1234, 10_000] {
        check(shop.get_item(&GetItemRequest { id }).await?, make_item(id))?;
    }
    for id in [0, BAD_ID] {
        check_refused("GetItem", shop.get_item(&GetItemRequest { id }).await)?;
    }
    Ok(())
}

async fn test_quote(shop: &dyn ShopClient) -> Result<()> {
    let mut request = QuoteRequest {
        customer: "Acme Tools".into(),
        lines: Vec::new(),
        token: (0..64).collect(),
    };
    let mut want = QuoteReply {
        customer: "Acme Tools".into(),
        token_sum: (0..64).sum(),
        ..Default::default()
    };
    for i in 1..=10 {
        let line = Line {
            item_id: 100 * i + 7,
            quantity: i,
        };
        let cents = make_item(line.item_id).price_cents * u64::from(i);
        request.lines.push(line);
        want.lines.push(QuotedLine {
            line: Some(line),
            cents,
        });
        want.total_cents += cents;
    }
    check(shop.quote(&request).await?, want)?;

    request.lines.push(Line {
        item_id: BAD_ID,
        quantity: 1,
    });
    check_refused("Quote", shop.quote(&request).await)
}

async fn test_list_items(shop: &dyn ShopClient) -> Result<()> {
    for (first, count, want) in [(500, 100, 100), (9990, 50, 11), (7, 0, 0)] {
        let stream = shop.list_items(&ListItemsRequest { first, count }).await?;
        let mut items: Vec<Item> = Vec::new();
        loop {
            match stream.recv().await {
                Ok(item) => items.push(item),
                Err(Error::StreamClosed) => break,
                Err(error) => return Err(error),
            }
        }
        check(items, (first..first + want).map(make_item).collect())?;
        let _ = stream.close().await;
    }
    let stream = shop
        .list_items(&ListItemsRequest {
            first: BAD_ID,
            count: 1,
        })
        .await?;
    check_refused("ListItems", stream.recv().await)
}

async fn test_add_up(shop: &dyn ShopClient) -> Result<()> {
    let stream = shop.add_up().await?;
    let mut want = Summary::default();
    for i in 1..=20 {
        let line = Line {
            item_id: 37 * i,
            quantity: i,
        };
        stream.send(&line).await?;
        want.lines += 1;
        want.units += u64::from(i);
        want.total_cents += make_item(37 * i).price_cents * u64::from(i);
    }
    check(stream.close_and_recv().await?, want)?;

    let stream = shop.add_up().await?;
    let line = Line {
        item_id: BAD_ID,
        quantity: 1,
    };
    stream.send(&line).await?;
    check_refused("AddUp", stream.close_and_recv().await)
}

async fn test_lookup(shop: &dyn ShopClient, client: &SrpcClient<Opener>) -> Result<()> {
    // The generated stream cannot half-close, so this call uses the stream beneath it.
    let stream = client.new_stream(SHOP_SERVICE_ID, "Lookup", None).await?;
    for id in [1234, 1, 10_000, 77] {
        stream.msg_send(&GetItemRequest { id }).await?;
        check(stream.msg_recv().await?, make_item(id))?;
    }
    stream.close_send().await?;
    match stream.msg_recv::<Item>().await {
        Err(Error::StreamClosed) => {}
        other => return Err(Error::remote(format!("want end of stream, got {other:?}"))),
    }
    let _ = stream.close().await;

    let stream = shop.lookup().await?;
    stream.send(&GetItemRequest { id: BAD_ID }).await?;
    check_refused("Lookup", stream.recv().await)
}

async fn run(shop: &dyn ShopClient, client: &SrpcClient<Opener>) -> Result<()> {
    test_get_item(shop).await?;
    println!("GetItem: PASSED");
    test_quote(shop).await?;
    println!("Quote: PASSED");
    test_list_items(shop).await?;
    println!("ListItems: PASSED");
    test_add_up(shop).await?;
    println!("AddUp: PASSED");
    test_lookup(shop, client).await?;
    println!("Lookup: PASSED");
    Ok(())
}

#[tokio::main]
async fn main() {
    let addr = std::env::args()
        .nth(1)
        .expect("usage: shop-client HOST:PORT");
    let client = SrpcClient::new(Opener { addr: addr.clone() });
    let shop = ShopClientImpl::new(SrpcClient::new(Opener { addr }));
    if let Err(error) = run(&shop, &client).await {
        eprintln!("failed: {error}");
        std::process::exit(1);
    }
    println!("All tests passed.");
}

//! Serves the Shop service over loopback TCP, one call per connection.

use std::sync::Arc;

use async_trait::async_trait;
use shop::{
    make_item, GetItemRequest, Item, Line, ListItemsRequest, QuoteReply, QuoteRequest, QuotedLine,
    ShopHandler, ShopServer, Summary, MAX_ITEM,
};
use starpc::{Error, Mux, Result, Server, Stream, StreamExt};
use tokio::net::TcpListener;

/// Answers from a catalog that never changes after start.
struct Catalog {
    /// Holds item `id` at index `id - 1`.
    items: Vec<Item>,
}

impl Catalog {
    fn new() -> Self {
        Self {
            items: (1..=MAX_ITEM).map(make_item).collect(),
        }
    }

    fn find(&self, id: u32) -> Result<&Item> {
        (id as usize)
            .checked_sub(1)
            .and_then(|index| self.items.get(index))
            .ok_or_else(|| Error::remote(format!("no item {id}")))
    }
}

#[async_trait]
impl ShopServer for Catalog {
    async fn get_item(&self, _context: &starpc::Context, request: GetItemRequest) -> Result<Item> {
        self.find(request.id).cloned()
    }

    async fn quote(&self, _context: &starpc::Context, request: QuoteRequest) -> Result<QuoteReply> {
        let mut total_cents = 0;
        let mut lines = Vec::with_capacity(request.lines.len());
        for line in request.lines {
            let cents = self.find(line.item_id)?.price_cents * u64::from(line.quantity);
            total_cents += cents;
            lines.push(QuotedLine {
                line: Some(line),
                cents,
            });
        }
        Ok(QuoteReply {
            customer: request.customer,
            lines,
            total_cents,
            token_sum: request.token.iter().map(|&byte| u64::from(byte)).sum(),
        })
    }

    async fn list_items(&self, request: ListItemsRequest, stream: Box<dyn Stream>) -> Result<()> {
        self.find(request.first)?;
        let rest = &self.items[request.first as usize - 1..];
        for item in rest.iter().take(request.count as usize) {
            stream.msg_send(item).await?;
        }
        Ok(())
    }

    async fn add_up(&self, stream: &dyn Stream) -> Result<Summary> {
        let mut sum = Summary::default();
        loop {
            match stream.msg_recv::<Line>().await {
                Ok(line) => {
                    let price = self.find(line.item_id)?.price_cents;
                    sum.lines += 1;
                    sum.units += u64::from(line.quantity);
                    sum.total_cents += price * u64::from(line.quantity);
                }
                Err(Error::StreamClosed) => return Ok(sum),
                Err(error) => return Err(error),
            }
        }
    }

    async fn lookup(&self, stream: Box<dyn Stream>) -> Result<()> {
        loop {
            match stream.msg_recv::<GetItemRequest>().await {
                Ok(request) => stream.msg_send(self.find(request.id)?).await?,
                Err(Error::StreamClosed) => return Ok(()),
                Err(error) => return Err(error),
            }
        }
    }
}

/// Serves each accepted connection on its own task, so calls spread over every core.
async fn accept_calls(listener: TcpListener, server: Arc<Server<Mux>>) -> std::io::Result<()> {
    loop {
        let (socket, _) = listener.accept().await?;
        socket.set_nodelay(true)?;
        let server = server.clone();
        tokio::spawn(async move {
            // A client that drops its connection ends only its own call.
            let _ = server.handle_stream(socket).await;
        });
    }
}

#[tokio::main]
async fn main() -> Result<()> {
    let mux = Arc::new(Mux::new());
    mux.register(Arc::new(ShopHandler::new(Catalog::new())))?;

    let listener = TcpListener::bind("127.0.0.1:0").await?;
    println!("LISTENING {}", listener.local_addr()?);

    // Accepting on a worker thread lets it start a call without waking another thread.
    let server = Arc::new(Server::with_arc(mux));
    tokio::spawn(accept_calls(listener, server))
        .await
        .map_err(std::io::Error::other)??;
    Ok(())
}

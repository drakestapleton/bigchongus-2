import net from 'net'

import { createHandler, createMux, Server } from '../../srpc/index.js'
import type { MessageStream } from '../../srpc/index.js'
import { tcpSocketToPacketStream } from '../../integration/cross-language/tcp-packet-stream.js'
import type {
  GetItemRequest,
  Item,
  Line,
  ListItemsRequest,
  QuotedLine,
  QuoteReply,
  QuoteRequest,
  Summary,
} from '../shop.pb.js'
import { ShopDefinition, type ShopHandler } from '../shop_srpc.pb.js'
import { makeItem, MAX_ITEM } from './catalog.js'

// items holds item id at index id - 1 and never changes after start.
const items = Array.from({ length: MAX_ITEM }, (_, index) =>
  makeItem(index + 1),
)

// find returns the shared, read-only item with the id.
function find(id = 0) {
  const item = items[id - 1]
  if (!item) throw new Error(`no item ${id}`)
  return item
}

const shop: ShopHandler = {
  async GetItem(request: GetItemRequest): Promise<Item> {
    return find(request.id)
  },

  async Quote(request: QuoteRequest): Promise<QuoteReply> {
    const lines: QuotedLine[] = []
    let totalCents = 0n
    for (const line of request.lines ?? []) {
      const cents = find(line.itemId).priceCents * BigInt(line.quantity ?? 0)
      lines.push({ line, cents })
      totalCents += cents
    }
    let tokenSum = 0
    if (request.token) {
      for (const byte of request.token) tokenSum += byte
    }
    return {
      customer: request.customer,
      lines,
      totalCents,
      tokenSum: BigInt(tokenSum),
    }
  },

  async *ListItems(request: ListItemsRequest): MessageStream<Item> {
    const first = request.first ?? 0
    find(first)
    const end = Math.min(first - 1 + (request.count ?? 0), MAX_ITEM)
    for (let index = first - 1; index < end; index++) yield items[index]
  },

  async AddUp(request: MessageStream<Line>): Promise<Summary> {
    let lines = 0
    let units = 0n
    let totalCents = 0n
    for await (const line of request) {
      const quantity = BigInt(line.quantity ?? 0)
      lines++
      units += quantity
      totalCents += find(line.itemId).priceCents * quantity
    }
    return { lines, units, totalCents }
  },

  async *Lookup(request: MessageStream<GetItemRequest>): MessageStream<Item> {
    for await (const { id } of request) yield find(id)
  },
}

const mux = createMux()
mux.register(createHandler(ShopDefinition, shop))
const server = new Server(mux.lookupMethod)

const tcpServer = net.createServer({ noDelay: true }, (socket) => {
  server.handlePacketStream(tcpSocketToPacketStream(socket))
})

tcpServer.listen(0, '127.0.0.1', () => {
  const addr = tcpServer.address() as net.AddressInfo
  console.log(`LISTENING ${addr.address}:${addr.port}`)
})

for (const signal of ['SIGINT', 'SIGTERM'] as const) {
  process.on(signal, () => process.exit(0))
}

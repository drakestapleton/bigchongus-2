import assert from 'node:assert/strict'
import net from 'net'

import { pushable } from 'it-pushable'

import { Client } from '../../srpc/client.js'
import type { PacketStream } from '../../srpc/stream.js'
import { tcpSocketToPacketStream } from '../../integration/cross-language/tcp-packet-stream.js'
import {
  GetItemRequest,
  Item,
  Line,
  QuoteReply,
  QuoteRequest,
  Summary,
} from '../shop.pb.js'
import { ShopClient } from '../shop_srpc.pb.js'
import { makeItem, MAX_ITEM } from './catalog.js'

// BAD_ID is one past the end of the catalog.
const BAD_ID = MAX_ITEM + 1

// checkItem requires every field of the item with the id.
function checkItem(got: Item | undefined, id: number) {
  assert.ok(got)
  assert.deepEqual(Item.toJson(got), Item.toJson(Item.create(makeItem(id))))
}

// checkRefused requires the call to fail.
async function checkRefused(method: string, call: Promise<unknown>) {
  let error: unknown
  try {
    await call
  } catch (err) {
    error = err
  }
  if (!error) throw new Error(`${method} accepted an unknown id`)
  console.log(`REFUSED ${method}: ${(error as Error).message}`)
}

// drain reads a stream to its end.
async function drain<T>(source: AsyncIterable<T>): Promise<T[]> {
  const out: T[] = []
  for await (const value of source) out.push(value)
  return out
}

async function* each<T>(values: T[]): AsyncIterable<T> {
  yield* values
}

async function testGetItem(shop: ShopClient) {
  for (const id of [1, 2, 3, 1234, 10000]) {
    checkItem(await shop.GetItem({ id }), id)
  }
  for (const id of [0, BAD_ID]) {
    await checkRefused('GetItem', shop.GetItem({ id }))
  }
}

async function testQuote(shop: ShopClient) {
  const lines: Line[] = []
  for (let i = 1; i <= 10; i++) lines.push({ itemId: 100 * i + 7, quantity: i })
  const token = Uint8Array.from({ length: 64 }, (_, i) => i)
  const request: QuoteRequest = { customer: 'Acme Tools', lines, token }
  const quoted = lines.map((line) => ({
    line,
    cents: makeItem(line.itemId!).priceCents * BigInt(line.quantity!),
  }))
  const want = QuoteReply.create({
    customer: 'Acme Tools',
    lines: quoted,
    totalCents: quoted.reduce((sum, { cents }) => sum + cents, 0n),
    tokenSum: 2016n,
  })
  const got = await shop.Quote(request)
  assert.deepEqual(QuoteReply.toJson(got), QuoteReply.toJson(want))

  lines.push({ itemId: BAD_ID, quantity: 1 })
  await checkRefused('Quote', shop.Quote(request))
}

async function testListItems(shop: ShopClient) {
  for (const [first, count, want] of [
    [500, 100, 100],
    [9990, 50, 11],
    [7, 0, 0],
  ]) {
    const got = await drain(shop.ListItems({ first, count }))
    assert.equal(got.length, want)
    got.forEach((item, i) => checkItem(item, first + i))
  }
  await checkRefused(
    'ListItems',
    drain(shop.ListItems({ first: BAD_ID, count: 1 })),
  )
}

async function testAddUp(shop: ShopClient) {
  const lines: Line[] = []
  const want = { lines: 20, units: 0n, totalCents: 0n }
  for (let i = 1; i <= 20; i++) {
    lines.push({ itemId: 37 * i, quantity: i })
    want.units += BigInt(i)
    want.totalCents += makeItem(37 * i).priceCents * BigInt(i)
  }
  const got = await shop.AddUp(each(lines))
  assert.deepEqual(Summary.toJson(got), Summary.toJson(Summary.create(want)))

  await checkRefused(
    'AddUp',
    shop.AddUp(each([{ itemId: BAD_ID, quantity: 1 }])),
  )
}

async function testLookup(shop: ShopClient) {
  const requests = pushable<GetItemRequest>({ objectMode: true })
  const replies = shop.Lookup(requests)[Symbol.asyncIterator]()
  for (const id of [1234, 1, 10000, 77]) {
    requests.push({ id })
    checkItem((await replies.next()).value, id)
  }
  requests.end()
  assert.equal((await replies.next()).done, true)

  await checkRefused('Lookup', drain(shop.Lookup(each([{ id: BAD_ID }]))))
}

async function main() {
  const match = /^(.+):(\d+)$/.exec(process.argv[2] ?? '')
  if (!match) throw new Error('usage: client HOST:PORT')
  const [, host, port] = match

  const shop = new ShopClient(
    new Client(async (): Promise<PacketStream> => {
      const socket = net.connect({ host, port: Number(port), noDelay: true })
      await new Promise<void>((resolve, reject) => {
        socket.once('connect', resolve)
        socket.once('error', reject)
      })
      return tcpSocketToPacketStream(socket)
    }),
  )
  for (const [name, test] of Object.entries({
    GetItem: testGetItem,
    Quote: testQuote,
    ListItems: testListItems,
    AddUp: testAddUp,
    Lookup: testLookup,
  })) {
    await test(shop)
    console.log(`${name}: PASSED`)
  }
  console.log('All tests passed.')
}

main().then(
  () => process.exit(0),
  (err) => {
    console.error('failed:', err)
    process.exit(1)
  },
)

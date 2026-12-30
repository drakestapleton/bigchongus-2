# Shop handlers: the same in every language

At start, build a table of items 1..10000 in memory. For id:
- name "Item <id>", price_cents 100 + (id*7919) % 99900, stock (id*31) % 201 - 100, kind id%3 + 1
- tags ["t<id%10>", "shelf-<id%100>"], weight_kg id * 0.25, active (id even), related [id+1, id+2, id+300]

Methods (an id outside 1..10000 fails the call with an error whose text contains "no item <id>"):
- GetItem: the item from the table.
- Quote: customer copied; one QuotedLine per line, in order, with line copied and cents = price_cents*quantity;
  total_cents their sum; token_sum the sum of the token's bytes.
- ListItems: items first, first+1, ... (count of them, stopping after 10000), one message each, no delay.
- AddUp: read Lines until the client completes, then Summary: number of lines, sum of quantity, sum of price*quantity.
- Lookup: for each request message, send that item back at once; end when the client completes.

// The go-client program checks every Shop method of the server at HOST:PORT.
package main

import (
	"context"
	"fmt"
	"io"
	"net"
	"os"

	"github.com/aperturerobotics/starpc/shop"
	"github.com/aperturerobotics/starpc/srpc"
)

// badID is one past the end of the catalog.
const badID = 10001

func price(id uint32) uint64 { return 100 + uint64(id)*7919%99900 }

func wantItem(id uint32) *shop.Item {
	return &shop.Item{
		Id:         id,
		Name:       fmt.Sprintf("Item %d", id),
		PriceCents: price(id),
		Stock:      int32(id*31%201) - 100, //nolint:gosec
		Kind:       shop.Kind(id%3 + 1),    //nolint:gosec
		Tags:       []string{fmt.Sprintf("t%d", id%10), fmt.Sprintf("shelf-%d", id%100)},
		WeightKg:   float64(id) * 0.25,
		Active:     id%2 == 0,
		Related:    []uint32{id + 1, id + 2, id + 300},
	}
}

func checkItem(got *shop.Item, id uint32) error {
	if want := wantItem(id); !got.EqualVT(want) {
		return fmt.Errorf("item %d: got %v want %v", id, got, want)
	}
	return nil
}

// checkRefused requires a failed call that is not merely the end of a stream.
func checkRefused(method string, err error) error {
	if err == nil || err == io.EOF {
		return fmt.Errorf("%s accepted an unknown id", method)
	}
	fmt.Printf("REFUSED %s: %v\n", method, err)
	return nil
}

func testGetItem(ctx context.Context, c shop.SRPCShopClient) error {
	for _, id := range []uint32{1, 2, 3, 1234, 10000} {
		got, err := c.GetItem(ctx, &shop.GetItemRequest{Id: id})
		if err != nil {
			return err
		}
		if err := checkItem(got, id); err != nil {
			return err
		}
	}
	for _, id := range []uint32{0, badID} {
		_, err := c.GetItem(ctx, &shop.GetItemRequest{Id: id})
		if err := checkRefused("GetItem", err); err != nil {
			return err
		}
	}
	return nil
}

func testQuote(ctx context.Context, c shop.SRPCShopClient) error {
	req := &shop.QuoteRequest{Customer: "Acme Tools"}
	want := &shop.QuoteReply{Customer: "Acme Tools"}
	for i := uint32(1); i <= 10; i++ {
		line := &shop.Line{ItemId: 100*i + 7, Quantity: i}
		cents := price(line.ItemId) * uint64(i)
		req.Lines = append(req.Lines, line)
		want.Lines = append(want.Lines, &shop.QuotedLine{Line: line, Cents: cents})
		want.TotalCents += cents
	}
	for b := range 64 {
		req.Token = append(req.Token, byte(b))
		want.TokenSum += uint64(b)
	}
	got, err := c.Quote(ctx, req)
	if err != nil {
		return err
	}
	if !got.EqualVT(want) {
		return fmt.Errorf("got %v want %v", got, want)
	}

	req.Lines = append(req.Lines, &shop.Line{ItemId: badID, Quantity: 1})
	_, err = c.Quote(ctx, req)
	return checkRefused("Quote", err)
}

func testListItems(ctx context.Context, c shop.SRPCShopClient) error {
	for _, r := range [][3]uint32{{500, 100, 100}, {9990, 50, 11}, {7, 0, 0}} {
		strm, err := c.ListItems(ctx, &shop.ListItemsRequest{First: r[0], Count: r[1]})
		if err != nil {
			return err
		}
		n := uint32(0)
		for {
			got, err := strm.Recv()
			if err == io.EOF {
				break
			}
			if err != nil {
				return err
			}
			if err := checkItem(got, r[0]+n); err != nil {
				return err
			}
			n++
		}
		if n != r[2] {
			return fmt.Errorf("first %d count %d: got %d items want %d", r[0], r[1], n, r[2])
		}
	}
	strm, err := c.ListItems(ctx, &shop.ListItemsRequest{First: badID, Count: 1})
	if err != nil {
		return err
	}
	_, err = strm.Recv()
	return checkRefused("ListItems", err)
}

func testAddUp(ctx context.Context, c shop.SRPCShopClient) error {
	strm, err := c.AddUp(ctx)
	if err != nil {
		return err
	}
	want := &shop.Summary{}
	for i := uint32(1); i <= 20; i++ {
		if err := strm.Send(&shop.Line{ItemId: 37 * i, Quantity: i}); err != nil {
			return err
		}
		want.Lines++
		want.Units += uint64(i)
		want.TotalCents += price(37*i) * uint64(i)
	}
	got, err := strm.CloseAndRecv()
	if err != nil {
		return err
	}
	if !got.EqualVT(want) {
		return fmt.Errorf("got %v want %v", got, want)
	}

	if strm, err = c.AddUp(ctx); err != nil {
		return err
	}
	if err := strm.Send(&shop.Line{ItemId: badID, Quantity: 1}); err != nil {
		return err
	}
	_, err = strm.CloseAndRecv()
	return checkRefused("AddUp", err)
}

func testLookup(ctx context.Context, c shop.SRPCShopClient) error {
	strm, err := c.Lookup(ctx)
	if err != nil {
		return err
	}
	for _, id := range []uint32{1234, 1, 10000, 77} {
		if err := strm.Send(&shop.GetItemRequest{Id: id}); err != nil {
			return err
		}
		got, err := strm.Recv()
		if err != nil {
			return err
		}
		if err := checkItem(got, id); err != nil {
			return err
		}
	}
	if err := strm.CloseSend(); err != nil {
		return err
	}
	if _, err := strm.Recv(); err != io.EOF {
		return fmt.Errorf("want end of stream, got %v", err)
	}

	if strm, err = c.Lookup(ctx); err != nil {
		return err
	}
	if err := strm.Send(&shop.GetItemRequest{Id: badID}); err != nil {
		return err
	}
	_, err = strm.Recv()
	return checkRefused("Lookup", err)
}

func main() {
	if len(os.Args) != 2 {
		fmt.Fprintln(os.Stderr, "usage: go-client HOST:PORT")
		os.Exit(2)
	}
	addr := os.Args[1]
	client := shop.NewSRPCShopClient(srpc.NewClient(func(ctx context.Context, msgHandler srpc.PacketDataHandler, closeHandler srpc.CloseHandler) (srpc.PacketWriter, error) {
		var dialer net.Dialer
		conn, err := dialer.DialContext(ctx, "tcp", addr)
		if err != nil {
			return nil, err
		}
		prw := srpc.NewPacketReadWriter(conn)
		go prw.ReadPump(msgHandler, closeHandler)
		return prw, nil
	}))

	ctx := context.Background()
	for _, test := range []struct {
		name string
		run  func(context.Context, shop.SRPCShopClient) error
	}{
		{"GetItem", testGetItem},
		{"Quote", testQuote},
		{"ListItems", testListItems},
		{"AddUp", testAddUp},
		{"Lookup", testLookup},
	} {
		if err := test.run(ctx, client); err != nil {
			fmt.Fprintf(os.Stderr, "%s failed: %v\n", test.name, err)
			os.Exit(1)
		}
		fmt.Printf("%s: PASSED\n", test.name)
	}
	fmt.Println("All tests passed.")
}

// The go-server program serves the Shop service over loopback TCP, one call per connection.
package main

import (
	"context"
	"fmt"
	"io"
	"net"
	"os"
	"os/signal"
	"syscall"

	"github.com/aperturerobotics/starpc/shop"
	"github.com/aperturerobotics/starpc/srpc"
)

// maxItem is the highest item id; ids start at 1.
const maxItem = 10000

// shopServer answers from a catalog that never changes after start.
type shopServer struct {
	// items is indexed by id; items[0] is nil.
	items []*shop.Item
}

func newShopServer() *shopServer {
	items := make([]*shop.Item, maxItem+1)
	for id := uint32(1); id <= maxItem; id++ {
		items[id] = &shop.Item{
			Id:         id,
			Name:       fmt.Sprintf("Item %d", id),
			PriceCents: 100 + uint64(id)*7919%99900,
			Stock:      int32(id*31%201) - 100, //nolint:gosec
			Kind:       shop.Kind(id%3 + 1),    //nolint:gosec
			Tags:       []string{fmt.Sprintf("t%d", id%10), fmt.Sprintf("shelf-%d", id%100)},
			WeightKg:   float64(id) * 0.25,
			Active:     id%2 == 0,
			Related:    []uint32{id + 1, id + 2, id + 300},
		}
	}
	return &shopServer{items: items}
}

// find returns the shared, read-only item with the id.
func (s *shopServer) find(id uint32) (*shop.Item, error) {
	if id < 1 || id > maxItem {
		return nil, fmt.Errorf("no item %d", id)
	}
	return s.items[id], nil
}

// GetItem returns one item.
func (s *shopServer) GetItem(_ context.Context, req *shop.GetItemRequest) (*shop.Item, error) {
	return s.find(req.GetId())
}

// Quote prices each line and sums the token's bytes.
func (s *shopServer) Quote(_ context.Context, req *shop.QuoteRequest) (*shop.QuoteReply, error) {
	reply := &shop.QuoteReply{
		Customer: req.GetCustomer(),
		Lines:    make([]*shop.QuotedLine, len(req.GetLines())),
	}
	quoted := make([]shop.QuotedLine, len(req.GetLines()))
	for i, line := range req.GetLines() {
		item, err := s.find(line.GetItemId())
		if err != nil {
			return nil, err
		}
		cents := item.PriceCents * uint64(line.GetQuantity())
		quoted[i].Line = line
		quoted[i].Cents = cents
		reply.Lines[i] = &quoted[i]
		reply.TotalCents += cents
	}
	for _, b := range req.GetToken() {
		reply.TokenSum += uint64(b)
	}
	return reply, nil
}

// ListItems streams count items from first and stops at the end of the catalog.
func (s *shopServer) ListItems(req *shop.ListItemsRequest, strm shop.SRPCShop_ListItemsStream) error {
	first := req.GetFirst()
	if _, err := s.find(first); err != nil {
		return err
	}
	end := min(uint64(first)+uint64(req.GetCount()), maxItem+1)
	for _, item := range s.items[first:end] {
		if err := strm.Send(item); err != nil {
			return err
		}
	}
	return nil
}

// AddUp totals the lines until the client completes.
func (s *shopServer) AddUp(strm shop.SRPCShop_AddUpStream) (*shop.Summary, error) {
	sum := &shop.Summary{}
	var line shop.Line
	for {
		line.Reset()
		if err := strm.RecvTo(&line); err != nil {
			if err == io.EOF {
				return sum, nil
			}
			return nil, err
		}
		item, err := s.find(line.GetItemId())
		if err != nil {
			return nil, err
		}
		sum.Lines++
		sum.Units += uint64(line.GetQuantity())
		sum.TotalCents += item.PriceCents * uint64(line.GetQuantity())
	}
}

// Lookup answers each request at once until the client completes.
func (s *shopServer) Lookup(strm shop.SRPCShop_LookupStream) error {
	var req shop.GetItemRequest
	for {
		req.Reset()
		if err := strm.RecvTo(&req); err != nil {
			if err == io.EOF {
				return nil
			}
			return err
		}
		item, err := s.find(req.GetId())
		if err != nil {
			return err
		}
		if err := strm.Send(item); err != nil {
			return err
		}
	}
}

func main() {
	ctx, cancel := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer cancel()

	mux := srpc.NewMux()
	if err := shop.SRPCRegisterShop(mux, newShopServer()); err != nil {
		fmt.Fprintf(os.Stderr, "register error: %v\n", err)
		os.Exit(1)
	}
	server := srpc.NewServer(mux)
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		fmt.Fprintf(os.Stderr, "listen error: %v\n", err)
		os.Exit(1)
	}
	defer ln.Close()

	fmt.Printf("LISTENING %s\n", ln.Addr().String())
	go func() {
		<-ctx.Done()
		_ = ln.Close()
	}()
	for {
		conn, err := ln.Accept()
		if err != nil {
			return
		}
		go server.HandleStream(ctx, conn)
	}
}

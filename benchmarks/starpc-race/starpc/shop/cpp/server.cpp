//go:build deps_only

/* Serves the Shop service over loopback TCP, one call per connection. */

#include "catalog.hpp"
#include "shop/shop_srpc.pb.hpp"
#include "transport.hpp"

#include <algorithm>
#include <arpa/inet.h>
#include <atomic>
#include <iostream>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <system_error>
#include <thread>
#include <unistd.h>
#include <vector>

namespace {

using starpc::Error;

/*
 * no_item reports an unknown id. A handler returns only an Error code, and the
 * library writes that code's fixed text, so the id cannot reach the client.
 */
constexpr Error no_item = Error::InvalidMessage;

/* Catalog answers from a table that never changes after start. */
class Catalog : public shop::SRPCShopServer {
public:
	Catalog()
	{
		items.reserve(shop::max_item);
		for (uint32_t id = 1; id <= shop::max_item; id++)
			items.push_back(shop::MakeItem(id));
	}

	Error GetItem(const shop::GetItemRequest &req,
		      shop::Item *resp) override
	{
		const shop::Item *item = Find(req.id());
		if (item == nullptr)
			return no_item;
		*resp = *item;
		return Error::OK;
	}

	Error Quote(const shop::QuoteRequest &req,
		    shop::QuoteReply *resp) override
	{
		resp->set_customer(req.customer());
		resp->mutable_lines()->Reserve(req.lines_size());
		uint64_t total = 0;
		for (const shop::Line &line : req.lines()) {
			const shop::Item *item = Find(line.item_id());
			if (item == nullptr)
				return no_item;
			const uint64_t cents =
				item->price_cents() * line.quantity();
			shop::QuotedLine *quoted = resp->add_lines();
			*quoted->mutable_line() = line;
			quoted->set_cents(cents);
			total += cents;
		}
		resp->set_total_cents(total);
		uint64_t token_sum = 0;
		for (unsigned char byte : req.token())
			token_sum += byte;
		resp->set_token_sum(token_sum);
		return Error::OK;
	}

	Error ListItems(const shop::ListItemsRequest &req,
			shop::SRPCShop_ListItemsStream *strm) override
	{
		if (Find(req.first()) == nullptr)
			return no_item;
		const uint64_t begin = req.first() - 1;
		const uint64_t end =
			std::min<uint64_t>(begin + req.count(), items.size());
		for (uint64_t i = begin; i < end; i++) {
			const Error err = strm->Send(items[i]);
			if (err != Error::OK)
				return err;
		}
		return Error::OK;
	}

	Error AddUp(shop::SRPCShop_AddUpStream *strm,
		    shop::Summary *resp) override
	{
		uint32_t lines = 0;
		uint64_t units = 0, total = 0;
		shop::Line line;
		Error err;
		while ((err = strm->Recv(&line)) == Error::OK) {
			const shop::Item *item = Find(line.item_id());
			if (item == nullptr)
				return no_item;
			lines++;
			units += line.quantity();
			total += item->price_cents() * line.quantity();
		}
		if (err != Error::EOF_)
			return err;
		resp->set_lines(lines);
		resp->set_units(units);
		resp->set_total_cents(total);
		return Error::OK;
	}

	Error Lookup(shop::SRPCShop_LookupStream *strm) override
	{
		shop::GetItemRequest req;
		Error err;
		while ((err = strm->Recv(&req)) == Error::OK) {
			const shop::Item *item = Find(req.id());
			if (item == nullptr)
				return no_item;
			err = strm->Send(*item);
			if (err != Error::OK)
				return err;
		}
		return err == Error::EOF_ ? Error::OK : err;
	}

private:
	/* Find returns the item, or null for an id outside the catalog. */
	const shop::Item *Find(uint32_t id) const
	{
		return id >= 1 && id <= items.size() ? &items[id - 1] : nullptr;
	}

	/* items holds item id at index id - 1. */
	std::vector<shop::Item> items;
};

/* ServeCall runs the one call that fd carries and closes fd. */
void ServeCall(int fd, starpc::Mux *mux)
{
	const int on = 1;
	setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &on, sizeof(on));
	{
		shop::TcpPacketWriter writer(fd);
		starpc::ServerRPC rpc(mux, &writer);
		shop::ReadPackets(fd, [&rpc](const srpc::Packet &packet) {
			const Error err = rpc.HandlePacket(packet);
			return err == Error::OK || err == Error::Completed;
		});
		rpc.HandleStreamClose(Error::EOF_);
	}
	close(fd);
}

/*
 * Listener accepts on a pool of threads. Each thread serves the call it
 * accepted, and the last thread to leave accept starts another, so there are as
 * many threads as the busiest moment needed and one more.
 */
class Listener {
public:
	Listener(int fd, starpc::Mux *mux)
		: fd(fd),
		  mux(mux)
	{
	}

	/* Run accepts and serves calls until the process ends. */
	[[noreturn]] void Run()
	{
		while (true) {
			accepting.fetch_add(1);
			const int conn = accept(fd, nullptr, nullptr);
			if (accepting.fetch_sub(1) == 1)
				StartThread();
			if (conn < 0) {
				std::this_thread::yield();
				continue;
			}
			ServeCall(conn, mux);
		}
	}

private:
	/* StartThread adds a thread; without one, callers wait for this one. */
	void StartThread()
	{
		try {
			std::thread([this] { Run(); }).detach();
		} catch (const std::system_error &) {
		}
	}

	int fd;
	starpc::Mux *mux;
	std::atomic<int> accepting{0};
};

/* Listen binds a free loopback port, or returns -1. */
int Listen(sockaddr_in *addr)
{
	const int fd = socket(AF_INET, SOCK_STREAM, 0);
	if (fd < 0)
		return -1;
	const int on = 1;
	setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, sizeof(on));
	*addr = {};
	addr->sin_family = AF_INET;
	addr->sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	socklen_t len = sizeof(*addr);
	auto *generic = reinterpret_cast<sockaddr *>(addr);
	if (bind(fd, generic, len) < 0 || listen(fd, 1024) < 0 ||
	    getsockname(fd, generic, &len) < 0) {
		close(fd);
		return -1;
	}
	return fd;
}

} // namespace

int main()
{
	auto mux = starpc::NewMux();
	Catalog catalog;
	auto [handler, err] = shop::SRPCRegisterShop(mux.get(), &catalog);
	if (err != Error::OK) {
		std::cerr << "register error: " << starpc::ErrorString(err)
			  << std::endl;
		return 1;
	}

	sockaddr_in addr;
	const int fd = Listen(&addr);
	if (fd < 0) {
		std::cerr << "listen error" << std::endl;
		return 1;
	}
	std::cout << "LISTENING 127.0.0.1:" << ntohs(addr.sin_port)
		  << std::endl;
	Listener(fd, mux.get()).Run();
}

//go:build deps_only

/* Checks every Shop method of the server at HOST:PORT. */

#include "catalog.hpp"
#include "shop/shop_srpc.pb.hpp"
#include "transport.hpp"

#include <arpa/inet.h>
#include <cstdlib>
#include <iostream>
#include <memory>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <string>
#include <thread>
#include <unistd.h>

namespace {

using starpc::Error;

/* bad_id is one past the end of the catalog. */
constexpr uint32_t bad_id = shop::max_item + 1;

/* Fail ends the program with a reason. */
[[noreturn]] void Fail(const std::string &reason)
{
	std::cerr << "failed: " << reason << std::endl;
	std::exit(1);
}

void CheckOK(Error err, const std::string &what)
{
	if (err != Error::OK)
		Fail(what + ": " + starpc::ErrorString(err));
}

/* Check requires equal messages, field by field through their encoding. */
template <typename T> void Check(const T &got, const T &want)
{
	if (got.SerializeAsString() != want.SerializeAsString())
		Fail("got " + got.ShortDebugString() + " want " +
		     want.ShortDebugString());
}

/* CheckRefused requires an error that the server sent. */
void CheckRefused(const std::string &method, Error err,
		  const std::string &message)
{
	if (err != Error::RemoteError)
		Fail(method + " accepted an unknown id: " +
		     starpc::ErrorString(err));
	std::cout << "REFUSED " << method << ": " << message << std::endl;
}

/* Connection is one call's socket; destruction joins its reader. */
class Connection : public starpc::PacketWriter {
public:
	Connection(int fd, starpc::PacketHandler on_packet,
		   starpc::CloseHandler on_close)
		: fd(fd),
		  writer(fd),
		  reader([fd, on_packet, on_close] {
			  shop::ReadPackets(
				  fd, [&on_packet](const srpc::Packet &packet) {
					  return on_packet(packet) == Error::OK;
				  });
			  on_close(Error::EOF_);
		  })
	{
	}
	~Connection() override
	{
		shutdown(fd, SHUT_RDWR);
		reader.join();
		close(fd);
	}

	Error WritePacket(const srpc::Packet &pkt) override
	{
		return writer.WritePacket(pkt);
	}
	Error Close() override
	{
		shutdown(fd, SHUT_RDWR);
		return Error::OK;
	}

private:
	int fd;
	shop::TcpPacketWriter writer;
	std::thread reader;
};

/* NewOpener dials addr once for each call. */
starpc::OpenStreamFunc NewOpener(sockaddr_in addr)
{
	return [addr](starpc::PacketDataHandler on_data,
		      starpc::CloseHandler on_close)
		       -> std::pair<std::unique_ptr<starpc::PacketWriter>,
				    Error> {
		const int fd = socket(AF_INET, SOCK_STREAM, 0);
		if (fd < 0)
			return {nullptr, Error::Reset};
		const int on = 1;
		setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &on, sizeof(on));
		if (connect(fd, reinterpret_cast<const sockaddr *>(&addr),
			    sizeof(addr)) < 0) {
			close(fd);
			return {nullptr, Error::Reset};
		}
		auto on_packet = [on_data](const srpc::Packet &packet) {
			return on_data(packet.SerializeAsString());
		};
		return {std::make_unique<Connection>(fd, on_packet, on_close),
			Error::OK};
	};
}

void TestGetItem(shop::SRPCShopClient *client)
{
	for (uint32_t id : {1u, 2u, 3u, 1234u, 10000u}) {
		shop::GetItemRequest req;
		req.set_id(id);
		shop::Item item;
		CheckOK(client->GetItem(req, &item), "GetItem");
		Check(item, shop::MakeItem(id));
	}
	for (uint32_t id : {0u, bad_id}) {
		shop::GetItemRequest req;
		req.set_id(id);
		shop::Item item;
		const Error err = client->GetItem(req, &item);
		CheckRefused("GetItem", err, starpc::ErrorString(err));
	}
}

void TestQuote(shop::SRPCShopClient *client)
{
	shop::QuoteRequest req;
	shop::QuoteReply want;
	req.set_customer("Acme Tools");
	want.set_customer("Acme Tools");
	uint64_t total = 0;
	for (uint32_t i = 1; i <= 10; i++) {
		shop::Line *line = req.add_lines();
		line->set_item_id(100 * i + 7);
		line->set_quantity(i);
		const uint64_t cents =
			shop::MakeItem(line->item_id()).price_cents() * i;
		shop::QuotedLine *quoted = want.add_lines();
		*quoted->mutable_line() = *line;
		quoted->set_cents(cents);
		total += cents;
	}
	want.set_total_cents(total);
	std::string token;
	for (int i = 0; i < 64; i++)
		token.push_back(static_cast<char>(i));
	req.set_token(token);
	want.set_token_sum(2016);

	shop::QuoteReply got;
	CheckOK(client->Quote(req, &got), "Quote");
	Check(got, want);

	shop::Line *bad = req.add_lines();
	bad->set_item_id(bad_id);
	bad->set_quantity(1);
	const Error err = client->Quote(req, &got);
	CheckRefused("Quote", err, starpc::ErrorString(err));
}

void TestListItems(shop::SRPCShopClient *client)
{
	const uint32_t ranges[][3] = {
		{500, 100, 100}, {9990, 50, 11}, {7, 0, 0}};
	for (const auto &[first, count, want] : ranges) {
		shop::ListItemsRequest req;
		req.set_first(first);
		req.set_count(count);
		auto [strm, err] = client->ListItems(req);
		CheckOK(err, "ListItems");
		uint32_t n = 0;
		shop::Item item;
		while ((err = strm->Recv(&item)) == Error::OK)
			Check(item, shop::MakeItem(first + n++));
		if (err != Error::EOF_)
			CheckOK(err, "ListItems");
		if (n != want)
			Fail("ListItems sent " + std::to_string(n) +
			     " items, want " + std::to_string(want));
	}

	shop::ListItemsRequest req;
	req.set_first(bad_id);
	req.set_count(1);
	auto [strm, err] = client->ListItems(req);
	CheckOK(err, "ListItems");
	shop::Item item;
	err = strm->Recv(&item);
	CheckRefused("ListItems", err, strm->RemoteErrorMessage());
}

void TestAddUp(shop::SRPCShopClient *client)
{
	auto [strm, err] = client->AddUp();
	CheckOK(err, "AddUp");
	uint64_t total = 0;
	for (uint32_t i = 1; i <= 20; i++) {
		shop::Line line;
		line.set_item_id(37 * i);
		line.set_quantity(i);
		CheckOK(strm->Send(line), "AddUp");
		total += shop::MakeItem(37 * i).price_cents() * i;
	}
	shop::Summary got, want;
	want.set_lines(20);
	want.set_units(210);
	want.set_total_cents(total);
	CheckOK(strm->CloseAndRecv(&got), "AddUp");
	Check(got, want);

	auto [refused, open_err] = client->AddUp();
	CheckOK(open_err, "AddUp");
	shop::Line bad;
	bad.set_item_id(bad_id);
	bad.set_quantity(1);
	CheckOK(refused->Send(bad), "AddUp");
	err = refused->CloseAndRecv(&got);
	CheckRefused("AddUp", err, refused->RemoteErrorMessage());
}

void TestLookup(shop::SRPCShopClient *client)
{
	auto [strm, err] = client->Lookup();
	CheckOK(err, "Lookup");
	shop::GetItemRequest req;
	shop::Item item;
	for (uint32_t id : {1234u, 1u, 10000u, 77u}) {
		req.set_id(id);
		CheckOK(strm->Send(req), "Lookup");
		CheckOK(strm->Recv(&item), "Lookup");
		Check(item, shop::MakeItem(id));
	}
	CheckOK(strm->CloseSend(), "Lookup");
	err = strm->Recv(&item);
	if (err != Error::EOF_)
		Fail(std::string("Lookup did not end: ") +
		     starpc::ErrorString(err));

	auto [refused, open_err] = client->Lookup();
	CheckOK(open_err, "Lookup");
	req.set_id(bad_id);
	CheckOK(refused->Send(req), "Lookup");
	err = refused->Recv(&item);
	CheckRefused("Lookup", err, refused->RemoteErrorMessage());
}

} // namespace

int main(int argc, char **argv)
{
	const std::string target = argc == 2 ? argv[1] : "";
	const size_t colon = target.rfind(':');
	sockaddr_in addr{};
	addr.sin_family = AF_INET;
	if (colon == std::string::npos ||
	    inet_pton(AF_INET, target.substr(0, colon).c_str(),
		      &addr.sin_addr) != 1)
		Fail("usage: shop-client HOST:PORT");
	addr.sin_port = htons(static_cast<uint16_t>(
		std::atoi(target.c_str() + colon + 1)));

	auto transport = starpc::NewClient(NewOpener(addr));
	auto client = shop::NewSRPCShopClient(transport.get());
	TestGetItem(client.get());
	std::cout << "GetItem: PASSED" << std::endl;
	TestQuote(client.get());
	std::cout << "Quote: PASSED" << std::endl;
	TestListItems(client.get());
	std::cout << "ListItems: PASSED" << std::endl;
	TestAddUp(client.get());
	std::cout << "AddUp: PASSED" << std::endl;
	TestLookup(client.get());
	std::cout << "Lookup: PASSED" << std::endl;
	std::cout << "All tests passed." << std::endl;
	return 0;
}

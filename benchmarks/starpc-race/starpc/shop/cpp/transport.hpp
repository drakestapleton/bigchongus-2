#pragma once

/*
 * Length-prefixed packets over a TCP socket: a little-endian uint32 length,
 * then the serialized srpc.Packet.
 */

#include "srpc/rpcproto.pb.h"
#include "srpc/starpc.hpp"

#include <cerrno>
#include <cstdint>
#include <cstring>
#include <mutex>
#include <string>
#include <string_view>
#include <sys/socket.h>
#include <vector>

namespace shop {

/* maximum_frame bounds one packet, as in every starpc implementation. */
constexpr size_t maximum_frame = 10'000'000;

/*
 * TcpPacketWriter sends each packet, prefix included, in one call. The fd is
 * borrowed.
 */
class TcpPacketWriter : public starpc::PacketWriter {
public:
	explicit TcpPacketWriter(int fd)
		: fd(fd)
	{
	}

	starpc::Error WritePacket(const srpc::Packet &pkt) override
	{
		std::lock_guard<std::mutex> lock(mu);

		const size_t size = pkt.ByteSizeLong();
		if (size == 0 || size > maximum_frame)
			return starpc::Error::InvalidMessage;
		const uint32_t len = static_cast<uint32_t>(size);
		frame.resize(sizeof(len) + size);
		std::memcpy(frame.data(), &len, sizeof(len));
		pkt.SerializeWithCachedSizesToArray(reinterpret_cast<uint8_t *>(
			frame.data() + sizeof(len)));

		std::string_view rest = frame;
		while (!rest.empty()) {
			const ssize_t n = send(fd, rest.data(), rest.size(),
					       MSG_NOSIGNAL);
			if (n < 0 && errno == EINTR)
				continue;
			if (n <= 0)
				return starpc::Error::EOF_;
			rest.remove_prefix(static_cast<size_t>(n));
		}
		return starpc::Error::OK;
	}

	starpc::Error Close() override
	{
		shutdown(fd, SHUT_WR);
		return starpc::Error::OK;
	}

private:
	int fd;
	std::mutex mu;
	/* frame keeps its capacity between packets. */
	std::string frame;
};

/*
 * ReadPackets passes each packet from fd to handle until the input ends, a
 * frame is malformed, or handle returns false.
 */
template <typename Handle> void ReadPackets(int fd, Handle handle)
{
	std::vector<char> buffer(16 * 1024);
	size_t begin = 0, end = 0;
	srpc::Packet packet;
	while (true) {
		/* Handle every complete frame that has arrived. */
		uint32_t len = 0;
		while (end - begin >= sizeof(len)) {
			std::memcpy(&len, buffer.data() + begin, sizeof(len));
			if (len == 0 || len > maximum_frame)
				return;
			if (end - begin < sizeof(len) + len)
				break;
			if (!packet.ParseFromArray(buffer.data() + begin +
							   sizeof(len),
						   static_cast<int>(len)) ||
			    !handle(packet))
				return;
			begin += sizeof(len) + len;
			len = 0;
		}

		/* Make room for the rest of a partial frame, then read more. */
		std::memmove(buffer.data(), buffer.data() + begin, end - begin);
		end -= begin;
		begin = 0;
		if (buffer.size() < sizeof(len) + len)
			buffer.resize(sizeof(len) + len);
		const ssize_t n = recv(fd, buffer.data() + end,
				       buffer.size() - end, 0);
		if (n < 0 && errno == EINTR)
			continue;
		if (n <= 0)
			return;
		end += static_cast<size_t>(n);
	}
}

} // namespace shop

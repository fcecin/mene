// Header-only SHA-1 + Base64 for the RFC6455 WebSocket handshake accept value.
// SHA-1 is cryptographically broken and used only because RFC6455 mandates it for
// the handshake; do not reuse for security.

#ifndef MENE_SHA1_HPP
#define MENE_SHA1_HPP

#include <string>
#include <cstdint>
#include <cstddef>

namespace mene {
namespace crypto {

// SHA-1 digest of `data`; returns 20 raw bytes.
inline std::string sha1(const std::string& data) {
  uint32_t h0 = 0x67452301u, h1 = 0xEFCDAB89u, h2 = 0x98BADCFEu,
           h3 = 0x10325476u, h4 = 0xC3D2E1F0u;

  // Pre-processing: append 0x80, pad with zeros to 56 mod 64, then 64-bit length.
  std::string msg = data;
  uint64_t bitLen = static_cast<uint64_t>(msg.size()) * 8u;
  msg.push_back(static_cast<char>(0x80));
  while (msg.size() % 64 != 56) msg.push_back('\0');
  for (int i = 7; i >= 0; --i)
    msg.push_back(static_cast<char>((bitLen >> (i * 8)) & 0xFF));

  auto rol = [](uint32_t v, int b) -> uint32_t {
    return (v << b) | (v >> (32 - b));
  };

  for (size_t chunk = 0; chunk < msg.size(); chunk += 64) {
    uint32_t w[80];
    for (int i = 0; i < 16; ++i) {
      const unsigned char* p =
          reinterpret_cast<const unsigned char*>(msg.data()) + chunk + i * 4;
      w[i] = (uint32_t(p[0]) << 24) | (uint32_t(p[1]) << 16) |
             (uint32_t(p[2]) << 8) | uint32_t(p[3]);
    }
    for (int i = 16; i < 80; ++i)
      w[i] = rol(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);

    uint32_t a = h0, b = h1, c = h2, d = h3, e = h4;
    for (int i = 0; i < 80; ++i) {
      uint32_t f, k;
      if (i < 20)      { f = (b & c) | ((~b) & d);        k = 0x5A827999u; }
      else if (i < 40) { f = b ^ c ^ d;                   k = 0x6ED9EBA1u; }
      else if (i < 60) { f = (b & c) | (b & d) | (c & d); k = 0x8F1BBCDCu; }
      else             { f = b ^ c ^ d;                   k = 0xCA62C1D6u; }
      uint32_t tmp = rol(a, 5) + f + e + k + w[i];
      e = d; d = c; c = rol(b, 30); b = a; a = tmp;
    }
    h0 += a; h1 += b; h2 += c; h3 += d; h4 += e;
  }

  std::string out(20, '\0');
  uint32_t hs[5] = {h0, h1, h2, h3, h4};
  for (int i = 0; i < 5; ++i) {
    out[i * 4 + 0] = static_cast<char>((hs[i] >> 24) & 0xFF);
    out[i * 4 + 1] = static_cast<char>((hs[i] >> 16) & 0xFF);
    out[i * 4 + 2] = static_cast<char>((hs[i] >> 8) & 0xFF);
    out[i * 4 + 3] = static_cast<char>(hs[i] & 0xFF);
  }
  return out;
}

// Standard Base64 with '+' '/' and '=' padding.
inline std::string base64(const std::string& in) {
  static const char* tbl =
      "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  std::string out;
  out.reserve(((in.size() + 2) / 3) * 4);
  size_t i = 0;
  const unsigned char* p = reinterpret_cast<const unsigned char*>(in.data());
  size_t n = in.size();
  while (i + 3 <= n) {
    uint32_t v = (uint32_t(p[i]) << 16) | (uint32_t(p[i + 1]) << 8) | p[i + 2];
    out.push_back(tbl[(v >> 18) & 0x3F]);
    out.push_back(tbl[(v >> 12) & 0x3F]);
    out.push_back(tbl[(v >> 6) & 0x3F]);
    out.push_back(tbl[v & 0x3F]);
    i += 3;
  }
  size_t rem = n - i;
  if (rem == 1) {
    uint32_t v = uint32_t(p[i]) << 16;
    out.push_back(tbl[(v >> 18) & 0x3F]);
    out.push_back(tbl[(v >> 12) & 0x3F]);
    out.push_back('=');
    out.push_back('=');
  } else if (rem == 2) {
    uint32_t v = (uint32_t(p[i]) << 16) | (uint32_t(p[i + 1]) << 8);
    out.push_back(tbl[(v >> 18) & 0x3F]);
    out.push_back(tbl[(v >> 12) & 0x3F]);
    out.push_back(tbl[(v >> 6) & 0x3F]);
    out.push_back('=');
  }
  return out;
}

// RFC6455 accept value for a Sec-WebSocket-Key: base64(SHA1(key + magic)).
inline std::string websocketAccept(const std::string& key) {
  static const char* kMagic = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";
  return base64(sha1(key + kMagic));
}

}  // namespace crypto
}  // namespace mene

#endif  // MENE_SHA1_HPP

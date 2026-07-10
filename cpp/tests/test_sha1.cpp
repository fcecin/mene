// SHA-1 / Base64 / RFC6455-accept known-answer tests.

#include "test_framework.hpp"
#include "mene_sha1.hpp"

#include <string>

using namespace mene::crypto;

// Hex-encode raw bytes.
static std::string hex(const std::string& raw) {
  static const char* h = "0123456789abcdef";
  std::string out;
  for (unsigned char c : raw) {
    out.push_back(h[(c >> 4) & 0xF]);
    out.push_back(h[c & 0xF]);
  }
  return out;
}

TEST(sha1_empty) {
  // SHA1("") = da39a3ee5e6b4b0d3255bfef95601890afd80709.
  CHECK_EQ(hex(sha1("")), std::string("da39a3ee5e6b4b0d3255bfef95601890afd80709"));
}

TEST(sha1_abc) {
  // SHA1("abc") = a9993e364706816aba3e25717850c26c9cd0d89d.
  CHECK_EQ(hex(sha1("abc")), std::string("a9993e364706816aba3e25717850c26c9cd0d89d"));
}

TEST(sha1_quick_brown_fox) {
  CHECK_EQ(hex(sha1("The quick brown fox jumps over the lazy dog")),
           std::string("2fd4e1c67a2d28fced849ee1bb76e7391b93eb12"));
}

TEST(sha1_long_message) {
  // Multi-block message.
  CHECK_EQ(hex(sha1("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq")),
           std::string("84983e441c3bd26ebaae4aa1f95129e5e54670f1"));
}

TEST(base64_basic) {
  CHECK_EQ(base64(""), std::string(""));
  CHECK_EQ(base64("f"), std::string("Zg=="));
  CHECK_EQ(base64("fo"), std::string("Zm8="));
  CHECK_EQ(base64("foo"), std::string("Zm9v"));
  CHECK_EQ(base64("foob"), std::string("Zm9vYg=="));
  CHECK_EQ(base64("fooba"), std::string("Zm9vYmE="));
  CHECK_EQ(base64("foobar"), std::string("Zm9vYmFy"));
}

TEST(base64_binary) {
  // base64 of the 20-byte SHA1("") digest.
  CHECK_EQ(base64(sha1("")), std::string("2jmj7l5rSw0yVb/vlWAYkK/YBwk="));
}

TEST(websocket_accept_rfc6455) {
  // key "dGhlIHNhbXBsZSBub25jZQ==" -> accept "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=".
  CHECK_EQ(websocketAccept("dGhlIHNhbXBsZSBub25jZQ=="),
           std::string("s3pPLMBiTxaQ9kYGzzhZRbK+xOo="));
}

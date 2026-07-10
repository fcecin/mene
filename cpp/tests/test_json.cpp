// JSON writer + reader tests.

#include "test_framework.hpp"
#include "mene_json.hpp"

#include <string>
#include <cmath>
#include <limits>
#include <utility>
#include <vector>

using namespace mene::json;

// Writer: string escaping.

TEST(json_escape_basic) {
  CHECK_EQ(escapeString("hello"), std::string("\"hello\""));
  CHECK_EQ(escapeString(""), std::string("\"\""));
}

TEST(json_escape_quote_backslash) {
  CHECK_EQ(escapeString("a\"b"), std::string("\"a\\\"b\""));
  CHECK_EQ(escapeString("a\\b"), std::string("\"a\\\\b\""));
}

TEST(json_escape_short_controls) {
  CHECK_EQ(escapeString("\b\f\n\r\t"), std::string("\"\\b\\f\\n\\r\\t\""));
}

TEST(json_escape_other_controls_uXX) {
  // 0x01 and 0x1F have no short escape; emitted as \u00XX with lowercase hex.
  std::string s;
  s.push_back('\x01');
  s.push_back('\x1f');
  CHECK_EQ(escapeString(s), std::string("\"\\u0001\\u001f\""));
  // 0x00 (NUL) emitted as \u0000.
  std::string z;
  z.push_back('\0');
  CHECK_EQ(escapeString(z), std::string("\"\\u0000\""));
}

TEST(json_escape_slash_not_escaped) {
  CHECK_EQ(escapeString("a/b"), std::string("\"a/b\""));
}

TEST(json_escape_utf8_passthrough) {
  // Multi-byte UTF-8 passes through verbatim.
  std::string s = "\xC3\xA9 \xE4\xB8\x96";
  CHECK_EQ(escapeString(s), std::string("\"\xC3\xA9 \xE4\xB8\x96\""));
}

// Writer: number formatting.

TEST(json_num_integers) {
  CHECK_EQ(formatNumber(0), std::string("0"));
  CHECK_EQ(formatNumber(1), std::string("1"));
  CHECK_EQ(formatNumber(-1), std::string("-1"));
  CHECK_EQ(formatNumber(42), std::string("42"));
  CHECK_EQ(formatNumber(-42), std::string("-42"));
  CHECK_EQ(formatNumber(2147483648.0), std::string("2147483648"));
}

TEST(json_num_neg_zero_normalizes) {
  CHECK_EQ(formatNumber(-0.0), std::string("0"));
}

TEST(json_num_boundary_2pow53) {
  // 2^53 - 1 formats as integer; 2^53 and beyond fall to %.14g.
  CHECK_EQ(formatNumber(9007199254740991.0), std::string("9007199254740991"));
  CHECK_EQ(formatNumber(9007199254740992.0), std::string("9.007199254741e+15"));
  CHECK_EQ(formatNumber(-9007199254740992.0), std::string("-9.007199254741e+15"));
}

TEST(json_num_floats) {
  CHECK_EQ(formatNumber(3.14), std::string("3.14"));
  CHECK_EQ(formatNumber(1.5), std::string("1.5"));
  CHECK_EQ(formatNumber(-2.5), std::string("-2.5"));
  CHECK_EQ(formatNumber(0.1), std::string("0.1"));
  CHECK_EQ(formatNumber(1e20), std::string("1e+20"));
}

TEST(json_num_nan_inf_throw) {
  double nan = std::numeric_limits<double>::quiet_NaN();
  double inf = std::numeric_limits<double>::infinity();
  CHECK_THROWS(formatNumber(nan), std::runtime_error);
  CHECK_THROWS(formatNumber(inf), std::runtime_error);
  CHECK_THROWS(formatNumber(-inf), std::runtime_error);
}

// Writer: JsonWriter arrays/objects (sorted keys, empties).

TEST(json_writer_empty) {
  CHECK_EQ(JsonWriter::array({}), std::string("[]"));
  CHECK_EQ(JsonWriter::object({}), std::string("{}"));
}

TEST(json_writer_array) {
  CHECK_EQ(JsonWriter::array({"1", "2", "3"}), std::string("[1,2,3]"));
  CHECK_EQ(JsonWriter::array({JsonWriter::str("a"), JsonWriter::num(2)}),
           std::string("[\"a\",2]"));
}

TEST(json_writer_object_sorts_keys) {
  // Keys inserted out of order; output is bytewise-ascending.
  std::vector<std::pair<std::string, std::string>> m = {
      {"z", "1"}, {"a", "2"}, {"m", "3"}};
  CHECK_EQ(JsonWriter::object(m), std::string("{\"a\":2,\"m\":3,\"z\":1}"));
}

TEST(json_writer_object_bytewise_order) {
  // Bytewise order: digits < uppercase < lowercase; shorter prefix before longer.
  std::vector<std::pair<std::string, std::string>> m = {
      {"a b", "6"}, {"m", "5"}, {"z", "1"}, {"A", "3"}, {"a", "2"}, {"1", "4"}};
  CHECK_EQ(JsonWriter::object(m),
           std::string("{\"1\":4,\"A\":3,\"a\":2,\"a b\":6,\"m\":5,\"z\":1}"));
}

// Reader.

TEST(json_read_primitives) {
  CHECK(parse("null").isNull());
  CHECK(parse("true").isBool());
  CHECK_EQ(parse("true").b, true);
  CHECK_EQ(parse("false").b, false);
  CHECK(parse("42").isNumber());
  CHECK_EQ(parse("42").n, 42.0);
  CHECK_EQ(parse("-3.5").n, -3.5);
  CHECK_EQ(parse("1e3").n, 1000.0);
  CHECK(parse("\"hi\"").isString());
  CHECK_EQ(parse("\"hi\"").s, std::string("hi"));
}

TEST(json_read_string_escapes) {
  CHECK_EQ(parse("\"a\\\"b\"").s, std::string("a\"b"));
  CHECK_EQ(parse("\"a\\nb\"").s, std::string("a\nb"));
  CHECK_EQ(parse("\"\\t\\r\\b\\f\"").s, std::string("\t\r\b\f"));
  CHECK_EQ(parse("\"a\\/b\"").s, std::string("a/b"));
  // \u escape decodes to UTF-8: U+00E9 -> 0xC3 0xA9.
  CHECK_EQ(parse("\"\\u00e9\"").s, std::string("\xC3\xA9"));
  // Surrogate pair U+1F600 decodes to 4-byte UTF-8.
  CHECK_EQ(parse("\"\\ud83d\\ude00\"").s, std::string("\xF0\x9F\x98\x80"));
}

TEST(json_read_array) {
  Json a = parse("[1,2,3]");
  CHECK(a.isArray());
  CHECK_EQ(a.arr.size(), size_t(3));
  CHECK_EQ(a.arr[0].n, 1.0);
  CHECK_EQ(a.arr[2].n, 3.0);
  CHECK(parse("[]").isArray());
  CHECK_EQ(parse("[]").arr.size(), size_t(0));
}

TEST(json_read_object) {
  Json o = parse("{\"on\":\"start\",\"value\":null}");
  CHECK(o.isObject());
  const Json* on = o.find("on");
  CHECK(on != nullptr);
  CHECK_EQ(on->s, std::string("start"));
  const Json* v = o.find("value");
  CHECK(v != nullptr);
  CHECK(v->isNull());
  CHECK(o.find("missing") == nullptr);
}

TEST(json_read_nested_frame) {
  // A full event frame.
  Json f = parse(
      "{\"type\":\"event\",\"event\":{\"on\":\"put\","
      "\"value\":{\"key\":\"x\",\"value\":\"y\"}}}");
  CHECK_EQ(f.find("type")->s, std::string("event"));
  const Json* ev = f.find("event");
  CHECK(ev && ev->isObject());
  CHECK_EQ(ev->find("on")->s, std::string("put"));
  const Json* val = ev->find("value");
  CHECK(val && val->isObject());
  CHECK_EQ(val->find("key")->s, std::string("x"));
  CHECK_EQ(val->find("value")->s, std::string("y"));
}

TEST(json_read_whitespace_tolerant) {
  Json o = parse("  {  \"a\" : 1 , \"b\" : [ 2 , 3 ] }  ");
  CHECK_EQ(o.find("a")->n, 1.0);
  CHECK_EQ(o.find("b")->arr.size(), size_t(2));
}

TEST(json_read_errors) {
  CHECK_THROWS(parse("{"), ParseError);
  CHECK_THROWS(parse("[1,2"), ParseError);
  CHECK_THROWS(parse("nul"), ParseError);
  CHECK_THROWS(parse("\"unterminated"), ParseError);
  CHECK_THROWS(parse("{\"a\":1} trailing"), ParseError);
  CHECK_THROWS(parse(""), ParseError);
}

// Reader: depth guard.

TEST(json_read_deep_array_throws_no_crash) {
  // ~25k-deep nested array must throw ParseError cleanly, not crash.
  const int kDepth = 25000;
  std::string deep;
  deep.reserve(kDepth * 2 + 1);
  deep.append(kDepth, '[');
  deep.push_back('1');
  deep.append(kDepth, ']');
  CHECK_THROWS(parse(deep), ParseError);
}

TEST(json_read_deep_object_throws_no_crash) {
  // ~25k-deep nested object value must throw ParseError cleanly, not crash.
  const int kDepth = 25000;
  std::string deep;
  deep.reserve(kDepth * 6 + 1);
  for (int i = 0; i < kDepth; ++i) deep += "{\"a\":";
  deep.push_back('1');
  deep.append(kDepth, '}');
  CHECK_THROWS(parse(deep), ParseError);
}

TEST(json_read_legal_depth_still_parses) {
  // Nesting below the limit parses; 150 arrays deep is legal.
  const int kDepth = 150;
  std::string ok;
  ok.append(kDepth, '[');
  ok.push_back('7');
  ok.append(kDepth, ']');
  Json j = parse(ok);
  // Innermost element is 7.
  const Json* cur = &j;
  int seen = 0;
  while (cur->isArray() && !cur->arr.empty()) { cur = &cur->arr[0]; ++seen; }
  CHECK_EQ(seen, kDepth);
  CHECK(cur->isNumber());
  CHECK_EQ(cur->n, 7.0);
}

TEST(json_read_depth_boundary) {
  // 200 container levels is within the limit and parses.
  std::string mid;
  mid.append(200, '[');
  mid.push_back('0');
  mid.append(200, ']');
  bool threw = false;
  try { (void)parse(mid); } catch (const ParseError&) { threw = true; }
  CHECK(!threw);
}

// Reader: non-finite number rejected.

TEST(json_read_overflow_number_throws) {
  // "1e999" overflows to non-finite; the reader rejects it.
  CHECK_THROWS(parse("1e999"), ParseError);
  CHECK_THROWS(parse("-1e999"), ParseError);
  CHECK_THROWS(parse("1e400"), ParseError);
  // A large-but-finite magnitude still parses.
  CHECK(parse("1e300").isNumber());
}

// Reader: surrogate handling.

TEST(json_read_lone_low_surrogate_rejected) {
  // A lone low surrogate is rejected, not encoded.
  CHECK_THROWS(parse("\"\\udc00\""), ParseError);
  CHECK_THROWS(parse("\"\\udfff\""), ParseError);
}

TEST(json_read_lone_high_surrogate_rejected) {
  // A lone high surrogate is rejected.
  CHECK_THROWS(parse("\"\\ud800\""), ParseError);
  CHECK_THROWS(parse("\"\\ud83d nope\""), ParseError);
}

TEST(json_read_valid_surrogate_pair_still_ok) {
  // A valid surrogate pair U+1F600 decodes to 4-byte UTF-8.
  CHECK_EQ(parse("\"\\ud83d\\ude00\"").s, std::string("\xF0\x9F\x98\x80"));
  // A BMP escape below the surrogate range still decodes.
  CHECK_EQ(parse("\"\\u00e9\"").s, std::string("\xC3\xA9"));
}

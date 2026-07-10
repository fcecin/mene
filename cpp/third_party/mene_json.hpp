// Header-only canonical-JSON writer + recursive-descent reader for the Mene wire format.
// The writer emits byte-for-byte identical output to the Lua encoder.

#ifndef MENE_JSON_HPP
#define MENE_JSON_HPP

#include <string>
#include <vector>
#include <utility>
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cmath>
#include <cstring>
#include <stdexcept>
#include <memory>

namespace mene {
namespace json {

// 2^53: boundary at/above which an integer is no longer exactly representable in
// an IEEE double; at or above this magnitude, format falls back to %.14g.
constexpr double kMaxSafeInt = 9007199254740992.0;  // 2^53

// Reader nesting cap. Bounds recursion so hostile deep JSON throws ParseError
// instead of overflowing the C stack; 200 is above any legitimate wire frame.
constexpr int kMaxParseDepth = 200;

// String escaping (canonical).
// Escapes " \ \b \f \n \r \t; other control chars <0x20 as \u00XX (lowercase hex);
// "/" is not escaped; bytes >=0x20 (incl. UTF-8 continuation bytes) pass through.
// Appends the quoted, escaped form (with surrounding quotes) to `out`.
inline void appendEscaped(const std::string& s, std::string& out) {
  out.push_back('"');
  for (unsigned char c : s) {
    switch (c) {
      case '"':  out += "\\\""; break;
      case '\\': out += "\\\\"; break;
      case '\b': out += "\\b";  break;
      case '\f': out += "\\f";  break;
      case '\n': out += "\\n";  break;
      case '\r': out += "\\r";  break;
      case '\t': out += "\\t";  break;
      default:
        if (c < 0x20) {
          // \u00XX, lowercase hex.
          static const char* hex = "0123456789abcdef";
          out += "\\u00";
          out.push_back(hex[(c >> 4) & 0xF]);
          out.push_back(hex[c & 0xF]);
        } else {
          out.push_back(static_cast<char>(c));
        }
    }
  }
  out.push_back('"');
}

inline std::string escapeString(const std::string& s) {
  std::string out;
  out.reserve(s.size() + 2);
  appendEscaped(s, out);
  return out;
}

// Number formatting (canonical).
// v integral and strictly within (-2^53, 2^53) -> base-10 integer (no ".0", no
// exponent); else %.14g. NaN/Inf have no wire representation and throw.
inline std::string formatNumber(double v) {
  if (std::isnan(v)) throw std::runtime_error("mene.encode: cannot encode NaN");
  if (std::isinf(v)) throw std::runtime_error("mene.encode: cannot encode infinity");
  char buf[64];
  // Integral and within the exact-integer range -> plain base-10 integer.
  if (v == std::floor(v) && v < kMaxSafeInt && v > -kMaxSafeInt) {
    // Exact integer in [-(2^53-1), 2^53-1]; +0.0 normalizes -0 to 0.
    long long iv = static_cast<long long>(v + 0.0);
    std::snprintf(buf, sizeof(buf), "%lld", iv);
    return std::string(buf);
  }
  std::snprintf(buf, sizeof(buf), "%.14g", v);
  return std::string(buf);
}

inline void appendBool(bool b, std::string& out) { out += b ? "true" : "false"; }

// JsonWriter — assemble arrays/objects that emit canonical JSON.
// Object keys sorted ascending bytewise at emit time; empty object -> {}, empty
// array -> [].
class JsonWriter {
 public:
  // Raw, already-formatted JSON fragment; caller guarantees validity.
  static std::string raw(std::string s) { return s; }

  static std::string str(const std::string& s) { return escapeString(s); }
  static std::string num(double v) { return formatNumber(v); }
  static std::string boolean(bool b) { return b ? "true" : "false"; }
  static std::string null() { return "null"; }

  // Array from already-serialized element strings, in order.
  static std::string array(const std::vector<std::string>& elems) {
    if (elems.empty()) return "[]";
    std::string out = "[";
    for (size_t i = 0; i < elems.size(); ++i) {
      if (i) out.push_back(',');
      out += elems[i];
    }
    out.push_back(']');
    return out;
  }

  // Object from (key, serialized-value) pairs; keys sorted ascending bytewise so
  // callers can add in any order.
  static std::string object(std::vector<std::pair<std::string, std::string>> members) {
    if (members.empty()) return "{}";
    std::sort(members.begin(), members.end(),
              [](const auto& a, const auto& b) { return a.first < b.first; });
    std::string out = "{";
    for (size_t i = 0; i < members.size(); ++i) {
      if (i) out.push_back(',');
      out += escapeString(members[i].first);
      out.push_back(':');
      out += members[i].second;
    }
    out.push_back('}');
    return out;
  }
};

// Json value + recursive-descent reader.

enum class Type { Null, Bool, Number, String, Array, Object };

struct Json {
  Type type = Type::Null;
  bool b = false;
  double n = 0.0;
  std::string s;
  std::vector<Json> arr;
  // Members in insertion (parse) order; lookup is linear.
  std::vector<std::pair<std::string, Json>> obj;

  bool isNull()   const { return type == Type::Null; }
  bool isBool()   const { return type == Type::Bool; }
  bool isNumber() const { return type == Type::Number; }
  bool isString() const { return type == Type::String; }
  bool isArray()  const { return type == Type::Array; }
  bool isObject() const { return type == Type::Object; }

  // Member access; nullptr if absent or not an object.
  const Json* find(const std::string& key) const {
    if (type != Type::Object) return nullptr;
    for (const auto& kv : obj) if (kv.first == key) return &kv.second;
    return nullptr;
  }

  static Json makeNull() { return Json{}; }
  static Json makeBool(bool v)   { Json j; j.type = Type::Bool;   j.b = v; return j; }
  static Json makeNumber(double v){ Json j; j.type = Type::Number; j.n = v; return j; }
  static Json makeString(std::string v){ Json j; j.type = Type::String; j.s = std::move(v); return j; }
  static Json makeArray()  { Json j; j.type = Type::Array;  return j; }
  static Json makeObject() { Json j; j.type = Type::Object; return j; }
};

class ParseError : public std::runtime_error {
 public:
  explicit ParseError(const std::string& m) : std::runtime_error(m) {}
};

class Parser {
 public:
  explicit Parser(const std::string& src) : s_(src), i_(0), n_(src.size()) {}

  Json parse() {
    skipWs();
    Json v = parseValue(0);
    skipWs();
    if (i_ != n_) fail("trailing characters after JSON value");
    return v;
  }

 private:
  const std::string& s_;
  size_t i_;
  size_t n_;

  [[noreturn]] void fail(const std::string& m) const {
    throw ParseError("JSON parse error at offset " + std::to_string(i_) + ": " + m);
  }

  char peek() const { return i_ < n_ ? s_[i_] : '\0'; }
  char get() { return i_ < n_ ? s_[i_++] : '\0'; }
  bool eof() const { return i_ >= n_; }

  void skipWs() {
    while (i_ < n_) {
      char c = s_[i_];
      if (c == ' ' || c == '\t' || c == '\n' || c == '\r') ++i_;
      else break;
    }
  }

  // `depth` is the nesting level of the value about to be parsed (0 at top);
  // containers increment it for their elements. Exceeding kMaxParseDepth throws
  // ParseError rather than recursing until the C stack overflows.
  Json parseValue(int depth) {
    if (depth > kMaxParseDepth) fail("nesting too deep");
    skipWs();
    if (eof()) fail("unexpected end of input");
    char c = peek();
    switch (c) {
      case '{': return parseObject(depth);
      case '[': return parseArray(depth);
      case '"': return Json::makeString(parseString());
      case 't': case 'f': return parseBool();
      case 'n': return parseNull();
      default:
        if (c == '-' || (c >= '0' && c <= '9')) return parseNumber();
        fail(std::string("unexpected character '") + c + "'");
    }
    return Json{};  // unreachable
  }

  Json parseObject(int depth) {
    Json o = Json::makeObject();
    get();  // consume '{'
    skipWs();
    if (peek() == '}') { get(); return o; }
    for (;;) {
      skipWs();
      if (peek() != '"') fail("expected string key in object");
      std::string key = parseString();
      skipWs();
      if (get() != ':') fail("expected ':' after object key");
      Json val = parseValue(depth + 1);
      o.obj.emplace_back(std::move(key), std::move(val));
      skipWs();
      char c = get();
      if (c == ',') continue;
      if (c == '}') break;
      fail("expected ',' or '}' in object");
    }
    return o;
  }

  Json parseArray(int depth) {
    Json a = Json::makeArray();
    get();  // consume '['
    skipWs();
    if (peek() == ']') { get(); return a; }
    for (;;) {
      Json val = parseValue(depth + 1);
      a.arr.emplace_back(std::move(val));
      skipWs();
      char c = get();
      if (c == ',') continue;
      if (c == ']') break;
      fail("expected ',' or ']' in array");
    }
    return a;
  }

  // Parse a JSON string (leading '"' expected at cursor). Handles standard escapes
  // plus \uXXXX (encoded to UTF-8). Returns decoded bytes.
  std::string parseString() {
    if (get() != '"') fail("expected '\"'");
    std::string out;
    for (;;) {
      if (eof()) fail("unterminated string");
      unsigned char c = static_cast<unsigned char>(get());
      if (c == '"') break;
      if (c == '\\') {
        if (eof()) fail("unterminated escape");
        char e = get();
        switch (e) {
          case '"':  out.push_back('"');  break;
          case '\\': out.push_back('\\'); break;
          case '/':  out.push_back('/');  break;
          case 'b':  out.push_back('\b'); break;
          case 'f':  out.push_back('\f'); break;
          case 'n':  out.push_back('\n'); break;
          case 'r':  out.push_back('\r'); break;
          case 't':  out.push_back('\t'); break;
          case 'u': {
            unsigned cp = parseHex4();
            if (cp >= 0xD800 && cp <= 0xDBFF) {
              // High surrogate must be followed by a low surrogate.
              if (get() != '\\' || get() != 'u') fail("expected low surrogate");
              unsigned lo = parseHex4();
              if (lo < 0xDC00 || lo > 0xDFFF) fail("invalid low surrogate");
              cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
            } else if (cp >= 0xDC00 && cp <= 0xDFFF) {
              // Lone low surrogate is not a valid scalar value; reject.
              fail("unexpected low surrogate");
            }
            appendUtf8(cp, out);
            break;
          }
          default: fail(std::string("invalid escape '\\") + e + "'");
        }
      } else if (c < 0x20) {
        fail("unescaped control character in string");
      } else {
        out.push_back(static_cast<char>(c));
      }
    }
    return out;
  }

  unsigned parseHex4() {
    unsigned v = 0;
    for (int k = 0; k < 4; ++k) {
      if (eof()) fail("truncated \\u escape");
      char c = get();
      v <<= 4;
      if (c >= '0' && c <= '9') v |= unsigned(c - '0');
      else if (c >= 'a' && c <= 'f') v |= unsigned(c - 'a' + 10);
      else if (c >= 'A' && c <= 'F') v |= unsigned(c - 'A' + 10);
      else fail("invalid hex digit in \\u escape");
    }
    return v;
  }

  static void appendUtf8(unsigned cp, std::string& out) {
    if (cp <= 0x7F) {
      out.push_back(static_cast<char>(cp));
    } else if (cp <= 0x7FF) {
      out.push_back(static_cast<char>(0xC0 | (cp >> 6)));
      out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    } else if (cp <= 0xFFFF) {
      out.push_back(static_cast<char>(0xE0 | (cp >> 12)));
      out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
      out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    } else {
      out.push_back(static_cast<char>(0xF0 | (cp >> 18)));
      out.push_back(static_cast<char>(0x80 | ((cp >> 12) & 0x3F)));
      out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
      out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    }
  }

  Json parseNumber() {
    size_t start = i_;
    if (peek() == '-') get();
    while (i_ < n_ && s_[i_] >= '0' && s_[i_] <= '9') ++i_;
    if (peek() == '.') { get(); while (i_ < n_ && s_[i_] >= '0' && s_[i_] <= '9') ++i_; }
    if (peek() == 'e' || peek() == 'E') {
      get();
      if (peek() == '+' || peek() == '-') get();
      while (i_ < n_ && s_[i_] >= '0' && s_[i_] <= '9') ++i_;
    }
    std::string tok = s_.substr(start, i_ - start);
    if (tok.empty() || tok == "-") fail("invalid number");
    double v = std::strtod(tok.c_str(), nullptr);
    // Overflow (e.g. "1e999") yields a non-finite double with no canonical JSON
    // representation; reject at parse time rather than admitting inf/nan.
    if (!std::isfinite(v)) fail("number out of range");
    return Json::makeNumber(v);
  }

  Json parseBool() {
    if (s_.compare(i_, 4, "true") == 0) { i_ += 4; return Json::makeBool(true); }
    if (s_.compare(i_, 5, "false") == 0) { i_ += 5; return Json::makeBool(false); }
    fail("invalid literal");
    return Json{};
  }

  Json parseNull() {
    if (s_.compare(i_, 4, "null") == 0) { i_ += 4; return Json::makeNull(); }
    fail("invalid literal");
    return Json{};
  }
};

// Parse a JSON document. Throws ParseError on malformed input.
inline Json parse(const std::string& src) {
  Parser p(src);
  return p.parse();
}

}  // namespace json
}  // namespace mene

#endif  // MENE_JSON_HPP

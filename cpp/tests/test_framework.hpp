// Minimal assert/test harness. TEST registers a case; CHECK/CHECK_EQ/CHECK_THROWS
// record failures; runAll runs all cases and returns 0 iff all pass.

#ifndef MENE_TEST_FRAMEWORK_HPP
#define MENE_TEST_FRAMEWORK_HPP

#include <string>
#include <vector>
#include <functional>
#include <sstream>
#include <iostream>

namespace mene {
namespace test {

struct Case {
  std::string name;
  std::function<void(int&)> fn;  // arg: per-case failure counter
};

inline std::vector<Case>& registry() {
  static std::vector<Case> r;
  return r;
}

struct Registrar {
  Registrar(const std::string& name, std::function<void(int&)> fn) {
    registry().push_back({name, std::move(fn)});
  }
};

// Printable string for CHECK_EQ diagnostics.
template <typename T>
std::string show(const T& v) {
  std::ostringstream os;
  os << v;
  return os.str();
}
inline std::string show(const std::string& v) { return "\"" + v + "\""; }
inline std::string show(bool v) { return v ? "true" : "false"; }

inline int runAll() {
  int total = 0, passed = 0, failedCases = 0;
  for (auto& c : registry()) {
    ++total;
    int fails = 0;
    try {
      c.fn(fails);
    } catch (const std::exception& e) {
      std::cout << "  [THROW] " << c.name << ": " << e.what() << "\n";
      ++fails;
    } catch (...) {
      std::cout << "  [THROW] " << c.name << ": unknown exception\n";
      ++fails;
    }
    if (fails == 0) {
      ++passed;
      std::cout << "  [PASS] " << c.name << "\n";
    } else {
      ++failedCases;
      std::cout << "  [FAIL] " << c.name << " (" << fails << " check(s) failed)\n";
    }
  }
  std::cout << "\n"
            << (failedCases == 0 ? "OK" : "FAILED") << ": " << passed << "/" << total
            << " test cases passed";
  if (failedCases) std::cout << ", " << failedCases << " failed";
  std::cout << "\n";
  return failedCases == 0 ? 0 : 1;
}

}  // namespace test
}  // namespace mene

// `__fails` is the per-case failure counter CHECK macros increment.
#define TEST(NAME)                                                             \
  static void mene_test_##NAME(int& __fails);                                  \
  static ::mene::test::Registrar mene_test_reg_##NAME(#NAME,                   \
                                                      mene_test_##NAME);       \
  static void mene_test_##NAME(int& __fails)

#define CHECK(COND)                                                            \
  do {                                                                         \
    if (!(COND)) {                                                             \
      ++__fails;                                                               \
      std::cout << "    CHECK failed: " << #COND << "  @ " << __FILE__ << ":"  \
                << __LINE__ << "\n";                                           \
    }                                                                         \
  } while (0)

#define CHECK_EQ(A, B)                                                         \
  do {                                                                         \
    auto __a = (A);                                                            \
    auto __b = (B);                                                            \
    if (!(__a == __b)) {                                                       \
      ++__fails;                                                               \
      std::cout << "    CHECK_EQ failed: " << #A << " == " << #B << "\n"       \
                << "      lhs = " << ::mene::test::show(__a) << "\n"           \
                << "      rhs = " << ::mene::test::show(__b) << "\n"           \
                << "      @ " << __FILE__ << ":" << __LINE__ << "\n";          \
    }                                                                         \
  } while (0)

// Asserts EXPR throws an exception of (at least) type EXC.
#define CHECK_THROWS(EXPR, EXC)                                                \
  do {                                                                         \
    bool __threw = false;                                                      \
    try { (void)(EXPR); }                                                      \
    catch (const EXC&) { __threw = true; }                                     \
    catch (...) { __threw = false; }                                          \
    if (!__threw) {                                                            \
      ++__fails;                                                               \
      std::cout << "    CHECK_THROWS failed: " << #EXPR << " did not throw "   \
                << #EXC << "  @ " << __FILE__ << ":" << __LINE__ << "\n";      \
    }                                                                         \
  } while (0)

#endif  // MENE_TEST_FRAMEWORK_HPP

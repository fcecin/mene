// Entry point. Runs all self-registered TEST cases; returns 0 iff all pass.

#include "test_framework.hpp"

#include <iostream>

int main() {
  std::cout << "mene-tests: running libmene unit tests\n\n";
  return mene::test::runAll();
}

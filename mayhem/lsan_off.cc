// Leak detection off at build time (ASan/UBSan stay on); see the fleet's C rules.
extern "C" int __lsan_is_turned_off() { return 1; }

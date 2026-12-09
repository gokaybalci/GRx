#include "../Logic.h"
#include <cstdio>
static int failed;
#define CHECK(x) do { if (!(x)) { printf("FAIL line %d: %s\n", __LINE__, #x); failed++; } } while (0)
int main() {
    CHECK(IGTThresholdFails(999, "<1000"));
    CHECK(!IGTThresholdFails(1000, "<1000"));
    CHECK(IGTThresholdFails(100001, ">100000"));
    CHECK(!IGTThresholdFails(100000, ">100000"));
    CHECK(!IGTThresholdFails(5, ""));
    CHECK(!IGTThresholdFails(5, "<"));
    CHECK(!IGTThresholdFails(5, "x10"));
    CHECK(IGTIsDayHour(12, 7, 19));
    CHECK(!IGTIsDayHour(19, 7, 19));
    CHECK(!IGTIsDayHour(3, 7, 19));
    CHECK(IGTIsDayHour(23, 18, 6));  // day wraps midnight
    CHECK(IGTIsDayHour(2, 18, 6));
    CHECK(!IGTIsDayHour(12, 18, 6));
    printf(failed ? "%d failed\n" : "all passed\n", failed);
    return failed != 0;
}

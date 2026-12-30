#include "lecm_runtime.h"

int main(void) {
    if (lecm_runtime_abi_version() != 1) return 1;
    if (lecm_runtime_accepts_abi(1) != 1) return 2;
    if (lecm_runtime_accepts_abi(0) != 0) return 3;
    if (lecm_runtime_accepts_abi(2) != 0) return 4;
    return 0;
}

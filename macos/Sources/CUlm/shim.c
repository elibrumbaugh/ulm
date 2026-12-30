#include "ulm.h"

/* SwiftPM needs a translation unit for this C target. The real symbols live
 * in macos/.build-ffi/libulm_ffi.a, which the Ulm targets link by path. */
int ulm_c_shim_anchor(void) {
    return 0;
}

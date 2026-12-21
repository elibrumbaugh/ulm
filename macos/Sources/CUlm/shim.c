#include "ulm.h"

/* SwiftPM needs a translation unit for this C target. The real symbols live
 * in libulm_ffi.a, which the Ulm targets link. */
int ulm_c_shim_anchor(void) {
    return 0;
}

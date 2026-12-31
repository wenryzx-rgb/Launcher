# 32-bit Windows 7 SP1 target for the ElyPrismLauncher Windows 7 port.
# Based on the stock x86-windows triplet, but keeps dependencies static and
# targets the Windows 7 API level so vcpkg libraries do not pull in Windows 8+
# imports.
set(VCPKG_TARGET_ARCHITECTURE x86)
set(VCPKG_CRT_LINKAGE dynamic)
set(VCPKG_LIBRARY_LINKAGE static)

set(VCPKG_C_FLAGS "${VCPKG_C_FLAGS} /D_WIN32_WINNT=0x0601 /DWINVER=0x0601")
set(VCPKG_CXX_FLAGS "${VCPKG_CXX_FLAGS} /D_WIN32_WINNT=0x0601 /DWINVER=0x0601")

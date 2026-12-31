#!/usr/bin/env python3
"""Static Windows 7 SP1 x86 package checks.

This is intentionally a static check: it verifies that the produced package
contains only 32-bit x86 PE files, has the required runtime and OpenSSL DLLs,
and does not import DLLs or functions that are unavailable on Windows 7 SP1.
It does NOT prove that the launcher runs on a real Windows 7 machine; that
still has to be tested on actual hardware/a VM.

Usage:
    python scripts/verify-win7-x86.py install-portable
"""

from __future__ import annotations

import argparse
import struct
import sys
from pathlib import Path
from typing import Dict, List, Optional, Tuple


MACHINE_I386 = 0x014C
PE32_MAGIC = 0x10B
PE32PLUS_MAGIC = 0x20B

# Files intentionally removed from the portable package. d3dcompiler_47.dll is
# built for Windows 8 (subsystem 6.02) and is not needed without ANGLE;
# libEGL/libGLESv2 are Qt's ANGLE fallback, only loaded dynamically and not
# needed by the launcher (the 3D skin preview is guarded by hasOpenGL()).
FORBIDDEN_FILES = {
    "d3dcompiler_47.dll",
    "libegl.dll",
    "libglesv2.dll",
    "opengl32sw.dll",
    "vc_redist.x86.exe",
}

# Runtime DLLs that must be shipped app-local (portable package, no VC++
# redistributable or KB2999226 required).
REQUIRED_FILES = [
    "elyprismlauncher.exe",
    "libssl-1_1.dll",
    "libcrypto-1_1.dll",
    "msvcp140.dll",
    "msvcp140_1.dll",
    "vcruntime140.dll",
    "ucrtbase.dll",
    "platforms/qwindows.dll",
]

# DLLs that exist on a stock Windows 7 SP1 (x86) installation and may be
# imported by the package. Imports of anything else must be satisfied by a DLL
# shipped in the package root.
WIN7_SYSTEM_DLLS = {
    "advapi32.dll",
    "bcrypt.dll",
    "cabinet.dll",
    "comctl32.dll",
    "comdlg32.dll",
    "crypt32.dll",
    "d3d9.dll",
    "d3d11.dll",
    "dnsapi.dll",
    "dwmapi.dll",
    "dxgi.dll",
    "gdi32.dll",
    "imm32.dll",
    "iphlpapi.dll",
    "kernel32.dll",
    "mpr.dll",
    "msi.dll",
    "msimg32.dll",
    "msvcrt.dll",
    "netapi32.dll",
    "normaliz.dll",
    "ntdll.dll",
    "ole32.dll",
    "oleaut32.dll",
    "opengl32.dll",
    "propsys.dll",
    "rpcrt4.dll",
    "secur32.dll",
    "setupapi.dll",
    "shell32.dll",
    "shlwapi.dll",
    "user32.dll",
    "userenv.dll",
    "uxtheme.dll",
    "version.dll",
    "wininet.dll",
    "winmm.dll",
    "winspool.drv",
    "wintrust.dll",
    "ws2_32.dll",
    "wtsapi32.dll",
}

# Function names that are only available in Windows 8, 8.1, 10, or 11.
# Grouped for readability; the check itself is a simple case-insensitive match
# of every imported symbol against this set.
POST_WIN7_FUNCTIONS = {
    # Windows 8 synchronization / wait APIs
    "WaitOnAddress",
    "WakeByAddressSingle",
    "WakeByAddressAll",
    "InitializeSynchronizationBarrier",
    "EnterSynchronizationBarrier",
    "DeleteSynchronizationBarrier",
    # Windows 8+ time APIs
    "GetSystemTimePreciseAsFileTime",
    "GetSystemTimeAdjustmentPrecise",
    "QueryInterruptTime",
    "QueryInterruptTimePrecise",
    "QueryUnbiasedInterruptTimePrecise",
    "QueryAuxiliaryCounterFrequency",
    "ConvertAuxiliaryCounterToPerformanceCounter",
    "ConvertPerformanceCounterToAuxiliaryCounter",
    # Windows 8+ loader / file / memory APIs
    "SetDefaultDllDirectories",
    "AddDllDirectory",
    "RemoveDllDirectory",
    "LoadPackagedLibrary",
    "CreateFile2",
    "CopyFile2",
    "GetTempPath2A",
    "GetTempPath2W",
    "GetOverlappedResultEx",
    "CreateFileMappingFromApp",
    "MapViewOfFileFromApp",
    "DiscardVirtualMemory",
    "OfferVirtualMemory",
    "ReclaimVirtualMemory",
    "PrefetchVirtualMemory",
    "VirtualAlloc2",
    "VirtualAlloc2FromApp",
    "MapViewOfFile3",
    "MapViewOfFile3FromApp",
    "UnmapViewOfFile2",
    "UnmapViewOfFileEx",
    "GetMachineTypeAttributes",
    "GetFileInformationByName",
    "SetFileInformationByName",
    "IsWow64Process2",
    "GetFirmwareType",
    "GetFirmwareEnvironmentVariableExW",
    "GetFirmwareEnvironmentVariableExA",
    # Windows 8+ process / thread / package APIs
    "GetProcessMitigationPolicy",
    "SetProcessMitigationPolicy",
    "GetProcessInformation",
    "SetProcessInformation",
    "GetThreadInformation",
    "SetThreadInformation",
    "GetThreadDescription",
    "SetThreadDescription",
    "GetCurrentPackageFullName",
    "GetCurrentPackageId",
    "GetCurrentPackageFamilyName",
    "GetCurrentPackagePath",
    "GetPackageFullName",
    "GetPackageFamilyName",
    "GetPackagePath",
    "GetPackageInfo",
    "GetPackageApplicationIds",
    "GetApplicationUserModelId",
    "GetCurrentApplicationUserModelId",
    "PackageFamilyNameFromFullName",
    "PackageFullNameFromId",
    "PackageIdFromFullName",
    "PackageNameAndPublisherIdFromFamilyName",
    "GetSystemCpuSetInformation",
    "GetProcessDefaultCpuSets",
    "SetProcessDefaultCpuSets",
    "GetThreadSelectedCpuSets",
    "SetThreadSelectedCpuSets",
    "GetProcessDefaultCpuSetMasks",
    "SetProcessDefaultCpuSetMasks",
    "GetThreadSelectedCpuSetMasks",
    "SetThreadSelectedCpuSetMasks",
    # WinRT / combase APIs (Windows 8+)
    "RoInitialize",
    "RoUninitialize",
    "RoGetActivationFactory",
    "RoActivateInstance",
    "RoRegisterActivationFactories",
    "WindowsCreateString",
    "WindowsCreateStringReference",
    "WindowsDeleteString",
    "WindowsDuplicateString",
    "WindowsGetStringRawBuffer",
    "WindowsGetStringLen",
    "WindowsCompareStringOrdinal",
    "WindowsStringHasEmbeddedNull",
    # Windows 8+ DPI / pointer / touch APIs
    "GetDpiForWindow",
    "GetDpiForSystem",
    "GetDpiForMonitor",
    "GetScaleFactorForMonitor",
    "GetSystemMetricsForDpi",
    "SystemParametersInfoForDpi",
    "AdjustWindowRectExForDpi",
    "EnableNonClientDpiScaling",
    "SetProcessDpiAwarenessContext",
    "SetThreadDpiAwarenessContext",
    "GetThreadDpiAwarenessContext",
    "GetWindowDpiAwarenessContext",
    "GetDpiFromDpiAwarenessContext",
    "AreDpiAwarenessContextsEqual",
    "GetAwarenessFromDpiAwarenessContext",
    "SetProcessDpiAwareness",
    "GetProcessDpiAwareness",
    "LogicalToPhysicalPointForPerMonitorDPI",
    "PhysicalToLogicalPointForPerMonitorDPI",
    "GetPointerInfo",
    "GetPointerInfoHistory",
    "GetPointerFrameInfo",
    "GetPointerFrameInfoHistory",
    "GetPointerType",
    "GetPointerCursorId",
    "GetPointerDevice",
    "GetPointerDeviceRects",
    "GetPointerDeviceCursors",
    "GetPointerDeviceProperties",
    "GetPointerDevices",
    "GetPointerPenInfo",
    "GetPointerPenInfoHistory",
    "GetPointerTouchInfo",
    "GetPointerTouchInfoHistory",
    "GetPointerFramePenInfo",
    "GetPointerFramePenInfoHistory",
    "GetPointerFrameTouchInfo",
    "GetPointerFrameTouchInfoHistory",
    "EnableMouseInPointer",
    "IsMouseInPointerEnabled",
    "InjectTouchInput",
    "InitializeTouchInjection",
    "InjectSyntheticPointerInput",
    "RegisterPointerInputTarget",
    "RegisterPointerInputTargetEx",
    "UnregisterPointerInputTarget",
    "UnregisterPointerInputTargetEx",
    "GetWindowFeedbackSetting",
    "SetWindowFeedbackSetting",
    # Windows 8+ networking APIs
    "GetHostNameW",
    "SetSocketMediaStreamingMode",
    "GetAddrInfoExCancel",
    "GetAddrInfoExOverlappedResult",
    "DnsQueryEx",
    "DnsCancelQuery",
    "GetNetworkConnectivityHint",
    "NotifyNetworkConnectivityHintChange",
    "GetTcpStatisticsEx2",
    "GetUdpStatisticsEx2",
    "GetIpStatisticsEx2",
    # Windows 8.1+ graphics APIs
    "CreateDXGIFactory2",
    "D3D12CreateDevice",
    "D3D12GetDebugInterface",
    "D3D12SerializeRootSignature",
    # Windows 8+ AppContainer APIs
    "CreateAppContainerProfile",
    "DeleteAppContainerProfile",
    "DeriveAppContainerSidFromAppContainerName",
    "GetAppContainerFolderPath",
    "GetAppContainerRegistryLocation",
    # Windows 8+ crypto APIs (Windows 7 only has the older CNG subset)
    "BCryptKeyDerivation",
}

# DLL names that must never be imported (absent on Windows 7, or deliberately
# removed from the package).
FORBIDDEN_IMPORT_DLLS = {
    "d3dcompiler_47.dll",
    "combase.dll",
    "dcomp.dll",
    "windows.ui.dll",
    "d3d12.dll",
    "opengl32sw.dll",
    "libegl.dll",
    "libglesv2.dll",
}

POST_WIN7_FUNCTIONS_LOWER = {name.lower() for name in POST_WIN7_FUNCTIONS}


class PEError(Exception):
    pass


class PEImage:
    """Minimal pure-stdlib PE32/PE32+ parser (imports and exports)."""

    def __init__(self, path: Path):
        self.path = path
        self.data = path.read_bytes()
        data = self.data
        if len(data) < 0x40 or data[:2] != b"MZ":
            raise PEError("not an MZ executable")
        self.pe_offset = struct.unpack_from("<I", data, 0x3C)[0]
        if self.pe_offset + 24 > len(data):
            raise PEError("PE header outside file")
        if data[self.pe_offset:self.pe_offset + 4] != b"PE\0\0":
            raise PEError("missing PE signature")
        coff = self.pe_offset + 4
        (self.machine, self.section_count, _ts, _sym_ptr, _sym_count,
         self.optional_header_size, self.characteristics) = struct.unpack_from("<HHIIIHH", data, coff)
        opt = coff + 20
        if opt + self.optional_header_size > len(data) or self.optional_header_size < 2:
            raise PEError("optional header outside file")
        self.magic = struct.unpack_from("<H", data, opt)[0]
        if self.magic == PE32_MAGIC:
            self.image_base = struct.unpack_from("<I", data, opt + 28)[0]
            self.subsystem = struct.unpack_from("<H", data, opt + 68)[0]
            self.num_rva = struct.unpack_from("<I", data, opt + 92)[0]
            dd_offset = opt + 96
        elif self.magic == PE32PLUS_MAGIC:
            self.image_base = struct.unpack_from("<Q", data, opt + 24)[0]
            self.subsystem = struct.unpack_from("<H", data, opt + 68)[0]
            self.num_rva = struct.unpack_from("<I", data, opt + 108)[0]
            dd_offset = opt + 112
        else:
            raise PEError("unsupported optional header magic 0x%x" % self.magic)
        self.data_dirs: List[Tuple[int, int]] = []
        for index in range(min(self.num_rva, 16)):
            offset = dd_offset + index * 8
            if offset + 8 <= opt + self.optional_header_size and offset + 8 <= len(data):
                self.data_dirs.append(struct.unpack_from("<II", data, offset))
            else:
                self.data_dirs.append((0, 0))
        section_offset = opt + self.optional_header_size
        self.sections: List[Tuple[int, int, int, int]] = []
        for index in range(self.section_count):
            offset = section_offset + index * 40
            if offset + 40 > len(data):
                raise PEError("section header outside file")
            vsize, va, raw_size, raw_ptr = struct.unpack_from("<IIII", data, offset + 8)
            self.sections.append((va, max(vsize, raw_size), raw_ptr, raw_size))

    def rva_to_offset(self, rva: int) -> Optional[int]:
        for va, size, raw_ptr, raw_size in self.sections:
            if va <= rva < va + size:
                offset = raw_ptr + (rva - va)
                if 0 <= offset < len(self.data):
                    return offset
        return None

    def read_cstring(self, rva: int) -> Optional[str]:
        offset = self.rva_to_offset(rva)
        if offset is None:
            return None
        end = self.data.find(b"\0", offset)
        if end < 0:
            return None
        return self.data[offset:end].decode("latin-1", "replace")

    def _read_thunks(self, rva: int, is_64: bool) -> List[str]:
        result: List[str] = []
        if not rva:
            return result
        offset = self.rva_to_offset(rva)
        if offset is None:
            return result
        step = 8 if is_64 else 4
        fmt = "<Q" if is_64 else "<I"
        ordinal_mask = (1 << 63) if is_64 else (1 << 31)
        while offset + step <= len(self.data):
            value = struct.unpack_from(fmt, self.data, offset)[0]
            if value == 0:
                break
            if value & ordinal_mask:
                result.append("#%d" % (value & 0xFFFF))
            else:
                name_offset = self.rva_to_offset(value)
                if name_offset is not None and name_offset + 2 <= len(self.data):
                    end = self.data.find(b"\0", name_offset + 2)
                    if end >= 0:
                        result.append(self.data[name_offset + 2:end].decode("latin-1", "replace"))
            offset += step
        return result

    def imports(self) -> Dict[str, List[str]]:
        result: Dict[str, List[str]] = {}
        is_64 = self.magic == PE32PLUS_MAGIC
        # Normal import descriptor table (data directory index 1).
        if len(self.data_dirs) > 1 and self.data_dirs[1][0]:
            offset = self.rva_to_offset(self.data_dirs[1][0])
            if offset is not None:
                while offset + 20 <= len(self.data):
                    ilt, timestamp, forwarder, name_rva, iat = struct.unpack_from("<IIIII", self.data, offset)
                    if not (ilt or timestamp or forwarder or name_rva or iat):
                        break
                    dll = self.read_cstring(name_rva)
                    if dll:
                        result.setdefault(dll, []).extend(self._read_thunks(ilt or iat, is_64))
                    offset += 20
        # Delay-load import descriptor table (data directory index 13).
        if len(self.data_dirs) > 13 and self.data_dirs[13][0]:
            offset = self.rva_to_offset(self.data_dirs[13][0])
            if offset is not None:
                while offset + 32 <= len(self.data):
                    (attrs, name_rva, _hmod, _iat, int_rva, _bound, _unload,
                     timestamp) = struct.unpack_from("<IIIIIIII", self.data, offset)
                    if not (attrs or name_rva or _hmod or _iat or int_rva or _bound or _unload or timestamp):
                        break
                    if not (attrs & 1):
                        if name_rva >= self.image_base:
                            name_rva -= self.image_base
                        if int_rva >= self.image_base:
                            int_rva -= self.image_base
                    dll = self.read_cstring(name_rva)
                    if dll:
                        result.setdefault(dll, []).extend(self._read_thunks(int_rva, is_64))
                    offset += 32
        return result

    def export_names(self) -> List[str]:
        names: List[str] = []
        if not self.data_dirs or not self.data_dirs[0][0]:
            return names
        offset = self.rva_to_offset(self.data_dirs[0][0])
        if offset is None or offset + 40 > len(self.data):
            return names
        (_chars, _ts, _maj, _min, _name_rva, _base, _nfunc, nnames,
         _addr_funcs, addr_names, addr_ords) = struct.unpack_from("<IIHHIIIIIII", self.data, offset)
        names_offset = self.rva_to_offset(addr_names)
        if names_offset is None:
            return names
        for index in range(nnames):
            entry = names_offset + index * 4
            if entry + 4 > len(self.data):
                break
            name_rva = struct.unpack_from("<I", self.data, entry)[0]
            name = self.read_cstring(name_rva)
            if name:
                names.append(name)
        return names


def check_package(root: Path) -> List[str]:
    errors: List[str] = []

    if not root.is_dir():
        return ["package directory does not exist: %s" % root]

    # Required files.
    for rel_name in REQUIRED_FILES:
        path = root / rel_name
        if not path.is_file():
            errors.append("required file missing: %s" % rel_name)

    # Forbidden files anywhere in the package.
    for path in sorted(p for p in root.rglob("*") if p.is_file()):
        rel = path.relative_to(root).as_posix()
        if path.name.lower() in FORBIDDEN_FILES:
            errors.append("forbidden file present: %s" % rel)

    # Enumerate all PE files and verify machine type.
    pe_files = sorted(
        p for p in root.rglob("*")
        if p.is_file() and p.suffix.lower() in (".exe", ".dll")
    )
    if not pe_files:
        errors.append("no .exe/.dll files found in package")
        return errors

    parsed: Dict[Path, PEImage] = {}
    for path in pe_files:
        rel = path.relative_to(root).as_posix()
        try:
            pe = PEImage(path)
        except (OSError, PEError, struct.error) as exc:
            errors.append("cannot parse PE %s: %s" % (rel, exc))
            continue
        parsed[path] = pe
        if pe.machine != MACHINE_I386 or pe.magic != PE32_MAGIC:
            errors.append(
                "not a 32-bit x86 PE file: %s (machine=0x%04x, magic=0x%x)"
                % (rel, pe.machine, pe.magic)
            )

    # OpenSSL 1.1.1 DLLs: presence is checked above; verify exports/imports.
    ssl_path = root / "libssl-1_1.dll"
    crypto_path = root / "libcrypto-1_1.dll"
    if ssl_path in parsed and crypto_path in parsed:
        ssl_pe = parsed[ssl_path]
        crypto_pe = parsed[crypto_path]
        try:
            ssl_exports = set(ssl_pe.export_names())
            crypto_exports = set(crypto_pe.export_names())
        except struct.error as exc:
            errors.append("cannot read OpenSSL exports: %s" % exc)
            ssl_exports = set()
            crypto_exports = set()
        required_ssl = {"SSL_CTX_new", "TLS_client_method", "OPENSSL_init_ssl"}
        required_crypto = {"OPENSSL_init_crypto", "OpenSSL_version_num", "CRYPTO_malloc"}
        for name in sorted(required_ssl - ssl_exports):
            errors.append("libssl-1_1.dll is missing expected export: %s" % name)
        for name in sorted(required_crypto - crypto_exports):
            errors.append("libcrypto-1_1.dll is missing expected export: %s" % name)
        if not any(dll.lower() == "libcrypto-1_1.dll" for dll in ssl_pe.imports()):
            errors.append("libssl-1_1.dll does not import libcrypto-1_1.dll")

    # Import audit.
    root_files = {p.name.lower() for p in root.iterdir() if p.is_file()}
    import_count = 0
    imported_dlls = set()
    for path in sorted(parsed):
        pe = parsed[path]
        rel = path.relative_to(root).as_posix()
        try:
            imports = pe.imports()
        except (PEError, struct.error) as exc:
            errors.append("cannot parse imports of %s: %s" % (rel, exc))
            continue
        for dll, functions in imports.items():
            dll_lower = dll.lower()
            imported_dlls.add(dll_lower)
            if dll_lower in FORBIDDEN_IMPORT_DLLS or dll_lower.startswith("api-ms-win-core-winrt"):
                errors.append("forbidden/Windows 8+ DLL import in %s: %s" % (rel, dll))
                continue
            if dll_lower not in root_files and dll_lower not in WIN7_SYSTEM_DLLS:
                errors.append(
                    "unresolved or Windows 8+ DLL import in %s: %s" % (rel, dll)
                )
            for function in functions:
                import_count += 1
                if function.startswith("#"):
                    continue
                if function.lower() in POST_WIN7_FUNCTIONS_LOWER:
                    errors.append(
                        "Windows 8+/10-only import in %s: %s!%s" % (rel, dll, function)
                    )

    if not errors:
        print("Package: %s" % root)
        print("PE files: %d (all PE32/i386 x86: OK)" % len(parsed))
        print("Required runtime files: OK (%s)" % ", ".join(REQUIRED_FILES))
        print("OpenSSL 1.1.1 DLLs: libssl-1_1.dll + libcrypto-1_1.dll present, x86, expected exports OK")
        print(
            "Imports: %d symbols from %d DLLs; no Windows 8+/10-only DLL or function imports"
            % (import_count, len(imported_dlls))
        )
        print("OK: Windows 7 SP1 x86 static package checks passed.")
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package_dir", type=Path, help="directory containing the portable package")
    args = parser.parse_args()
    root = args.package_dir.resolve()
    errors = check_package(root)
    if errors:
        print("FAILED: Windows 7 x86 package verification found %d problem(s):" % len(errors), file=sys.stderr)
        for error in errors:
            print("  - %s" % error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())

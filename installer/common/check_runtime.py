#!/usr/bin/env python3
"""
CHATGPT-AI runtime checker.

This script validates the local Python runtime used by Lazarus AI Suite
external components. It intentionally avoids installing anything.
"""

import argparse
import importlib
import platform
import struct
import sys
from pathlib import Path


def detect_pe_arch(path: Path) -> str:
    try:
        with path.open("rb") as f:
            if f.read(2) != b"MZ":
                return ""
            f.seek(0x3C)
            pe_offset = struct.unpack("<I", f.read(4))[0]
            f.seek(pe_offset)
            if f.read(4) != b"PE\x00\x00":
                return ""
            machine = struct.unpack("<H", f.read(2))[0]
            if machine == 0x8664:
                return "x86_64"
            if machine == 0x014C:
                return "x86"
    except Exception:
        return ""
    return ""


def check_windows_openssl(base_dir: Path, expected_arch: str) -> bool:
    if platform.system().lower() != "windows":
        return True
    if expected_arch == "x86":
        expected_files = ("libssl-1_1.dll", "libcrypto-1_1.dll")
    else:
        expected_arch = "x86_64"
        expected_files = ("libssl-1_1-x64.dll", "libcrypto-1_1-x64.dll")

    all_ok = True
    for name in expected_files:
        dll = base_dir / name
        if not dll.exists():
            print(f"[WARN] OpenSSL ({expected_arch}) ausente: {dll}")
            all_ok = False
            continue
        pe_arch = detect_pe_arch(dll)
        if pe_arch and pe_arch != expected_arch:
            print(f"[WARN] OpenSSL arquitetura incorreta em {dll}: esperado {expected_arch}, encontrado {pe_arch}")
            all_ok = False
        else:
            print(f"[OK] OpenSSL ({expected_arch}): {dll}")
    return all_ok


def check_import(package_name: str) -> bool:
    try:
        importlib.import_module(package_name)
        print(f"[OK] import {package_name}")
        return True
    except Exception as exc:
        print(f"[WARN] import {package_name}: {exc}")
        return False


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate CHATGPT-AI runtime")
    parser.add_argument("--profile", default="core", choices=["core", "vision", "ml", "voice", "full", "arm"], help="Runtime profile")
    parser.add_argument("--install-dir", default="", help="Installation directory")
    parser.add_argument("--arch", default="", help="Target architecture (x86_64 or x86)")
    args = parser.parse_args()

    print("CHATGPT-AI Runtime Check")
    print(f"System: {platform.system()}")
    print(f"Machine: {platform.machine()}")
    print(f"Python: {sys.version.split()[0]}")
    print(f"Executable: {sys.executable}")

    ok = True
    expected_arch = args.arch or ("x86_64" if platform.machine().lower() in ("amd64", "x86_64") else "x86")

    if args.install_dir:
        install_dir = Path(args.install_dir)
        print(f"InstallDir: {install_dir}")
        if not install_dir.exists():
            print("[WARN] install directory not found")
        elif platform.system().lower() == "windows":
            ssl_dir = install_dir / "runtime" / "openssl"
            if not ssl_dir.exists():
                ssl_dir = install_dir / "openssl"
            ok = check_windows_openssl(ssl_dir, expected_arch) and ok

    root_dir = Path(__file__).resolve().parents[2]
    ng_bin = root_dir / "NeuroGraph" / "bin"
    if platform.system().lower() == "windows" and ng_bin.exists():
        ng_arch = expected_arch
        for exe in ("neurograph_studio.exe", "neurograph_native.exe"):
            detected = detect_pe_arch(ng_bin / exe)
            if detected:
                ng_arch = detected
                break
        ok = check_windows_openssl(ng_bin, ng_arch) and ok

    # Minimal dependencies used by Python-enabled integrations.
    for pkg in ["requests"]:
        ok = check_import(pkg) and ok

    if args.profile in ("vision", "full"):
        for pkg in ["numpy", "PIL"]:
            ok = check_import(pkg) and ok
        # cv2 may be unavailable on ARM depending on distro/wheel support.
        check_import("cv2")

    if args.profile in ("ml", "full"):
        for pkg in ["numpy", "pandas"]:
            ok = check_import(pkg) and ok
        check_import("sklearn")

    if args.profile in ("voice", "full"):
        check_import("numpy")
        check_import("onnxruntime")
        check_import("paddlespeech")
        check_import("pyttsx3")
        print("[INFO] Modelo TTS padrao preparado no runtime: parakeet")

    print("Runtime ready." if ok else "Runtime has warnings/errors.")
    return 0 if ok else 2


if __name__ == "__main__":
    raise SystemExit(main())

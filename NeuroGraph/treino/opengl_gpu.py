#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Acelerador GPU via OpenGL 4.3+ Compute Shaders (SSBO) em Python puro (ctypes).

Usa exclusivamente `opengl32.dll` / `gdi32.dll` / `user32.dll` no Windows — sem
necessidade de CUDA, PyOpenGL ou moderngl. Compatível com placas NVIDIA, AMD e
Intel que suportem OpenGL 4.3+ (ex.: NVIDIA GeForce GT 730 OpenGL 4.6).

Se a máquina não tiver GPU com OpenGL 4.3+, faz fallback transparente para NumPy CPU.
"""
from __future__ import annotations

import ctypes
import sys
import time
from ctypes import wintypes
from typing import Any

import numpy as np

GL_VENDOR = 0x1F00
GL_RENDERER = 0x1F01
GL_VERSION = 0x1F02
GL_COMPUTE_SHADER = 0x91B9
GL_COMPILE_STATUS = 0x8B81
GL_LINK_STATUS = 0x8B82
GL_SHADER_STORAGE_BUFFER = 0x90D2
GL_DYNAMIC_DRAW = 0x88E8
GL_SHADER_STORAGE_BARRIER_BIT = 0x00002000

SHADER_MATMUL = b"""#version 430 core
layout(local_size_x = 16, local_size_y = 16) in;
layout(std430, binding = 0) readonly buffer BufA { float A[]; };
layout(std430, binding = 1) readonly buffer BufB { float B[]; };
layout(std430, binding = 2) buffer BufC { float C[]; };
uniform int uM;
uniform int uK;
uniform int uN;
uniform int uMode; // 0: A*B, 1: A^T*B (A[K,M], B[K,N]), 2: A*B^T (A[M,K], B[N,K])
shared float tileA[16][16];
shared float tileB[16][16];
void main() {
  int lx = int(gl_LocalInvocationID.x);
  int ly = int(gl_LocalInvocationID.y);
  int col = int(gl_GlobalInvocationID.x);
  int row = int(gl_GlobalInvocationID.y);
  float acc = 0.0;
  int numTiles = (uK + 15) / 16;
  for (int t = 0; t < numTiles; ++t) {
    int kA = t * 16 + lx;
    int kB = t * 16 + ly;
    if (uMode == 0) {
      tileA[ly][lx] = (row < uM && kA < uK) ? A[row * uK + kA] : 0.0;
      tileB[ly][lx] = (kB < uK && col < uN) ? B[kB * uN + col] : 0.0;
    } else if (uMode == 1) {
      tileA[ly][lx] = (kA < uK && row < uM) ? A[kA * uM + row] : 0.0;
      tileB[ly][lx] = (kB < uK && col < uN) ? B[kB * uN + col] : 0.0;
    } else {
      tileA[ly][lx] = (row < uM && kA < uK) ? A[row * uK + kA] : 0.0;
      tileB[ly][lx] = (col < uN && kB < uK) ? B[col * uK + kB] : 0.0;
    }
    barrier();
    for (int k = 0; k < 16; ++k) acc += tileA[ly][k] * tileB[k][lx];
    barrier();
  }
  if (row >= uM || col >= uN) return;
  C[row * uN + col] = acc;
}
"""


class _PIXELFORMATDESCRIPTOR(ctypes.Structure):
    _fields_ = [
        ("nSize", wintypes.WORD), ("nVersion", wintypes.WORD), ("dwFlags", wintypes.DWORD),
        ("iPixelType", wintypes.BYTE), ("cColorBits", wintypes.BYTE),
        ("cRedBits", wintypes.BYTE), ("cRedShift", wintypes.BYTE),
        ("cGreenBits", wintypes.BYTE), ("cGreenShift", wintypes.BYTE),
        ("cBlueBits", wintypes.BYTE), ("cBlueShift", wintypes.BYTE),
        ("cAlphaBits", wintypes.BYTE), ("cAlphaShift", wintypes.BYTE),
        ("cAccumBits", wintypes.BYTE), ("cAccumRedBits", wintypes.BYTE),
        ("cAccumGreenBits", wintypes.BYTE), ("cAccumBlueBits", wintypes.BYTE),
        ("cAccumAlphaBits", wintypes.BYTE), ("cDepthBits", wintypes.BYTE),
        ("cStencilBits", wintypes.BYTE), ("cAuxBuffers", wintypes.BYTE),
        ("iLayerType", wintypes.BYTE), ("bReserved", wintypes.BYTE),
        ("dwLayerMask", wintypes.DWORD), ("dwVisibleMask", wintypes.DWORD),
        ("dwDamageMask", wintypes.DWORD),
    ]


class OpenGLGPUAccelerator:
    """Acelerador matricial float32 via Compute Shaders OpenGL 4.3+."""

    _shared_instance: "OpenGLGPUAccelerator | None" = None

    @classmethod
    def get_shared(cls) -> "OpenGLGPUAccelerator":
        if cls._shared_instance is None or not cls._shared_instance.available:
            cls._shared_instance = cls()
        return cls._shared_instance

    def __init__(self) -> None:
        self.available = False
        self.vendor = ""
        self.renderer = ""
        self.version = ""
        self.last_error = ""
        self.dispatches = 0
        self._hwnd = None
        self._hdc = None
        self._hrc = None
        self._prog = 0
        self._bufs = (ctypes.c_uint * 3)()
        self._caps = [0, 0, 0]
        self._gl: dict[str, Any] = {}
        self._init_context()

    def _init_context(self) -> None:
        if sys.platform != "win32":
            self.last_error = "Contexto WGL OpenGL disponível apenas no Windows (fallback CPU)."
            return
        try:
            user32 = ctypes.windll.user32
            gdi32 = ctypes.windll.gdi32
            opengl32 = ctypes.windll.opengl32
            self._user32, self._gdi32, self._opengl32 = user32, gdi32, opengl32

            user32.CreateWindowExW.argtypes = [
                wintypes.DWORD, wintypes.LPCWSTR, wintypes.LPCWSTR, wintypes.DWORD,
                ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int,
                wintypes.HWND, wintypes.HMENU, wintypes.HINSTANCE, wintypes.LPVOID,
            ]
            user32.CreateWindowExW.restype = wintypes.HWND
            user32.GetDC.argtypes = [wintypes.HWND]
            user32.GetDC.restype = wintypes.HDC
            user32.ReleaseDC.argtypes = [wintypes.HWND, wintypes.HDC]
            user32.ReleaseDC.restype = ctypes.c_int
            user32.DestroyWindow.argtypes = [wintypes.HWND]
            user32.DestroyWindow.restype = wintypes.BOOL
            gdi32.ChoosePixelFormat.argtypes = [wintypes.HDC, ctypes.c_void_p]
            gdi32.ChoosePixelFormat.restype = ctypes.c_int
            gdi32.SetPixelFormat.argtypes = [wintypes.HDC, ctypes.c_int, ctypes.c_void_p]
            gdi32.SetPixelFormat.restype = wintypes.BOOL
            opengl32.wglCreateContext.argtypes = [wintypes.HDC]
            opengl32.wglCreateContext.restype = wintypes.HANDLE
            opengl32.wglMakeCurrent.argtypes = [wintypes.HDC, wintypes.HANDLE]
            opengl32.wglMakeCurrent.restype = wintypes.BOOL
            opengl32.wglGetCurrentContext.argtypes = []
            opengl32.wglGetCurrentContext.restype = wintypes.HANDLE
            opengl32.wglDeleteContext.argtypes = [wintypes.HANDLE]
            opengl32.wglDeleteContext.restype = wintypes.BOOL
            opengl32.glGetString.argtypes = [ctypes.c_uint]
            opengl32.glGetString.restype = ctypes.c_char_p
            opengl32.wglGetProcAddress.argtypes = [ctypes.c_char_p]
            opengl32.wglGetProcAddress.restype = ctypes.c_void_p

            self._hwnd = user32.CreateWindowExW(0, "STATIC", "NeuroGraphPyGL", 0, 0, 0, 1, 1, None, None, None, None)
            self._hdc = user32.GetDC(self._hwnd)
            pfd = _PIXELFORMATDESCRIPTOR()
            pfd.nSize = ctypes.sizeof(pfd)
            pfd.nVersion = 1
            pfd.dwFlags = 0x20 | 0x04 | 0x01
            pfd.iPixelType = 0
            pfd.cColorBits = 32
            pf = gdi32.ChoosePixelFormat(self._hdc, ctypes.byref(pfd))
            if not pf or not gdi32.SetPixelFormat(self._hdc, pf, ctypes.byref(pfd)):
                self.last_error = "SetPixelFormat falhou."
                self.close()
                return

            self._hrc = opengl32.wglCreateContext(self._hdc)
            if not self._hrc or not opengl32.wglMakeCurrent(self._hdc, self._hrc):
                self.last_error = "wglCreateContext/wglMakeCurrent falhou."
                self.close()
                return

            self.vendor = (opengl32.glGetString(GL_VENDOR) or b"").decode("utf-8", "replace")
            self.renderer = (opengl32.glGetString(GL_RENDERER) or b"").decode("utf-8", "replace")
            self.version = (opengl32.glGetString(GL_VERSION) or b"").decode("utf-8", "replace")

            def _bind(name: bytes, restype: Any, argtypes: list[Any]) -> Any:
                ptr = opengl32.wglGetProcAddress(name)
                if not ptr:
                    return None
                return ctypes.WINFUNCTYPE(restype, *argtypes)(ptr)

            sigs = {
                "glCreateShader": (ctypes.c_uint, [ctypes.c_uint]),
                "glShaderSource": (None, [ctypes.c_uint, ctypes.c_int, ctypes.POINTER(ctypes.c_char_p), ctypes.POINTER(ctypes.c_int)]),
                "glCompileShader": (None, [ctypes.c_uint]),
                "glGetShaderiv": (None, [ctypes.c_uint, ctypes.c_uint, ctypes.POINTER(ctypes.c_int)]),
                "glGetShaderInfoLog": (None, [ctypes.c_uint, ctypes.c_int, ctypes.POINTER(ctypes.c_int), ctypes.c_char_p]),
                "glDeleteShader": (None, [ctypes.c_uint]),
                "glCreateProgram": (ctypes.c_uint, []),
                "glAttachShader": (None, [ctypes.c_uint, ctypes.c_uint]),
                "glLinkProgram": (None, [ctypes.c_uint]),
                "glGetProgramiv": (None, [ctypes.c_uint, ctypes.c_uint, ctypes.POINTER(ctypes.c_int)]),
                "glUseProgram": (None, [ctypes.c_uint]),
                "glDeleteProgram": (None, [ctypes.c_uint]),
                "glGenBuffers": (None, [ctypes.c_int, ctypes.POINTER(ctypes.c_uint)]),
                "glDeleteBuffers": (None, [ctypes.c_int, ctypes.POINTER(ctypes.c_uint)]),
                "glBindBuffer": (None, [ctypes.c_uint, ctypes.c_uint]),
                "glBufferData": (None, [ctypes.c_uint, ctypes.c_ssize_t, ctypes.c_void_p, ctypes.c_uint]),
                "glBufferSubData": (None, [ctypes.c_uint, ctypes.c_ssize_t, ctypes.c_ssize_t, ctypes.c_void_p]),
                "glGetBufferSubData": (None, [ctypes.c_uint, ctypes.c_ssize_t, ctypes.c_ssize_t, ctypes.c_void_p]),
                "glBindBufferBase": (None, [ctypes.c_uint, ctypes.c_uint, ctypes.c_uint]),
                "glDispatchCompute": (None, [ctypes.c_uint, ctypes.c_uint, ctypes.c_uint]),
                "glMemoryBarrier": (None, [ctypes.c_uint]),
                "glGetUniformLocation": (ctypes.c_int, [ctypes.c_uint, ctypes.c_char_p]),
                "glUniform1i": (None, [ctypes.c_int, ctypes.c_int]),
            }
            for fname, (rt, at) in sigs.items():
                fn = _bind(fname.encode("ascii"), rt, at)
                if fn is None:
                    self.last_error = f"Função OpenGL 4.3 ausente: {fname}"
                    self.close()
                    return
                self._gl[fname] = fn

            sh = self._gl["glCreateShader"](GL_COMPUTE_SHADER)
            src_ptr = ctypes.c_char_p(SHADER_MATMUL)
            self._gl["glShaderSource"](sh, 1, ctypes.byref(src_ptr), None)
            self._gl["glCompileShader"](sh)
            status = ctypes.c_int(0)
            self._gl["glGetShaderiv"](sh, GL_COMPILE_STATUS, ctypes.byref(status))
            if status.value == 0:
                buf = ctypes.create_string_buffer(1024)
                self._gl["glGetShaderInfoLog"](sh, 1024, None, buf)
                self.last_error = "Erro compilando shader GLSL: " + buf.value.decode("utf-8", "replace")
                self._gl["glDeleteShader"](sh)
                self.close()
                return

            prog = self._gl["glCreateProgram"]()
            self._gl["glAttachShader"](prog, sh)
            self._gl["glLinkProgram"](prog)
            self._gl["glDeleteShader"](sh)
            self._gl["glGetProgramiv"](prog, GL_LINK_STATUS, ctypes.byref(status))
            if status.value == 0:
                self.last_error = "Erro linkando programa OpenGL."
                self._gl["glDeleteProgram"](prog)
                self.close()
                return

            self._prog = prog
            self._gl["glGenBuffers"](3, self._bufs)
            self._uM = self._gl["glGetUniformLocation"](prog, b"uM")
            self._uK = self._gl["glGetUniformLocation"](prog, b"uK")
            self._uN = self._gl["glGetUniformLocation"](prog, b"uN")
            self._uMode = self._gl["glGetUniformLocation"](prog, b"uMode")
            self.available = True
        except Exception as exc:
            self.last_error = str(exc)
            self.close()

    def _upload(self, slot: int, arr: np.ndarray) -> None:
        buf = self._bufs[slot]
        nbytes = arr.nbytes
        self._gl["glBindBuffer"](GL_SHADER_STORAGE_BUFFER, buf)
        if nbytes > self._caps[slot]:
            new_cap = max(nbytes, self._caps[slot] * 2)
            self._gl["glBufferData"](GL_SHADER_STORAGE_BUFFER, new_cap, None, GL_DYNAMIC_DRAW)
            self._caps[slot] = new_cap
        self._gl["glBufferSubData"](GL_SHADER_STORAGE_BUFFER, 0, nbytes, arr.ctypes.data)

    def _dispatch_mm(self, A: np.ndarray, B: np.ndarray, mode: int) -> np.ndarray:
        A32 = np.ascontiguousarray(A, dtype=np.float32)
        B32 = np.ascontiguousarray(B, dtype=np.float32)
        if mode == 0:
            M, K = A32.shape
            N = B32.shape[1]
        elif mode == 1:
            K, M = A32.shape
            N = B32.shape[1]
        else:
            M, K = A32.shape
            N = B32.shape[0]

        if not self.available or (M * K * N) < 16_384:
            if mode == 0:
                return A32 @ B32
            if mode == 1:
                return A32.T @ B32
            return A32 @ B32.T

        if self._opengl32.wglGetCurrentContext() != self._hrc:
            self._opengl32.wglMakeCurrent(self._hdc, self._hrc)
        self._upload(0, A32)
        self._upload(1, B32)

        out = np.empty((M, N), dtype=np.float32)
        buf_c = self._bufs[2]
        self._gl["glBindBuffer"](GL_SHADER_STORAGE_BUFFER, buf_c)
        if out.nbytes > self._caps[2]:
            new_cap = max(out.nbytes, self._caps[2] * 2)
            self._gl["glBufferData"](GL_SHADER_STORAGE_BUFFER, new_cap, None, GL_DYNAMIC_DRAW)
            self._caps[2] = new_cap

        self._gl["glBindBufferBase"](GL_SHADER_STORAGE_BUFFER, 0, self._bufs[0])
        self._gl["glBindBufferBase"](GL_SHADER_STORAGE_BUFFER, 1, self._bufs[1])
        self._gl["glBindBufferBase"](GL_SHADER_STORAGE_BUFFER, 2, buf_c)

        self._gl["glUseProgram"](self._prog)
        self._gl["glUniform1i"](self._uM, M)
        self._gl["glUniform1i"](self._uK, K)
        self._gl["glUniform1i"](self._uN, N)
        self._gl["glUniform1i"](self._uMode, mode)
        self._gl["glDispatchCompute"]((N + 15) // 16, (M + 15) // 16, 1)
        self._gl["glMemoryBarrier"](GL_SHADER_STORAGE_BARRIER_BIT)
        self._gl["glBindBuffer"](GL_SHADER_STORAGE_BUFFER, buf_c)
        self._gl["glGetBufferSubData"](GL_SHADER_STORAGE_BUFFER, 0, out.nbytes, out.ctypes.data)
        self.dispatches += 1
        return out

    def matmul(self, A: np.ndarray, B: np.ndarray) -> np.ndarray:
        return self._dispatch_mm(A, B, 0)

    def matmul_at_b(self, A: np.ndarray, B: np.ndarray) -> np.ndarray:
        return self._dispatch_mm(A, B, 1)

    def matmul_a_bt(self, A: np.ndarray, B: np.ndarray) -> np.ndarray:
        return self._dispatch_mm(A, B, 2)

    def summary(self) -> str:
        if self.available:
            return f"OpenGL GPU Ativo: {self.renderer} ({self.vendor} | {self.version})"
        return f"OpenGL GPU Indisponível (CPU fallback): {self.last_error}"

    def benchmark(self, m: int = 128, k: int = 96, n: int = 1536) -> dict[str, Any]:
        rng = np.random.default_rng(42)
        A = rng.standard_normal((m, k), dtype=np.float32) * 0.1
        B = rng.standard_normal((k, n), dtype=np.float32) * 0.1
        t0 = time.perf_counter()
        ref = A @ B
        cpu_ms = (time.perf_counter() - t0) * 1000.0
        if not self.available:
            return {"available": False, "error": self.last_error, "cpu_ms": round(cpu_ms, 3)}
        # Warmup
        _ = self.matmul(A, B)
        t0 = time.perf_counter()
        for _ in range(5):
            got = self.matmul(A, B)
        gpu_ms = ((time.perf_counter() - t0) * 1000.0) / 5.0
        max_err = float(np.max(np.abs(got - ref)))
        return {
            "available": True,
            "vendor": self.vendor,
            "renderer": self.renderer,
            "version": self.version,
            "shape": [m, k, n],
            "gpu_ms": round(gpu_ms, 3),
            "cpu_ms": round(cpu_ms, 3),
            "max_err": round(max_err, 6),
        }

    def close(self) -> None:
        try:
            if self._hrc and self._hdc:
                self._opengl32.wglMakeCurrent(self._hdc, self._hrc)
                if self._prog and "glDeleteProgram" in self._gl:
                    self._gl["glDeleteProgram"](self._prog)
                    self._prog = 0
                if self._bufs[0] and "glDeleteBuffers" in self._gl:
                    self._gl["glDeleteBuffers"](3, self._bufs)
                    self._bufs = (ctypes.c_uint * 3)()
                self._opengl32.wglMakeCurrent(None, None)
            if self._hrc:
                self._opengl32.wglDeleteContext(self._hrc)
                self._hrc = None
            if self._hdc and self._hwnd:
                self._user32.ReleaseDC(self._hwnd, self._hdc)
                self._hdc = None
            if self._hwnd:
                self._user32.DestroyWindow(self._hwnd)
                self._hwnd = None
        except Exception:
            pass
        self.available = False

    def __del__(self) -> None:
        self.close()


if __name__ == "__main__":
    acc = OpenGLGPUAccelerator()
    print(acc.summary())
    print("Benchmark:", acc.benchmark())
    acc.close()

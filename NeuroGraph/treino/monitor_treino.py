#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Telemetria ao vivo e persistência de Checkpoint (Parar & Retomar) do NeuroGraph.

Emite linhas estruturadas `@@MONITOR|{json}` no stdout (capturadas em tempo real pela
aba visual "📈 Monitor de Treino" do NeuroGraph Studio) e grava checkpoints em
`treino/dados/processados/treino_checkpoint.json` para parar e retomar exatamente do
ponto salvo.
"""
from __future__ import annotations

import json
import os
import sys
from datetime import datetime
from pathlib import Path
from typing import Any

DIR_TREINO = Path(__file__).resolve().parent
DIR_PROCESSADOS = DIR_TREINO / "dados" / "processados"
ARQ_MONITOR_LIVE = DIR_PROCESSADOS / "monitor_treino_live.json"
ARQ_CHECKPOINT_JSON = DIR_PROCESSADOS / "treino_checkpoint.json"
ARQ_CHECKPOINT_BIN = DIR_PROCESSADOS / "treino_checkpoint.ngckpt"
ARQ_STOP = DIR_TREINO / ".stop_training"

_HW_CACHE: dict[str, Any] = {"mtime": -1.0, "data": None}


def _caminho_neurograph_cfg() -> Path:
    local_app = os.environ.get("LOCALAPPDATA")
    if local_app:
        return Path(local_app) / "NeuroGraph" / "neurograph.cfg"
    return Path.home() / ".config" / "NeuroGraph" / "neurograph.cfg"


def formatar_nome_dispositivo(use_gpu: bool, use_cpu: bool) -> str:
    if use_gpu and use_cpu:
        return "Híbrido — GPU (OpenGL) + CPU (Usar Tudo)"
    if use_gpu:
        return "Placa Gráfica — GPU (OpenGL 4.3+)"
    if use_cpu:
        return "CPU (Processador Multi-Thread)"
    return "Pausado (GPU e CPU desativados)"


def ler_hardware_vivo(force: bool = False) -> dict[str, Any]:
    """Lê rapidamente o modo de hardware atual (GPU/CPU/Híbrido) do neurograph.cfg gravado por fsetmain.pas.

    Usa cache baseado no mtime do arquivo para permitir checagem ao vivo durante cada época/lote
    sem overhead perceptível (< 0.02 ms quando não houve alteração).
    """
    cfg = _caminho_neurograph_cfg()
    try:
        mtime = cfg.stat().st_mtime if cfg.exists() else -2.0
    except OSError:
        mtime = -2.0

    if (not force) and _HW_CACHE["data"] is not None and _HW_CACHE["mtime"] == mtime:
        return dict(_HW_CACHE["data"])

    training_device = 0
    use_gpu = False
    use_cpu = True
    has_use_cpu = False
    has_use_gpu = False
    cpu_threads = 0

    if cfg.exists():
        try:
            for raw in cfg.read_text(encoding="utf-8", errors="ignore").splitlines():
                if ":" not in raw:
                    continue
                k, v = raw.split(":", 1)
                ku = k.strip().upper()
                vs = v.strip()
                if ku == "TRAININGDEVICE":
                    try:
                        training_device = int(vs)
                    except ValueError:
                        training_device = 0
                elif ku == "USEOPENGL":
                    has_use_gpu = True
                    use_gpu = vs == "1" or vs.lower() == "true"
                elif ku == "USECPU":
                    has_use_cpu = True
                    use_cpu = vs == "1" or vs.lower() == "true"
                elif ku == "CPUTHREADS":
                    try:
                        cpu_threads = int(vs)
                    except ValueError:
                        cpu_threads = 0
        except OSError:
            pass

    if not has_use_gpu:
        use_gpu = training_device in (1, 2)
    if not has_use_cpu:
        use_cpu = training_device in (0, 2)

    if use_gpu and use_cpu:
        training_device = 2
    elif use_gpu:
        training_device = 1
    elif use_cpu:
        training_device = 0

    res = {
        "training_device": training_device,
        "use_gpu": bool(use_gpu),
        "use_opengl": bool(use_gpu),
        "use_cpu": bool(use_cpu),
        "use_hybrid": bool(use_gpu and use_cpu),
        "cpu_threads": cpu_threads,
        "device_name": formatar_nome_dispositivo(use_gpu, use_cpu),
    }
    _HW_CACHE["mtime"] = mtime
    _HW_CACHE["data"] = res
    return dict(res)


def parada_solicitada() -> bool:
    return ARQ_STOP.exists()


def emitir_monitor(
    *,
    status: str = "treinando",
    task: str = "",
    current_item: str = "-",
    model_path: str = "",
    dataset_path: str = "",
    mode: str = "com_grafo",
    device: str = "CPU Multi-Thread",
    using_gpu: bool = False,
    using_cpu: bool | None = None,
    use_graph: bool = True,
    gpu_dispatches: int = 0,
    input_tokens: int = 0,
    output_tokens: int = 0,
    input_features: int = 0,
    output_vocab: int = 0,
    total_docs: int = 0,
    done_docs: int = 0,
    total_steps: int = 0,
    done_steps: int = 0,
    epoch: int = 0,
    total_epochs: int = 0,
    loss: float = 0.0,
    val_loss: float = -1.0,
    acc: float = 0.0,
    elapsed_ms: int = 0,
    checkpoint_bin: str = "",
    command_args: str = "",
    gravar_live: bool = False,
) -> dict[str, Any]:
    if using_cpu is None:
        try:
            hw = ler_hardware_vivo()
            using_cpu = bool(hw.get("use_cpu", True))
        except Exception:
            using_cpu = not using_gpu
    payload: dict[str, Any] = {
        "status": status,
        "task": task,
        "current_item": current_item,
        "model_path": str(model_path),
        "dataset_path": str(dataset_path),
        "mode": mode,
        "device": device,
        "using_gpu": bool(using_gpu),
        "using_cpu": bool(using_cpu),
        "use_graph": bool(use_graph),
        "gpu_dispatches": int(gpu_dispatches),
        "input_tokens": int(input_tokens),
        "output_tokens": int(output_tokens),
        "input_features": int(input_features),
        "output_vocab": int(output_vocab),
        "total_docs": int(total_docs),
        "done_docs": int(done_docs),
        "total_steps": int(total_steps),
        "done_steps": int(done_steps),
        "epoch": int(epoch),
        "total_epochs": int(total_epochs),
        "loss": round(float(loss), 5),
        "val_loss": round(float(val_loss), 5),
        "acc": round(float(acc), 5),
        "elapsed_ms": int(elapsed_ms),
        "checkpoint_bin": str(checkpoint_bin),
        "command_args": str(command_args),
        "updated_at": datetime.now().isoformat(timespec="seconds"),
    }
    print("@@MONITOR|" + json.dumps(payload, ensure_ascii=False), flush=True)
    if gravar_live:
        try:
            DIR_PROCESSADOS.mkdir(parents=True, exist_ok=True)
            ARQ_MONITOR_LIVE.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        except OSError:
            pass
    return payload


def salvar_checkpoint(dados: dict[str, Any]) -> Path:
    DIR_PROCESSADOS.mkdir(parents=True, exist_ok=True)
    out = dict(dados)
    out["updated_at"] = datetime.now().isoformat(timespec="seconds")
    tmp = ARQ_CHECKPOINT_JSON.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(out, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    os.replace(tmp, ARQ_CHECKPOINT_JSON)
    return ARQ_CHECKPOINT_JSON


def carregar_checkpoint() -> dict[str, Any] | None:
    if not ARQ_CHECKPOINT_JSON.exists():
        return None
    try:
        dados = json.loads(ARQ_CHECKPOINT_JSON.read_text(encoding="utf-8"))
        return dados if isinstance(dados, dict) else None
    except Exception:
        return None


def limpar_checkpoint() -> None:
    for p in (ARQ_CHECKPOINT_JSON, ARQ_CHECKPOINT_BIN):
        try:
            if p.exists():
                p.unlink()
        except OSError:
            pass

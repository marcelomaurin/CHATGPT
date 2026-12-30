#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Treinamento Completo sobre Todos os Documentos de Referência com Ablação Com/Sem Grafo e GPU OpenGL.

Recursos:
1. Usa a lógica de curadoria/treino do usuário (`curador_chatgpt.py`, `gerenciador_bases.py`)
   para percorrer e incluir TODOS os documentos da pasta de referência (`.txt`, `.md`, `.pdf` —
   por padrão todas as 243 obras públicas do corpus Machado de Assis).
2. Permite treinar:
   - `com_grafo`: NeuroGraph completo (Grafo Associativo + Camadas Ocultas).
   - `sem_grafo`: Somente Rede Neural MLP (sem arestas/memória do grafo associativo).
   - `comparar`: Executa o comparativo A/B justo (Com Grafo vs. Sem Grafo) sobre
     exatamente o mesmo dataset de treino e holdout de validação, emitindo um veredito
     objetivo se o grafo ajudou ou atrapalhou.
3. Suporte opcional a aceleração GPU via OpenGL 4.3+ Compute Shaders (`--usar-opengl`),
   compatível com placas NVIDIA, AMD e Intel sem depender de CUDA.
"""
from __future__ import annotations

import argparse
import json
import math
import os
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path
from typing import Any

import numpy as np

if sys.platform == "win32" and hasattr(sys.stdout, "reconfigure"):
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
        sys.stderr.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass

DIR_TREINO = Path(__file__).resolve().parent
DIR_NEUROGRAPH = DIR_TREINO.parent
DIR_CONTEXTUAL_V7 = DIR_NEUROGRAPH / "experiments" / "contextual_v7"
DIR_BIN = DIR_NEUROGRAPH / "bin"

if str(DIR_CONTEXTUAL_V7) not in sys.path:
    sys.path.insert(0, str(DIR_CONTEXTUAL_V7))
if str(DIR_TREINO) not in sys.path:
    sys.path.insert(0, str(DIR_TREINO))

from curador_chatgpt import (
    curar_pdf_com_chatgpt,
    curar_transcricao_com_chatgpt,
    eh_par_conceitual_valido,
    extrair_pares_heuristicos,
    normalizar_texto_neurograph,
    tem_ia_ativa,
)
from gerenciador_bases import (
    DIR_BASES,
    NEGATIVOS_ABSTENCAO_TREINO,
    NEGATIVOS_ABSTENCAO_VAL,
    _carregar_exemplos_lista,
    _f1_tokens,
    ativar_base,
    coletar_documentos_referencia,
    filtrar_documento_referencia,
    garantir_backup_legado,
    ler_arquivo_referencia,
    limpar_texto_referencia,
)
from model import EOS, REFUSE, Example, TokenGraph, tokenize
from monitor_treino import (
    ARQ_CHECKPOINT_BIN,
    carregar_checkpoint,
    emitir_monitor,
    formatar_nome_dispositivo,
    ler_hardware_vivo,
    limpar_checkpoint,
    parada_solicitada,
    salvar_checkpoint,
)
from opengl_gpu import OpenGLGPUAccelerator


def caminho_cfg_fsetmain() -> Path:
    """Resolve o caminho compartilhado de neurograph.cfg gravado por fsetmain.pas (TSetMain)."""
    if sys.platform == "win32":
        base = os.environ.get("LOCALAPPDATA") or os.environ.get("APPDATA") or str(Path.home() / "AppData" / "Local")
        return Path(base) / "NeuroGraph" / "neurograph.cfg"
    xdg = os.environ.get("XDG_CONFIG_HOME") or str(Path.home() / ".config")
    return Path(xdg) / "NeuroGraph" / "neurograph.cfg"


def ler_setup_fsetmain() -> dict[str, Any]:
    """Lê os parâmetros persistidos por fsetmain.pas (formato CHAVE:VALOR)."""
    arq = caminho_cfg_fsetmain()
    cfg: dict[str, Any] = {
        "config_path": str(arq),
        "exists": False,
        "training_device": 0,
        "use_opengl": False,
        "use_gpu": False,
        "use_cpu": True,
        "use_hybrid": False,
        "cpu_threads": 0,
        "use_graph": True,
        "docs_referencia_dir": "",
        "device_name": "CPU (Processador Multi-Thread)",
    }
    if not arq.exists():
        return cfg
    cfg["exists"] = True
    has_use_gpu = False
    has_use_cpu = False
    try:
        for linha in arq.read_text(encoding="utf-8", errors="replace").splitlines():
            if ":" not in linha:
                continue
            chave, val = linha.split(":", 1)
            chave = chave.strip().upper()
            val = val.strip()
            if chave == "TRAININGDEVICE":
                try:
                    dev = int(val)
                    cfg["training_device"] = dev if dev in (0, 1, 2) else 0
                except ValueError:
                    pass
            elif chave == "USEOPENGL":
                has_use_gpu = True
                cfg["use_opengl"] = val in ("1", "true", "True", "TRUE")
            elif chave == "USECPU":
                has_use_cpu = True
                cfg["use_cpu"] = val in ("1", "true", "True", "TRUE")
            elif chave == "CPUTHREADS":
                try:
                    cfg["cpu_threads"] = max(0, int(val))
                except ValueError:
                    pass
            elif chave == "USEGRAPH":
                cfg["use_graph"] = val not in ("0", "false", "False", "FALSE")
            elif chave == "DOCSREFERENCIADIR" and val:
                cfg["docs_referencia_dir"] = val
    except Exception:
        pass
    if not has_use_gpu:
        cfg["use_opengl"] = cfg["training_device"] in (1, 2)
    if not has_use_cpu:
        cfg["use_cpu"] = cfg["training_device"] in (0, 2)
    cfg["use_gpu"] = bool(cfg["use_opengl"])
    cfg["use_hybrid"] = bool(cfg["use_opengl"] and cfg["use_cpu"])
    if cfg["use_hybrid"]:
        cfg["training_device"] = 2
    elif cfg["use_opengl"]:
        cfg["training_device"] = 1
    elif cfg["use_cpu"]:
        cfg["training_device"] = 0
    cfg["device_name"] = formatar_nome_dispositivo(cfg["use_gpu"], cfg["use_cpu"])
    return cfg


def construir_dataset_todos_documentos(
    nome_base: str = "base_pretreino",
    docs_referencia: list[str] | None = None,
    pares_por_doc: int = 3,
    usar_llm: bool = False,
    api_key: str | None = None,
) -> dict[str, Any]:
    """Percorre TODOS os documentos de referência usando a lógica de curadoria do usuário."""
    garantir_backup_legado()
    pasta_base = (DIR_BASES / nome_base).resolve()
    pasta_docs = pasta_base / "documentos_referencia"
    pasta_dados = pasta_base / "dados"
    pasta_modelos = pasta_base / "modelos"
    pasta_docs.mkdir(parents=True, exist_ok=True)
    pasta_dados.mkdir(parents=True, exist_ok=True)
    pasta_modelos.mkdir(parents=True, exist_ok=True)

    fontes = [Path(f) for f in docs_referencia] if docs_referencia else None
    arquivos = coletar_documentos_referencia(fontes, pasta_docs)
    if not arquivos:
        raise FileNotFoundError("Nenhum documento de referência (.txt, .md, .pdf) encontrado.")

    ia_ok = usar_llm and tem_ia_ativa(api_key)
    pares_por_doc = max(1, pares_por_doc)

    treino: list[dict[str, Any]] = []
    validacao: list[dict[str, Any]] = []
    vistos_treino: set[str] = set()
    vistos_val: set[str] = set()
    docs_processados = 0
    docs_treino_cnt = 0
    docs_val_cnt = 0
    tot_in_tok = 0
    tot_out_tok = 0
    n_total = len(arquivos)
    interrompido = False

    print("\n" + "=" * 74)
    print(f"=== CONSTRUINDO DATASET COM TODOS OS {n_total} DOCUMENTOS DE REFERÊNCIA ===")
    print(f"Lógica de curadoria: curador_chatgpt.py (heurística + conceitos + contexto) | LLM ativo: {ia_ok}")
    print("=" * 74, flush=True)
    _hw_cfg = ler_setup_fsetmain()
    _use_gl_lbl = bool(_hw_cfg.get("use_opengl", False))
    _dev_lbl = "Placa Gráfica — GPU (OpenGL 4.3+)" if _use_gl_lbl else "CPU Multi-Thread"
    emitir_monitor(
        status="treinando",
        task="Curadoria de Todos os Documentos (preparando lote)",
        current_item="Iniciando varredura dos documentos...",
        dataset_path=str(pasta_docs),
        mode="curadoria",
        device=_dev_lbl,
        using_gpu=_use_gl_lbl,
        total_docs=n_total,
        done_docs=0,
        total_steps=n_total,
        done_steps=0,
    )

    for idx, (arq, genero) in enumerate(arquivos):
        if parada_solicitada():
            interrompido = True
            print(f"[PARADA SOLICITADA] Curadoria pausada no documento {idx}/{n_total}. Salvando estado...", flush=True)
            break
        bruto = ler_arquivo_referencia(arq)
        if not bruto.strip():
            continue
        eh_verso = genero.lower() == "poesia"
        limpo = filtrar_documento_referencia(limpar_texto_referencia(bruto, verso=eh_verso), arq.name)
        if len(limpo) < 100:
            continue

        docs_processados += 1
        if n_total >= 20:
            eh_val = (idx % 20 == 13)
        elif n_total >= 2:
            eh_val = (idx == n_total - 1)
        else:
            eh_val = False

        destino = validacao if eh_val else treino
        vistos = vistos_val if eh_val else vistos_treino
        if eh_val:
            docs_val_cnt += 1
        else:
            docs_treino_cnt += 1

        extraidos_doc: list[tuple[str, str, str]] = []

        # 1. Se solicitado --usar-llm e houver IA ativa no INI, usa a curadoria LLM do usuário
        if ia_ok:
            try:
                if arq.suffix.lower() == ".pdf":
                    pares_llm = curar_pdf_com_chatgpt(limpo[:12000], arq.name, max_pares_total=pares_por_doc, api_key=api_key)
                else:
                    pares_llm = curar_transcricao_com_chatgpt(limpo[:8000], arq.stem, arq.name, max_pares=pares_por_doc, api_key=api_key)
                for p in pares_llm:
                    if eh_par_conceitual_valido(p.question, p.answer):
                        extraidos_doc.append((p.question, p.answer, "curadoria_llm_usuario"))
            except Exception:
                pass

        # 2. Aplica extrator heurístico de definições do usuário (curador_chatgpt.py)
        if len(extraidos_doc) < pares_por_doc:
            for item in extrair_pares_heuristicos(limpo[:25000], max_pares=pares_por_doc, titulo_video=arq.stem):
                q = normalizar_texto_neurograph(item.get("question", ""))
                a = normalizar_texto_neurograph(item.get("answer", ""))
                if q and a and eh_par_conceitual_valido(q, a):
                    extraidos_doc.append((q, a, "heuristica_usuario"))
                if len(extraidos_doc) >= pares_por_doc:
                    break

        # 3. Garante que TODOS os documentos contribuam (extração espaçada de trechos do próprio documento)
        if len(extraidos_doc) < pares_por_doc:
            paragrafos = [p.strip() for p in limpo.split("\n") if len(p.strip()) >= 55]
            passo = max(1, len(paragrafos) // max(1, pares_por_doc + 2))
            for par in paragrafos[::passo]:
                toks = tokenize(par)
                if len(toks) < 10:
                    continue
                q = " ".join(toks[:5])
                a = " ".join(toks[5:17])
                if len(tokenize(q)) >= 3 and len(tokenize(a)) >= 4:
                    extraidos_doc.append((q, a, "documentos_referencia"))
                if len(extraidos_doc) >= pares_por_doc:
                    break

        adicionados_doc = 0
        for q, a, orig in extraidos_doc:
            if q in vistos_treino or q in vistos_val:
                continue
            vistos.add(q)
            tot_in_tok += len(tokenize(q))
            tot_out_tok += len(tokenize(a))
            destino.append({
                "question": q,
                "answer": a,
                "context": [],
                "category": "holdout_documento" if eh_val else f"pretreino_{genero}",
                "video_id": arq.name,
                "origem": orig,
            })
            adicionados_doc += 1

        if (idx + 1) % 5 == 0 or (idx + 1) == n_total:
            emitir_monitor(
                status="treinando",
                task="Curadoria de Todos os Documentos (preparando lote)",
                current_item=f"{arq.name} ({genero})",
                dataset_path=str(pasta_docs),
                mode="curadoria",
                device=_dev_lbl,
                using_gpu=_use_gl_lbl,
                input_tokens=tot_in_tok,
                output_tokens=tot_out_tok,
                total_docs=n_total,
                done_docs=idx + 1,
                total_steps=n_total,
                done_steps=idx + 1,
            )
        if (idx + 1) % 40 == 0 or (idx + 1) == n_total:
            print(
                f"  [DOC {idx + 1:3d}/{n_total}] Processados={docs_processados} | "
                f"Treino={len(treino)} pares | Holdout={len(validacao)} pares",
                flush=True,
            )

    # Adiciona paráfrases de validação disjuntas (sobre amostra equilibrada dos documentos de treino)
    positivos_tr = [d for d in treino if d.get("answer") is not None]
    passo_p = max(1, len(positivos_tr) // 30)
    paraf_added = 0
    for d in positivos_tr[::passo_p]:
        q_p = "continue " + d["question"]
        if q_p not in vistos_treino and q_p not in vistos_val:
            vistos_val.add(q_p)
            validacao.append({
                "question": q_p,
                "answer": d["answer"],
                "context": [],
                "category": "paraphrase",
                "video_id": d["video_id"],
                "origem": "validacao_paraphrase",
            })
            paraf_added += 1
        if paraf_added >= 30:
            break

    # Controles negativos de abstenção (treino e validação totalmente disjuntos)
    for q_neg in NEGATIVOS_ABSTENCAO_TREINO:
        if q_neg not in vistos_treino and q_neg not in vistos_val:
            vistos_treino.add(q_neg)
            treino.append({
                "question": q_neg,
                "answer": None,
                "context": [],
                "category": "unknown",
                "video_id": "abstencao_treino",
                "origem": "calibracao_abstencao",
            })
    for q_neg in NEGATIVOS_ABSTENCAO_VAL:
        if q_neg not in vistos_treino and q_neg not in vistos_val:
            vistos_val.add(q_neg)
            validacao.append({
                "question": q_neg,
                "answer": None,
                "context": [],
                "category": "unknown",
                "video_id": "abstencao_val",
                "origem": "calibracao_abstencao",
            })

    assert not (vistos_treino & vistos_val), "Vazamento detectado entre treino e validação!"

    arq_tr = pasta_dados / "dataset_todos_documentos.json"
    arq_vl = pasta_dados / "dataset_todos_validacao.json"
    arq_comp = pasta_dados / "todos_documentos_completo.json"
    arq_tr.write_text(json.dumps(treino, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    arq_vl.write_text(json.dumps(validacao, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    arq_comp.write_text(
        json.dumps(
            {
                "version": 2,
                "nome": f"{nome_base}_todos_docs",
                "total_documentos": docs_processados,
                "docs_treino": docs_treino_cnt,
                "docs_validacao": docs_val_cnt,
                "train": treino,
                "validation": validacao,
                "test": validacao,
            },
            ensure_ascii=False,
            indent=2,
        ) + "\n",
        encoding="utf-8",
    )

    # Atualiza dataset principal da base também
    (pasta_dados / "dataset_pretreino.json").write_text(json.dumps(treino, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    (pasta_dados / "dataset_curado.json").write_text(json.dumps(treino, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    (pasta_dados / "dataset_validacao.json").write_text(json.dumps(validacao, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    (pasta_dados / "pretreino_completo.json").write_text(arq_comp.read_text(encoding="utf-8"), encoding="utf-8")

    resumo = {
        "pasta_base": str(pasta_base),
        "total_documentos": docs_processados,
        "docs_treino": docs_treino_cnt,
        "docs_validacao": docs_val_cnt,
        "total_treino": len(treino),
        "total_validacao": len(validacao),
        "input_tokens": tot_in_tok,
        "output_tokens": tot_out_tok,
        "interrompido": interrompido,
        "arquivo_completo": str(arq_comp),
        "arquivo_treino": str(arq_tr),
        "arquivo_validacao": str(arq_vl),
    }
    print(
        f"[OK] Dataset de TODOS os documentos pronto: {docs_processados} docs "
        f"({docs_treino_cnt} treino / {docs_val_cnt} holdout) -> {len(treino)} pares treino | {len(validacao)} validação"
    )
    return resumo


class PureNeuralMLPNoGraph:
    """Modelo neural puro (2 camadas ocultas SiLU, SEM grafo associativo) para comparação A/B em Python.

    Suporta aceleração opcional via OpenGL 4.3+ Compute Shaders (`OpenGLGPUAccelerator`).
    """

    def __init__(self, h1: int = 96, h2: int = 48, confidence: float = 0.12, use_opengl: bool = False, use_cpu: bool = True) -> None:
        self.h1 = h1
        self.h2 = h2
        self.confidence = confidence
        self.use_opengl = use_opengl
        self.use_cpu = use_cpu
        self.gl = OpenGLGPUAccelerator.get_shared() if use_opengl else None
        self.was_interrupted = False
        self.tokens: list[str] = [EOS, REFUSE]
        self.token_ids: dict[str, int] = {EOS: 0, REFUSE: 1}
        self.features: list[str] = []
        self.feature_ids: dict[str, int] = {}
        self.W1 = np.zeros((1, h1), dtype=np.float32)
        self.b1 = np.zeros((h1,), dtype=np.float32)
        self.W2 = np.zeros((h1, h2), dtype=np.float32)
        self.b2 = np.zeros((h2,), dtype=np.float32)
        self.Wout = np.zeros((h2, 2), dtype=np.float32)
        self.bout = np.zeros((2,), dtype=np.float32)

    def _feat_ids(self, question: str, prev: str, step: int, create: bool) -> list[int]:
        keys = ["bias", f"prev:{prev}", f"step:{min(step, 32)}"]
        for w in tokenize(question)[:32]:
            keys.append(f"q:{w}")
        ids: list[int] = []
        for k in keys:
            fid = self.feature_ids.get(k)
            if fid is None:
                if not create:
                    continue
                fid = len(self.features)
                self.features.append(k)
                self.feature_ids[k] = fid
            ids.append(fid)
        return ids

    @staticmethod
    def _silu(x: np.ndarray) -> np.ndarray:
        sig = 1.0 / (1.0 + np.exp(-np.clip(x, -15.0, 15.0)))
        return x * sig

    @staticmethod
    def _silu_deriv(x: np.ndarray) -> np.ndarray:
        sig = 1.0 / (1.0 + np.exp(-np.clip(x, -15.0, 15.0)))
        return sig * (1.0 + x * (1.0 - sig))

    def _mm(self, a: np.ndarray, b: np.ndarray) -> np.ndarray:
        if self.use_opengl and self.gl is not None and self.gl.available:
            return self.gl.matmul(a, b)
        return a @ b

    def _mm_at_b(self, a: np.ndarray, b: np.ndarray) -> np.ndarray:
        if self.use_opengl and self.gl is not None and self.gl.available:
            return self.gl.matmul_at_b(a, b)
        return a.T @ b

    def _mm_a_bt(self, a: np.ndarray, b: np.ndarray) -> np.ndarray:
        if self.use_opengl and self.gl is not None and self.gl.available:
            return self.gl.matmul_a_bt(a, b)
        return a @ b.T

    def fit(self, examples: list[Example], epochs: int = 50, lr: float = 0.015, batch_size: int = 128, live_hw_sync: bool = True) -> dict[str, Any]:
        samples_f: list[list[int]] = []
        targets: list[int] = []
        for ex in examples:
            ans = tokenize(ex.answer) if ex.answer is not None else [REFUSE]
            if not tokenize(ex.question) or not ans:
                continue
            for tok in ans + [EOS]:
                if tok not in self.token_ids:
                    self.token_ids[tok] = len(self.tokens)
                    self.tokens.append(tok)
            prev = "<bos>"
            for step, tok in enumerate(ans + [EOS]):
                samples_f.append(self._feat_ids(ex.question, prev, step, create=True))
                targets.append(self.token_ids[tok])
                prev = tok

        n_f = len(self.features)
        n_t = len(self.tokens)
        n_s = len(samples_f)
        rng = np.random.default_rng(1839)
        self.W1 = (rng.standard_normal((n_f, self.h1)).astype(np.float32)) * math.sqrt(2.0 / max(1, self.h1)) * 0.25
        self.b1 = np.zeros((self.h1,), dtype=np.float32)
        self.W2 = (rng.standard_normal((self.h1, self.h2)).astype(np.float32)) * math.sqrt(2.0 / max(1, self.h1 + self.h2))
        self.b2 = np.zeros((self.h2,), dtype=np.float32)
        self.Wout = (rng.standard_normal((self.h2, n_t)).astype(np.float32)) * 0.02
        self.bout = np.zeros((n_t,), dtype=np.float32)

        params = [self.W1, self.b1, self.W2, self.b2, self.Wout, self.bout]
        ms = [np.zeros_like(p) for p in params]
        vs = [np.zeros_like(p) for p in params]
        step_num = 0
        t0 = time.perf_counter()
        last_loss = 0.0
        last_acc = 0.0

        self.was_interrupted = False
        for ep in range(1, epochs + 1):
            if parada_solicitada():
                self.was_interrupted = True
                break
            if live_hw_sync:
                hw_now = ler_hardware_vivo()
                self.use_opengl = bool(hw_now.get("use_gpu", self.use_opengl))
                self.use_cpu = bool(hw_now.get("use_cpu", self.use_cpu))
                if self.use_opengl and self.gl is None:
                    self.gl = OpenGLGPUAccelerator.get_shared()
                if (not self.use_opengl) and (not self.use_cpu):
                    self.was_interrupted = True
                    break
            perm = rng.permutation(n_s)
            ep_loss = 0.0
            ep_acc = 0
            for start in range(0, n_s, batch_size):
                batch = perm[start:start + batch_size]
                bs = len(batch)
                step_num += 1

                # Sparse gather -> H1
                h1_pre = np.broadcast_to(self.b1, (bs, self.h1)).copy()
                for bi, si in enumerate(batch):
                    fids = samples_f[si]
                    h1_pre[bi] += self.W1[fids].sum(axis=0)
                h1_act = self._silu(h1_pre)

                h2_pre = self._mm(h1_act, self.W2) + self.b2
                h2_act = self._silu(h2_pre)

                logits = self._mm(h2_act, self.Wout) + self.bout
                logits -= logits.max(axis=1, keepdims=True)
                exp_l = np.exp(np.clip(logits, -35.0, 0.0))
                probs = exp_l / exp_l.sum(axis=1, keepdims=True)

                bt = np.array([targets[si] for si in batch], dtype=np.int32)
                ep_loss += float(-np.log(np.maximum(probs[np.arange(bs), bt], 1e-12)).sum())
                ep_acc += int((probs.argmax(axis=1) == bt).sum())

                probs[np.arange(bs), bt] -= 1.0
                probs /= float(bs)

                g_bout = probs.sum(axis=0)
                g_Wout = self._mm_at_b(h2_act, probs)
                g_h2 = self._mm_a_bt(probs, self.Wout)
                g_h2_pre = g_h2 * self._silu_deriv(h2_pre)
                g_b2 = g_h2_pre.sum(axis=0)
                g_W2 = self._mm_at_b(h1_act, g_h2_pre)
                g_h1 = self._mm_a_bt(g_h2_pre, self.W2)
                g_h1_pre = g_h1 * self._silu_deriv(h1_pre)
                g_b1 = g_h1_pre.sum(axis=0)

                g_W1 = np.zeros_like(self.W1)
                for bi, si in enumerate(batch):
                    for fid in samples_f[si]:
                        g_W1[fid] += g_h1_pre[bi]

                grads = [g_W1, g_b1, g_W2, g_b2, g_Wout, g_bout]
                cur_lr = lr * (0.1 + 0.9 * 0.5 * (1.0 + math.cos(math.pi * (ep - 1) / max(1, epochs))))
                bc1 = 1.0 - 0.9 ** step_num
                bc2 = math.sqrt(1.0 - 0.98 ** step_num)
                sc = cur_lr * (bc2 / bc1)
                for p, m, v, g in zip(params, ms, vs, grads):
                    m *= 0.9
                    m += 0.1 * g
                    v *= 0.98
                    v += 0.02 * (g * g)
                    p -= sc * m / (np.sqrt(v) + 1e-8)

            last_loss = ep_loss / max(1, n_s)
            last_acc = ep_acc / max(1, n_s)
            if self.use_opengl and (not self.use_cpu):
                time.sleep(0.002)

        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        return {
            "loss_final": round(last_loss, 4),
            "token_acc": round(last_acc, 4),
            "elapsed_ms": round(elapsed_ms, 1),
            "opengl": self.gl.summary() if self.gl else "CPU NumPy",
            "gpu_dispatches": self.gl.dispatches if self.gl else 0,
        }

    def generate(self, question: str, max_tokens: int = 32) -> tuple[str, bool]:
        words = tokenize(question)
        if not words or not any(f"q:{w}" in self.feature_ids for w in words):
            return "não tenho associações suficientes", True
        prev = "<bos>"
        out: list[str] = []
        for step in range(max_tokens):
            fids = self._feat_ids(question, prev, step, create=False)
            h1 = self._silu(self.b1 + (self.W1[fids].sum(axis=0) if fids else 0.0))
            h2 = self._silu(h1 @ self.W2 + self.b2)
            logits = h2 @ self.Wout + self.bout
            logits -= logits.max()
            ex = np.exp(np.clip(logits, -35.0, 0.0))
            probs = ex / ex.sum()
            best = int(probs.argmax())
            prob = float(probs[best])
            tok = self.tokens[best]
            if tok == REFUSE or prob < self.confidence:
                return "não tenho associações suficientes", True
            if tok == EOS:
                if not out:
                    return "não tenho associações suficientes", True
                return " ".join(out), False
            out.append(tok)
            prev = tok
        return (" ".join(out), False) if out else ("não tenho associações suficientes", True)

    def close(self) -> None:
        if self.gl is not None:
            self.gl.close()


def _executar_motor_pascal(
    arquivo_dataset: Path,
    pasta_modelos: Path,
    modo: str,
    usar_opengl: bool,
    epochs: int,
    cpu_threads: int = 0,
    total_docs: int = 0,
    retomar: bool = False,
    usar_cpu: bool = True,
) -> int:
    exe = DIR_BIN / "neurograph_native.exe"
    if not exe.exists():
        return -1

    args = [
        str(exe),
        "--dataset", str(arquivo_dataset),
        "--no-curado",
        f"--epochs={epochs}",
        "--checkpoint-file", str(ARQ_CHECKPOINT_BIN),
    ]
    if total_docs > 0:
        args.append(f"--total-docs={total_docs}")
    if retomar:
        args.append("--retomar")
    if usar_opengl and usar_cpu:
        args.append("--usar-hibrido")
    elif usar_opengl:
        args.append("--usar-opengl")
    else:
        args.append("--usar-cpu")
    if cpu_threads > 0:
        args.append(f"--threads={cpu_threads}")

    if modo == "comparar":
        args.append("--comparar-grafo")
        args.extend(["--modelo", str(pasta_modelos / "neurograph_todos_com_grafo.ngs")])
    elif modo == "sem_grafo":
        args.extend(["--train", "--sem-grafo", "--quant-int8", "--modelo", str(pasta_modelos / "neurograph_todos_sem_grafo.ngs")])
    else:
        args.extend(["--train", "--com-grafo", "--quant-int8", "--modelo", str(pasta_modelos / "neurograph_todos_com_grafo.ngs")])

    dev_disp = formatar_nome_dispositivo(usar_opengl, usar_cpu)
    print(f"\n[MOTOR PASCAL NATIVO] Executando: {' '.join(args)}", flush=True)
    emitir_monitor(
        status="treinando",
        task=f"Treinamento Motor Pascal ({modo})",
        current_item=f"Inicializando {dev_disp}...",
        model_path=str(pasta_modelos / ("neurograph_todos_sem_grafo.ngs" if modo == "sem_grafo" else "neurograph_todos_com_grafo.ngs")),
        dataset_path=str(arquivo_dataset),
        mode=modo,
        device=dev_disp,
        using_gpu=usar_opengl,
        using_cpu=usar_cpu,
        use_graph=(modo != "sem_grafo"),
        total_docs=total_docs,
        done_docs=0,
        total_steps=epochs,
        done_steps=0,
        epoch=0,
        total_epochs=epochs,
    )
    proc = subprocess.Popen(
        args,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        encoding="utf-8",
        errors="replace",
        bufsize=1,
    )
    try:
        assert proc.stdout is not None
        for linha in proc.stdout:
            print(linha, end="", flush=True)
        proc.wait()
        return proc.returncode
    except KeyboardInterrupt:
        try:
            proc.wait(timeout=8)
        except Exception:
            proc.terminate()
        raise
    finally:
        if proc.poll() is None:
            try:
                proc.terminate()
                proc.wait(timeout=5)
            except Exception:
                try:
                    proc.kill()
                except Exception:
                    pass


def executar_comparativo_ou_treino(
    nome_base: str = "base_pretreino",
    docs_referencia: list[str] | None = None,
    modo: str = "comparar",
    usar_opengl: bool | None = None,
    usar_llm: bool = False,
    pares_por_doc: int = 3,
    epochs: int = 50,
    motor: str = "auto",
    api_key: str | None = None,
    retomar: bool = False,
) -> dict[str, Any]:
    """Orquestra construção de dataset de TODOS os documentos + treino Com/Sem Grafo + GPU OpenGL."""
    setup_cfg = ler_setup_fsetmain()
    usar_cpu = bool(setup_cfg.get("use_cpu", True))
    if usar_opengl is None:
        usar_opengl = bool(setup_cfg["use_opengl"])
        origem_hw = f"fsetmain.pas ({setup_cfg['config_path']})" if setup_cfg["exists"] else "padrão CPU"
    else:
        origem_hw = "flag CLI"
    if (not usar_opengl) and (not usar_cpu):
        usar_cpu = True
    cpu_threads = int(setup_cfg.get("cpu_threads", 0))
    dev_disp_setup = formatar_nome_dispositivo(usar_opengl, usar_cpu)
    print(
        f"[SETUP] Dispositivo de treinamento: {dev_disp_setup} [origem: {origem_hw}]",
        flush=True,
    )

    pasta_base = (DIR_BASES / nome_base).resolve()
    pasta_dados = pasta_base / "dados"
    pasta_modelos = pasta_base / "modelos"
    arq_comp = pasta_dados / "todos_documentos_completo.json"

    if retomar and arq_comp.exists():
        comp_json = json.loads(arq_comp.read_text(encoding="utf-8"))
        ds_info = {
            "pasta_base": str(pasta_base),
            "total_documentos": int(comp_json.get("total_documentos", len(comp_json.get("train", [])))),
            "docs_treino": int(comp_json.get("docs_treino", 0)),
            "docs_validacao": int(comp_json.get("docs_validacao", 0)),
            "total_treino": len(comp_json.get("train", [])),
            "total_validacao": len(comp_json.get("validation", [])),
            "interrompido": False,
            "arquivo_completo": str(arq_comp),
            "arquivo_treino": str(pasta_dados / "dataset_todos_documentos.json"),
            "arquivo_validacao": str(pasta_dados / "dataset_todos_validacao.json"),
        }
        print(f"[CHECKPOINT] Reaproveitando dataset já curado ({ds_info['total_documentos']} docs) para retomada imediata!", flush=True)
    else:
        ds_info = construir_dataset_todos_documentos(
            nome_base=nome_base,
            docs_referencia=docs_referencia,
            pares_por_doc=pares_por_doc,
            usar_llm=usar_llm,
            api_key=api_key,
        )
        pasta_base = Path(ds_info["pasta_base"])
        pasta_dados = pasta_base / "dados"
        pasta_modelos = pasta_base / "modelos"
        arq_comp = Path(ds_info["arquivo_completo"])

    if ds_info.get("interrompido"):
        ckpt = {
            "status": "pausado",
            "task": f"Treino Todos os Docs ({modo})",
            "current_item": "Pausado durante curadoria de documentos",
            "model_path": str(pasta_modelos / ("neurograph_todos_sem_grafo.ngs" if modo == "sem_grafo" else "neurograph_todos_com_grafo.ngs")),
            "dataset_path": str(arq_comp),
            "mode": modo,
            "device": "Placa Gráfica — GPU (OpenGL 4.3+)" if usar_opengl else "CPU Multi-Thread",
            "using_gpu": bool(usar_opengl),
            "use_graph": modo != "sem_grafo",
            "input_tokens": int(ds_info.get("input_tokens", 0)),
            "output_tokens": int(ds_info.get("output_tokens", 0)),
            "total_docs": int(ds_info.get("total_documentos", 0)),
            "done_docs": int(ds_info.get("total_documentos", 0)),
            "total_steps": epochs,
            "done_steps": 0,
            "epoch": 0,
            "total_epochs": epochs,
            "command_args": json.dumps({"action": "treinar_todos_docs", "modo": modo, "epochs": epochs, "usar_opengl": usar_opengl, "docs_referencia": docs_referencia}),
        }
        salvar_checkpoint(ckpt)
        emitir_monitor(**ckpt, gravar_live=True)
        return {"motor": "curadoria", "status": "pausado", "dataset": ds_info}

    if motor in ("auto", "pascal") and (DIR_BIN / "neurograph_native.exe").exists():
        rc = _executar_motor_pascal(
            arq_comp,
            pasta_modelos,
            modo=modo,
            usar_opengl=usar_opengl,
            epochs=epochs,
            cpu_threads=cpu_threads,
            total_docs=int(ds_info.get("total_documentos", 0)),
            retomar=retomar,
            usar_cpu=usar_cpu,
        )
        if rc == 0:
            ckpt_pos = carregar_checkpoint()
            if ckpt_pos and ckpt_pos.get("status") == "pausado":
                ckpt_pos["command_args"] = json.dumps({
                    "action": "treinar_todos_docs",
                    "modo": modo,
                    "epochs": epochs,
                    "usar_opengl": usar_opengl,
                    "docs_referencia": docs_referencia,
                })
                salvar_checkpoint(ckpt_pos)
            else:
                limpar_checkpoint()
            return {"motor": "pascal", "modo": modo, "usar_opengl": usar_opengl, "dataset": ds_info, "rc": 0}
        if motor == "pascal":
            raise RuntimeError(f"neurograph_native.exe falhou com código {rc}")
        print("[AVISO] Fallback para motor Python...")

    # Caminho Python puro (Com Grafo via TokenGraph vs. Sem Grafo via PureNeuralMLPNoGraph + OpenGL GPU)
    itens_tr = json.loads(Path(ds_info["arquivo_treino"]).read_text(encoding="utf-8"))
    itens_vl = json.loads(Path(ds_info["arquivo_validacao"]).read_text(encoding="utf-8"))
    ex_tr = _carregar_exemplos_lista(itens_tr)
    ex_vl = _carregar_exemplos_lista(itens_vl)
    ex_eval = [ex for ex in ex_vl if ex.answer is None or any(d.get("question") == ex.question and d.get("category") == "paraphrase" for d in itens_vl)]

    relatorio: dict[str, Any] = {
        "executado_em": datetime.now().isoformat(timespec="seconds"),
        "motor": "python",
        "modo": modo,
        "usar_opengl": usar_opengl,
        "dataset": ds_info,
    }

    if modo in ("com_grafo", "comparar"):
        print(f"\n>>> [A] TREINANDO COM GRAFO (TokenGraph Associativo | {dev_disp_setup})...", flush=True)
        t0 = time.perf_counter()
        mod_g = TokenGraph(decay=0.65, confidence=0.12)
        mod_g.fit(ex_tr, epochs=epochs, learning_rate=0.05, use_opengl=usar_opengl, use_cpu=usar_cpu)
        ms_g = (time.perf_counter() - t0) * 1000.0
        mod_g.save(pasta_modelos / "neurograph_todos_com_grafo.ngs")
        f1s, neg_ok, neg_tot = [], 0, 0
        for ex in ex_eval:
            gen = mod_g.generate(ex.question, context=tuple(ex.context))
            if ex.answer is None:
                neg_tot += 1
                neg_ok += int(gen.abstained)
            else:
                f1s.append(0.0 if gen.abstained else _f1_tokens(ex.answer, gen.text))
        relatorio["com_grafo"] = {
            "tempo_ms": round(ms_g, 1),
            "f1_validacao_pct": round(100.0 * sum(f1s) / max(1, len(f1s)), 2),
            "abstencao": f"{neg_ok}/{neg_tot}",
            "arestas": sum(len(v) for v in mod_g.edges.values()),
        }
        print(f"    [COM GRAFO] F1={relatorio['com_grafo']['f1_validacao_pct']}% | Abstenção={neg_ok}/{neg_tot} | Tempo={ms_g/1000:.1f}s")

    if modo in ("sem_grafo", "comparar"):
        print(f"\n>>> [B] TREINANDO SEM GRAFO (Rede Neural MLP Pura | {dev_disp_setup})...", flush=True)
        mlp = PureNeuralMLPNoGraph(h1=96, h2=48, confidence=0.12, use_opengl=usar_opengl, use_cpu=usar_cpu)
        try:
            info_mlp = mlp.fit(ex_tr, epochs=epochs, lr=0.015, batch_size=128)
            f1s, neg_ok, neg_tot = [], 0, 0
            for ex in ex_eval:
                txt, abst = mlp.generate(ex.question)
                if ex.answer is None:
                    neg_tot += 1
                    neg_ok += int(abst)
                else:
                    f1s.append(0.0 if abst else _f1_tokens(ex.answer, txt))
            relatorio["sem_grafo"] = {
                "tempo_ms": info_mlp["elapsed_ms"],
                "f1_validacao_pct": round(100.0 * sum(f1s) / max(1, len(f1s)), 2),
                "abstencao": f"{neg_ok}/{neg_tot}",
                "arestas": 0,
                "opengl": info_mlp["opengl"],
                "gpu_dispatches": info_mlp["gpu_dispatches"],
            }
            print(
                f"    [SEM GRAFO] F1={relatorio['sem_grafo']['f1_validacao_pct']}% | Abstenção={neg_ok}/{neg_tot} | "
                f"Tempo={info_mlp['elapsed_ms']/1000:.1f}s | {info_mlp['opengl']} ({info_mlp['gpu_dispatches']} dispatches)"
            )
        finally:
            mlp.close()

    if "com_grafo" in relatorio and "sem_grafo" in relatorio:
        diff = relatorio["com_grafo"]["f1_validacao_pct"] - relatorio["sem_grafo"]["f1_validacao_pct"]
        if diff > 1.0:
            veredito = f"GRAFO AJUDOU (+{diff:.2f}% F1 na validação)"
        elif diff < -1.0:
            veredito = f"SEM GRAFO FOI MELHOR (+{-diff:.2f}% F1 na validação)"
        else:
            veredito = f"EMPATE TÉCNICO ({diff:+.2f}% F1 na validação)"
        relatorio["veredito"] = veredito
        print("\n" + "=" * 74)
        print(f"=== VEREDITO COMPARATIVO (COM GRAFO vs SEM GRAFO): {veredito} ===")
        print("=" * 74)

    arq_rel = pasta_dados / "relatorio_comparacao_grafo.json"
    arq_rel.write_text(json.dumps(relatorio, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return relatorio


def main() -> int:
    parser = argparse.ArgumentParser(description="Treino de Todos os Documentos (Com/Sem Grafo + GPU OpenGL)")
    parser.add_argument("--base", default="base_pretreino", help="Nome da base em treino/bases/")
    parser.add_argument("--docs-referencia", nargs="+", default=None, help="Pasta(s) ou arquivo(s) de referência")
    parser.add_argument("--modo", choices=["com_grafo", "sem_grafo", "comparar"], default="comparar")
    parser.add_argument("--usar-opengl", action="store_true", help="Força uso da placa gráfica (OpenGL 4.3+ Compute Shaders)")
    parser.add_argument("--usar-cpu", action="store_true", help="Força treinamento somente em CPU (ignora GPU do fsetmain.pas)")
    parser.add_argument("--usar-llm", action="store_true", help="Usa o LLM configurado no INI durante a curadoria dos documentos")
    parser.add_argument("--pares-por-doc", type=int, default=3, help="Quantidade alvo de pares por documento (padrão: 3)")
    parser.add_argument("--epochs", type=int, default=45, help="Épocas de treinamento (padrão: 45)")
    parser.add_argument("--motor", choices=["auto", "pascal", "python"], default="auto")
    parser.add_argument("--retomar", action="store_true", help="Retoma treinamento do último checkpoint salvo")
    parser.add_argument("--api-key", type=str, default=None)
    args = parser.parse_args()

    if args.usar_opengl:
        usar_gl: bool | None = True
    elif args.usar_cpu:
        usar_gl = False
    else:
        usar_gl = None

    executar_comparativo_ou_treino(
        nome_base=args.base,
        docs_referencia=args.docs_referencia,
        modo=args.modo,
        usar_opengl=usar_gl,
        usar_llm=args.usar_llm,
        pares_por_doc=args.pares_por_doc,
        epochs=args.epochs,
        motor=args.motor,
        api_key=args.api_key,
        retomar=args.retomar,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

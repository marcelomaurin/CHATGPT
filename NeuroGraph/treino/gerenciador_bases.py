#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Gerenciador de Bases de Treinamento e Pré-Treino do NeuroGraph.

Responsabilidades:
1. Criar e manter bases isoladas em `NeuroGraph/treino/bases/<nome>/`:
   - `base_zerada`: base completamente limpa (0 fatos, estado zerado, `.ngs`/`.ngm` virgens)
     para iniciar o dataset e o treinamento do zero sem contaminação do acervo legado.
   - `base_pretreino`: base de pré-treino construída DIRETAMENTE a partir dos
     **documentos de referência** (por padrão, o corpus público completo de
     Machado de Assis do projeto exemplo Machadinho — `machado.zip` / NLTK /
     `machado.mec.gov.br` — e/ou qualquer pasta ou arquivos `.txt`, `.md`, `.pdf`
     informados pelo usuário via `--docs-referencia`):
       * Limpeza tipográfica, remoção de cabeçalhos, exclusões `FORA` e filtro `TRAVA`
         fiéis ao `treino/corpus.py` do projeto Machadinho.
       * Split determinístico por documento inteiro (`i % 20 == 13` para validação
         holdout) garantindo zero vazamento entre treino e validação.
       * Geração de `dados/corpus_treino.txt` e `dados/corpus_validacao.txt` reais
         para pré-treino BPE / TinyGPT (`TMachadoGPTEngine` / `TAINeuroGraph`).
       * Treino do tokenizador BPE (1.024 fichas) diretamente sobre `corpus_treino.txt`
         (`dados/tokenizador_bpe.json`, formato compatível com `TTokenList` e Machadinho).
       * Extração dos pares de pré-treino (`dados/dataset_pretreino.json`,
         `dados/dataset_validacao.json` e `dados/pretreino_completo.json`) diretamente
         dos documentos de referência (continuação contextual e conceitos presentes
         nos documentos + controles negativos de abstenção).
   - `base_legado_backup`: cópia automática de segurança do acervo anterior em
     `dados/processados/` antes de qualquer troca ou reset.
2. Ativar uma base de forma segura (`ativar_base`) atualizando `dados/processados/`
   e gravando `base_ativa.json` com `incluir_base_legado: false`.
3. Executar o pré-treino limpo (`executar_pretreino`) sobre os documentos de
   referência da `base_pretreino`, gerando `.ngs`, `.ngm` e relatório JSON.

Créditos e Inspirações:
  Projeto Machadinho (https://github.com/mandelli05/machadinho)
  Autor: Matheus Mandelli (https://mandelli05.github.io)
  Corpus público de referência: Machado (NLTK / machado.mec.gov.br)
"""
from __future__ import annotations

import argparse
import io
import json
import re
import shutil
import struct
import sys
import urllib.request
import zipfile
from collections import Counter, defaultdict
from datetime import datetime
from pathlib import Path
from typing import Any

if sys.platform == "win32" and hasattr(sys.stdout, "reconfigure"):
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
        sys.stderr.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass

DIR_TREINO = Path(__file__).resolve().parent
DIR_NEUROGRAPH = DIR_TREINO.parent
DIR_CONTEXTUAL_V7 = DIR_NEUROGRAPH / "experiments" / "contextual_v7"
DIR_BASES = DIR_TREINO / "bases"
DIR_PROCESSADOS = DIR_TREINO / "dados" / "processados"
ARQ_BASE_ATIVA = DIR_PROCESSADOS / "base_ativa.json"

if str(DIR_CONTEXTUAL_V7) not in sys.path:
    sys.path.insert(0, str(DIR_CONTEXTUAL_V7))
if str(DIR_TREINO) not in sys.path:
    sys.path.insert(0, str(DIR_TREINO))

from model import EOS, REFUSE, Example, TokenGraph, tokenize

# ============================================================================
# CONFIGURAÇÃO FIEL AO PROJETO EXEMPLO MACHADINHO (Matheus Mandelli)
# ============================================================================
URL_CORPUS_MACHADO = "https://raw.githubusercontent.com/nltk/nltk_data/gh-pages/packages/corpora/machado.zip"
GENEROS_MACHADO = ["romance", "contos", "cronica", "teatro", "critica", "miscelanea", "poesia"]

# Lista TRAVA fiel ao Machadinho (treino/corpus.py)
TRAVA_PREFIXOS = tuple(
    "brux feitiç feitic diab endiab demôn demoni satan satã lúcif lucif "
    "belzeb capeta infern cartoman sortíl sortil crioul mulat mucam negrinh".split()
)

# Contos excluídos do treino no exemplo Machadinho (treino/corpus.py)
FORA_MACHADO: dict[str, list[tuple[str, str]]] = {
    "macn003.txt": [("NA ARCA", "D. BENEDITA")],
    "macn004.txt": [("A IGREJA DO DIABO", "O LAPSO"), ("A SEGUNDA VIDA", "NOITE DE ALMIRANTE")],
    "macn005.txt": [("A CARTOMANTE", "ENTRE SANTOS"), ("ADÃO E EVA", "O ENFERMEIRO")],
    "macr21.txt": [("O SERMÃO DO DIABO", "CANÇÃO DE PIRATAS")],
}

TROCAS_TIPOGRAFICAS = {
    "“": '"', "”": '"', "«": '"', "»": '"', "‘": "'", "’": "'", "´": "'", "`": "'",
    "—": "--", "–": "--", "\x96": "--", "\x97": "--", "\x93": '"', "\x94": '"',
    "\x91": "'", "\x92": "'", "\x85": "...", "…": "...", "\xa0": " ", "\t": " ", "\r": "",
}
LETRAS_PT = "abcdefghijklmnopqrstuvwxyzáàâãäéèêëíìîïóòôõöúùûüçñ"
CARACTERES_PERMITIDOS = set(LETRAS_PT + LETRAS_PT.upper() + "0123456789 \n.,;:!?-'\"()ºª")
RE_LINHA_RUIM = re.compile(
    r"(edi[cç][aã]o de refer|publica(do|da) originalmente|obra completa|nova aguilar|jackson|"
    r"literatura brasileira|textos liter[aá]rios|www\.|http|minist[eé]rio|^\W*\d*\W*$|^[ivxlc]+\.?$)",
    re.I,
)
RE_PEDACOS_BPE = re.compile(r" ?[A-Za-zÀ-ÿ]+| ?[0-9]+| ?[^\sA-Za-zÀ-ÿ0-9]+|\n| +")

# Controles negativos explícitos fora dos documentos de referência (calibração de abstenção)
NEGATIVOS_ABSTENCAO_TREINO = [
    "qual é a senha secreta do servidor orbital",
    "qual é a população exata de marte em 2099",
    "quem ganhou a copa intergaláctica de 2050",
    "como compilar um reator de dobra quântica",
    "qual é a cotação do bitcoin no próximo milênio",
    "qual é a capital da atlântida submersa",
    "quem descobriu o planeta vulcano fictício",
    "qual é o código bancário secreto do satélite",
    "o que é um quasar hiperdimensional artificial",
    "quantos habitantes existem em alfa centauri",
    "qual foi o resultado da loteria da próxima semana",
    "quem inventou o teletransporte quântico comercial",
]

NEGATIVOS_ABSTENCAO_VAL = [
    "qual é a temperatura na superfície de plutão hoje",
    "quem vai vencer o campeonato interplanetário amanhã",
    "o que é um neutrino estéril hiperdimensional",
    "qual é o número da conta secreta do banco central",
    "como fabricar combustível de antimatéria caseiro",
    "qual é a população de londres em 3025",
    "quem descobriu o décimo quinto planeta do sistema solar",
    "qual é a senha administrativa do sistema remoto",
]


def _passa_trava(texto: str) -> bool:
    palavras = re.findall(r"\w+", texto.lower())
    return not any(w.startswith(pref) for w in palavras for pref in TRAVA_PREFIXOS)


def limpar_texto_referencia(texto: str, verso: bool = False) -> str:
    """Limpeza textual fiel ao `treino/corpus.py` do projeto Machadinho."""
    for de, para in TROCAS_TIPOGRAFICAS.items():
        texto = texto.replace(de, para)
    linhas = [re.sub(r" +", " ", l).strip() for l in texto.split("\n")]
    linhas = ["" if RE_LINHA_RUIM.search(l) else l for l in linhas]
    if verso:
        texto = "\n".join(linhas)
    else:
        texto = "\n".join(" ".join(p.split("\n")) for p in re.split(r"\n{2,}", "\n".join(linhas)))
    texto = "".join(c for c in texto if c in CARACTERES_PERMITIDOS)
    texto = re.sub(r"-{3,}", "--", texto)
    texto = re.sub(r" +", " ", texto)
    return re.sub(r"\s*\n\s*", "\n", texto).strip()


def filtrar_documento_referencia(texto: str, nome_arquivo: str) -> str:
    """Remove trechos de FORA (quando aplicável ao corpus Machado) e parágrafos bloqueados pela TRAVA."""
    for titulo, proximo in FORA_MACHADO.get(nome_arquivo, []):
        try:
            ini = ("\n" + texto).rindex(f"\n{titulo}\n")
            fim = texto.rindex(f"\n{proximo}\n")
            if 0 < ini < fim:
                texto = texto[:ini] + texto[fim + 1:]
        except ValueError:
            pass
    return "\n".join(p for p in texto.split("\n") if p.strip() and _passa_trava(p))


def ler_arquivo_referencia(caminho: Path) -> str:
    """Lê texto de documento de referência (.txt, .md, .pdf ou .json com campo texto/raw_text)."""
    ext = caminho.suffix.lower()
    if ext == ".pdf":
        from leitor_pdf import extrair_texto_pdf
        info = extrair_texto_pdf(caminho)
        return info.texto_extraido if info.sucesso else ""
    if ext == ".json":
        try:
            dados = json.loads(caminho.read_text(encoding="utf-8", errors="replace"))
            if isinstance(dados, dict):
                return str(dados.get("texto") or dados.get("raw_text") or "")
        except Exception:
            return ""
        return ""
    # .txt / .md — tenta UTF-8 primeiro; fallback latin-1 (padrão do corpus machado.zip)
    raw = caminho.read_bytes()
    try:
        return raw.decode("utf-8")
    except UnicodeDecodeError:
        return raw.decode("latin-1", errors="replace")


def garantir_corpus_machado_referencia(pasta_destino: Path) -> Path:
    """Garante que os documentos de referência do Machadinho (corpus Machado/NLTK) estejam disponíveis."""
    pasta_destino = pasta_destino.resolve()
    pasta_machado = pasta_destino / "machado"
    if pasta_machado.is_dir() and any((pasta_machado / "romance").glob("*.txt")):
        return pasta_destino

    # Reaproveita se o usuário já baixou no projeto de exemplo C:\projetos\machadinho\treino\dados
    candidatos_existentes = [
        Path(r"C:\projetos\machadinho\treino\dados\machado"),
        DIR_NEUROGRAPH.parent.parent / "machadinho" / "treino" / "dados" / "machado",
    ]
    for cand in candidatos_existentes:
        if cand.is_dir() and any((cand / "romance").glob("*.txt")):
            print(f"[INFO] Copiando documentos de referência do exemplo Machadinho de: {cand}")
            pasta_destino.mkdir(parents=True, exist_ok=True)
            shutil.copytree(cand, pasta_machado, dirs_exist_ok=True)
            return pasta_destino

    # Baixa diretamente do repositório oficial NLTK (domínio público — machado.mec.gov.br)
    print(f"[DOWNLOAD] Baixando corpus público de referência Machado de Assis ({URL_CORPUS_MACHADO})...")
    pasta_destino.mkdir(parents=True, exist_ok=True)
    with urllib.request.urlopen(URL_CORPUS_MACHADO, timeout=60) as resp:
        dados_zip = resp.read()
    with zipfile.ZipFile(io.BytesIO(dados_zip)) as zf:
        zf.extractall(pasta_destino)
    print(f"[OK] Corpus Machado de Assis extraído em: {pasta_machado} ({len(dados_zip):,} bytes)")
    return pasta_destino


def coletar_documentos_referencia(fontes: list[Path] | None, pasta_padrao: Path) -> list[tuple[Path, str]]:
    """Coleta a lista ordenada de (arquivo, genero/grupo) a partir das fontes informadas ou do corpus Machado."""
    arqs: list[tuple[Path, str]] = []
    if not fontes:
        pasta_ref = garantir_corpus_machado_referencia(pasta_padrao)
        raiz_machado = pasta_ref / "machado"
        for genero in GENEROS_MACHADO:
            dir_g = raiz_machado / genero
            if dir_g.is_dir():
                for arq in sorted(dir_g.glob("*.txt")):
                    arqs.append((arq, genero))
        return arqs

    exts_ok = {".txt", ".md", ".pdf"}
    for fonte in fontes:
        p = Path(fonte).resolve()
        if not p.exists():
            print(f"[AVISO] Fonte de referência não encontrada: {p}")
            continue
        if p.is_file():
            arqs.append((p, p.parent.name or "documento"))
            continue
        # Se for diretório com estrutura machado/<genero>/*.txt, segue exatamente os gêneros oficiais (exclui tradução)
        sub_machado = p / "machado" if (p / "machado").is_dir() else p
        if any((sub_machado / g).is_dir() for g in GENEROS_MACHADO):
            for genero in GENEROS_MACHADO:
                dir_g = sub_machado / genero
                if dir_g.is_dir():
                    for arq in sorted(dir_g.glob("*.txt")):
                        arqs.append((arq, genero))
            # Também inclui eventuais .pdf/.md/.txt extras colocados na raiz da pasta de referência
            for extra in sorted(p.iterdir()):
                if extra.is_file() and extra.suffix.lower() in exts_ok:
                    arqs.append((extra, "extra_usuario"))
        else:
            for arq in sorted(p.rglob("*")):
                if arq.is_file() and arq.suffix.lower() in exts_ok:
                    rel_grp = arq.parent.name if arq.parent != p else "referencia"
                    arqs.append((arq, rel_grp))
    return arqs


def treinar_bpe_machadinho(texto: str, tamanho_vocab: int = 1024, max_chars_treino: int = 2_000_000) -> tuple[list[str], list[list[str]]]:
    """Treina tokenizador BPE compatível 100% com `machadinho/treino/bpe.py` e `TTokenList`."""
    amostra = texto[:max_chars_treino] if len(texto) > max_chars_treino else texto
    palavras = Counter(RE_PEDACOS_BPE.findall(amostra))
    letras = sorted({c for p in palavras for c in p})
    vocab, fusoes = list(letras), []
    seqs = [list(p) for p in palavras]
    vezes = list(palavras.values())
    pares: Counter[tuple[str, str]] = Counter()
    onde: dict[tuple[str, str], set[int]] = defaultdict(set)
    for i, s in enumerate(seqs):
        for a, b in zip(s, s[1:]):
            pares[(a, b)] += vezes[i]
            onde[(a, b)].add(i)

    while len(vocab) < tamanho_vocab and pares:
        (a, b), n = max(pares.items(), key=lambda kv: (kv[1], kv[0]))
        if n < 2:
            break
        novo = a + b
        fusoes.append([a, b])
        if novo not in vocab:
            vocab.append(novo)
        for i in list(onde[(a, b)]):
            s = seqs[i]
            for x, y in zip(s, s[1:]):
                pares[(x, y)] -= vezes[i]
                if pares[(x, y)] <= 0:
                    del pares[(x, y)]
                onde[(x, y)].discard(i)
            junto = []
            k = 0
            while k < len(s):
                if k + 1 < len(s) and s[k] == a and s[k + 1] == b:
                    junto.append(novo)
                    k += 2
                else:
                    junto.append(s[k])
                    k += 1
            seqs[i] = junto
            for x, y in zip(junto, junto[1:]):
                pares[(x, y)] += vezes[i]
                onde[(x, y)].add(i)
    return vocab, fusoes


def _extrair_pares_de_documentos(
    docs: list[tuple[str, str, str]],
    max_pares: int,
    ctx_palavras: int = 5,
    alvo_palavras: int = 12,
    perguntas_proibidas: set[str] | None = None,
) -> list[dict[str, Any]]:
    """Extrai pares de continuação linguística distribuídos proporcionalmente entre os documentos de referência."""
    if not docs or max_pares <= 0:
        return []

    proibidas = set(perguntas_proibidas or set())
    por_doc: list[list[dict[str, Any]]] = []
    min_palavras = ctx_palavras + 5

    for nome_doc, genero, texto in docs:
        candidatos_doc: list[dict[str, Any]] = []
        paragrafos = [p.strip() for p in texto.split("\n") if len(p.strip()) >= 60]
        # Amostra espaçada ao longo do documento inteiro (início, meio e fim)
        passo = max(1, len(paragrafos) // max(4, (max_pares // max(1, len(docs))) + 6))
        for p in paragrafos[::passo]:
            toks = tokenize(p)
            if len(toks) < min_palavras:
                continue
            q = " ".join(toks[:ctx_palavras])
            a = " ".join(toks[ctx_palavras:ctx_palavras + alvo_palavras])
            if len(tokenize(q)) < 3 or len(tokenize(a)) < 4:
                continue
            if q in proibidas:
                continue
            proibidas.add(q)
            candidatos_doc.append({
                "question": q,
                "answer": a,
                "context": [],
                "category": f"pretreino_{genero}",
                "video_id": nome_doc,
                "origem": "documentos_referencia",
            })
        if candidatos_doc:
            por_doc.append(candidatos_doc)

    # Round-robin entre todos os documentos para cobertura balanceada (sem concentrar em 1 livro)
    selecionados: list[dict[str, Any]] = []
    idx = 0
    while len(selecionados) < max_pares and por_doc:
        adicionou = False
        for lista in por_doc:
            if idx < len(lista):
                selecionados.append(lista[idx])
                adicionou = True
                if len(selecionados) >= max_pares:
                    break
        if not adicionou:
            break
        idx += 1

    return selecionados


def _salvar_ngm_vazio(caminho_ngm: Path, modelo_vazio: TokenGraph) -> None:
    """Grava um arquivo NGMAP001 válido e limpo (0 arestas) compatível com NeuroGraphStore e NeuroGraphEngine."""
    caminho_ngm.parent.mkdir(parents=True, exist_ok=True)
    tokens = [EOS, REFUSE]
    with caminho_ngm.open("wb") as f:
        f.write(b"NGMAP001")
        f.write(struct.pack("<II", len(tokens), 0))
        for tok in tokens:
            raw = tok.encode("utf-8")
            f.write(struct.pack("<I", len(raw)))
            f.write(raw)
        f.write(modelo_vazio._bytes())


def ler_base_ativa() -> dict[str, Any]:
    if not ARQ_BASE_ATIVA.exists():
        return {}
    try:
        dados = json.loads(ARQ_BASE_ATIVA.read_text(encoding="utf-8"))
        return dados if isinstance(dados, dict) else {}
    except Exception:
        return {}


def deve_incluir_base_legado(padrao: bool = True) -> bool:
    ativa = ler_base_ativa()
    if "incluir_base_legado" in ativa:
        return bool(ativa["incluir_base_legado"])
    return padrao


def garantir_backup_legado() -> Path | None:
    """Preserva o acervo anterior de dados/processados em bases/base_legado_backup (uma vez)."""
    pasta_backup = DIR_BASES / "base_legado_backup"
    pasta_dados = pasta_backup / "dados"
    arq_curado_orig = DIR_PROCESSADOS / "dataset_curado.json"
    if not arq_curado_orig.exists():
        return None
    if (pasta_dados / "dataset_curado.json").exists():
        return pasta_backup

    try:
        itens = json.loads(arq_curado_orig.read_text(encoding="utf-8", errors="replace"))
        if not isinstance(itens, list) or len(itens) == 0:
            return None
    except Exception:
        return None

    pasta_dados.mkdir(parents=True, exist_ok=True)
    for nome in ("dataset_curado.json", "ultimo_treino_topicos.json", "estado_treino_continuo.json"):
        src = DIR_PROCESSADOS / nome
        if src.exists():
            shutil.copy2(src, pasta_dados / nome)

    manifest = {
        "nome": "base_legado_backup",
        "tipo": "backup_legado",
        "descricao": "Backup automático do dataset acumulado anteriormente antes de criar/ativar novas bases.",
        "criado_em": datetime.now().isoformat(timespec="seconds"),
        "incluir_base_legado": True,
        "total_treino": len(itens),
        "total_validacao": 0,
        "dataset_treino": "dados/dataset_curado.json",
        "dataset_validacao": "",
        "modelo_ngs": str((DIR_TREINO / "modelos" / "neurograph_pascal_v8.ngs").resolve()),
        "modelo_ngm": str((DIR_TREINO / "modelos" / "neurograph_pascal_v8.ngm").resolve()),
    }
    (pasta_backup / "base_manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    print(f"[BACKUP] Acervo anterior preservado com segurança em: {pasta_backup} ({len(itens)} pares)")
    return pasta_backup


def criar_base_zerada(nome: str = "base_zerada", ativar: bool = False) -> Path:
    """Cria uma nova base totalmente zerada (0 fatos, estado limpo, modelos virgens)."""
    garantir_backup_legado()

    pasta_base = (DIR_BASES / nome).resolve()
    pasta_dados = pasta_base / "dados"
    pasta_modelos = pasta_base / "modelos"
    pasta_dados.mkdir(parents=True, exist_ok=True)
    pasta_modelos.mkdir(parents=True, exist_ok=True)

    (pasta_dados / "dataset_curado.json").write_text("[]\n", encoding="utf-8")
    (pasta_dados / "dataset_validacao.json").write_text("[]\n", encoding="utf-8")
    (pasta_dados / "ultimo_treino_topicos.json").write_text("[]\n", encoding="utf-8")
    (pasta_dados / "corpus_treino.txt").write_text("", encoding="utf-8")
    (pasta_dados / "corpus_validacao.txt").write_text("", encoding="utf-8")
    (pasta_dados / "estado_treino_continuo.json").write_text(
        json.dumps(
            {
                "ultimo_ciclo_sessao": 0,
                "total_ciclos": 0,
                "ultimo_assunto": "",
                "pares_gerados_sessao": 0,
                "videos_pt_processados": 0,
                "paginas_web_processadas": 0,
                "total_dataset_acumulado": 0,
                "tokens_matriz_ngm": 0,
                "arestas_matriz_ngm": 0,
                "assuntos_visitados": [],
            },
            ensure_ascii=False,
            indent=2,
        ) + "\n",
        encoding="utf-8",
    )

    arq_ngs = pasta_modelos / "neurograph_zerado.ngs"
    arq_ngm = pasta_modelos / "neurograph_zerado.ngm"
    modelo_virgem = TokenGraph(decay=0.65, confidence=0.10)
    modelo_virgem.save(arq_ngs)
    _salvar_ngm_vazio(arq_ngm, modelo_virgem)

    manifest = {
        "nome": nome,
        "tipo": "zerada",
        "descricao": "Base limpa e zerada (0 fatos) para começar um dataset e treinamento do zero sem herdar dados antigos.",
        "criado_em": datetime.now().isoformat(timespec="seconds"),
        "incluir_base_legado": False,
        "total_treino": 0,
        "total_validacao": 0,
        "dataset_treino": "dados/dataset_curado.json",
        "dataset_validacao": "dados/dataset_validacao.json",
        "corpus_treino": "dados/corpus_treino.txt",
        "corpus_validacao": "dados/corpus_validacao.txt",
        "modelo_ngs": str(arq_ngs),
        "modelo_ngm": str(arq_ngm),
    }
    (pasta_base / "base_manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    print(f"[OK] Base zerada criada em: {pasta_base}")
    print(f"     Dataset: {pasta_dados / 'dataset_curado.json'} (0 fatos)")
    print(f"     Modelo : {arq_ngs}")

    if ativar:
        ativar_base(nome, fazer_backup=True)

    return pasta_base


def criar_base_pretreino(
    nome: str = "base_pretreino",
    docs_referencia: list[str] | None = None,
    max_pares_treino: int = 360,
    max_pares_val: int = 48,
    bpe_vocab: int = 1024,
    ativar: bool = False,
) -> Path:
    """Cria a base de pré-treino diretamente a partir dos documentos de referência (padrão: Machadinho / Machado de Assis)."""
    garantir_backup_legado()

    pasta_base = (DIR_BASES / nome).resolve()
    pasta_docs = pasta_base / "documentos_referencia"
    pasta_dados = pasta_base / "dados"
    pasta_modelos = pasta_base / "modelos"
    pasta_docs.mkdir(parents=True, exist_ok=True)
    pasta_dados.mkdir(parents=True, exist_ok=True)
    pasta_modelos.mkdir(parents=True, exist_ok=True)

    fontes = [Path(f) for f in docs_referencia] if docs_referencia else None
    arquivos = coletar_documentos_referencia(fontes, pasta_docs)
    if not arquivos:
        raise FileNotFoundError(
            "Nenhum documento de referência (.txt, .md, .pdf) encontrado para criar a base de pré-treino."
        )

    docs_treino: list[tuple[str, str, str]] = []
    docs_val: list[tuple[str, str, str]] = []
    indice_docs: list[dict[str, Any]] = []
    n_total = len(arquivos)

    for i, (arq, genero) in enumerate(arquivos):
        bruto = ler_arquivo_referencia(arq)
        if not bruto.strip():
            continue
        eh_verso = genero.lower() == "poesia"
        limpo = filtrar_documento_referencia(limpar_texto_referencia(bruto, verso=eh_verso), arq.name)
        if len(limpo) < 120:
            continue

        # Split por documento inteiro fiel ao Machadinho (1 em cada 20 arquivos -> i % 20 == 13)
        if n_total >= 20:
            eh_val = (i % 20 == 13)
        elif n_total >= 2:
            eh_val = (i == n_total - 1)
        else:
            eh_val = False

        if eh_val:
            docs_val.append((arq.name, genero, limpo))
            particao = "validacao"
        else:
            docs_treino.append((arq.name, genero, limpo))
            particao = "treino"

        indice_docs.append({
            "arquivo": arq.name,
            "caminho": str(arq),
            "genero": genero,
            "particao": particao,
            "caracteres": len(limpo),
        })

    # Caso o usuário tenha passado um único arquivo, divide os últimos 15% dos parágrafos para validação
    if len(docs_treino) == 1 and not docs_val:
        nome_u, gen_u, txt_u = docs_treino[0]
        pars = [p for p in txt_u.split("\n") if p.strip()]
        corte = max(1, int(len(pars) * 0.85))
        docs_treino = [(nome_u, gen_u, "\n".join(pars[:corte]))]
        docs_val = [(nome_u + "#holdout", gen_u, "\n".join(pars[corte:]))]

    corpus_treino = "\n".join(t for _, _, t in docs_treino)
    corpus_val = "\n".join(t for _, _, t in docs_val)

    arq_corpus_tr = pasta_dados / "corpus_treino.txt"
    arq_corpus_val = pasta_dados / "corpus_validacao.txt"
    arq_corpus_tr.write_text(corpus_treino, encoding="utf-8")
    arq_corpus_val.write_text(corpus_val, encoding="utf-8")

    # Treina tokenizador BPE (1.024 fichas) diretamente sobre os documentos de referência
    print(f"[BPE] Treinando tokenizador BPE ({bpe_vocab} fichas) sobre os documentos de referência...")
    vocab_bpe, fusoes_bpe = treinar_bpe_machadinho(corpus_treino, tamanho_vocab=bpe_vocab)
    arq_bpe = pasta_dados / "tokenizador_bpe.json"
    arq_bpe.write_text(
        json.dumps({"vocab": vocab_bpe, "fusoes": fusoes_bpe}, ensure_ascii=False),
        encoding="utf-8",
    )

    # Extrai pares de pré-treino diretamente dos documentos de referência (zero fatos externos inventados)
    pares_treino = _extrair_pares_de_documentos(docs_treino, max_pares=max_pares_treino)
    perguntas_treino = {p["question"] for p in pares_treino}

    # Adiciona controles negativos explícitos para calibrar abstenção
    for q_neg in NEGATIVOS_ABSTENCAO_TREINO:
        if q_neg not in perguntas_treino:
            pares_treino.append({
                "question": q_neg,
                "answer": None,
                "context": [],
                "category": "unknown",
                "video_id": "abstencao_pretreino",
                "origem": "calibracao_abstencao",
            })
            perguntas_treino.add(q_neg)

    # Partição de validação 100% disjunta:
    # 1) Paráfrases de prefixo curto (4 palavras) sobre trechos de treino (mede generalização no NeuroGraph)
    # 2) Continuações dos documentos de validação holdout (nunca vistos no treino)
    # 3) Controles negativos inéditos de abstenção
    pares_val: list[dict[str, Any]] = []
    perguntas_val: set[str] = set()
    pares_positivos_treino = [p for p in pares_treino if p.get("answer") is not None]
    passo_paraf = max(1, len(pares_positivos_treino) // max(1, max_pares_val // 2))
    for item in pares_positivos_treino[::passo_paraf]:
        toks_q = tokenize(item["question"])
        if len(toks_q) >= 4:
            q_paraf = "continue " + " ".join(toks_q)
            if q_paraf not in perguntas_treino and q_paraf not in perguntas_val:
                pares_val.append({
                    "question": q_paraf,
                    "answer": item["answer"],
                    "context": [],
                    "category": "paraphrase",
                    "video_id": item["video_id"],
                    "origem": "documentos_referencia_validacao",
                })
                perguntas_val.add(q_paraf)
        if len(pares_val) >= max_pares_val // 2:
            break

    # Pares de documentos inteiros de holdout (nunca vistos no treino)
    pares_docs_val = _extrair_pares_de_documentos(
        docs_val,
        max_pares=max(8, max_pares_val - len(pares_val)),
        perguntas_proibidas=perguntas_treino | perguntas_val,
    )
    for item in pares_docs_val:
        item["category"] = "holdout_documento"
        item["origem"] = "documentos_referencia_holdout"
        pares_val.append(item)
        perguntas_val.add(item["question"])

    for q_neg in NEGATIVOS_ABSTENCAO_VAL:
        if q_neg not in perguntas_treino and q_neg not in perguntas_val:
            pares_val.append({
                "question": q_neg,
                "answer": None,
                "context": [],
                "category": "unknown",
                "video_id": "abstencao_validacao",
                "origem": "calibracao_abstencao",
            })
            perguntas_val.add(q_neg)

    assert not (perguntas_treino & perguntas_val), "Vazamento detectado entre treino e validação!"

    arq_treino = pasta_dados / "dataset_pretreino.json"
    arq_curado = pasta_dados / "dataset_curado.json"
    arq_val = pasta_dados / "dataset_validacao.json"
    arq_topicos = pasta_dados / "ultimo_treino_topicos.json"
    arq_bench = pasta_dados / "pretreino_completo.json"
    arq_indice = pasta_dados / "documentos_index.json"
    arq_estado = pasta_dados / "estado_treino_continuo.json"

    json_treino = json.dumps(pares_treino, ensure_ascii=False, indent=2) + "\n"
    arq_treino.write_text(json_treino, encoding="utf-8")
    arq_curado.write_text(json_treino, encoding="utf-8")
    arq_topicos.write_text(json_treino, encoding="utf-8")
    arq_val.write_text(json.dumps(pares_val, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    arq_indice.write_text(json.dumps(indice_docs, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    arq_bench.write_text(
        json.dumps(
            {
                "version": 2,
                "nome": nome,
                "fonte_documentos": str(fontes[0].resolve()) if fontes else str(pasta_docs),
                "descricao": "Base de pré-treino construída diretamente dos documentos de referência (Machadinho / usuário).",
                "train": pares_treino,
                "validation": pares_val,
                "test": pares_val,
            },
            ensure_ascii=False,
            indent=2,
        ) + "\n",
        encoding="utf-8",
    )
    arq_estado.write_text(
        json.dumps(
            {
                "ultimo_ciclo_sessao": 0,
                "total_ciclos": 0,
                "ultimo_assunto": "pré-treino sobre documentos de referência",
                "pares_gerados_sessao": len(pares_treino),
                "videos_pt_processados": 0,
                "paginas_web_processadas": 0,
                "total_dataset_acumulado": len(pares_treino),
                "tokens_matriz_ngm": 0,
                "arestas_matriz_ngm": 0,
                "assuntos_visitados": sorted({d["genero"] for d in indice_docs}),
            },
            ensure_ascii=False,
            indent=2,
        ) + "\n",
        encoding="utf-8",
    )

    arq_ngs = pasta_modelos / "neurograph_pretreino.ngs"
    arq_ngm = pasta_modelos / "neurograph_pretreino.ngm"
    if not arq_ngs.exists():
        modelo_inicial = TokenGraph(decay=0.65, confidence=0.10)
        modelo_inicial.save(arq_ngs)
        _salvar_ngm_vazio(arq_ngm, modelo_inicial)

    positivos = sum(1 for x in pares_treino if x.get("answer") is not None)
    negativos = sum(1 for x in pares_treino if x.get("answer") is None)
    manifest = {
        "nome": nome,
        "tipo": "pretreino_referencia",
        "descricao": "Base de pré-treino gerada a partir dos documentos de referência do exemplo Machadinho (Machado de Assis — domínio público) e/ou documentos informados pelo usuário.",
        "criado_em": datetime.now().isoformat(timespec="seconds"),
        "incluir_base_legado": False,
        "pasta_documentos_referencia": str(fontes[0].resolve()) if fontes else str(pasta_docs),
        "total_documentos_referencia": len(indice_docs),
        "documentos_treino": len(docs_treino),
        "documentos_validacao": len(docs_val),
        "generos_ou_grupos": sorted({d["genero"] for d in indice_docs}),
        "corpus_treino_chars": len(corpus_treino),
        "corpus_validacao_chars": len(corpus_val),
        "bpe_vocab_size": len(vocab_bpe),
        "bpe_merges": len(fusoes_bpe),
        "total_treino": len(pares_treino),
        "total_treino_positivos": positivos,
        "total_treino_negativos": negativos,
        "total_validacao": len(pares_val),
        "dataset_treino": "dados/dataset_pretreino.json",
        "dataset_validacao": "dados/dataset_validacao.json",
        "dataset_completo": "dados/pretreino_completo.json",
        "corpus_treino": "dados/corpus_treino.txt",
        "corpus_validacao": "dados/corpus_validacao.txt",
        "tokenizador_bpe": "dados/tokenizador_bpe.json",
        "indice_documentos": "dados/documentos_index.json",
        "modelo_ngs": str(arq_ngs),
        "modelo_ngm": str(arq_ngm),
        "creditos": "Inspirado no projeto Machadinho (Matheus Mandelli, https://github.com/mandelli05/machadinho) e corpus público Machado (NLTK / machado.mec.gov.br).",
    }
    (pasta_base / "base_manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )

    print(f"[OK] Base de pré-treino (Documentos de Referência) criada em: {pasta_base}")
    print(f"     Documentos: {len(indice_docs)} arquivos ({len(docs_treino)} treino | {len(docs_val)} validação holdout)")
    print(f"     Corpus    : {len(corpus_treino):,} chars treino | {len(corpus_val):,} chars validação")
    print(f"     BPE       : {len(vocab_bpe)} fichas ({len(fusoes_bpe)} fusões) -> {arq_bpe.name}")
    print(f"     Dataset   : {len(pares_treino)} pares treino ({positivos} referências + {negativos} abstenções) | {len(pares_val)} validação")
    print(f"     Modelo    : {arq_ngs}")

    if ativar:
        ativar_base(nome, fazer_backup=True)

    return pasta_base


def ativar_base(nome_ou_caminho: str, fazer_backup: bool = True) -> dict[str, Any]:
    """Ativa uma base copiando seus arquivos para dados/processados e gravando base_ativa.json."""
    if fazer_backup:
        garantir_backup_legado()

    cand = Path(nome_ou_caminho)
    if cand.is_dir() and (cand / "base_manifest.json").exists():
        pasta_base = cand.resolve()
    else:
        pasta_base = (DIR_BASES / nome_ou_caminho).resolve()

    arq_manifest = pasta_base / "base_manifest.json"
    if not arq_manifest.exists():
        raise FileNotFoundError(f"Base não encontrada ou sem base_manifest.json: {pasta_base}")

    manifest = json.loads(arq_manifest.read_text(encoding="utf-8"))
    pasta_dados = pasta_base / "dados"
    DIR_PROCESSADOS.mkdir(parents=True, exist_ok=True)

    for nome_arq in ("dataset_curado.json", "ultimo_treino_topicos.json", "estado_treino_continuo.json"):
        src = pasta_dados / nome_arq
        dst = DIR_PROCESSADOS / nome_arq
        if src.exists():
            shutil.copy2(src, dst)
        elif nome_arq.endswith(".json"):
            dst.write_text("[]\n" if "estado" not in nome_arq else "{}\n", encoding="utf-8")

    src_val = pasta_dados / "dataset_validacao.json"
    if src_val.exists():
        shutil.copy2(src_val, DIR_PROCESSADOS / "dataset_validacao.json")
    elif (DIR_PROCESSADOS / "dataset_validacao.json").exists():
        (DIR_PROCESSADOS / "dataset_validacao.json").write_text("[]\n", encoding="utf-8")

    ativa_info = dict(manifest)
    ativa_info["pasta_base"] = str(pasta_base)
    ativa_info["ativada_em"] = datetime.now().isoformat(timespec="seconds")
    ARQ_BASE_ATIVA.write_text(json.dumps(ativa_info, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    print(f"[BASE ATIVA] '{manifest.get('nome')}' ({manifest.get('tipo')}) ativada com sucesso!")
    print(f"             Fatos em dados/processados/dataset_curado.json: {manifest.get('total_treino', 0)}")
    print(f"             Incluir base legado antiga: {manifest.get('incluir_base_legado', False)}")
    print(f"             Modelo alvo: {manifest.get('modelo_ngs', '')}")
    return ativa_info


def _f1_tokens(esperado: str, predito: str) -> float:
    t_exp = tokenize(esperado)
    t_pred = tokenize(predito)
    if not t_exp and not t_pred:
        return 1.0
    if not t_exp or not t_pred:
        return 0.0
    s_exp: dict[str, int] = {}
    for t in t_exp:
        s_exp[t] = s_exp.get(t, 0) + 1
    comum = 0
    for t in t_pred:
        if s_exp.get(t, 0) > 0:
            comum += 1
            s_exp[t] -= 1
    if comum == 0:
        return 0.0
    prec = comum / len(t_pred)
    rec = comum / len(t_exp)
    return 2.0 * prec * rec / (prec + rec)


def _carregar_exemplos_lista(itens: list[dict[str, Any]]) -> list[Example]:
    exemplos: list[Example] = []
    for d in itens:
        q = str(d.get("question", "")).strip()
        if not q:
            continue
        raw_ctx = d.get("context", [])
        ctx = tuple(str(c) for c in raw_ctx) if isinstance(raw_ctx, list) else ()
        a = d.get("answer")
        if a is None:
            exemplos.append(Example(question=q, answer=None, context=ctx))
        else:
            a_str = str(a).strip()
            if a_str:
                exemplos.append(Example(question=q, answer=a_str, context=ctx))
    return exemplos


def executar_pretreino(
    nome_base: str = "base_pretreino",
    docs_referencia: list[str] | None = None,
    epochs: int = 80,
    learning_rate: float = 0.05,
    caminho_modelo_saida: Path | None = None,
    ativar: bool = False,
) -> dict[str, Any]:
    """Executa o pré-treino limpo sobre os documentos de referência da base de pré-treino."""
    pasta_base = (DIR_BASES / nome_base).resolve()
    if docs_referencia or not (pasta_base / "dados" / "documentos_index.json").exists():
        pasta_base = criar_base_pretreino(nome_base, docs_referencia=docs_referencia, ativar=False)

    pasta_dados = pasta_base / "dados"
    pasta_modelos = pasta_base / "modelos"
    arq_treino = pasta_dados / "dataset_pretreino.json"
    arq_val = pasta_dados / "dataset_validacao.json"

    itens_treino = json.loads(arq_treino.read_text(encoding="utf-8"))
    itens_val = json.loads(arq_val.read_text(encoding="utf-8")) if arq_val.exists() else []

    exemplos_treino = _carregar_exemplos_lista(itens_treino)
    exemplos_val = _carregar_exemplos_lista(itens_val)

    alvo_ngs = (
        Path(caminho_modelo_saida).resolve()
        if caminho_modelo_saida
        else (pasta_modelos / "neurograph_pretreino.ngs").resolve()
    )
    alvo_ngm = alvo_ngs.with_suffix(".ngm")

    print("\n" + "=" * 72)
    print(f"=== PRÉ-TREINO LIMPO SOBRE DOCUMENTOS DE REFERÊNCIA — BASE: {nome_base} ===")
    print(f"Exemplos extraídos   : {len(exemplos_treino)} treino | {len(exemplos_val)} validação")
    print(f"Épocas: {epochs} | LR: {learning_rate} | Destino: {alvo_ngs}")
    print("=" * 72, flush=True)

    from monitor_treino import emitir_monitor, ler_hardware_vivo, limpar_checkpoint, parada_solicitada, salvar_checkpoint
    import time as _time
    t0_pre = _time.perf_counter()
    setup_pre = ler_hardware_vivo(force=True)
    usar_gpu_pre = bool(setup_pre.get("use_gpu", False))
    usar_cpu_pre = bool(setup_pre.get("use_cpu", True))
    if (not usar_gpu_pre) and (not usar_cpu_pre):
        usar_cpu_pre = True
    dev_pre = str(setup_pre.get("device_name", "CPU (Processador Multi-Thread)"))
    tot_in_tok = sum(len(tokenize(ex.question)) for ex in exemplos_treino)
    tot_out_tok = sum(len(tokenize(ex.answer)) if ex.answer else 1 for ex in exemplos_treino)
    n_docs_ref = len(json.loads((pasta_dados / "documentos_index.json").read_text(encoding="utf-8"))) if (pasta_dados / "documentos_index.json").exists() else len(exemplos_treino)

    modelo = TokenGraph(decay=0.65, confidence=0.10)
    emitir_monitor(
        status="treinando",
        task=f"Pré-Treino Limpo ({nome_base})",
        current_item=f"Treinando {len(exemplos_treino)} pares de {n_docs_ref} documentos",
        model_path=str(alvo_ngs),
        dataset_path=str(arq_treino),
        mode="pretreino",
        device=dev_pre,
        using_gpu=usar_gpu_pre,
        using_cpu=usar_cpu_pre,
        use_graph=True,
        input_tokens=tot_in_tok,
        output_tokens=tot_out_tok,
        total_docs=n_docs_ref,
        done_docs=0,
        total_steps=epochs,
        done_steps=0,
        epoch=0,
        total_epochs=epochs,
    )
    ep_feitas = 0
    passo_ep = max(10, min(20, (epochs + 3) // 4))
    ult_loss, ult_acc = 0.0, 0.0
    pausado_pre = False
    while ep_feitas < epochs:
        if parada_solicitada():
            pausado_pre = True
            break
        hw_now = ler_hardware_vivo()
        usar_gpu_pre = bool(hw_now.get("use_gpu", usar_gpu_pre))
        usar_cpu_pre = bool(hw_now.get("use_cpu", usar_cpu_pre))
        dev_pre = str(hw_now.get("device_name", dev_pre))
        if (not usar_gpu_pre) and (not usar_cpu_pre):
            pausado_pre = True
            break
        bloco = min(passo_ep, epochs - ep_feitas)
        rep = modelo.fit(
            exemplos_treino,
            epochs=bloco,
            learning_rate=learning_rate,
            use_opengl=usar_gpu_pre,
            use_cpu=usar_cpu_pre,
            live_hw_sync=True,
        )
        if getattr(modelo, "last_opengl_status", ""):
            dev_pre = modelo.last_opengl_status
        ep_feitas += int(getattr(modelo, "last_completed_epoch", bloco))
        if getattr(modelo, "was_interrupted", False):
            pausado_pre = True
            break
        for r in rep:
            if "cross_entropy" in r:
                ult_loss = float(r["cross_entropy"])
            if "teacher_forced_token_accuracy" in r:
                ult_acc = float(r["teacher_forced_token_accuracy"])
        emitir_monitor(
            status="treinando",
            task=f"Pré-Treino Limpo ({nome_base})",
            current_item=f"Época {ep_feitas}/{epochs} ({n_docs_ref} documentos)",
            model_path=str(alvo_ngs),
            dataset_path=str(arq_treino),
            mode="pretreino",
            device=dev_pre,
            using_gpu=usar_gpu_pre,
            use_graph=True,
            gpu_dispatches=getattr(modelo, "gpu_dispatches", 0),
            input_tokens=tot_in_tok,
            output_tokens=tot_out_tok,
            input_features=len(modelo.features),
            output_vocab=len(modelo.tokens),
            total_docs=n_docs_ref,
            done_docs=n_docs_ref,
            total_steps=epochs,
            done_steps=ep_feitas,
            epoch=ep_feitas,
            total_epochs=epochs,
            loss=ult_loss,
            acc=ult_acc,
            elapsed_ms=int((_time.perf_counter() - t0_pre) * 1000),
        )
    if pausado_pre and ep_feitas < epochs:
        alvo_ngs.parent.mkdir(parents=True, exist_ok=True)
        modelo.save(alvo_ngs)
        ckpt_pre = emitir_monitor(
            status="pausado",
            task=f"Pré-Treino Limpo ({nome_base})",
            current_item=f"Pausado na época {ep_feitas}/{epochs}",
            model_path=str(alvo_ngs),
            dataset_path=str(arq_treino),
            mode="pretreino",
            device=dev_pre,
            using_gpu=usar_gpu_pre,
            use_graph=True,
            gpu_dispatches=getattr(modelo, "gpu_dispatches", 0),
            input_tokens=tot_in_tok,
            output_tokens=tot_out_tok,
            input_features=len(modelo.features),
            output_vocab=len(modelo.tokens),
            total_docs=n_docs_ref,
            done_docs=n_docs_ref,
            total_steps=epochs,
            done_steps=ep_feitas,
            epoch=ep_feitas,
            total_epochs=epochs,
            loss=ult_loss,
            acc=ult_acc,
            elapsed_ms=int((_time.perf_counter() - t0_pre) * 1000),
            command_args=json.dumps({"action": "treinar", "epochs": epochs}),
            gravar_live=True,
        )
        salvar_checkpoint(ckpt_pre)
        return {"status": "pausado", "epoch": ep_feitas, "total_epochs": epochs, "modelo_ngs": str(alvo_ngs)}
    limpar_checkpoint()

    # Calibra limiar de confiança nos exemplos de validação (paráfrases + abstenção)
    ex_calib = [ex for ex in exemplos_val if ex.answer is None or any(d.get("question") == ex.question and d.get("category") == "paraphrase" for d in itens_val)]
    melhor_conf = modelo.confidence
    if ex_calib:
        melhor_score = -1.0
        for conf in (0.08, 0.12, 0.16, 0.20, 0.24, 0.28):
            modelo.confidence = conf
            acertos = 0.0
            for ex in ex_calib:
                gen = modelo.generate(ex.question, context=tuple(ex.context))
                if ex.answer is None:
                    acertos += 1.0 if gen.abstained else 0.0
                elif not gen.abstained:
                    acertos += _f1_tokens(ex.answer, gen.text)
            score = acertos / len(ex_calib)
            if score > melhor_score:
                melhor_score = score
                melhor_conf = conf
        modelo.confidence = melhor_conf

    alvo_ngs.parent.mkdir(parents=True, exist_ok=True)
    modelo.save(alvo_ngs)

    from treino_continuo import exportar_matriz_ngm_de_modelo
    info_ngm = exportar_matriz_ngm_de_modelo(modelo, alvo_ngm, incluir_vocab_base=False)

    def avaliar_conjunto(lista_ex: list[Example]) -> dict[str, Any]:
        pos_total = 0
        pos_ok = 0
        f1_soma = 0.0
        neg_total = 0
        neg_ok = 0
        amostra = []
        for ex in lista_ex:
            gen = modelo.generate(ex.question, context=tuple(ex.context))
            if ex.answer is None:
                neg_total += 1
                ok = gen.abstained
                if ok:
                    neg_ok += 1
                amostra.append({"q": ex.question, "esperado": None, "predito": gen.text, "absteve": gen.abstained, "ok": ok})
            else:
                pos_total += 1
                f1 = 0.0 if gen.abstained else _f1_tokens(ex.answer, gen.text)
                f1_soma += f1
                ok = (not gen.abstained) and (f1 >= 0.65)
                if ok:
                    pos_ok += 1
                amostra.append({"q": ex.question, "esperado": ex.answer, "predito": gen.text, "f1": round(f1, 4), "ok": ok})
        return {
            "total": len(lista_ex),
            "positivos_total": pos_total,
            "positivos_acertos_f1_065": pos_ok,
            "f1_medio_positivos": round(f1_soma / pos_total, 4) if pos_total else 0.0,
            "negativos_total": neg_total,
            "negativos_abstencao_correta": neg_ok,
            "taxa_abstencao_negativos": round(neg_ok / neg_total, 4) if neg_total else 0.0,
            "amostra": amostra[:8],
        }

    metricas_treino = avaliar_conjunto(exemplos_treino)
    metricas_calib = avaliar_conjunto(ex_calib) if ex_calib else {}

    relatorio = {
        "base": nome_base,
        "executado_em": datetime.now().isoformat(timespec="seconds"),
        "epochs": epochs,
        "learning_rate": learning_rate,
        "confidence_calibrada": melhor_conf,
        "tokens": len(modelo.tokens),
        "features": len(modelo.features),
        "edges_ngs": sum(len(v) for v in modelo.edges.values()),
        "modelo_ngs": str(alvo_ngs),
        "modelo_ngs_bytes": alvo_ngs.stat().st_size,
        "modelo_ngm": str(alvo_ngm),
        "ngm_info": info_ngm,
        "metricas_treino": metricas_treino,
        "metricas_validacao_paraphrase_abstencao": metricas_calib,
    }
    arq_rel = pasta_dados / "relatorio_pretreino.json"
    arq_rel.write_text(json.dumps(relatorio, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    arq_manifest = pasta_base / "base_manifest.json"
    if arq_manifest.exists():
        manifest = json.loads(arq_manifest.read_text(encoding="utf-8"))
        manifest["ultimo_pretreino"] = relatorio["executado_em"]
        manifest["modelo_ngs"] = str(alvo_ngs)
        manifest["modelo_ngm"] = str(alvo_ngm)
        manifest["metricas_resumo"] = {
            "f1_treino": metricas_treino["f1_medio_positivos"],
            "abstencao_treino": metricas_treino["taxa_abstencao_negativos"],
            "f1_validacao": metricas_calib.get("f1_medio_positivos", 0.0),
            "abstencao_validacao": metricas_calib.get("taxa_abstencao_negativos", 0.0),
        }
        arq_manifest.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    print("\n" + "=" * 72)
    print("[PRÉ-TREINO SOBRE DOCUMENTOS DE REFERÊNCIA CONCLUÍDO]")
    print(f"  Modelo .ngs   : {alvo_ngs} ({relatorio['modelo_ngs_bytes']:,} bytes)")
    print(f"  Matriz .ngm   : {alvo_ngm} ({info_ngm['tokens']} tokens, {info_ngm['edges']} arestas)")
    print(f"  Confiança cal.: {melhor_conf:.2f}")
    print(
        f"  Treino        : F1={metricas_treino['f1_medio_positivos']*100:.1f}% "
        f"({metricas_treino['positivos_acertos_f1_065']}/{metricas_treino['positivos_total']}) | "
        f"Abstenção={metricas_treino['negativos_abstencao_correta']}/{metricas_treino['negativos_total']}"
    )
    if metricas_calib:
        print(
            f"  Validação     : F1={metricas_calib['f1_medio_positivos']*100:.1f}% "
            f"({metricas_calib['positivos_acertos_f1_065']}/{metricas_calib['positivos_total']}) | "
            f"Abstenção={metricas_calib['negativos_abstencao_correta']}/{metricas_calib['negativos_total']}"
        )
    print(f"  Relatório     : {arq_rel}")
    print("=" * 72, flush=True)

    if ativar:
        ativar_base(nome_base, fazer_backup=True)

    return relatorio


def listar_bases() -> list[dict[str, Any]]:
    resultado: list[dict[str, Any]] = []
    if not DIR_BASES.exists():
        return resultado
    for pasta in sorted(DIR_BASES.iterdir()):
        arq = pasta / "base_manifest.json"
        if pasta.is_dir() and arq.exists():
            try:
                m = json.loads(arq.read_text(encoding="utf-8"))
                m["pasta_base"] = str(pasta.resolve())
                resultado.append(m)
            except Exception:
                pass
    return resultado


def main() -> int:
    parser = argparse.ArgumentParser(description="Gerenciador de Bases (Zerada e Pré-Treino por Documentos de Referência) do NeuroGraph")
    parser.add_argument("--criar-zerada", nargs="?", const="base_zerada", help="Cria uma nova base zerada (0 fatos)")
    parser.add_argument("--criar-pretreino", nargs="?", const="base_pretreino", help="Cria base de pré-treino a partir dos documentos de referência (padrão: corpus Machado do Machadinho)")
    parser.add_argument("--docs-referencia", nargs="+", default=None, help="Pasta(s) ou arquivo(s) .txt/.md/.pdf de referência para o pré-treino")
    parser.add_argument("--max-pares-treino", type=int, default=360, help="Máximo de pares extraídos dos documentos de referência para o NeuroGraph (padrão: 360)")
    parser.add_argument("--bpe-vocab", type=int, default=1024, help="Tamanho do vocabulário BPE (padrão: 1024, igual ao Machadinho)")
    parser.add_argument("--ativar", type=str, help="Ativa uma base existente (copiando para dados/processados com backup)")
    parser.add_argument("--pretreinar", nargs="?", const="base_pretreino", help="Executa o pré-treino limpo da base de pré-treino")
    parser.add_argument("--epochs", type=int, default=80, help="Número de épocas para --pretreinar (padrão: 80)")
    parser.add_argument("--lr", type=float, default=0.05, help="Taxa de aprendizado para --pretreinar (padrão: 0.05)")
    parser.add_argument("--modelo", type=str, default=None, help="Caminho de saída opcional (.ngs) para --pretreinar")
    parser.add_argument("--listar", action="store_true", help="Lista todas as bases disponíveis")
    args = parser.parse_args()

    executou = False
    if args.criar_zerada:
        criar_base_zerada(args.criar_zerada, ativar=False)
        executou = True
    if args.criar_pretreino:
        criar_base_pretreino(
            args.criar_pretreino,
            docs_referencia=args.docs_referencia,
            max_pares_treino=max(20, args.max_pares_treino),
            bpe_vocab=max(128, args.bpe_vocab),
            ativar=False,
        )
        executou = True
    if args.pretreinar:
        executar_pretreino(
            nome_base=args.pretreinar,
            docs_referencia=args.docs_referencia,
            epochs=max(10, args.epochs),
            learning_rate=max(0.001, args.lr),
            caminho_modelo_saida=Path(args.modelo) if args.modelo else None,
            ativar=False,
        )
        executou = True
    if args.ativar:
        ativar_base(args.ativar, fazer_backup=True)
        executou = True
    if args.listar or not executou:
        ativa = ler_base_ativa().get("nome", "(padrão legado)")
        print(f"\n=== BASES DISPONÍVEIS EM {DIR_BASES} | ATIVA: {ativa} ===")
        for b in listar_bases():
            print(
                f"  - {b.get('nome'):20s} | tipo={b.get('tipo'):20s} | "
                f"docs={b.get('total_documentos_referencia', 0):3d} | "
                f"treino={b.get('total_treino', 0):4d} | val={b.get('total_validacao', 0):3d} | "
                f"modelo={Path(b.get('modelo_ngs', '')).name}"
            )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

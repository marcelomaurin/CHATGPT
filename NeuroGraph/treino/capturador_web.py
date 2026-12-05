"""Captura de textos da internet em português para o Treino Contínuo.

Fontes de busca, em ordem:

1. Wikipédia em português (API pública, sem chave) - sempre disponível.
2. SearXNG (instância própria ou de confiança) - se ``web.searxng_url`` em
   ``config.json`` ou a variável ``NEUROGRAPH_SEARXNG_URL`` estiver definida.
3. Brave Search API - se a variável ``BRAVE_API_KEY`` (ou a indicada em
   ``web.brave_api_key_env``) estiver definida.

Não raspa páginas de resultado de buscadores (Google, Bing, DuckDuckGo): eles
bloqueiam robôs e os termos de uso proíbem. Páginas comuns só são baixadas se
o ``robots.txt`` do site permitir.

Só usa a biblioteca padrão.
"""

from __future__ import annotations

import hashlib
import json
import logging
import os
import re
import urllib.error
import urllib.parse
import urllib.request
import urllib.robotparser
from dataclasses import dataclass, field
from datetime import datetime, timezone
from html.parser import HTMLParser
from pathlib import Path

from capturador_youtube import eh_texto_em_portugues

DIR_TREINO = Path(__file__).resolve().parent

USER_AGENT = "NeuroGraphTreino/1.0 (coleta de textos em portugues para treino; python-urllib)"
WIKIPEDIA_API = "https://pt.wikipedia.org/w/api.php"
BRAVE_API = "https://api.search.brave.com/res/v1/web/search"

MAX_BYTES_PAGINA = 2_000_000
MIN_PALAVRAS_TEXTO = 80

# Domínios cujo conteúdo não é texto corrido útil (vídeo, redes sociais, lojas).
DOMINIOS_IGNORADOS = (
    "youtube.com", "youtu.be", "facebook.com", "instagram.com", "tiktok.com",
    "twitter.com", "x.com", "linkedin.com", "pinterest.com", "reddit.com",
    "mercadolivre.com.br", "amazon.com", "amazon.com.br", "shopee.com.br",
)


@dataclass
class PaginaWeb:
    url: str
    title: str
    raw_text: str
    query: str
    fonte: str
    sucesso: bool = True
    erro: str = ""
    num_palavras: int = 0
    capturado_em: str = field(default_factory=lambda: datetime.now(timezone.utc).isoformat())

    @property
    def page_id(self) -> str:
        return hashlib.sha1(self.url.encode("utf-8")).hexdigest()[:16]


@dataclass
class ResultadoBusca:
    url: str
    title: str
    fonte: str
    texto: str = ""  # já preenchido quando a fonte devolve o texto (Wikipédia)


# ---------------------------------------------------------------------------
# Configuração
# ---------------------------------------------------------------------------

def carregar_config_web() -> dict:
    cfg: dict = {}
    arq = DIR_TREINO / "config.json"
    if arq.exists():
        try:
            cfg = dict(json.loads(arq.read_text(encoding="utf-8")).get("web") or {})
        except (OSError, ValueError):
            cfg = {}
    searx = os.environ.get("NEUROGRAPH_SEARXNG_URL") or cfg.get("searxng_url") or ""
    brave_env = cfg.get("brave_api_key_env") or "BRAVE_API_KEY"
    return {
        "wikipedia": bool(cfg.get("wikipedia", True)),
        "searxng_url": searx.strip().rstrip("/"),
        "brave_api_key": (os.environ.get(brave_env) or "").strip(),
        "timeout": float(cfg.get("timeout_segundos", 15)),
        "max_caracteres": int(cfg.get("max_caracteres_por_pagina", 20000)),
    }


# ---------------------------------------------------------------------------
# HTTP
# ---------------------------------------------------------------------------

def _http_get(url: str, timeout: float, headers: dict | None = None) -> tuple[bytes, str]:
    h = {"User-Agent": USER_AGENT, "Accept-Language": "pt-BR,pt;q=0.9"}
    if headers:
        h.update(headers)
    req = urllib.request.Request(url, headers=h)
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        ctype = resp.headers.get("Content-Type", "")
        dados = resp.read(MAX_BYTES_PAGINA + 1)
    if len(dados) > MAX_BYTES_PAGINA:
        dados = dados[:MAX_BYTES_PAGINA]
    return dados, ctype


def _http_json(url: str, timeout: float, headers: dict | None = None) -> dict:
    dados, _ = _http_get(url, timeout, dict({"Accept": "application/json"}, **(headers or {})))
    return json.loads(dados.decode("utf-8", errors="replace"))


_robots_cache: dict[str, urllib.robotparser.RobotFileParser | None] = {}


def permitido_por_robots(url: str, timeout: float = 10) -> bool:
    partes = urllib.parse.urlsplit(url)
    base = f"{partes.scheme}://{partes.netloc}"
    if base not in _robots_cache:
        rp = urllib.robotparser.RobotFileParser()
        try:
            dados, _ = _http_get(base + "/robots.txt", timeout)
            rp.parse(dados.decode("utf-8", errors="replace").splitlines())
            _robots_cache[base] = rp
        except urllib.error.HTTPError as exc:
            # 4xx: sem robots.txt, tudo liberado; 5xx: na dúvida, não baixa.
            _robots_cache[base] = None if exc.code < 500 else rp
            if exc.code >= 500:
                rp.disallow_all = True
        except (OSError, ValueError):
            rp.disallow_all = True
            _robots_cache[base] = rp
    rp = _robots_cache[base]
    return True if rp is None else rp.can_fetch(USER_AGENT, url)


# ---------------------------------------------------------------------------
# Extração de texto de HTML
# ---------------------------------------------------------------------------

class _ExtratorTexto(HTMLParser):
    IGNORAR = {"script", "style", "noscript", "nav", "header", "footer", "aside",
               "form", "button", "svg", "iframe", "select", "template"}
    BLOCOS = {"p", "div", "li", "h1", "h2", "h3", "h4", "h5", "h6", "br",
              "section", "article", "tr", "blockquote", "dd", "dt"}

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.partes: list[str] = []
        self.titulo = ""
        self._ignorando = 0
        self._no_titulo = False

    def handle_starttag(self, tag, attrs):
        if tag in self.IGNORAR:
            self._ignorando += 1
        elif tag == "title":
            self._no_titulo = True
        elif tag in self.BLOCOS:
            self.partes.append("\n")

    def handle_endtag(self, tag):
        if tag in self.IGNORAR and self._ignorando:
            self._ignorando -= 1
        elif tag == "title":
            self._no_titulo = False
        elif tag in self.BLOCOS:
            self.partes.append("\n")

    def handle_data(self, data):
        if self._no_titulo:
            self.titulo += data
        elif not self._ignorando:
            self.partes.append(data)


def extrair_texto_html(html: str) -> tuple[str, str]:
    """Devolve (titulo, texto) mantendo só linhas com cara de frase."""
    ext = _ExtratorTexto()
    try:
        ext.feed(html)
        ext.close()
    except Exception:  # HTML quebrado: aproveita o que já foi lido
        pass
    linhas = []
    for linha in "".join(ext.partes).splitlines():
        linha = re.sub(r"\s+", " ", linha).strip()
        # Menus, rodapés e botões costumam ter poucas palavras e nenhuma pontuação.
        if len(linha.split()) >= 8 or (len(linha.split()) >= 4 and linha[-1:] in ".!?:"):
            linhas.append(linha)
    return re.sub(r"\s+", " ", ext.titulo).strip(), "\n".join(linhas)


def _limpar_texto_wiki(texto: str) -> str:
    # Remove seções finais sem conteúdo conceitual.
    corte = re.search(r"\n==+\s*(Ver também|Referências|Notas|Bibliografia|Ligações externas)\s*==+", texto)
    if corte:
        texto = texto[: corte.start()]
    texto = re.sub(r"\n==+\s*([^=\n]+?)\s*==+\n", r"\n\1.\n", texto)
    return re.sub(r"\n{3,}", "\n\n", texto).strip()


# ---------------------------------------------------------------------------
# Fontes de busca
# ---------------------------------------------------------------------------

def buscar_wikipedia(consulta: str, max_resultados: int, timeout: float) -> list[ResultadoBusca]:
    params = urllib.parse.urlencode({
        "action": "query", "list": "search", "srsearch": consulta,
        "srlimit": max(1, max_resultados), "format": "json", "utf8": 1,
    })
    dados = _http_json(f"{WIKIPEDIA_API}?{params}", timeout)
    ids = [str(r["pageid"]) for r in dados.get("query", {}).get("search", [])]
    if not ids:
        return []
    params = urllib.parse.urlencode({
        "action": "query", "prop": "extracts|info", "inprop": "url", "explaintext": 1,
        "exsectionformat": "wiki", "pageids": "|".join(ids), "format": "json", "utf8": 1,
    })
    paginas = _http_json(f"{WIKIPEDIA_API}?{params}", timeout).get("query", {}).get("pages", {})
    resultados = []
    for pid in ids:  # mantém a ordem de relevância da busca
        p = paginas.get(pid) or {}
        texto = _limpar_texto_wiki(p.get("extract") or "")
        if texto:
            resultados.append(ResultadoBusca(
                url=p.get("fullurl") or f"https://pt.wikipedia.org/?curid={pid}",
                title=p.get("title", ""), fonte="wikipedia", texto=texto))
    return resultados


def buscar_searxng(base_url: str, consulta: str, max_resultados: int, timeout: float) -> list[ResultadoBusca]:
    params = urllib.parse.urlencode({"q": consulta, "format": "json", "language": "pt-BR", "safesearch": 1})
    dados = _http_json(f"{base_url}/search?{params}", timeout)
    return [ResultadoBusca(url=r["url"], title=r.get("title", ""), fonte="searxng")
            for r in dados.get("results", [])[: max_resultados * 3] if r.get("url")]


def buscar_brave(api_key: str, consulta: str, max_resultados: int, timeout: float) -> list[ResultadoBusca]:
    params = urllib.parse.urlencode({"q": consulta, "count": min(20, max_resultados * 3),
                                     "search_lang": "pt-br", "country": "BR", "safesearch": "strict"})
    dados = _http_json(f"{BRAVE_API}?{params}", timeout, {"X-Subscription-Token": api_key})
    return [ResultadoBusca(url=r["url"], title=r.get("title", ""), fonte="brave")
            for r in dados.get("web", {}).get("results", []) if r.get("url")]


def _dominio_ignorado(url: str) -> bool:
    host = (urllib.parse.urlsplit(url).hostname or "").lower()
    return any(host == d or host.endswith("." + d) for d in DOMINIOS_IGNORADOS)


def baixar_pagina(url: str, consulta: str, fonte: str, timeout: float, max_caracteres: int) -> PaginaWeb:
    if urllib.parse.urlsplit(url).scheme not in ("http", "https"):
        return PaginaWeb(url, "", "", consulta, fonte, False, "esquema não suportado")
    if _dominio_ignorado(url):
        return PaginaWeb(url, "", "", consulta, fonte, False, "domínio ignorado")
    if not permitido_por_robots(url, timeout):
        return PaginaWeb(url, "", "", consulta, fonte, False, "bloqueado pelo robots.txt")
    try:
        dados, ctype = _http_get(url, timeout)
    except (OSError, ValueError) as exc:
        return PaginaWeb(url, "", "", consulta, fonte, False, str(exc))
    if "html" not in ctype.lower():
        return PaginaWeb(url, "", "", consulta, fonte, False, f"tipo não suportado: {ctype}")
    m = re.search(r"charset=([\w-]+)", ctype, re.I)
    try:
        html = dados.decode(m.group(1) if m else "utf-8", errors="replace")
    except LookupError:
        html = dados.decode("utf-8", errors="replace")
    titulo, texto = extrair_texto_html(html)
    return PaginaWeb(url, titulo, texto[:max_caracteres], consulta, fonte)


def buscar_paginas_web(
    consulta: str,
    max_paginas: int = 2,
    urls_ignoradas: set[str] | None = None,
) -> list[PaginaWeb]:
    """Busca ``consulta`` nas fontes configuradas e devolve até ``max_paginas``
    textos em português com conteúdo suficiente para curadoria."""
    cfg = carregar_config_web()
    timeout, max_car = cfg["timeout"], cfg["max_caracteres"]
    vistos = set(urls_ignoradas or ())
    paginas: list[PaginaWeb] = []

    fontes = []
    if cfg["searxng_url"]:
        fontes.append(("searxng", lambda: buscar_searxng(cfg["searxng_url"], consulta, max_paginas, timeout)))
    if cfg["brave_api_key"]:
        fontes.append(("brave", lambda: buscar_brave(cfg["brave_api_key"], consulta, max_paginas, timeout)))
    if cfg["wikipedia"]:
        fontes.append(("wikipedia", lambda: buscar_wikipedia(consulta, max_paginas + 1, timeout)))

    for nome, buscar in fontes:
        if len(paginas) >= max_paginas:
            break
        try:
            resultados = buscar()
        except (OSError, ValueError, KeyError) as exc:
            logging.warning("Busca %s falhou para '%s': %s", nome, consulta, exc)
            continue
        for r in resultados:
            if len(paginas) >= max_paginas:
                break
            if r.url in vistos:
                continue
            vistos.add(r.url)
            if r.texto:
                pag = PaginaWeb(r.url, r.title, r.texto[:max_car], consulta, r.fonte)
            else:
                pag = baixar_pagina(r.url, consulta, r.fonte, timeout, max_car)
                if not pag.title:
                    pag.title = r.title
            pag.num_palavras = len(pag.raw_text.split())
            if not pag.sucesso:
                logging.info("Página ignorada (%s): %s", pag.erro, r.url)
                continue
            if pag.num_palavras < MIN_PALAVRAS_TEXTO or not eh_texto_em_portugues(pag.raw_text, min_palavras=20):
                continue
            paginas.append(pag)
    return paginas


def salvar_pagina_raw(pagina: PaginaWeb, pasta_raw: Path) -> Path:
    pasta_raw.mkdir(parents=True, exist_ok=True)
    arq = pasta_raw / f"web_{pagina.page_id}.json"
    arq.write_text(json.dumps({
        "fonte": pagina.fonte,
        "url": pagina.url,
        "title": pagina.title,
        "query": pagina.query,
        "capturado_em": pagina.capturado_em,
        "num_palavras": pagina.num_palavras,
        "raw_text": pagina.raw_text,
    }, ensure_ascii=False, indent=2), encoding="utf-8")
    return arq


def urls_ja_capturadas(pasta_raw: Path) -> set[str]:
    urls: set[str] = set()
    for arq in pasta_raw.glob("web_*.json"):
        try:
            u = json.loads(arq.read_text(encoding="utf-8")).get("url")
        except (OSError, ValueError):
            continue
        if u:
            urls.add(u)
    return urls


if __name__ == "__main__":
    import argparse
    import sys

    sys.stdout.reconfigure(encoding="utf-8")
    ap = argparse.ArgumentParser(description="Testa a captura de textos da internet em português")
    ap.add_argument("consulta")
    ap.add_argument("--max", type=int, default=2)
    ap.add_argument("--salvar", action="store_true", help="Grava em dados/raw/web_<id>.json")
    a = ap.parse_args()
    for pg in buscar_paginas_web(a.consulta, a.max):
        print(f"[{pg.fonte}] {pg.title} - {pg.url} ({pg.num_palavras} palavras)")
        print("   " + pg.raw_text[:300].replace("\n", " ") + "...")
        if a.salvar:
            print("   ->", salvar_pagina_raw(pg, DIR_TREINO / "dados" / "raw"))

"""Build NeuroGraph GUI projects using the existing pinned dependency resolver."""
import importlib.util
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("install_suite", root / "installer/common/install_suite.py")
suite = importlib.util.module_from_spec(spec)
spec.loader.exec_module(suite)
manifest = suite.load_manifest()
profile = "neurograph-ci"
manifest["profiles"][profile] = ["openai_core", "openai_ml", "openai_input", "openai_output", "openai_graph"]
lazbuild = suite.find_lazbuild("")
if lazbuild is None:
    raise SystemExit("lazbuild not found")
report = {"installed_deps": [], "failed_deps": [], "compiled_packages": [], "failed_packages": [], "errors": []}
if not suite.resolve_dependencies(manifest, lazbuild, root / ".dependencies", False, profile, report):
    raise SystemExit(f"Dependency resolution failed: {report}")
if not suite.process_packages(manifest, lazbuild, profile, False, report):
    raise SystemExit(f"Package compilation failed: {report}")
for project in ["lazarus_pure/neurograph_native.lpi", "treino/lazarus/neurograph_studio.lpi",
                "play/lazarus/neurograph_player.lpi", "tests/lazarus/neurograph_tester.lpi"]:
    subprocess.run([str(lazbuild), str(root / "NeuroGraph" / project)], check=True)

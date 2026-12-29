"""Refresh the small, offline OpenAI-format capability table. Python 3.11+."""
import argparse
import io
import json
import pathlib
import re
import tarfile
import tomllib
import urllib.request

parser = argparse.ArgumentParser()
parser.add_argument("revision", nargs="?", default="f486d5ad0c3f9517624b90581d8a234dac31b086")
parser.add_argument("--archive", type=pathlib.Path)
args = parser.parse_args()
assert re.fullmatch("[a-f0-9]{40}", args.revision)
root = pathlib.Path(__file__).resolve().parents[1]
url = f"https://codeload.github.com/anomalyco/models.dev/tar.gz/{args.revision}"
blob = args.archive.read_bytes() if args.archive else urllib.request.urlopen(url, timeout=45).read()
data = {}
with tarfile.open(fileobj=io.BytesIO(blob)) as archive:
    prefix = f"models.dev-{args.revision}/"
    license_text = archive.extractfile(prefix + "LICENSE").read().decode()
    for file in archive:
        match = re.fullmatch(prefix + r"providers/(openai|deepseek|openrouter)/models/(.+)\.toml", file.name)
        if not match or not file.isfile():
            continue
        vendor, model = match.groups()
        spec = tomllib.loads(archive.extractfile(file).read().decode())
        if spec.get("schema") != 2:
            continue
        common = spec.get("capabilities", {})
        for api, info in spec.get("api", {}).items():
            if api not in ("chat-completions", "responses"):
                continue
            caps = common | info.get("capabilities", {})
            reasoning = caps.get("reasoning", {})
            known = {"none", "minimal", "low", "medium", "high", "xhigh", "max"}
            efforts = [x for x in reasoning.get("effort", []) if x in known] if reasoning.get("supported") else []
            priority = vendor == "openai" and "priority" in caps.get("service_tier", [])
            if efforts or priority:
                data[f"{vendor}/{api}/{model}"] = {"efforts": efforts, "priority": priority}
assert "openai/responses/gpt-6.1-terra" in data
out = root / "Mac" / "ModelCatalog.json"
rows = [f"  {json.dumps(k)}: {json.dumps(data[k])}" for k in sorted(data)]
out.write_text("{\n" + ",\n".join(rows) + "\n}\n")
(root / "Mac" / "ModelCatalog.LICENSE").write_text(
    f"Source: https://github.com/anomalyco/models.dev/tree/{args.revision}\n\n" + license_text.rstrip() + "\n"
)
print(f"{len(data)} model/endpoint pairs, {out.stat().st_size} bytes")

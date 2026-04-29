import json, re, sys

json_file = sys.argv[1]
asset_pattern = sys.argv[2]

with open(json_file, "r", errors="replace") as f:
    raw = f.read()

raw = re.sub(r"[\x00-\x08\x0b\x0c\x0e-\x1f]", "", raw)
data = json.loads(raw)

tag = data.get("tag_name", "")
for asset in data.get("assets", []):
    name = asset.get("name", "")
    url = asset.get("browser_download_url", "")
    if asset_pattern in name and "tar.gz" in name and "kleidiai" not in name and url:
        sys.stdout.write(url + "\n" + tag + "\n")
        sys.stdout.flush()
        sys.exit(0)

sys.stderr.write("No match\n")
sys.exit(1)

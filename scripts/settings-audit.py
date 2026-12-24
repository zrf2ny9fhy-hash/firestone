"""Generate the settings wiring report using --settings-check --integration-check --settings-audit output."""
import collections
import json
import pathlib
import re
import sys

src = pathlib.Path(__file__).resolve().parents[1] / "Sources/FirestoneUIPrototype"
catalog = json.loads((src / "Resources/SettingsCatalog/settings_catalog.json").read_text())
pages = {p["id"]: p["title"] for p in catalog["pages"]}
rows = collections.defaultdict(list)
for line in sys.stdin:
    if not line.startswith("ITEM\t"):
        continue
    _, page, key, kind, status, label = line.rstrip("\n").split("\t", 5)
    if page not in pages or status not in ("active", "stored"):
        raise ValueError("Unexpected catalog")
    rows[page].append((key, kind, status, label))

if set(rows) != set(pages):
    raise ValueError("Missing catalog pages")
handler = "\n".join((src / file).read_text() for file in ("SettingsWindow.swift", "SettingsCenterView.swift"))
buttons = []
pending = []
print("# 设置接入清单\n")
print("按内置设置页核对。接入数由客户端的功能登记表决定，包含共用同一偏好的多个入口。说明行单列。登记只能确认有对应实现，还需要结合场景测试验证实际效果。\n")
print("| 页面 | 接入 | 说明 | 仅保存 |")
print("| --- | ---: | ---: | ---: |")
for page, title in pages.items():
    counter = collections.Counter()
    for key, kind, status, label in rows[page]:
        counter["note" if kind == "note" else status] += 1
        if status == "stored":
            pending.append((title, key, label))
        if kind == "button":
            if '"' + key + '"' not in handler:
                raise ValueError("No action reference for " + key)
            buttons.append((title, key, label))
    print(f"| {title} （{page}） | {counter['active']} | {counter['note']} | {counter['stored']} |")
for title, entries in [("设置按钮", buttons), ("仅保存的选项", pending)]:
    print(f"\n## {title}（{len(entries)}）\n")
    print("| 页面 | 控件 | 标识 |")
    print("| --- | --- | --- |")
    for page, key, label in entries:
        print("| {} | {} | \x60{}\x60 |".format(page, label.replace("|", "／"), key))

print("\n## 控件源码扫描\n")
print("按文件统计控件声明，包含旧版页面和测试视图。动态生成的多个按钮可能共用一处声明。此表用于定位需继续核对的代码，不代表逐个点击通过。\n")
controls = ("Button", "Menu", "Picker", "Toggle", "Slider", "TextField")
print("| 源文件 | " + " | ".join(controls) + " |")
print("| --- |" + " ---: |" * len(controls))
for path in sorted(src.glob("*.swift")):
    code = re.sub(r"(?m)^\s*//.*$", "", path.read_text())
    counts = [len(re.findall(r"\b" + c + r"\s*[({]", code)) for c in controls]
    if sum(counts):
        print(f"| [{path.stem}](../Sources/FirestoneUIPrototype/{path.name}) | " + " | ".join(map(str, counts)) + " |")

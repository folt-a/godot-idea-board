"""Run with python3 tests/run_search_test.py [path/to/godot]."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
GODOT = sys.argv[1] if len(sys.argv) > 1 else "godot"


def run_editor(project, *args):
    result = subprocess.run(
        [GODOT, "--headless", "--path", str(project), *args],
        env=dict(os.environ, HOME=str(project.parent / "home")), timeout=60,
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
    )
    # Godot can return zero even when a tool script failed or the run timed out.
    failed = "SCRIPT ERROR:" in result.stdout or "GDScript backtrace" in result.stdout
    if result.returncode or failed or ("--editor" in args and "Board search passed" not in result.stdout):
        print(result.stdout)
        sys.exit(1)


with tempfile.TemporaryDirectory() as tmp:
    project = Path(tmp) / "project"
    shutil.copytree(ROOT / "addons" / "godot-idea-board", project / "addons" / "godot-idea-board",
                    ignore=shutil.ignore_patterns("*.import", "*.translation", "savedata"))
    for path, root in [("a", "RiverBank"), ("b", "Harbor")]:
        (project / (path + ".tscn")).write_text(f'[gd_scene format=3]\n[node name="{root}" type="Node2D"]\n')

    cards = [
        dict(node="File", path="res://a.tscn"),
        dict(node="File", path="res://b.tscn"),
        dict(node="TextDocument", header_text="Route", text_edit_text="渡船 #dock"),
        dict(node="Label", header_text="Map #dock"),
        dict(node="LineHandle", from_node_id=3, to_node_id=1, is_main_handle=True),
        dict(node="LineHandle", from_node_id=1, to_node_id=4, is_main_handle=True),
        dict(node="LineHandle", from_node_id=4, to_node_id=2, is_main_handle=True),
        dict(node="File", path="res://missing.tscn"),
    ]
    for i, card in enumerate(cards, 1):
        card.update(id=i, position_offset_x=i * 1000, position_offset_y=800)
    (project / "boards").mkdir()
    (project / "boards/test.json").write_text(json.dumps({"data": cards}))

    # Import SVGs before enabling the editor plugins.
    cfg = project / "project.godot"
    cfg.write_text('config_version=5\n[godot_idea_board]\ndirectory_path="res://boards/"\n')
    run_editor(project, "--import")
    check = project / "addons/check"
    check.mkdir()
    (check / "plugin.cfg").write_text('[plugin]\nname="Check"\ndescription=""\nauthor=""\nversion="1"\nscript="test.gd"\n')
    shutil.copy2(ROOT / "tests/test_search.gd", check / "test.gd")
    with cfg.open("a") as f:
        f.write('\n[editor_plugins]\nenabled=PackedStringArray("res://addons/godot-idea-board/plugin.cfg", "res://addons/check/plugin.cfg")\n')
    run_editor(project, "--editor", "--quit-after", "600")
    print("Board search passed")

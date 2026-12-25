#!/bin/bash

# Close Notepad++ before running this script so it does not overwrite these changes on exit.

set -euo pipefail # Exit on errors and undefined variables.

SETTINGS_PATH_DST="/mnt/c/Users/$USER/AppData/Roaming/Notepad++/config.xml"
SETTINGS_PATH_SRC=$(mktemp)
trap 'rm -f "$SETTINGS_PATH_SRC"' EXIT

update_settings_file() {
  if cmp --silent "$SETTINGS_PATH_SRC" "$SETTINGS_PATH_DST"; then
    echo "The \"$SETTINGS_PATH_DST\" file is already up to date."
    return
  fi

  diff --unified --color=auto "$SETTINGS_PATH_DST" "$SETTINGS_PATH_SRC" || true
  cp "$SETTINGS_PATH_SRC" "$SETTINGS_PATH_DST"
  echo "Successfully updated: $SETTINGS_PATH_DST"
}

# Apply the following settings in order:
# View --> Show Symbol --> Show Space and Tab
# View --> Word Wrap
# Settings --> Preferences --> Margins/Border/Edge --> Uncheck "Display Change History"
# Settings --> Preferences --> New Document --> Format (Line ending) --> Unix (LF)
sed --regexp-extended \
  --expression 's/whiteSpaceShow="hide"/whiteSpaceShow="show"/g' \
  --expression 's/ Wrap="no"/ Wrap="yes"/g' \
  --expression 's/isChangeHistoryEnabled="1"/isChangeHistoryEnabled="0"/g' \
  --expression 's/(<GUIConfig name="NewDocDefaultSettings" format=")[0-9](")/\12\2/g' \
  "$SETTINGS_PATH_DST" > "$SETTINGS_PATH_SRC"

update_settings_file

SETTINGS_PATH_DST="/mnt/c/Users/$USER/AppData/Roaming/Notepad++/langs.xml"

# Settings --> Style Configurator --> AutoIt --> User ext. --> ahk
# Settings --> Preferences --> Indentation --> AutoIt --> Indent size: 2, Replace by space
python3 - "$SETTINGS_PATH_DST" > "$SETTINGS_PATH_SRC" << 'PY'
import re
import sys
from pathlib import Path

contents = Path(sys.argv[1]).read_bytes()
match = re.search(rb'<Language name="autoit"[^>]*>', contents)
if match is None:
    sys.exit("Error: The AutoIt language is missing from langs.xml.")

tag = match.group(0)
tag = re.sub(rb'ext="[^"]*"', b'ext="au3 ahk"', tag)
tag = re.sub(rb' tabSettings="[^"]*"', b"", tag)
tag = tag.replace(b">", b' tabSettings="130">')
sys.stdout.buffer.write(contents[: match.start()] + tag + contents[match.end() :])
PY

update_settings_file

SETTINGS_PATH_DST="/mnt/c/Users/$USER/AppData/Roaming/Notepad++/shortcuts.xml"

# Settings --> Shortcut Mapper --> Macros --> Trim Trailing Space and Save --> Ctrl+S
# Settings --> Shortcut Mapper --> Main menu --> Save --> Alt+Shift+S
# Settings --> Shortcut Mapper --> Main menu --> Print... --> Clear
# Settings --> Shortcut Mapper --> Plugin commands --> Quick Open... (Explorer.dll) --> Ctrl+P
python3 - "$SETTINGS_PATH_DST" > "$SETTINGS_PATH_SRC" << 'PY'
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

original = Path(sys.argv[1]).read_bytes()
parser = ET.XMLParser(target=ET.TreeBuilder(insert_comments=True))
root = ET.fromstring(original, parser=parser)
changed = False


def find_or_create(parent, tag, attributes):
    global changed
    path = f"./{tag}" + "".join(f"[@{name}='{value}']" for name, value in attributes.items())
    element = parent.find(path)
    if element is None:
        element = ET.SubElement(parent, tag, attributes)
        changed = True
    return element


macro = root.find("./Macros/Macro[@name='Trim Trailing Space and Save']")
if macro is None:
    sys.exit("Error: The Trim Trailing Space and Save macro is missing from shortcuts.xml.")

internal_commands = find_or_create(root, "InternalCommands", {})
plugin_commands = find_or_create(root, "PluginCommands", {})
save = find_or_create(internal_commands, "Shortcut", {"id": "41006"})
print_ = find_or_create(internal_commands, "Shortcut", {"id": "41010"})
quick_open = find_or_create(
    plugin_commands, "PluginCommand", {"moduleName": "Explorer.dll", "internalID": "2"}
)

for element, attributes in (
    (macro, {"Ctrl": "yes", "Alt": "no", "Shift": "no", "Key": "83"}),
    (save, {"Ctrl": "no", "Alt": "yes", "Shift": "yes", "Key": "83"}),
    (print_, {"Ctrl": "no", "Alt": "no", "Shift": "no", "Key": "0"}),
    (quick_open, {"Ctrl": "yes", "Alt": "no", "Shift": "no", "Key": "80"}),
):
    for name, value in attributes.items():
        if element.get(name) != value:
            element.set(name, value)
            changed = True

if changed:
    sys.stdout.buffer.write(ET.tostring(root, encoding="utf-8", xml_declaration=True))
else:
    sys.stdout.buffer.write(original)
PY

update_settings_file

import subprocess

result = subprocess.run(["wmctrl", "-x", "-a", "org.gnome.Terminal.Gnome-terminal"])
if result.returncode != 0:
    subprocess.Popen(["gnome-terminal"])

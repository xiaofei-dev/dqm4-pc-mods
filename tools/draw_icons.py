"""Compatibility entry point for the SVG marker generator (Node and sharp)."""

import argparse
from pathlib import Path
import subprocess


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    directory = parser.parse_args().destination
    subprocess.run(["node", Path(__file__).with_suffix(".cjs"), directory], check=True)

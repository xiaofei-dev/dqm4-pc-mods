"""Paths to the shipped Lua modules and the offline game-engine fixtures."""
from pathlib import Path


TESTS = Path(__file__).resolve().parent
MODS = TESTS.parent / "mods"
SYNTH_SCRIPTS = MODS / "SynthesisAssist" / "Scripts"
PACE_SCRIPTS = MODS / "GamePace" / "Scripts"
MAP_SCRIPTS = MODS / "MinimapExplorer" / "Scripts"
FIXTURES = TESTS / "fixtures"

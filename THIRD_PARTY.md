# Third-party credits

- [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) supplies the runtime and LuaMadeSimple API. [DQM4 Mod Hub](https://github.com/OneCritNick/DQM4-ModHub) supplies in-game configuration and UI helpers. Install these dependencies separately.
- The Game Pace native scouting helper uses [MinHook 1.3.4](https://github.com/TsudaKageyu/minhook/tree/v1.3.4). Its license and the bundled disassembler notices are embedded in the DLL and included with the native sources.
- Synthesis Assist adapts the weighted blossom implementation from [Shahjalal Shohag's code library](https://github.com/ShahjalalShohag/code-library/tree/0884be6ab81fce26b8bba76d6013b3fcaadd92fd). The MIT notice is retained in `mods/SynthesisAssist/Scripts/weighted_pairs.lua`.
- Offline talent and monster names are joined across the nine language versions of the [GameWith talent catalog](https://gamewith.ai/dragon-quest-monsters-the-withered-world/en/talents). The generator matches talent unlock sequences and monster slugs by ID.
- Wanted-monster planning uses family, special and four-grandparent recipe facts from the [GameWith synthesis calculator](https://gamewith.ai/dragon-quest-monsters-the-withered-world/en/synthesis/calculator). The mod checks each proposed birth against the available offspring in the game.
- Some interface translations were drafted using [M2M100](https://huggingface.co/facebook/m2m100_418M). Gameplay names come from the game catalog. Models and translation tools are not shipped with the mods.
- See [Minimap Explorer](docs/minimap-explorer.md) for its map data sources.

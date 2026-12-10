# UE4SS regression cases

When investigating a controller, UI or travel issue, compare the failure sequence with the DragonSword controller replays and lifecycle notes. Reproduce the sequence with this game's own objects and input readers. The two games have different widget trees, native layouts and hooks. No DragonSword binaries or game data are needed to run these tests.

## Input ownership

Build 009 covers the next frame as well. A completed click can coincide with an old pressed state. Ignore that stale state during page replacement, drain old clicks before returning from Mod Hub and restore the cursor input mode. For navigation and numeric adjustments, the optional Windows reader can recover a missed release on the same hovered control. It samples the primary mouse button only inside the foreground game client. Moving off the control, switching apps, dragging a window or changing input devices cancels recovery. Confirmations and batch actions always require their normal input path.

Build 008 also tests the mouse behavior seen in the DragonSword menus. A complete press and release can fall between two Lua samples. The assistant checks a native DownAndUp latch before replacing a widget, clears it before dispatch, and rejects a release inherited from an earlier screen. The overlay keeps the original button size. Number controls alone repeat when held. [Widget tests](../tests/test_mouse_panel.py) exercise both the latch and the plain-button fallback.

| Replay | Failure in Synthesis Assist 006 | Expected in 007 |
| --- | --- | --- |
| Press a stick, overlap both clicks, release one, release the other. Interrupt one sample at a time. | A press that started on another page or passed through Mod Hub could open a preview. | Only a continuous gesture on the same empty parent page opens it. A fresh press works after returning to neutral. |
| Open Mod Hub during a batch. Give both Lua VMs the same B samples, in both update orders. | When the Hub handled release first, one press could close it and also stop the batch. | The batch continues. A separate B press still stops remaining pairs, allowing verification of any submitted birth. |
| Replace the parent widget while holding A on review, without replacing the world or synthesis root. | The root alone could identify both pages as the same session. | Release sends no action to the replacement widget. No backup or batch starts. |

The interruption sweep in [test_pad_entry.py](../tests/test_pad_entry.py) covers both lead sticks, five interruption positions, six faults and four sample intervals (8, 17, 37 and 109 ms). [test_hub_controller.py](../tests/test_hub_controller.py) covers both sides of native submission. [test_pad_input.py](../tests/test_pad_input.py) checks contact bounce, disconnected samples and the shortcut timeout. [test_room_view.py](../tests/test_room_view.py) checks the owner, world, root and page identities.

## Travel and teardown

- **Minimap Explorer 004.** In [map_pins.lua](../tests/fixtures/map_pins.lua), make an old layer throw during cleanup. Replace the canvas and redraw three times. Check for exactly one layer, no stale updates and no duplicate markers. Expire cached texture, class and rendering handles. A successful replacement loads once. A failed import uses the fallback until the next map.
- **Game Pace 004.** In [encounter_recovery.lua](../tests/fixtures/encounter_recovery.lua), expire one sequence player during travel. The other player must still restore its rate. Reject a pooled player that now owns another sequence and preserve rates changed externally. [pace_recovery.lua](../tests/fixtures/pace_recovery.lua) checks that an old retry delay cannot suppress the next map's first update.
- **Batch safety.** Use isolated fixture saves for interrupted writes and recovery. Check that an interrupted selection produces no backup and that a submitted pair gets verified before the next pair starts. Preserve player settings, history and the existing rollback baseline during upgrades.

## Evidence to retain

Record the build, input order, first failing sample or object replacement, expected state, observed side effects and the fresh action that proves recovery. Keep a failing case and a normal control together. Rerun the [Windows suite](building.md#regression-tests) from the shipped archives. Report skipped tests separately.

The fixtures simulate Lua errors and state transitions. Native access violations, physical controller routing, Steam Input, glyph rendering, scene fades and shutdown still need [in-game checks](release-audit.md#in-game-checks).

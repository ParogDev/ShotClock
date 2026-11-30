# ShotClock

A hunter Auto Shot bar for kiting on World of Warcraft: Forever.

The bar runs over one ranged swing. Its right end is always the moment the shot leaves, which is also the
moment you may move again.

| The bar | Words | Do |
|---|---|---|
| Grey, filling | MOVE | The weapon is reloading. Run. |
| Amber, just before the white marker | STOP | Stop now: your stop needs your latency to reach the server. |
| Purple, past the marker | STAND | The shot is winding up. Stand and face the target. |
| Red, held at the marker | STOP +0.4 | You are moving past the marker. The shot is 0.4 s late and counting. |
| Dim purple, full | ... | You stand and the shot does not come: out of range, not facing, no line of sight. |

The white marker is the last moment to stop. The thin amber line left of it is the same moment minus your
latency. While you keep moving past the marker the fill stays on it, because the shot is always one wind-up
away from the moment you stop; the number says how late the shot already is.

## The model

One swing is a cooldown, during which moving is free, then a wind-up of 0.5 s, during which you must stand.
The shot leaves at the end of the wind-up. Moving in the wind-up cancels it but never resets the cooldown.
After a late stop the game retries on a 0.5 s grid, so the shot leaves between 0.5 and 1.0 s after you stop.

The clock is the client's `PLAYER_SWING` event (ranged), which carries the current weapon speed with haste.
The retry grid comes from `UNIT_SPELLCAST_FAILED_QUIET` for Auto Shot. Nothing is read from the combat log.

The 0.5 s wind-up and the retry grid are Classic's numbers. The addon records every shot so they can be
checked against play:

```
/shotclock            what was measured: lateness standing still, stop-to-shot after a late stop, first shots
/shotclock windup 0.4 set the wind-up (windup reset: back to 0.5)
/shotclock pos 233 17 move the bar (offsets of its centre from the screen centre)
/shotclock size 166 8 width and height
/shotclock lead       latency line on or off
/shotclock text       words under the bar on or off
/shotclock reset      clear the samples
```

Hunters only. On another class the addon does nothing.

## Development

`luacheck .`, `busted`, `stylua --check .`. The model is `Logic.lua`, plain functions tested in
`tests/logic_spec.lua`.

MIT licence.

# ShotClock

A hunter Auto Shot bar for kiting on World of Warcraft: Forever.

The bar runs over one ranged swing. Its right end is always the moment the shot leaves, which is also the
moment you may move again.

| The bar | Do |
|---|---|
| Grey, filling | The weapon is reloading. Run. |
| Amber, from the white marker to the thin line | Stop now. Past the thin line the shot is refused. |
| Purple, past the thin line | The shot is winding up. Stand and face the target. |
| Purple, held at the thin line | The shot was refused and is tried again. Keep standing. |
| Amber held at the thin line, the end beating red | You are still moving and the shot is getting later. Each beat is half a second. |
| Dim purple, full | You stand and the shot does not come: out of range, not facing, no line of sight. |

The bar is thin, slightly see-through and has no words; nothing reaches outside it. The white marker is the
moment to stop. The thin line right of it is where the weapon is ready: the server must already see you
standing there, so the marker is earlier by your latency plus a margin (0.10 s). While you keep moving past
the thin line the fill stays on it, because the shot is always one wind-up away from the moment you stop,
and the end of the bar beats red for as long as time is being added. The beating ends when you stop. The
bar does not show how much was added or that the shot was pushed back.

## The model

One swing is a cooldown, during which moving is free, then a wind-up of 0.5 s, during which you must stand.
The shot leaves at the end of the wind-up. Moving in the wind-up cancels it but never resets the cooldown.
A refused shot is tried again 0.5 s later, so it leaves 1.0 s after the refusal: a stop that is a little
late costs a flat 0.5 s.

The clock is the client's `PLAYER_SWING` event (ranged), which carries the current weapon speed with haste.
Refusals come from `UNIT_SPELLCAST_FAILED_QUIET` for Auto Shot. Nothing is read from the combat log.

The wind-up and the retry were measured on Forever 1.60.1. The margin is a working guess. The addon records
every shot so it can be pinned:

```
/shotclock            what was measured: lateness standing still, refused and on-time stops, first shots
/shotclock margin 0.1 how much earlier than your latency the white marker sits (margin reset: back to 0.10)
/shotclock windup 0.4 set the wind-up (windup reset: back to 0.5)
/shotclock pos 233 17 move the bar (offsets of its centre from the screen centre)
/shotclock size 166 5 width and height
/shotclock alpha 0.7  how see-through the bar is (0.2 to 1)
/shotclock lead       the lead (latency + margin) on or off
/shotclock reset      clear the samples
```

Hunters only. On another class the addon does nothing.

## Development

`luacheck .`, `busted`, `stylua --check .`. The model is `Logic.lua`, plain functions tested in
`tests/logic_spec.lua`.

MIT licence.

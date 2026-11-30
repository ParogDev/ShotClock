# Changelog

## 0.1.2

- A quieter bar: 5 px high instead of 8, 70% opaque (`/shotclock alpha <0.2 to 1>`), and the markers no
  longer reach outside it. A bar still at the old default height is thinned once; a height you chose is kept.
- No words under the bar. `/shotclock text` is gone.
- While you move with the weapon ready, the end of the bar beats red, once per half second added. It ends
  when you stop. The bar no longer shows how late the shot is (`STOP +0.4`, `STAND +0.5`).

## 0.1.1

- The white marker is now the moment to stop: the cooldown's end minus your latency and a margin (0.10 s,
  `/shotclock margin <s>`). Stops that were only a latency early were still refused, each costing 0.5 s. The
  thin line shows where the cooldown really ends, and the amber STOP zone runs between the two.
- A shot refused while you already stand moves the bar's end: the shot leaves one retry and one wind-up
  (1.0 s) after the refusal. Before, the bar ended 0.5 s early in that case.
- The first shot after Auto Shot goes on is predicted one lead later (measured 0.64 to 0.70 s standing).
- Each sample records how early the stop was (`stopLead`), and `/shotclock` reports the earliest stop that
  was refused and the latest that was on time, so the margin can be pinned.
- A refusal from before Auto Shot went on no longer shows in the first shot's sample.
- A saved wind-up of 0.65 s (the stopgap for 0.1.0) is set back to 0.5 s once, on the first load.

## 0.1.0

- The Auto Shot bar: cooldown, wind-up marker, latency line, and an end that slides while you move past the marker.
- Records each shot (standing still, stopped in time, stopped late, first shot) and reports it with `/shotclock`.

# Station specs

The ratings the bridge knows for each Pecron model, from
[`station-specs.json`](../station-specs.json) and `BATTERY_CAPACITY_WH` in
`vendor/pecron_monitor/constants.py`. No station reports any of them: they
come from the spec sheets, so they say what a model is rated for, not what one
station measures.

The panel uses capacity, nominal voltage and rated output: for energy stored,
time left, the pack's measured capacity in Ah and the load %. Peak output and
the input limits go out in the status, for reference.

Read from the product pages on 2026-12-10:

- **120 V:** [pecron.com](https://www.pecron.com), the North American store.
- **230 V:** [eu.pecron.com](https://eu.pecron.com), the European store
  (de.pecron.com is the same store).

Which column a station gets is set by GRID in the panel's settings, which
starts from the account region. See [Grid](telemetry-fields.md#grid).

## Table

Values are in watts, except capacity (Wh) and nominal voltage (V).

| Model | Capacity | Nominal | Rated output | Peak output | AC in, 120 V | AC in, 230 V | PV in |
|---|---|---|---|---|---|---|---|
| E300LFP | 288 ᵛ | 19.2 | 600 | — | 300 | — | 100 |
| E500LFP | 576 ᵛ | 19.2 | 600 | — | 500 | 500 | 100 |
| E600LFP | 614 ᵛ | — | 1200 | — | — | 400 | 400 |
| E1000LFP | 1024 ᵛ | 51.2 | 1800 | 3000 | 1000 | 1000 | 600 |
| E1500LFP | 1536 ᵛ | 51.2 ᵃ | 2200 | 4400 | 1400 | 700 | 1000 |
| E2000LFP | 1920 ᵛ | — | — | — | — | — | — |
| E2400LFP | 2048 ᵛ | 51.2 | 2400 | 4000 | 1800 | — | 700 ᶜ |
| E3600LFP, E3600 | 3072 ᵛ | 51.2 ᵃ | 3600 | 7000 ᵇ | 3200 | 1800 | 2400 ᵇ |
| E3800LFP | 3840 ᵛ | 51.2 | 4200 | — | 3200 | 3200 | 3000 |
| F1000LFP | 960 ᵈ | — | 1500 | 3000 | 1000 | 1000 | 600 |
| F2000LFP | 1920 ᵈ | — | 2400 | 3000 | 1800 | — | 1200 |
| F3000LFP | 3072 ᵛ | 51.2 | 3600 | 4500 | 1800 | 2200 | 1600 |
| F5000LFP | 5120 ᵛ | 51.2 ᵃ | 7200 ᵉ | — | 3600 | — | 6400 ᵉ |

Unmarked figures are as the product page gives them. — means neither page gives one, and the
bridge reports nothing.

- ᵛ From the vendored `BATTERY_CAPACITY_WH`, which matches the product pages
  wherever both give a figure.
- ᵃ **Inferred, not from the site.** The page gives no pack voltage. 51.2 V is
  assumed because the station takes Pecron's 48 V expansion batteries
  (EP3000-48V, EP3800-48V, FP5000-48V), and it divides the capacity evenly:
  1536 Wh / 51.2 V = 30 Ah, 3072 / 51.2 = 60 Ah, 5120 / 51.2 = 100 Ah.
- ᵇ From the 120 V page only, and taken to be the same on the 230 V version.
  The 230 V page gives no surge, and puts its solar input only as "8 × 300 W
  panels".
- ᶜ The main solar port, GX16, at 700 W. The small DC5521 input adds 100 W,
  which is the 800 W the 230 V page gives for both together.
- ᵈ Overrides the vendored table. F1000LFP is 960 Wh on both stores, where the
  vendored table has 1004. The vendored table has no F2000LFP.
- ᵉ 7200 W is both phases at 240 V together; each 120 V phase gives 3600 W.
  The solar ports take 6400 W only with an extra battery, 5800 W on their own.

## How the figures were picked

- **Same on both grids.** Rated output, peak output, PV input and nominal
  voltage belong to the inverter and the pack, so a figure from one store is
  used for both versions. Where the two stores agree, as for F1000LFP,
  F3000LFP, E1000LFP and E3800LFP, that holds. Only E2400LFP's PV input
  appeared to differ, and that was the two inputs counted together, see ᶜ.
  The AC input is the one figure kept apart for each grid.
- **AC input** is the most the inlet takes. On the 120 V models with a 30 A
  cable, such as the E3600LFP, E3800LFP and F5000LFP, that is with the 30 A
  cable; the 15 A cable that comes in the box gives 1800 W.
- **Models on one store only.** E600LFP is on the 230 V store only, and
  E300LFP, F2000LFP and F5000LFP on the 120 V one only. On the other grid
  their AC input is left empty. E500LFP is on both, at 500 W. For F5000LFP rated output and PV input are left
  empty too, since a 230 V version may be built differently.
- **E1500LFP at 230 V** is 700 W on the European page ("Mains (700W)"), half
  the 1400 W of the 120 V page. That is as the page says, not checked on a
  station.
- **E3600LFP at 230 V** is 1800 W on the European spec line ("AC Input: AC
  220–240V, 1800W Max"), though its description also mentions 3200 W
  charging. The spec line is used.
- **Not on either store:** E2000LFP, so only its vendored capacity is
  known.

Only the F3000LFP, 230 V, has been checked against a real station.

## Adding a model

Add it under `models` in `station-specs.json`, keyed by the station's name
with the spaces taken out and in capitals, as the Pecron app shows it:
`E3600LFP`. Fields the same on both versions go at the top, the AC input under
`"120"` and `"230"`. Leave out a field the spec sheet does not give, and say in
`notes` where a figure came from if it is not plainly on the page. A station
that names itself differently goes under `aliases`. Then update the table here.

# MQlPanel plugin for MT5TickDesk

TradingView-style risk/reward panel by ChartMasters, built on the
MT5TickDesk Plugin SDK v2.1 (QuickJS sandbox, permissioned `ctx` API).

- Draws a long/short RR box on the MT5 chart (profit/loss zones,
  TP / 50% / Risk free / entry / SL lines, draggable).
- Opens simulated trades through `trader@1` (paper-trader, demo-only).
- Optional `journal@1` link; session state via `session.collect` filter.
- Provides `panel@1` for other plugins and future add-ons (ATLAS guard).

## Install

Copy this folder into `<AppData>/CleanReplay/plugins/mqlpanel/` and click
**Reload** in Settings → Plugins, or install the packaged `.mtdplug`.

## Known SDK gaps

See `docs/SDK-GAPS.md` in the MQlPanel repo: partial close, modify
SL/TP, and a before-trade intercept hook are not in the current
`trader@1` / SDK surface yet.

MIT licensed. Not a signal and not a profit promise.

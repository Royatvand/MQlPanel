/**
 * mqlpanel (panel@1) — ChartMasters risk/reward panel for MT5TickDesk.
 *
 * Consumes trader@1 (paper-trader) for simulated execution and journal@1
 * (quick-journal) when present. Draws a TradingView-style long/short
 * risk/reward box on the MT5 chart through the permissioned chart API.
 * No file or network access: everything goes through ctx.
 *
 * Known SDK gaps (see docs/SDK-GAPS.md in the MQlPanel repo):
 *  - trader@1 has no partial-close or modify-SL/TP API yet, so the
 *    "close 50%" and "risk free" actions cannot be wired for real.
 *  - There is no documented before-trade intercept hook yet, so the
 *    ATLAS prop-rule guard cannot veto/mutate an order pre-execution.
 */

/** @type {import('../../mt5tickdesk-sdk').PluginApply} */
export default function apply(ctx) {
  const NS = "mqlpanel";

  // --- state (persisted in own storage + session collect/restore)
  let side = ctx.storage.get("side") || "buy"; // "buy" | "sell"
  let lots = Number(ctx.storage.get("lots") || 0.08);
  let riskDistance = Number(ctx.storage.get("riskDistance") || 3.0); // price units
  let rewardRatio = Number(ctx.storage.get("rewardRatio") || 2.0);
  let box = ctx.storage.get("box") || null; // {side, entry, tp, sl, lots, timeSec}

  const persist = () => {
    ctx.storage.set("side", side);
    ctx.storage.set("lots", lots);
    ctx.storage.set("riskDistance", riskDistance);
    ctx.storage.set("rewardRatio", rewardRatio);
    ctx.storage.set("box", box);
  };

  const chartSec = () => {
    const st = ctx.replay.state() || {};
    if (st.chart_ms && st.chart_ms > 0) return Math.floor(st.chart_ms / 1000);
    return st.utc_sec || 0;
  };

  const fmt = (n, digits) => {
    const d = typeof digits === "number" ? digits : 2;
    return Number(n || 0).toFixed(d);
  };

  // --- drawing the RR box on the MT5 chart
  const drawBox = () => {
    if (!box) return;
    const t0 = box.timeSec;
    const t1 = t0 + 3600; // one hour wide, like the reference box
    const up = box.side === "buy";
    const profitTop = up ? box.tp : box.entry;
    const profitBottom = up ? box.entry : box.tp;
    const lossTop = up ? box.entry : box.sl;
    const lossBottom = up ? box.sl : box.entry;
    const half = box.entry + (box.tp - box.entry) / 2;
    const rf = box.entry + (box.tp - box.entry) / 4;

    const rect = (id, price, price2, color) =>
      ctx.chart.setObject(NS, {
        id, type: "rect", time_chart_sec: t0, price,
        time2_chart_sec: t1, price2, color, back: true, selectable: false
      });
    const hline = (id, price, color, style, text) =>
      ctx.chart.setObject(NS, {
        id, type: "hline", time_chart_sec: t0, price,
        color, style: style || "solid", width: 1, selectable: true, text
      });

    rect("rr-profit", profitTop, profitBottom, "#B2DFDB");
    rect("rr-loss", lossTop, lossBottom, "#FFCDD2");
    hline("rr-tp", box.tp, "#089981", "dash", `TP ${fmt(box.tp)}`);
    hline("rr-half", half, "#FFC107", "dash", "50%");
    hline("rr-rf", rf, "#9C27B0", "dash", "Risk free");
    hline("rr-entry", box.entry, "#2962FF", "solid",
      `${fmt(box.lots)} ${box.side.toUpperCase()} @ ${fmt(box.entry)}`);
    hline("rr-sl", box.sl, "#F23645", "dash", `SL ${fmt(box.sl)}`);
  };

  const clearBox = () => {
    box = null;
    try { ctx.chart.clearNamespace(NS); } catch (_) {}
    persist();
    render();
  };

  const makeBox = () => {
    const st = ctx.replay.state() || {};
    const bid = Number(st.bid) || 0;
    const ask = Number(st.ask) >= bid ? Number(st.ask) : bid;
    if (bid <= 0) {
      ctx.notice("MQlPanel: start replay first to get live Bid/Ask quotes.");
      return null;
    }
    const entry = side === "buy" ? ask : bid;
    const dir = side === "buy" ? 1 : -1;
    box = {
      side,
      entry,
      tp: entry + dir * riskDistance * rewardRatio,
      sl: entry - dir * riskDistance,
      lots,
      timeSec: chartSec()
    };
    persist();
    drawBox();
    render();
    return box;
  };

  // --- execution through trader@1 (simulated, demo-only by design)
  const openTrade = () => {
    if (!box) makeBox();
    if (!box) return null;
    const trader = ctx.inject("trader@1?");
    if (!trader || typeof trader.openOrder !== "function") {
      ctx.notice("MQlPanel: paper-trader (trader@1) is not active; box drawn only.");
      return null;
    }
    const pos = trader.openOrder(box.side, { lots: box.lots, sl: box.sl, tp: box.tp });
    if (pos) {
      ctx.emit("panel.tradeOpened", { ticket: pos.ticket, side: box.side, entry: box.entry, sl: box.sl, tp: box.tp, lots: box.lots });
      ctx.notice(`MQlPanel: ${box.side.toUpperCase()} #${pos.ticket} opened from RR box.`);
    }
    render();
    return pos;
  };

  // --- declarative UI (bar.right + status pill + settings)
  const render = () => {
    const st = ctx.replay.state() || {};
    const bid = Number(st.bid) || 0;
    let pill = "RR —";
    if (box && bid > 0) {
      const dir = box.side === "buy" ? 1 : -1;
      const r = ((bid - box.entry) * dir) / Math.max(0.0000001, Math.abs(box.entry - box.sl));
      pill = `RR ${r >= 0 ? "+" : ""}${r.toFixed(2)}R`;
    }
    ctx.ui.render("panel-pill", {
      kind: "badge", id: "panel-pill-badge", text: pill,
      tone: pill.includes("-") ? "negative" : "positive"
    });

    ctx.ui.render("panel-bar", {
      kind: "stack", direction: "row", gap: 4,
      children: [
        {
          kind: "segmented", id: "panel-side", value: side, action: "set-side",
          options: [
            { value: "buy", label: "Long" },
            { value: "sell", label: "Short" }
          ]
        },
        { kind: "input", id: "panel-lots", label: "Lot", value: String(lots), inputType: "number", action: "set-lots" },
        { kind: "button", id: "panel-draw", label: "Draw Box", variant: "secondary", action: "draw-box" },
        { kind: "button", id: "panel-open", label: "Open Trade", variant: "primary", action: "open-trade" },
        { kind: "button", id: "panel-clear", label: "Clear", variant: "ghost", action: "clear-box" }
      ]
    });

    ctx.ui.render("panel-settings", {
      kind: "stack", direction: "column", gap: 6,
      children: [
        { kind: "text", text: "MQlPanel — ChartMasters risk/reward panel", muted: false },
        { kind: "input", id: "panel-risk", label: "Risk distance (price units)", value: String(riskDistance), inputType: "number", action: "set-risk" },
        { kind: "input", id: "panel-ratio", label: "Reward ratio (R)", value: String(rewardRatio), inputType: "number", action: "set-ratio" },
        {
          kind: "text", muted: true,
          text: box
            ? `Box: ${box.side.toUpperCase()} entry ${fmt(box.entry)} TP ${fmt(box.tp)} SL ${fmt(box.sl)} lot ${fmt(box.lots)}`
            : "No box yet. Start replay, then Draw Box."
        },
        {
          kind: "text", muted: true,
          text: "Execution goes through trader@1 (simulated, demo-only). Journal link is optional."
        }
      ]
    });
  };

  const onAction = (msg) => {
    if (!msg || typeof msg !== "object") return;
    const action = msg.action || msg.type;
    const value = msg.value;
    if (action === "set-side" && (value === "buy" || value === "sell")) { side = value; persist(); makeBox(); }
    else if (action === "set-lots") { lots = Math.max(0.01, Number(value) || lots); persist(); render(); }
    else if (action === "set-risk") { riskDistance = Math.max(0.01, Number(value) || riskDistance); persist(); if (box) makeBox(); else render(); }
    else if (action === "set-ratio") { rewardRatio = Math.max(0.1, Number(value) || rewardRatio); persist(); if (box) makeBox(); else render(); }
    else if (action === "draw-box") makeBox();
    else if (action === "open-trade") openTrade();
    else if (action === "clear-box") clearBox();
  };

  ctx.ui.onMessage("panel-bar", onAction);
  ctx.ui.onMessage("panel-settings", onAction);

  ctx.command("mqlpanel.drawBox", () => makeBox());
  ctx.command("mqlpanel.openTrade", () => openTrade());
  ctx.command("mqlpanel.clearBox", () => clearBox());

  // Dragging entry/TP/SL lines on the chart updates the box.
  ctx.on("chart.objectDragged", (evt) => {
    if (!box || !evt || !evt.object_name) return;
    const px = Number(evt.price);
    if (!Number.isFinite(px) || px <= 0) return;
    if (/_rr-entry$/.test(evt.object_name)) box.entry = px;
    else if (/_rr-tp$/.test(evt.object_name)) box.tp = px;
    else if (/_rr-sl$/.test(evt.object_name)) box.sl = px;
    else return;
    persist();
    drawBox();
    render();
  });

  ctx.on("tick.batch", () => render());
  ctx.on("replay.state", () => render());

  // Session persistence through the waterfall filter.
  ctx.filter("session.collect", (snap) => {
    if (!snap || typeof snap !== "object") return snap;
    snap.plugins = snap.plugins || {};
    snap.plugins[ctx.pluginId] = { side, lots, riskDistance, rewardRatio, box };
    return snap;
  });

  ctx.on("session.restore", (plugins) => {
    const saved = plugins && plugins[ctx.pluginId];
    if (!saved) return;
    side = saved.side || side;
    lots = Number(saved.lots) || lots;
    riskDistance = Number(saved.riskDistance) || riskDistance;
    rewardRatio = Number(saved.rewardRatio) || rewardRatio;
    box = saved.box || null;
    persist();
    if (box) drawBox();
    render();
  });

  // Service for other plugins / add-ons (e.g. a future ATLAS guard).
  ctx.provide("panel@1", {
    getBox: () => (box ? { ...box } : null),
    setBox: (next) => {
      if (!next || typeof next !== "object") return null;
      side = next.side === "sell" ? "sell" : "buy";
      if (next.lots) lots = Math.max(0.01, Number(next.lots));
      if (next.riskDistance) riskDistance = Math.max(0.01, Number(next.riskDistance));
      if (next.rewardRatio) rewardRatio = Math.max(0.1, Number(next.rewardRatio));
      return makeBox();
    },
    openTrade,
    clearBox
  });

  ctx.effect(() => {
    return () => {
      persist();
      try { ctx.chart.clearNamespace(NS); } catch (_) {}
    };
  });

  if (box) drawBox();
  render();
}

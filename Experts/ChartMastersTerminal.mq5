//+------------------------------------------------------------------+
//| ChartMastersTerminal.mq5                                         |
//| TradingView-style terminal interface inside MetaTrader 5         |
//| ChartMasters | MQlPanel                                          |
//+------------------------------------------------------------------+
#property copyright "ChartMasters"
#property link      "https://www.chartmasters.top"
#property version   "0.10"
#property description "رابط ترمینال شبیه تریدینگ‌ویو داخل متاتریدر ۵: چارت کانوسی، تولبار، باکس ریسک/ریوارد، پنل اخبار و ریپلی"
#property strict

#include <Canvas\Canvas.mqh>

//--- ورودی‌ها
input int    InpBarsVisible   = 140;      // تعداد کندل قابل مشاهده
input double InpLot           = 0.08;     // حجم پیش‌فرض باکس ریسک/ریوارد
input bool   InpShowNews      = false;    // نمایش پنل اخبار هنگام شروع
input bool   InpShowRRBox     = true;     // نمایش باکس ریسک/ریوارد
input color  InpUpColor       = C'8,153,129';
input color  InpDownColor     = C'19,23,34';

//--- رنگ‌های تم (از روی مرجع تصویری)
#define CLR_BG        C'236,236,236'
#define CLR_PANEL     C'255,255,255'
#define CLR_BORDER    C'224,227,235'
#define CLR_TEXT      C'19,23,34'
#define CLR_MUTED     C'120,123,134'
#define CLR_BLUE      C'41,98,255'
#define CLR_TEAL      C'8,153,129'
#define CLR_RED       C'242,54,69'
#define CLR_YELLOW    C'255,193,7'
#define CLR_PURPLE    C'156,39,176'
#define CLR_SESSION   C'190,190,190'
#define CLR_RR_UP     C'178,223,219'
#define CLR_RR_DOWN   C'255,205,210'

//--- ابعاد چیدمان
#define TOP_H    38
#define LEFT_W   46
#define RIGHT_W  66
#define BOTTOM_H 24

CCanvas canvas;
int     g_w = 0, g_h = 0;
int     g_bars_visible = 140;
int     g_offset = 0;              // جابه‌جایی به گذشته (پن/ریپلی)
bool    g_replay = false;
bool    g_playing = false;
int     g_speed = 10;
bool    g_show_news = false;
bool    g_show_rr = true;

//--- باکس ریسک/ریوارد (قیمت‌ها؛ 0 یعنی هنوز ساخته نشده)
double  g_rr_entry = 0, g_rr_tp = 0, g_rr_sl = 0;
int     g_drag = 0;                // 1=entry 2=tp 3=sl 4=pan
int     g_drag_x = 0, g_drag_offset = 0;

//--- تایم‌فریم‌های نوار بالا
string  g_tf_label[]  = {"1m","3m","5m","15m","30m","1h","4h","D","W","M"};
ENUM_TIMEFRAMES g_tf[] = {PERIOD_M1,PERIOD_M3,PERIOD_M5,PERIOD_M15,PERIOD_M30,
                          PERIOD_H1,PERIOD_H4,PERIOD_D1,PERIOD_W1,PERIOD_MN1};
int     g_tf_x[10], g_tf_w[10];

//+------------------------------------------------------------------+
//| ابزارهای کمکی                                                    |
//+------------------------------------------------------------------+
uint A(color c, uchar alpha = 255) { return ColorToARGB(c, alpha); }

string PriceStr(double p)
{
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   if(digits > 2 && p > 100) digits = 2;
   return DoubleToString(p, digits);
}

double TickValuePerLot()
{
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(ts <= 0) return 0;
   return tv / ts;   // سود هر لات به ازای یک واحد قیمت
}

//+------------------------------------------------------------------+
//| راه‌اندازی                                                       |
//+------------------------------------------------------------------+
int OnInit()
{
   g_bars_visible = MathMax(30, InpBarsVisible);
   g_show_news = InpShowNews;
   g_show_rr = InpShowRRBox;

   ChartSetInteger(0, CHART_SHOW, false);            // مخفی کردن چارت بومی
   ChartSetInteger(0, CHART_EVENT_MOUSE_MOVE, true);
   ChartSetInteger(0, CHART_EVENT_OBJECT_CREATE, false);
   ChartSetInteger(0, CHART_EVENT_OBJECT_DELETE, false);

   if(!CreateCanvas()) return INIT_FAILED;
   EventSetMillisecondTimer(200);
   Draw();
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   canvas.Destroy();
   ChartSetInteger(0, CHART_SHOW, true);
   ChartRedraw();
}

bool CreateCanvas()
{
   g_w = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   g_h = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
   if(g_w < 300 || g_h < 200) { g_w = 1280; g_h = 720; }
   canvas.Destroy();
   return canvas.CreateBitmapLabel(0, 0, 0, 0, g_w, g_h, COLOR_FORMAT_ARGB_NORMALIZE);
}

void OnTimer()
{
   if(g_replay && g_playing && g_offset > 0)
   {
      g_offset = MathMax(0, g_offset - MathMax(1, g_speed / 5));
      if(g_offset == 0) g_playing = false;
   }
   Draw();
}

void OnTick() { if(!g_replay) Draw(); }

//+------------------------------------------------------------------+
//| رسم اصلی                                                         |
//+------------------------------------------------------------------+
void Draw()
{
   int w = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   int h = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
   if(w > 0 && h > 0 && (w != g_w || h != g_h)) CreateCanvas();

   canvas.Erase(A(CLR_BG));

   //--- داده کندل‌ها
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   int need = g_bars_visible + g_offset + 5;
   int copied = CopyRates(_Symbol, _Period, 0, need, rates);
   if(copied < 10)
   {
      canvas.FontSet("Tahoma", 12);
      canvas.TextOut(LEFT_W + 20, TOP_H + 20, "Waiting for data...", A(CLR_MUTED));
      canvas.Update();
      return;
   }

   int chart_x = LEFT_W, chart_y = TOP_H;
   int chart_w = g_w - LEFT_W - RIGHT_W;
   int chart_h = g_h - TOP_H - BOTTOM_H;

   //--- محدوده قیمت از کندل‌های قابل مشاهده
   double pmax = -DBL_MAX, pmin = DBL_MAX;
   int first = g_offset, last = MathMin(copied - 1, g_offset + g_bars_visible - 1);
   for(int i = first; i <= last; i++)
   {
      pmax = MathMax(pmax, rates[i].high);
      pmin = MathMin(pmin, rates[i].low);
   }
   double pad = (pmax - pmin) * 0.08;
   pmax += pad; pmin -= pad;
   double bar_w = (double)chart_w / g_bars_visible;

   DrawSessions(rates, first, last, chart_x, chart_y, chart_w, chart_h, bar_w);
   DrawGrid(chart_x, chart_y, chart_w, chart_h, pmin, pmax);
   if(g_show_rr) DrawRRBox(chart_x, chart_y, chart_w, chart_h, pmin, pmax, rates, first);
   DrawCandles(rates, first, last, chart_x, chart_y, chart_h, bar_w, pmin, pmax);
   DrawStructureLabels(rates, first, last, chart_x, chart_y, chart_h, bar_w, pmin, pmax);
   DrawPriceScale(chart_x + chart_w, chart_y, chart_h, pmin, pmax, rates[first].close);
   DrawTimeScale(rates, first, last, chart_x, chart_y + chart_h, bar_w);
   DrawTopBar(rates[first]);
   DrawLeftToolbar();
   if(g_show_news) DrawNewsPanel();

   canvas.Update();
}

int PriceToY(double price, int chart_y, int chart_h, double pmin, double pmax)
{
   if(pmax <= pmin) return chart_y;
   return chart_y + (int)((pmax - price) / (pmax - pmin) * chart_h);
}

int BarToX(int index_from_right, int chart_x, int chart_w, double bar_w)
{
   // index_from_right: 0 = آخرین کندل قابل مشاهده
   return chart_x + chart_w - (int)((index_from_right + 0.5) * bar_w);
}

void DrawGrid(int x, int y, int w, int h, double pmin, double pmax)
{
   canvas.FontSet("Tahoma", 9);
   for(int i = 0; i <= 8; i++)
   {
      int gy = y + h * i / 8;
      canvas.Line(x, gy, x + w, gy, A(C'220,220,220'));
   }
}

void DrawSessions(MqlRates &rates[], int first, int last,
                  int chart_x, int chart_y, int chart_w, int chart_h, double bar_w)
{
   // باکس خاکستری سشن‌ها بر اساس ساعت سرور: آسیا / لندن / نیویورک
   for(int i = first; i <= last; i++)
   {
      MqlDateTime dt;
      TimeToStruct(rates[i].time, dt);
      bool in_session = (dt.hour >= 8 && dt.hour < 17) || (dt.hour >= 13 && dt.hour < 22);
      if(!in_session) continue;
      int x = BarToX(i - first, chart_x, chart_w, bar_w);
      canvas.FillRectangle(x - (int)(bar_w / 2), chart_y, x + (int)(bar_w / 2), chart_y + chart_h,
                           A(CLR_SESSION, 45));
   }
}

void DrawCandles(MqlRates &rates[], int first, int last,
                 int chart_x, int chart_y, int chart_h, double bar_w,
                 double pmin, double pmax)
{
   int chart_w = g_w - LEFT_W - RIGHT_W;
   int body_w = MathMax(1, (int)(bar_w * 0.65));
   for(int i = first; i <= last; i++)
   {
      int x = BarToX(i - first, chart_x, chart_w, bar_w);
      int y_open  = PriceToY(rates[i].open,  chart_y, chart_h, pmin, pmax);
      int y_close = PriceToY(rates[i].close, chart_y, chart_h, pmin, pmax);
      int y_high  = PriceToY(rates[i].high,  chart_y, chart_h, pmin, pmax);
      int y_low   = PriceToY(rates[i].low,   chart_y, chart_h, pmin, pmax);
      bool up = rates[i].close >= rates[i].open;
      uint clr = A(up ? InpUpColor : InpDownColor);
      canvas.Line(x, y_high, x, y_low, clr);
      int top = MathMin(y_open, y_close);
      int bottom = MathMax(y_open, y_close);
      if(bottom - top < 1) bottom = top + 1;
      canvas.FillRectangle(x - body_w / 2, top, x + body_w / 2, bottom, clr);
   }
}

void DrawStructureLabels(MqlRates &rates[], int first, int last,
                         int chart_x, int chart_y, int chart_h, double bar_w,
                         double pmin, double pmax)
{
   // برچسب کوچک تایم‌فریم روی سقف/کف‌های سوئینگ (مثل مرجع)
   int chart_w = g_w - LEFT_W - RIGHT_W;
   canvas.FontSet("Tahoma", 8);
   string tf = StringSubstr(EnumToString(_Period), 7);
   for(int i = first + 3; i <= last - 3; i++)
   {
      bool swing_high = rates[i].high > rates[i-1].high && rates[i].high > rates[i-2].high &&
                        rates[i].high > rates[i+1].high && rates[i].high > rates[i+2].high;
      bool swing_low  = rates[i].low < rates[i-1].low && rates[i].low < rates[i-2].low &&
                        rates[i].low < rates[i+1].low && rates[i].low < rates[i+2].low;
      int x = BarToX(i - first, chart_x, chart_w, bar_w);
      if(swing_high)
      {
         int y = PriceToY(rates[i].high, chart_y, chart_h, pmin, pmax) - 22;
         canvas.FillRectangle(x - 14, y, x + 14, y + 16, A(C'200,200,200', 200));
         canvas.TextOut(x, y + 2, tf, A(CLR_TEXT), TA_CENTER);
      }
      if(swing_low)
      {
         int y = PriceToY(rates[i].low, chart_y, chart_h, pmin, pmax) + 6;
         canvas.FillRectangle(x - 14, y, x + 14, y + 16, A(C'200,200,200', 200));
         canvas.TextOut(x, y + 2, tf, A(CLR_TEXT), TA_CENTER);
      }
   }
}

void DrawPriceScale(int x, int y, int h, double pmin, double pmax, double last_price)
{
   canvas.FillRectangle(x, y, g_w, y + h, A(CLR_BG));
   canvas.FontSet("Tahoma", 9);
   for(int i = 0; i <= 8; i++)
   {
      double p = pmax - (pmax - pmin) * i / 8.0;
      int gy = y + h * i / 8;
      canvas.TextOut(x + 6, gy - 6, PriceStr(p), A(CLR_MUTED));
   }
   // برچسب قیمت آخر
   int ly = PriceToY(last_price, y, h, pmin, pmax);
   canvas.FillRectangle(x + 2, ly - 10, g_w - 2, ly + 10, A(CLR_TEAL));
   canvas.FontSet("Tahoma", 10);
   canvas.TextOut(x + 8, ly - 7, PriceStr(last_price), A(clrWhite));
   // خط نقطه‌چین قیمت آخر روی چارت
   for(int dx = LEFT_W; dx < x; dx += 8)
      canvas.Line(dx, ly, MathMin(dx + 4, x), ly, A(CLR_MUTED, 160));
}

void DrawTimeScale(MqlRates &rates[], int first, int last, int chart_x, int y, double bar_w)
{
   int chart_w = g_w - LEFT_W - RIGHT_W;
   canvas.FillRectangle(chart_x, y, g_w - RIGHT_W, g_h, A(CLR_BG));
   canvas.FontSet("Tahoma", 9);
   int step = MathMax(1, g_bars_visible / 9);
   for(int i = first; i <= last; i += step)
   {
      int x = BarToX(i - first, chart_x, chart_w, bar_w);
      string t = TimeToString(rates[i].time, TIME_MINUTES);
      canvas.TextOut(x, y + 5, t, A(CLR_MUTED), TA_CENTER);
   }
}

//+------------------------------------------------------------------+
//| باکس ریسک/ریوارد شبیه تریدینگ‌ویو                                |
//+------------------------------------------------------------------+
void DrawRRBox(int chart_x, int chart_y, int chart_w, int chart_h,
               double pmin, double pmax, MqlRates &rates[], int first)
{
   double atr = (pmax - pmin) * 0.16;
   if(g_rr_entry == 0)
   {
      g_rr_entry = rates[first].close;
      g_rr_tp = g_rr_entry + atr * 1.6;
      g_rr_sl = g_rr_entry - atr * 0.55;
   }
   int x1 = chart_x + (int)(chart_w * 0.62);
   int x2 = chart_x + chart_w - 4;
   int y_entry = PriceToY(g_rr_entry, chart_y, chart_h, pmin, pmax);
   int y_tp    = PriceToY(g_rr_tp,    chart_y, chart_h, pmin, pmax);
   int y_sl    = PriceToY(g_rr_sl,    chart_y, chart_h, pmin, pmax);
   int y_half  = (y_entry + y_tp) / 2;
   int y_rf    = y_entry - (y_entry - y_tp) / 4;

   // ناحیه سود و ضرر
   canvas.FillRectangle(x1, y_tp, x2, y_entry, A(CLR_RR_UP, 130));
   canvas.FillRectangle(x1, y_entry, x2, y_sl, A(CLR_RR_DOWN, 130));

   double per_unit = TickValuePerLot() * InpLot;
   double profit_tp = (g_rr_tp - g_rr_entry) * per_unit;
   double profit_half = profit_tp / 2.0;
   double loss_sl = (g_rr_entry - g_rr_sl) * per_unit;
   double profit_now = (rates[first].close - g_rr_entry) * per_unit;

   DashedLine(x1, y_tp, x2, CLR_TEAL);
   DashedLine(x1, y_half, x2, CLR_YELLOW);
   DashedLine(x1, y_rf, x2, CLR_PURPLE);
   canvas.Line(x1, y_entry, x2, y_entry, A(CLR_BLUE));
   DashedLine(x1, y_sl, x2, CLR_RED);

   RRLabel(x2, y_tp, DoubleToString(InpLot, 2) + "  +" + DoubleToString(profit_tp, 2) + " USD", CLR_TEAL, clrWhite);
   RRLabel(x2, y_half, DoubleToString(InpLot / 2, 2) + "  50%  +" + DoubleToString(profit_half, 2) + " USD", CLR_YELLOW, CLR_TEXT);
   RRLabel(x2, y_rf, DoubleToString(InpLot, 2) + "  Risk free", CLR_PURPLE, clrWhite);
   RRLabel(x2, y_entry, DoubleToString(InpLot, 2) + "  " +
           (profit_now >= 0 ? "+" : "") + DoubleToString(profit_now, 2) + " USD  50%  RF", CLR_BLUE, clrWhite);
   RRLabel(x2, y_sl, DoubleToString(InpLot, 2) + "  -" + DoubleToString(loss_sl, 2) + " USD", CLR_RED, clrWhite);

   // برچسب قیمت روی محور راست
   PriceTag(y_tp, g_rr_tp, CLR_TEAL);
   PriceTag(y_rf, g_rr_entry + (g_rr_tp - g_rr_entry) / 4.0, CLR_PURPLE);
   PriceTag(y_entry, g_rr_entry, CLR_BLUE);
   PriceTag(y_sl, g_rr_sl, CLR_RED);
}

void DashedLine(int x1, int y, int x2, color clr)
{
   for(int x = x1; x < x2; x += 7)
      canvas.Line(x, y, MathMin(x + 4, x2), y, A(clr));
}

void RRLabel(int right_x, int y, string text, color bg, color fg)
{
   canvas.FontSet("Tahoma", 9);
   int tw = canvas.TextWidth(text) + 16;
   int x = right_x - tw - 26;
   canvas.FillRectangle(x, y - 10, x + tw, y + 10, A(clrWhite, 235));
   canvas.Rectangle(x, y - 10, x + tw, y + 10, A(bg));
   canvas.TextOut(x + 8, y - 7, text, A(fg == clrWhite ? CLR_TEXT : fg));
}

void PriceTag(int y, double price, color bg)
{
   int x = g_w - RIGHT_W + 2;
   canvas.FillRectangle(x, y - 10, g_w - 2, y + 10, A(bg));
   canvas.FontSet("Tahoma", 10);
   canvas.TextOut(x + 6, y - 7, PriceStr(price), A(clrWhite));
}

//+------------------------------------------------------------------+
//| نوار بالا                                                        |
//+------------------------------------------------------------------+
void DrawTopBar(MqlRates &last)
{
   canvas.FillRectangle(0, 0, g_w, TOP_H, A(CLR_PANEL));
   canvas.Line(0, TOP_H, g_w, TOP_H, A(CLR_BORDER));
   canvas.FontSet("Tahoma", 11);

   int x = 8;
   // تب نماد
   string tab = _Symbol;
   int tw = canvas.TextWidth(tab) + 34;
   canvas.FillRectangle(x, 5, x + tw, TOP_H - 5, A(C'240,243,250'));
   canvas.TextOut(x + 8, 11, tab, A(CLR_TEXT));
   canvas.TextOut(x + tw - 18, 11, "+", A(CLR_MUTED));
   x += tw + 10;

   // تایم‌فریم‌ها
   canvas.FontSet("Tahoma", 10);
   for(int i = 0; i < 10; i++)
   {
      int wdt = canvas.TextWidth(g_tf_label[i]) + 14;
      g_tf_x[i] = x; g_tf_w[i] = wdt;
      if(_Period == g_tf[i])
      {
         canvas.FillRectangle(x, 6, x + wdt, TOP_H - 6, A(C'227,238,255'));
         canvas.TextOut(x + 7, 12, g_tf_label[i], A(CLR_BLUE));
      }
      else
         canvas.TextOut(x + 7, 12, g_tf_label[i], A(CLR_TEXT));
      x += wdt + 2;
   }
   x += 8;
   canvas.TextOut(x, 12, "Indicators", A(CLR_TEXT)); x += 78;
   canvas.TextOut(x, 12, "Templates", A(CLR_TEXT)); x += 82;

   // دکمه ریپلی
   int rw = 74;
   canvas.Rectangle(x, 6, x + rw, TOP_H - 6, A(CLR_BLUE));
   if(g_replay) canvas.FillRectangle(x + 1, 7, x + rw - 1, TOP_H - 7, A(C'227,238,255'));
   canvas.TextOut(x + 10, 12, "<< Replay", A(CLR_BLUE));
   x += rw + 10;
   canvas.TextOut(x, 12, "|< Select bar", A(CLR_TEXT)); x += 104;

   // دکمه پخش
   int cx = x + 13, cy = TOP_H / 2;
   canvas.FillRectangle(cx - 13, cy - 13, cx + 13, cy + 13, A(CLR_BLUE));
   if(g_playing)
   {
      canvas.FillRectangle(cx - 6, cy - 7, cx - 2, cy + 7, A(clrWhite));
      canvas.FillRectangle(cx + 2, cy - 7, cx + 6, cy + 7, A(clrWhite));
   }
   else
   {
      int px[3] = {cx - 4, cx - 4, cx + 7};
      int py[3] = {cy - 7, cy + 7, cy};
      canvas.PolygonFill(px, py, A(clrWhite));
   }
   x += 36;
   canvas.TextOut(x, 12, IntegerToString(g_speed) + "x", A(CLR_TEXT)); x += 34;
   canvas.TextOut(x, 12, "1m", A(CLR_TEXT));

   // سمت راست: ساعت و اطلاعات نماد
   canvas.FontSet("Tahoma", 10);
   string clock = TimeToString(TimeCurrent(), TIME_SECONDS) + " UTC+3:30";
   canvas.TextOut(g_w - 190, 12, clock, A(CLR_TEXT));
   canvas.TextOut(g_w - 70, 12, "default", A(CLR_TEXT));

   // خط اطلاعات زیر نوار بالا
   canvas.FontSet("Tahoma", 10);
   string desc = SymbolInfoString(_Symbol, SYMBOL_DESCRIPTION);
   string info = desc + "  ·  " + EnumToString(_Period) +
                 "   O" + PriceStr(last.open) + " H" + PriceStr(last.high) +
                 " L" + PriceStr(last.low) + " C" + PriceStr(last.close);
   canvas.TextOut(LEFT_W + 10, TOP_H + 6, info, A(CLR_MUTED));
   canvas.TextOut(LEFT_W + 10, TOP_H + 24, "ChartMasters Terminal v0.1", A(CLR_MUTED));
   canvas.TextOut(LEFT_W + 10, TOP_H + 40, "Sessions", A(CLR_MUTED));
}

//+------------------------------------------------------------------+
//| تولبار سمت چپ                                                    |
//+------------------------------------------------------------------+
void DrawLeftToolbar()
{
   canvas.FillRectangle(0, TOP_H, LEFT_W, g_h, A(CLR_PANEL));
   canvas.Line(LEFT_W, TOP_H, LEFT_W, g_h, A(CLR_BORDER));
   string icons[] = {"+", "/", "#", "=", "T", "B", "S", "*", "M", "Z", "E", "D", "L", "?"};
   canvas.FontSet("Tahoma", 13);
   for(int i = 0; i < ArraySize(icons); i++)
   {
      int y = TOP_H + 14 + i * 40;
      if(y > g_h - 30) break;
      if(i == 7)   // ابزار انتخاب‌شده
         canvas.FillRectangle(4, y - 4, LEFT_W - 4, y + 22, A(C'227,238,255'));
      canvas.TextOut(LEFT_W / 2, y, icons[i], A(i == 7 ? CLR_BLUE : CLR_TEXT), TA_CENTER);
   }
}

//+------------------------------------------------------------------+
//| پنل اخبار (تقویم اقتصادی MQL5)                                   |
//+------------------------------------------------------------------+
void DrawNewsPanel()
{
   int pw = 460, ph = 380;
   int x = g_w - RIGHT_W - pw - 16;
   int y = TOP_H + 14;
   canvas.FillRectangle(x, y, x + pw, y + ph, A(clrWhite, 248));
   canvas.Rectangle(x, y, x + pw, y + ph, A(CLR_BORDER));
   canvas.FillRectangle(x, y, x + 4, y + 30, A(CLR_BLUE));
   canvas.FontSet("Tahoma", 12);
   canvas.TextOut(x + 14, y + 8, "News  " + _Symbol, A(CLR_TEXT));
   canvas.TextOut(x + pw - 24, y + 8, "x", A(CLR_MUTED));

   // فیلترها
   string filters[] = {"High", "Medium", "Low", "Holiday"};
   int fx = x + 14;
   canvas.FontSet("Tahoma", 10);
   for(int i = 0; i < 4; i++)
   {
      int fw = canvas.TextWidth(filters[i]) + 22;
      canvas.FillRectangle(fx, y + 42, fx + fw, y + 66, A(i == 0 ? CLR_RED : C'240,243,250'));
      canvas.TextOut(fx + 11, y + 47, filters[i], A(i == 0 ? clrWhite : CLR_TEXT));
      fx += fw + 6;
   }
   canvas.TextOut(x + pw - 120, y + 47, "On chart", A(CLR_TEXT));

   // رویدادهای امروز دلار با اهمیت بالا
   datetime day_start = StringToTime(TimeToString(TimeCurrent(), TIME_DATE));
   MqlCalendarValue values[];
   int count = CalendarValueHistory(values, day_start, day_start + 86400, "USD");
   int row_y = y + 84;
   canvas.FontSet("Tahoma", 9);
   canvas.TextOut(x + 14, row_y, "Time", A(CLR_MUTED));
   canvas.TextOut(x + 70, row_y, "Cur", A(CLR_MUTED));
   canvas.TextOut(x + 110, row_y, "Event", A(CLR_MUTED));
   canvas.TextOut(x + pw - 170, row_y, "Actual", A(CLR_MUTED));
   canvas.TextOut(x + pw - 105, row_y, "Forecast", A(CLR_MUTED));
   canvas.TextOut(x + pw - 45, row_y, "Previous", A(CLR_MUTED));
   row_y += 22;

   int shown = 0;
   for(int i = 0; i < count && shown < 12; i++)
   {
      MqlCalendarEvent ev;
      if(!CalendarEventById(values[i].event_id, ev)) continue;
      if(ev.importance != CALENDAR_IMPORTANCE_HIGH) continue;
      canvas.FontSet("Tahoma", 10);
      canvas.TextOut(x + 14, row_y, TimeToString(values[i].time, TIME_MINUTES), A(CLR_TEXT));
      canvas.FillRectangle(x + 64, row_y - 1, x + 100, row_y + 16, A(CLR_RED));
      canvas.TextOut(x + 70, row_y, "USD", A(clrWhite));
      string name = ev.name;
      if(StringLen(name) > 34) name = StringSubstr(name, 0, 34);
      canvas.TextOut(x + 110, row_y, name, A(CLR_TEXT));
      canvas.TextOut(x + pw - 170, row_y, CalValue(values[i].actual_value, ev.digits), A(CLR_TEXT));
      canvas.TextOut(x + pw - 105, row_y, CalValue(values[i].forecast_value, ev.digits), A(CLR_TEXT));
      canvas.TextOut(x + pw - 45, row_y, CalValue(values[i].prev_value, ev.digits), A(CLR_TEXT));
      row_y += 24;
      shown++;
   }
   if(shown == 0)
      canvas.TextOut(x + 14, row_y + 6, "No high-impact USD events today (or calendar unavailable).", A(CLR_MUTED));
   canvas.FontSet("Tahoma", 9);
   canvas.TextOut(x + 14, y + ph - 22, "Events from the MT5 calendar", A(CLR_MUTED));
}

string CalValue(long v, int digits)
{
   if(v == LONG_MIN) return "-";
   return DoubleToString(v / 1000000.0, MathMax(0, digits));
}

//+------------------------------------------------------------------+
//| رویدادهای موس و کیبورد                                           |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id == CHARTEVENT_CHART_CHANGE) { CreateCanvas(); Draw(); return; }

   if(id == CHARTEVENT_KEYDOWN)
   {
      if(lparam == 'N') g_show_news = !g_show_news;
      if(lparam == 'R') ToggleReplay();
      if(lparam == ' ') g_playing = !g_playing;
      if(lparam == 'B') g_show_rr = !g_show_rr;
      Draw();
      return;
   }

   if(id == CHARTEVENT_MOUSE_WHEEL)
   {
      int delta = (int)dparam;
      g_bars_visible = (int)MathMax(30, MathMin(400, g_bars_visible + (delta > 0 ? -10 : 10)));
      Draw();
      return;
   }

   int mx = (int)lparam, my = (int)dparam;
   uint mouse_state = (uint)StringToInteger(sparam);
   bool left_down = (mouse_state & 1) != 0;

   if(id == CHARTEVENT_CLICK)
   {
      HandleClick(mx, my);
      return;
   }

   if(id == CHARTEVENT_MOUSE_MOVE)
   {
      if(left_down && g_drag == 0)
      {
         g_drag = HitTestRRLine(my);
         if(g_drag == 0 && mx > LEFT_W && my > TOP_H)
         {
            g_drag = 4;
            g_drag_x = mx;
            g_drag_offset = g_offset;
         }
      }
      if(!left_down) g_drag = 0;
      if(g_drag >= 1 && g_drag <= 3) DragRRLine(my);
      if(g_drag == 4)
      {
         double bar_w = (double)(g_w - LEFT_W - RIGHT_W) / g_bars_visible;
         int shift = (int)((mx - g_drag_x) / MathMax(1.0, bar_w));
         g_offset = MathMax(0, g_drag_offset + shift);
         Draw();
      }
   }
}

void ToggleReplay()
{
   g_replay = !g_replay;
   g_playing = false;
   g_offset = g_replay ? 120 : 0;
}

void HandleClick(int mx, int my)
{
   // تایم‌فریم‌ها
   if(my < TOP_H)
   {
      for(int i = 0; i < 10; i++)
         if(mx >= g_tf_x[i] && mx <= g_tf_x[i] + g_tf_w[i])
         {
            ChartSetSymbolPeriod(0, _Symbol, g_tf[i]);
            return;
         }
      // دکمه ریپلی و پخش (موقعیت تقریبی بعد از منوها)
      if(mx > g_w - 420 && mx < g_w - 200) { ToggleReplay(); Draw(); return; }
   }
   // آیکن اخبار در تولبار چپ (هشتمین آیکن)
   if(mx < LEFT_W && my > TOP_H + 14 + 7 * 40 && my < TOP_H + 14 + 8 * 40)
   {
      g_show_news = !g_show_news;
      Draw();
   }
}

int HitTestRRLine(int my)
{
   if(!g_show_rr || g_rr_entry == 0) return 0;
   // نگاشت معکوس تقریبی با آخرین محدوده رسم‌شده از روی نرخ‌ها
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   if(CopyRates(_Symbol, _Period, 0, g_bars_visible + g_offset + 5, rates) < 10) return 0;
   double pmax = -DBL_MAX, pmin = DBL_MAX;
   int last = MathMin(ArraySize(rates) - 1, g_offset + g_bars_visible - 1);
   for(int i = g_offset; i <= last; i++)
   {
      pmax = MathMax(pmax, rates[i].high);
      pmin = MathMin(pmin, rates[i].low);
   }
   double pad = (pmax - pmin) * 0.08;
   pmax += pad; pmin -= pad;
   int chart_h = g_h - TOP_H - BOTTOM_H;
   int y_entry = PriceToY(g_rr_entry, TOP_H, chart_h, pmin, pmax);
   int y_tp = PriceToY(g_rr_tp, TOP_H, chart_h, pmin, pmax);
   int y_sl = PriceToY(g_rr_sl, TOP_H, chart_h, pmin, pmax);
   if(MathAbs(my - y_entry) <= 5) return 1;
   if(MathAbs(my - y_tp) <= 5) return 2;
   if(MathAbs(my - y_sl) <= 5) return 3;
   return 0;
}

void DragRRLine(int my)
{
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   if(CopyRates(_Symbol, _Period, 0, g_bars_visible + g_offset + 5, rates) < 10) return;
   double pmax = -DBL_MAX, pmin = DBL_MAX;
   int last = MathMin(ArraySize(rates) - 1, g_offset + g_bars_visible - 1);
   for(int i = g_offset; i <= last; i++)
   {
      pmax = MathMax(pmax, rates[i].high);
      pmin = MathMin(pmin, rates[i].low);
   }
   double pad = (pmax - pmin) * 0.08;
   pmax += pad; pmin -= pad;
   int chart_h = g_h - TOP_H - BOTTOM_H;
   double price = pmax - (double)(my - TOP_H) / chart_h * (pmax - pmin);
   if(g_drag == 1) g_rr_entry = price;
   if(g_drag == 2) g_rr_tp = MathMax(price, g_rr_entry);
   if(g_drag == 3) g_rr_sl = MathMin(price, g_rr_entry);
   Draw();
}
//+------------------------------------------------------------------+

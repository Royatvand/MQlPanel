# نیازهای SDK که هنگام ساخت MQlPanel پیدا شد

این فایل تست واقعی قرارداد پلاگین MT5TickDesk است: هر جا MQlPanel به
قرارداد ناقص خورد، به‌جای دور زدن، اینجا ثبت شده است.

## ۱. بستن جزئی پوزیشن (Close 50%)
`trader@1` فعلی فقط `openOrder`، `closePosition(ticket)` و `closeAll` دارد.
باکس ریسک/ریوارد به `closePartial(ticket, percent)` نیاز دارد تا دکمه
«۵۰٪» روی خط وسط باکس کار کند.

## ۲. اصلاح SL/TP پوزیشن باز (Risk free)
برای انتقال حد ضرر به نقطه ورود بعد از رسیدن قیمت به خط Risk free،
`modifyPosition(ticket, {sl, tp})` لازم است. الان فقط درگ دستی خط‌های
SL/TP روی چارت در paper-trader پشتیبانی می‌شود.

## ۳. هوک قبل از معامله (ATLAS guard)
هوک سه‌حالته برای عملیات معامله در SDK مستند نشده است. نگهبان قوانین
پراپ (ATLAS) به `intercept("beforeTrade", ...)` نیاز دارد تا بتواند
حجم را کم کند (mutate) یا معامله ناقض قانون را کنسل کند (veto)،
قبل از اجرا و نه بعد از آن.

## ۴. سود دلاری باکس
محاسبه سود/ضرر دلاری باکس به مشخصات نماد (tick value/size) نیاز دارد؛
مجوز `symbol:spec` در paper-trader استفاده شده ولی در SDK تایپ‌ها
(`mt5tickdesk-sdk.d.ts`) مستند نشده است. MQlPanel فعلاً R را نشان می‌دهد.

## ۵. مجوزهای استفاده‌شده ولی مستندنشده در تایپ‌ها
`service:provide`، `trade:sim`، `scene:render`، `chart:telemetry`،
`symbol:spec`، `account:read` در مانیفست‌های رسمی هستند ولی در
`PluginPermission` تایپ‌ها نیستند. همگام‌سازی تایپ‌ها با ران‌تایم لازم است.

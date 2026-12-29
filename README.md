<div dir="rtl" align="right">

# 🐧 Ubuntu روی MikroTik (با Container) — فقط Ubuntu

این ریپو یک روش کامل و خودکار می‌دهد که روی MikroTik شما (CHR یا هر دستگاه RouterOS 7.21 به بالا که پکیج **Container** داشته باشد) یک کانتینر **Ubuntu** بالا بیاید — **بدون نصب ربات**. فقط کافی است اسکریپت را در ترمینال MikroTik وارد (import) کنید.

همه‌چیز اتوماتیک انجام می‌شود:

- نصب پکیج **Container** اگر نباشد (و reboot خودکار روتر)
- فعال‌سازی Container در **device-mode** (با یک تأیید فیزیکی یک‌باره — محدودیت امنیتی خود MikroTik)
- ساخت شبکه داخلی کانتینر (veth) و NAT خروج به اینترنت
- **دسترسی از خارج به Ubuntu**: فوروارد پورت SSH از سمت WAN روتر به داخل Ubuntu
- ورود به Ubuntu با کاربر **root** (رمز AUTO تصادفی در لاگ روتر چاپ می‌شود، یا رمز دلخواه خودتان)
- آپدیت و آپگرید apt و نصب همه ابزارهای استاندارد یک **VPS کامل** (مثل خرید یک سرور VPS): ویرایشگرها و مانیتورینگ (`vim`/`nano`/`tmux`/`htop`)، ابزارهای شبکه (`curl`/`wget`/DNS/`tcpdump`/`mtr` و...)، ابزارهای بیلد (`build-essential`)، ‏`cron` و آپدیت امنیتی خودکار روزانه، منطقه زمانی Asia/Tehran و لوکیل — به‌همراه **همه پیش‌نیازهای نصب همین ربات** (‏`git`/`curl`/`tar`/`ca-certificates`/`python3`+`venv`+`pip`/`supervisor`/`openssh-server`)؛ بدون اینکه خود پنل نصب شود.
- استارت خودکار کانتینر بعد از reboot روتر (`start-on-boot`)

> این ریپو **ربات/پنل را نصب نمی‌کند**؛ فقط Ubuntu را کامل بالا می‌آورد.

## پیش‌نیازها

- RouterOS **7.21 یا بالاتر** روی CHR ‏(x86_64) یا دستگاهی با معماری arm/arm64/x86
- یک دیسک با فایل‌سیستم ext3/ext4 برای کانتینر (روی CHR همان دیسک مجازی سیستم کافی است، به‌شرط جا داشتن؛ روی دستگاه سخت‌افزاری یک USB/SSD جدا توصیه می‌شود)
- دسترسی فیزیکی **یک‌بار** به روتر برای تأیید device-mode (دکمه Reset یا قطع/وصل برق؛ روی CHR یعنی stop/start کردن ماشین مجازی)
- اینترنت روی روتر (برای pull کردن ایمیج Ubuntu از Docker Hub و نصب apt داخل Ubuntu)

## روش اجرا

### روش پیشنهادی: ویرایش متغیرها + import

۱. فایل [`mikrotik-install-ubuntu.rsc`](mikrotik-install-ubuntu.rsc) را دانلود کنید و متغیرهای بالای فایل را ویرایش کنید:

| متغیر | توضیح |
|---|---|
| `DiskName` | نام دیسک از روی `/disk/print` (روی CHR معمولاً `disk1`). اگر دیسک جداگانه ندارید خالی بگذارید تا از دیسک سیستم روتر استفاده شود. |
| `SshExternalPort` | پورت خارجی SSH روی روتر (پیش‌فرض 2222 ← داخل Ubuntu روی 22) |
| `UbuntuRootPassword` | ‏`"AUTO"` رمز قوی تصادفی می‌سازد و در لاگ روتر چاپ می‌کند؛ یا رمز دلخواه خودتان |
| `UbuntuImage` | ایمیج کانتینر (پیش‌فرض `ubuntu:24.04`) |

۲. فایل را با WinBox (Files) روی روتر آپلود کنید و در ترمینال MikroTik بزنید:

```routeros
/import file-name=mikrotik-install-ubuntu.rsc
```

### روش سریع: import مستقیم از GitHub

```routeros
/tool fetch url="https://raw.githubusercontent.com/khkhhasan/ubunto-on-mikrotik/main/mikrotik-install-ubuntu.rsc" dst-path=install-ubuntu.rsc check-certificate=no
/import file-name=install-ubuntu.rsc
```

## جریان اجرا (ممکن است دو مرحله reboot داشته باشد — نرمال است)

1. **پکیج Container:** اگر نصب نباشد اسکریپت آن را از سرور آپدیت MikroTik فعال و نصب می‌کند و روتر reboot می‌شود. بعد از بالا آمدن، اسکریپت را **دوباره** import کنید. (اگر نصب خودکار جواب نداد: از صفحه دانلود MikroTik، پکیج Extra Packages مربوط به نسخه و معماری روتر را بگیرید، فایل `container` داخلش را با WinBox روی روتر بریزید، reboot کنید و اسکریپت را دوباره import کنید.)
2. **device-mode:** اسکریپت پیام «PHYSICAL CONFIRMATION NEEDED» می‌دهد. ظرف ۵ دقیقه دکمه Reset/Mode را فشار دهید یا برق را قطع/وصل کنید (روی CHR: ماشین مجازی را stop/start کنید — **reboot معمولی درخواست را لغو می‌کند**). بعد از بالا آمدن روتر، اسکریپت را **دوباره** import کنید.
3. **ساخت کانتینر:** شبکه veth، قوانین NAT (خروج + فوروارد SSH از WAN) و دانلود ایمیج Ubuntu از Docker Hub انجام می‌شود (چند دقیقه طول می‌کشد؛ وضعیتش را با `/container print` ببینید — تا وقتی `extracting` است صبر کنید).
4. **استارت و بوت‌استرپ داخل Ubuntu:** کانتینر استارت می‌شود و [`bootstrap.sh`](bootstrap.sh) داخلش اجرا می‌گردد: DNS، آپدیت/آپگرید apt و نصب ابزارهای VPS کامل و پیش‌نیازهای ربات، تنظیم منطقه زمانی تهران و لوکیل، فعال‌سازی SSH با root و استارت `cron` با آپدیت امنیتی خودکار روزانه. خروجی این مراحل در لاگ روتر با پیشوند `UBUNTU-BOOTSTRAP:` دیده می‌شود. بعد از اولین بوت، Ubuntu مثل یک VPS آماده است (ورود root با SSH، ابزارهای کامل سرور و پیش‌نیازهای ربات حاضر) — فقط خودِ ربات نصب نشده است.

## بعد از اتمام: ورود به Ubuntu

```routeros
/container print          ← وضعیت کانتینر (باید running باشد)
/log print follow         ← لاگ زنده؛ دنبال UBUNTU-BOOTSTRAP و UBUNTU-SSH بگردید
```

ورود SSH از خارج (پورت و آی‌پی عمومی روترتان):

```bash
ssh -p 2222 root@YOUR-ROUTER-PUBLIC-IP
```

اگر رمز را روی `AUTO` گذاشته باشید، رمز root یک‌بار در لاگ روتر چاپ شده (دنبال `UBUNTU-SSH` بگردید) و داخل خود Ubuntu هم در فایل `/root/.ubuntu-root-password` ذخیره است.

## مدیریت کانتینر

```routeros
/container print                  ← وضعیت
/container stop ubuntu-panel      ← توقف
/container start ubuntu-panel     ← شروع (bootstrap دوباره اجرا می‌شود؛ سریع و idempotent است)
/container set ubuntu-panel start-on-boot=yes
```

> ⚠️ `/container repull` پوشه root-dir کانتینر را از نو می‌سازد و اطلاعات داخل Ubuntu پاک می‌شود؛ برای نو شدن Ubuntu از روش دیگری استفاده کنید، نه repull.

## عیب‌یابی

- **کانتینر بالا نمی‌آید / bootstrap اجرا نمی‌شود:** `/log print` را چک کنید؛ پیام‌های `UBUNTU-BOOTSTRAP` مسیر را نشان می‌دهند. اگر دانلود bootstrap از GitHub خطا داده، DNS و اینترنت روتر را بررسی و اسکریپت را دوباره import کنید.
- **SSH از خارج وصل نمی‌شود:** مطمئن شوید روتر آی‌پی عمومی دارد (اگر روتر پشت NAT اپراتور/مودم دیگری است، فوروارد باید روی آن دستگاه هم تا روتر انجام شود)، پورت `SshExternalPort` روی WAN باز است و قانون `ubuntu-ssh` در `/ip firewall nat` ساخته شده.
- **نام دیسک اشتباه است:** `/disk print` را ببینید؛ اگر دیسکتان نام دیگری دارد متغیر `DiskName` را اصلاح و اسکریپت را دوباره import کنید (کانتینر موجود دست‌نخورده می‌ماند).
- **بعد از reboot روتر کانتینر خودکار بالا نمی‌آید:** `start-on-boot=yes` باید روی کانتینر باشد (`/container print`)؛ اسکریپت آن را در هر import دوباره تنظیم می‌کند.
- **نسخه جدید bootstrap روی کانتینر قبلی اعمال نمی‌شود:** فایل bootstrap هنگام import روی دیسک روتر دانلود می‌شود؛ کافی است اسکریپت را دوباره import کنید و بعد `/container stop ubuntu-panel` و `/container start ubuntu-panel` بزنید تا bootstrap جدید اجرا و ابزارهای تازه نصب شوند.

## امنیت

- رمز root را بلافاصله بعد از اولین ورود عوض کنید (اگر AUTO گذاشته‌اید، همان رمز تصادفی چاپ‌شده در لاگ قوی است ولی در لاگ روتر می‌ماند).
- فعال‌سازی device-mode سطح دسترسی کانتینرها را زیاد می‌کند؛ این کار را فقط روی روتری انجام دهید که کامل امن و وصله‌شده است.
- پورت SSH را عمومی گذاشته‌اید؛ رمز قوی انتخاب کنید و در صورت امکان بعداً دسترسی را به آی‌پی‌های خودتان محدود کنید.

## فایل‌های این ریپو

- [`mikrotik-install-ubuntu.rsc`](mikrotik-install-ubuntu.rsc) — اسکریپت اصلی برای ترمینال MikroTik (پکیج، device-mode، شبکه، NAT، ساخت و استارت کانتینر Ubuntu)
- [`bootstrap.sh`](bootstrap.sh) — اسکریپت داخل Ubuntu (ابزارها و پیش‌نیازهای apt + SSH با root + زنده نگه‌داشتن کانتینر) — **بدون نصب ربات**

</div>

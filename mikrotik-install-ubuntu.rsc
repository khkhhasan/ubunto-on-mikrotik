# =====================================================================
#  Ubuntu روی MikroTik (CHR یا هر دستگاه RouterOS 7.21+ دارای Container)
#  + نصب خودکار پیش‌نیازها و پنل ربات فروش OpenVPN داخل Ubuntu
#
#  روش اجرا:
#    1) همین فایل را دانلود کنید و متغیرهای بخش «تنظیمات» پایین را ویرایش کنید.
#    2) در ترمینال MikroTik فایل را import کنید:
#         /import file-name=mikrotik-install-ubuntu.rsc
#       (یا کل محتوای فایل را در ترمینال paste کنید.)
#
#  اجرا ممکن است یک‌تکه‌ای نباشد و نرمال است:
#    - اگر پکیج container نصب نباشد، اسکریپت خودش نصبش می‌کند و روتر reboot
#      می‌شود؛ بعد از بالا آمدن، همین اسکریپت را دوباره import کنید.
#    - اگر Container در device-mode خاموش باشد، اسکریپت پیام می‌دهد؛ باید
#      ظرف ۵ دقیقه دکمه Reset را فشار دهید یا برق را قطع/وصل کنید (روی CHR:
#      ماشین مجازی را stop/start کنید؛ reboot معمولی درخواست را لغو می‌کند)
#      و بعد از بالا آمدن، اسکریپت را دوباره import کنید.
# =====================================================================

# ---------------- تنظیمات (همین‌ها را ویرایش کنید) ----------------
# نام دیسک از روی /disk/print — روی CHR معمولاً disk1 است.
# اگر هیچ دیسک جداگانه‌ای ندارید، خالی بگذارید تا از فایل‌سیستم ریشه روتر (دیسک خود CHR) استفاده شود:
:local DiskName "disk1"

# پورت خارجی SSH روی MikroTik (به پورت 22 داخل Ubuntu فوروارد می‌شود):
:local SshExternalPort 2222

# رمز root اوبونتو:
#   "AUTO"  = رمز قوی تصادفی ساخته می‌شود و یک‌بار در لاگ روتر چاپ می‌شود
#             (لاگ: دستور /log/print — دنبال UBUNTU-SSH بگردید، همان اول کار ذخیره‌اش کنید)
#   یا یک رمز دلخواه خودتان بگذارید، مثلاً: "MyStrongPass123!"
:local UbuntuRootPassword "AUTO"

# اگر این دو مقدار را پر کنید، پنل ربات هم کامل و خودکار داخل Ubuntu نصب می‌شود.
# اگر خالی بمانند، فقط Ubuntu + پیش‌نیازها + SSH آماده می‌شوند و پنل را بعداً با SSH نصب می‌کنید:
:local TelegramBotToken ""
:local SuperAdminId ""

# ایمیج و شبکه داخلی کانتینر:
:local UbuntuImage "ubuntu:24.04"
:local ContainerSubnet "172.28.0"
# =====================================================================

:local UbuntuAddr ($ContainerSubnet . ".2")
:local GatewayAddr ($ContainerSubnet . ".1")
:local DiskPrefix ""
:if ($DiskName != "") do={ :set DiskPrefix ($DiskName . "/") }
:local RootDir ($DiskPrefix . "ubuntu-panel")
:local TmpDir ($DiskPrefix . "ubuntu-pull-tmp")
:local BootstrapDir ($DiskPrefix . "ubuntu-bootstrap")

:put "================================================================"
:put "Ubuntu-on-MikroTik installer"
:put ("RouterOS:        " . [/system resource get version])
:put ("Architecture:    " . [/system resource get architecture-name])
:put ("Disk:            " . $DiskName)
:put ("Container IP:    " . $UbuntuAddr)
:put ("External SSH:    port " . $SshExternalPort . " -> Ubuntu port 22")
:put "================================================================"

# ---------- گام ۱) پکیج container ----------
:if ([:len [/system/package/find name="container" disabled=no]] = 0) do={
    :put "[1/6] Container package NOT installed -> installing it now (needs internet)..."
    :do { /system/package/update/check-for-updates } on-error={ :put "    check-for-updates failed; if enable also fails, install the container .npk manually (see README)." }
    :do { /system/package/enable container } on-error={ :put "    enable failed; install the container .npk manually (see README), then re-run this script." }
    :do { /system/package/apply-changes } on-error={ :put "    apply-changes failed; reboot the router manually, then re-run this script." }
    :put "[1/6] If the router did not reboot automatically, reboot it now and re-run this script."
} else={

# ---------- گام ۲) device-mode: فعال‌سازی Container (نیازمند تأیید فیزیکی) ----------
:local ContainerMode [/system/device-mode/print get container]
:if ($ContainerMode != "yes") do={
    /system/device-mode/update container=yes
    :put "================================================================"
    :put "PHYSICAL CONFIRMATION NEEDED (device-mode):"
    :put "  Within 5 minutes press the RESET/MODE button, or power-cycle"
    :put "  the device. On CHR: stop and start the virtual machine."
    :put "  A regular /system/reboot CANCELS the request!"
    :put "After the device comes back, run this script again:"
    :put "    /import file-name=mikrotik-install-ubuntu.rsc"
    :put "================================================================"
} else={

# ---------- گام ۳) DNS و NTP و دانلود اسکریپت bootstrap داخل Ubuntu ----------
:do { /ip dns set servers=1.1.1.1,8.8.8.8 allow-remote-requests=yes } on-error={ :put "    /ip dns set failed (already set ?)" }
:do { /system ntp client set enabled=yes servers=pool.ntp.org,1.pool.ntp.org } on-error={ :put "    NTP client set failed (optional)." }
:put "[3/6] Downloading Ubuntu bootstrap script..."
:do {
    /tool fetch url="https://raw.githubusercontent.com/khkhhasan/ubunto-on-mikrotik/main/bootstrap.sh" dst-path=($BootstrapDir . "/bootstrap.sh") check-certificate=no
} on-error={ :error "Failed to download bootstrap.sh - check internet/DNS on the router and try again." }

# ---------- گام ۴) شبکه veth + NAT (داخلی و دسترسی خارجی SSH) ----------
:put "[4/6] Creating veth, gateway address and NAT rules..."
:if ([:len [/interface veth find name=veth-ubuntu]] = 0) do={
    /interface veth add name=veth-ubuntu address=($UbuntuAddr . "/24") gateway=$GatewayAddr comment="Ubuntu panel container"
}
:if ([:len [/ip address find interface=veth-ubuntu]] = 0) do={
    /ip address add address=($GatewayAddr . "/24") interface=veth-ubuntu comment="ubuntu-panel-gw"
}
:if ([:len [/ip firewall nat find comment="ubuntu-panel-out"]] = 0) do={
    /ip firewall nat add chain=srcnat action=masquerade src-address=($ContainerSubnet . ".0/24") comment="ubuntu-panel-out"
}
:local WanInterface "ether1"
:do {
    :set WanInterface [/ip route get [find dst-address=0.0.0.0/0 active=yes] interface]
} on-error={ :set WanInterface "ether1" }
:put ("    WAN interface (default route): " . $WanInterface)
:if ([:len [/ip firewall nat find comment="ubuntu-ssh"]] = 0) do={
    /ip firewall nat add chain=dstnat in-interface=$WanInterface dst-port=$SshExternalPort protocol=tcp action=dst-nat to-addresses=$UbuntuAddr to-ports=22 comment="ubuntu-ssh"
}
:if ([:len [/ip firewall filter find comment="ubuntu-ssh-fwd"]] = 0) do={
    /ip firewall filter add place-before=0 chain=forward action=accept protocol=tcp dst-address=$UbuntuAddr dst-port=22 comment="ubuntu-ssh-fwd"
}
:if ([:len [/ip firewall filter find comment="ubuntu-ssh-fwd-back"]] = 0) do={
    /ip firewall filter add place-before=0 chain=forward action=accept protocol=tcp src-address=$UbuntuAddr src-port=22 connection-state=established,related comment="ubuntu-ssh-fwd-back"
}

# ---------- گام ۵) ساخت کانتینر Ubuntu ----------
:put "[5/6] Preparing container definition (image pull may take several minutes)..."
:do { /container config set registry-url=https://registry-1.docker.io tmpdir=$TmpDir } on-error={ :put "    /container config set failed (check tmpdir path)." }

:local RootPwEnv $UbuntuRootPassword
:if ($RootPwEnv = "") do={ :set RootPwEnv "AUTO" }
:local BotTokenEnv $TelegramBotToken
:if ($BotTokenEnv = "") do={ :set BotTokenEnv "not-set" }
:local BotAdminEnv $SuperAdminId
:if ($BotAdminEnv = "") do={ :set BotAdminEnv "not-set" }
:if ([:len [/container envs find list=ubuntu-panel-env]] = 0) do={
    /container envs add list=ubuntu-panel-env key=UBUNTU_ROOT_PASSWORD value="$RootPwEnv"
    /container envs add list=ubuntu-panel-env key=TELEGRAM_BOT_TOKEN value="$BotTokenEnv"
    /container envs add list=ubuntu-panel-env key=SUPER_ADMIN_IDS value="$BotAdminEnv"
}
:if ([:len [/container mounts find list=ubuntu-bootstrap]] = 0) do={
    /container mounts add list=ubuntu-bootstrap src="$BootstrapDir" dst=/bootstrap mode=ro
}

:if ([:len [/container find name=ubuntu-panel]] = 0) do={
    /container add name=ubuntu-panel remote-image=$UbuntuImage interface=veth-ubuntu root-dir="$RootDir" envlists=ubuntu-panel-env mountlists=ubuntu-bootstrap logging=yes start-on-boot=yes cmd="/bin/bash /bootstrap/bootstrap.sh" comment="Ubuntu for VPN bot panel"
    :local tries 0
    :local cstatus [/container print get [find name=ubuntu-panel] status]
    :while (($tries < 180) and ([:len $cstatus] > 9) and ([:pick $cstatus 0 10] = "extracting")) do={
        :set tries ($tries + 1)
        :delay 10s
        :set cstatus [/container print get [find name=ubuntu-panel] status]
        :if (($tries % 6) = 0) do={ :put ("    extracting image... (" . $tries . " x 10s)") }
    }
    :put ("    image status: " . $cstatus)
} else={
    :put "    container ubuntu-panel already exists; reusing it."
    /container set [find name=ubuntu-panel] start-on-boot=yes logging=yes
}

# ---------- گام ۶) استارت کانتینر ----------
:put "[6/6] Starting container (first boot installs apt prerequisites + SSH + optional bot panel)..."
:local cstatus2 [/container print get [find name=ubuntu-panel] status]
:if ([:len $cstatus2] < 7 || [:pick $cstatus2 0 7] != "running") do={
    /container start [find name=ubuntu-panel]
}
:put "================================================================"
:put "DONE. Container is starting; watch its bootstrap log:"
:put "    /log print follow"
:put "  (search for UBUNTU-BOOTSTRAP; for the AUTO root password search UBUNTU-SSH)"
:put ("External SSH:  ssh -p " . $SshExternalPort . " root@<YOUR-ROUTER-PUBLIC-IP>")
:put ("Management:    /container print   |   /container stop|start ubuntu-panel")
:put "After SSH login, add your MikroTik server and card info from the bot admin panel."
:put "================================================================"

}

}

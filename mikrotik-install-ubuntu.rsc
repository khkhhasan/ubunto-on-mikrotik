# =====================================================================
#  Ubuntu روی MikroTik (CHR یا هر دستگاه RouterOS 7 دارای Container؛ سینتکس env/mount خودکار تشخیص داده می‌شود)
#  فقط Ubuntu بالا می‌آید (با پیش‌نیازها و SSH روت)؛ پنل ربات نصب نمی‌شود.
#
#  روش اجرا:
#    1) همین فایل را دانلود کنید و متغیرهای بخش «تنظیمات» پایین را ویرایش کنید.
#    2) در ترمینال MikroTik فایل را import کنید:
#         /import file-name=mikrotik-install-ubuntu.rsc
#       (یا کل محتوای فایل را در ترمینال paste کنید.)
#
#  پیش‌نیاز (فقط یک‌بار و دستی انجام دهید؛ اسکریپت فقط بررسی می‌کند و اگر
#  آماده نباشد با چاپ راهنما در همان اول متوقف می‌شود):
#    1) پکیج Container نصب باشد: WinBox -> System -> Packages ، گزینهٔ
#       container را Enable و Apply Changes کنید (روتر reboot می‌شود).
#    2) در device-mode گزینهٔ container روشن باشد:
#         /system device-mode update container=yes
#       و ظرف ۵ دقیقه برق دستگاه قطع/وصل شود (روی CHR: در پنل هتزنر ماشین
#       مجازی را stop/start کنید؛ reboot معمولی درخواست را لغو می‌کند).
#  وقتی هر دو آماده بودند، همین اسکریپت را یک‌بار import کنید؛ بقیه مراحل
#  (بررسی کانتینرها، نصب اوبونتو جدید، دسترسی از بیرون، ورود با روت) در یک
#  اجرا و به‌صورت خودکار انجام می‌شود.
#
#  قبل از هر نصب، بررسی اولیه (preflight) انجام می‌شود:
#    - کانتینرها و vethهای موجود چاپ می‌شوند؛ هر اجرا یک Ubuntu شماره‌دارِ
#      تازه (ubuntu-panel-1، ‎-2، ...) می‌سازد و نمونه‌های قبلی هرگز reuse
#      یا بازنویسی نمی‌شوند؛ بقیه کانتینرها هم دست‌نخورده می‌مانند.
#    - برای شبکه داخلی، اولین ساب‌نت خالی 172.x.0.0/24 انتخاب می‌شود تا با
#      شبکه‌ها/کانتینرهای دیگر تداخل IP نداشته باشد.
#    - اگر پورت SSH خارجی قبلاً با قانون NAT دیگری گرفته شده باشد، پورت
#      آزاد بعدی انتخاب می‌شود.
#  بعد از چک‌ها، نصب به‌صورت خودکار ادامه پیدا می‌کند.
# =====================================================================

# ---------------- تنظیمات (همین‌ها را ویرایش کنید) ----------------
# نام دیسک از روی /disk/print — روی CHR معمولاً disk1 است.
# اگر هیچ دیسک جداگانه‌ای ندارید، خالی بگذارید تا از فایل‌سیستم ریشه روتر (دیسک خود CHR) استفاده شود:
:local DiskName "disk1"

# پورت خارجی SSH روی MikroTik (به پورت 22 داخل Ubuntu فوروارد می‌شود):
:local SshExternalPort 2222

# رمز root اوبونتو:
#   "AUTO"  = هنگام نصب از شما رمز پرسیده می‌شود؛ Enter خالی = رمز قوی تصادفی ساخته و
#             یک‌بار در لاگ روتر چاپ می‌شود (دنبال UBUNTU-SSH بگردید، همان اول کار ذخیره‌اش کنید)
#   یا برای اجرای بدون پرسش، یک رمز دلخواه خودتان همین‌جا بگذارید، مثلاً: "MyStrongPass123!"
:local UbuntuRootPassword "AUTO"

# ایمیج و شبکه داخلی کانتینر:
:local UbuntuImage "ubuntu:24.04"
:local ContainerSubnet "172.28.0"
# =====================================================================

:local UbuntuAddr ($ContainerSubnet . ".2")
:local GatewayAddr ($ContainerSubnet . ".1")
:local DiskPrefix "/"
:if ($DiskName != "") do={ :set DiskPrefix ($DiskName . "/") }
:local RootDir ($DiskPrefix . "ubuntu-panel")
:local TmpDir ($DiskPrefix . "ubuntu-pull-tmp")
:local BootstrapDir ($DiskPrefix . "ubuntu-bootstrap")

:put "================================================================"
:put "Ubuntu-on-MikroTik installer"
:put ("RouterOS:        " . [/system resource get version])
:put ("Architecture:    " . [/system resource get architecture-name])
:put ("Disk:            " . $DiskName)
:put ("Preferred subnet:" . " " . $ContainerSubnet . ".0/24 (auto-adjusts to first FREE subnet)")
:put ("External SSH:    port " . $SshExternalPort . " -> Ubuntu port 22")
:put "================================================================"

# DNS و NTP از همین اول: روی روتر تازه برای check-for-updates و دانلود پکیج/ایمیج لازم‌اند:
:do { /ip dns set servers=1.1.1.1,8.8.8.8 allow-remote-requests=yes } on-error={ :put "    /ip dns set failed (already set ?)" }
:do { /system ntp client set enabled=yes servers=pool.ntp.org,1.pool.ntp.org } on-error={ :put "    NTP client set failed (optional)." }

# ---------- پیش‌نیاز دستی ۱) پکیج container ----------
:if ([:len [/system/package/find name="container" disabled=no]] = 0) do={
    :put "================================================================="
    :put "PREREQUISITE NOT DONE: container package is not installed yet."
    :put "Install it MANUALLY once, then run this script again:"
    :put "  WinBox: System -> Packages -> Check for Updates -> select container"
    :put "          -> Enable -> Apply Changes -> Yes (router reboots and installs it)"
    :put "  Terminal: /system package enable container  then  /system package apply-changes  (confirm y)"
    :put "================================================================="
} else={

# ---------- پیش‌نیاز دستی ۲) device-mode: container=yes ----------
:local ContainerMode [/system/device-mode/get container]
:if (($ContainerMode != "yes") and ($ContainerMode != true)) do={
    :put "================================================================="
    :put "PREREQUISITE NOT DONE: containers are not allowed yet (device-mode)."
    :put "Allow them MANUALLY once, then run this script again:"
    :put "  1) terminal:  /system device-mode update container=yes"
    :put "  2) within 5 minutes power-cycle the device (Hetzner CHR: stop/start the VM"
    :put "     in the panel). A normal /system reboot CANCELS the request!"
    :put "  3) after boot verify:  /system device-mode print  (container: yes)"
    :put "================================================================="
} else={

# رمز root: اگر در فایل رمز مشخصی گذاشته نشده باشد (AUTO)، همین‌جا هنگام نصب پرسیده می‌شود؛
# Enter خالی = همان رمز تصادفی AUTO. در RouterOS قدیمی‌تر از 7.11 که /terminal/ask نیست، بدون پرسش AUTO می‌ماند.
:if ($UbuntuRootPassword = "AUTO") do={
    :put "================================================================"
    :put "Ubuntu root password: type a password and press Enter, or just press Enter for an AUTO random password."
    :local EnteredPw ""
    :local AskOk true
    :do { :set EnteredPw [/terminal/ask "Root password (Enter=AUTO): "] } on-error={ :set AskOk false }
    :if ($AskOk = false) do={
        :put "    interactive password prompt unavailable on this RouterOS version -> using AUTO random password"
    } else={
        :if ([:len $EnteredPw] > 0) do={
            :local BadChar false
            :if ([:find $EnteredPw "\""] >= 0) do={ :set BadChar true }
            :if ([:find $EnteredPw "\\"] >= 0) do={ :set BadChar true }
            :if ([:find $EnteredPw "\$"] >= 0) do={ :set BadChar true }
            :if ($BadChar = true) do={
                :put "    password contains an unsupported character (quote/backslash/dollar) -> using AUTO random password instead"
            } else={
                :set UbuntuRootPassword $EnteredPw
                :put "    using the root password you entered"
                :if ([:len $EnteredPw] < 8) do={ :put "    WARNING: password is shorter than 8 characters" }
            }
        } else={
            :put "    using AUTO random root password (printed in the log as UBUNTU-SSH)"
        }
    }
    :put "================================================================"
}

# ---------- گام ۰) بررسی اولیه: کانتینر/veth موجود + انتخاب ساب‌نت خالی (ضد تداخل IP) ----------
:put "================================================================"
:put "PREFLIGHT CHECK (before installing anything):"
:put ("    containers found: " . [:len [/container find]])
:foreach ci in=[/container find] do={
    :do {
        :local cinfo [/container get $ci]
        :local cst ""
        :if (([:typeof ($cinfo->"status")] = "str") and ([:len ($cinfo->"status")] > 0)) do={
            :set cst ($cinfo->"status")
        } else={
            :if (($cinfo->"stopped") = true) do={ :set cst "stopped" }
            :if (($cinfo->"running") = true) do={ :set cst "running" }
            :if (($cinfo->"extracting") = true) do={ :set cst "extracting" }
            :if (($cinfo->"error") = true) do={ :set cst "error" }
        }
        :put ("    - container " . ($cinfo->"name") . " interface=" . ($cinfo->"interface") . " status=" . $cst)
    } on-error={ :put "    - container (details unavailable)" }
}
:put ("    veth interfaces found: " . [:len [/interface veth find]])
:foreach vi in=[/interface veth find] do={
    :put ("    - veth " . [/interface veth get $vi name] . " address=" . [/interface veth get $vi address])
}
# چند Ubuntu روی یک MikroTik: هر اجرا یک نمونه شماره‌دارِ تازه می‌سازد
# (ubuntu-panel-1، ubuntu-panel-2، ...) و نمونه‌های قبلی هرگز reuse یا بازنویسی نمی‌شوند؛
# نمونه قدیمی بدون شماره (ubuntu-panel / veth-ubuntu) هم جای شمارهٔ ۱ حساب می‌شود:
:local InstanceNum 1
:if (([:len [/container find name=ubuntu-panel]] > 0) or ([:len [/interface veth find name=veth-ubuntu]] > 0)) do={
    :set InstanceNum 2
}
:local NameTaken 1
:while ($NameTaken = 1) do={
    :set NameTaken 0
    :local CandName ("ubuntu-panel" . $InstanceNum)
    :local CandVeth ("veth-ubuntu" . $InstanceNum)
    :if ([:len [/container find name=$CandName]] > 0) do={ :set NameTaken 1 }
    :if ([:len [/interface veth find name=$CandVeth]] > 0) do={ :set NameTaken 1 }
    :if ($NameTaken = 1) do={ :set InstanceNum ($InstanceNum + 1) }
}
:local ContainerName ("ubuntu-panel" . $InstanceNum)
:local VethName ("veth-ubuntu" . $InstanceNum)
:put ("    new instance: container=" . $ContainerName . " veth=" . $VethName . " (existing containers are left untouched)")
# انتخاب اولین ساب‌نت آزاد؛ نمونه‌های قبلی ساب‌نت‌های قبلی را اشغال کرده‌اند و خودکار رد می‌شوند:
:put "    scanning for a FREE 172.x.0.0/24 subnet (checking /ip address, veth, ip pool, routes)..."
:local ChosenSubnet ""
:local TryOctet 28
:while (($ChosenSubnet = "") and ($TryOctet <= 80)) do={
    :local Cand ("172." . $TryOctet . ".0")
    :local Busy 0
    :local CandPrefix ($Cand . ".")
    :local CandPrefixLen [:len $CandPrefix]
    :foreach aId in=[/ip address find] do={
        :local aVal [/ip address get $aId address]
        :if ([:pick $aVal 0 $CandPrefixLen] = $CandPrefix) do={ :set Busy 1 }
    }
    :foreach vId in=[/interface veth find] do={
        :local vVal [/interface veth get $vId address]
        :if ([:pick $vVal 0 $CandPrefixLen] = $CandPrefix) do={ :set Busy 1 }
    }
    :foreach pId in=[/ip pool find] do={
        :local pVal [/ip pool get $pId ranges]
        :if ([:pick $pVal 0 $CandPrefixLen] = $CandPrefix) do={ :set Busy 1 }
    }
    :foreach rId in=[/ip route find] do={
        :local rVal [/ip route get $rId dst-address]
        :if ([:pick $rVal 0 $CandPrefixLen] = $CandPrefix) do={ :set Busy 1 }
    }
    :if ($Busy = 0) do={
        :set ChosenSubnet $Cand
    } else={
        :put ("    - " . $Cand . ".0/24 is already used -> skipped")
    }
    :set TryOctet ($TryOctet + 1)
}
:if ($ChosenSubnet = "") do={ :error "PREFLIGHT FAILED: no free 172.28-80.0/24 subnet found. Free a subnet manually or change the scan range (TryOctet) in this script." }
:set ContainerSubnet $ChosenSubnet
:set UbuntuAddr ($ChosenSubnet . ".2")
:set GatewayAddr ($ChosenSubnet . ".1")
:put ("    chosen FREE subnet: " . $ChosenSubnet . ".0/24 (Ubuntu: " . $UbuntuAddr . ", gateway: " . $GatewayAddr . ")")
:local UbuntuAddrCidr ($UbuntuAddr . "/24")
:local GatewayAddrCidr ($GatewayAddr . "/24")
:local Subnet24 ($ContainerSubnet . ".0/24")
:local GwComment ("ubuntu" . $InstanceNum . "-gw")
:local OutComment ("ubuntu" . $InstanceNum . "-out")
:local SshComment ("ubuntu" . $InstanceNum . "-ssh")
:local FwdComment ("ubuntu" . $InstanceNum . "-ssh-fwd")
:local FwdBackComment ("ubuntu" . $InstanceNum . "-ssh-fwd-back")
:local InstanceComment ("Ubuntu container #" . $InstanceNum)

# چک دیسک: اگر دیسک خواسته‌شده پیدا نشد، به فایل‌سیستم ریشه روتر برمی‌گردیم (با هشدار):
:if ($DiskName != "") do={
    :local DiskFound 0
    :do {
        :foreach di in=[/disk find] do={
            :do { :if ([/disk get $di name] = $DiskName) do={ :set DiskFound 1 } } on-error={}
        }
    } on-error={ :set DiskFound -1 }
    :if ($DiskFound != 1) do={
        :if ($DiskFound = 0) do={ :put ("    WARNING: disk '" . $DiskName . "' not found in /disk/print; falling back to router root filesystem. Check /disk/print and DiskName in the script if you meant an external disk.") }
        :if ($DiskFound = -1) do={ :put "    WARNING: /disk check failed; falling back to router root filesystem." }
        :set DiskName ""
        :set DiskPrefix "/"
        :set RootDir "/ubuntu-panel"
        :set TmpDir "/ubuntu-pull-tmp"
        :set BootstrapDir "/ubuntu-bootstrap"
    } else={
        :put ("    disk '" . $DiskName . "' found")
    }
}
:set RootDir ($DiskPrefix . "ubuntu-panel-" . $InstanceNum)
:put ("    container files: root-dir=" . $RootDir . " tmpdir=" . $TmpDir)
:put ("    instance summary: " . $ContainerName . " ip=" . $UbuntuAddr . " gateway=" . $GatewayAddr)
:put "PREFLIGHT OK -> proceeding with installation..."
:put "================================================================"

# ---------- گام ۳) DNS و NTP و دانلود اسکریپت bootstrap داخل Ubuntu ----------
:do { /ip dns set servers=1.1.1.1,8.8.8.8 allow-remote-requests=yes } on-error={ :put "    /ip dns set failed (already set ?)" }
:do { /system ntp client set enabled=yes servers=pool.ntp.org,1.pool.ntp.org } on-error={ :put "    NTP client set failed (optional)." }
:put "[1/4] Downloading Ubuntu bootstrap script..."
# نکته: آدرس دانلود bootstrap عمداً لینک ثابتِ یک کامیت است نه شاخه main؛ CDN شاخه main روی بعضی روترها عقب می‌ماند
# و bootstrap قدیمی (بدون فیکس‌های SSH) می‌آورد (میدانی تأیید شد). بعد از هر تغییر bootstrap، این پین را در کامیت بعدی بالا ببرید.
:local BootstrapPath ($BootstrapDir . "/bootstrap.sh")
:do {
    /tool fetch url="https://raw.githubusercontent.com/khkhhasan/ubunto-on-mikrotik/3466d19ecc80eab18e2c9aa8115a7fa0ffe19def/bootstrap.sh" dst-path=$BootstrapPath check-certificate=no
} on-error={ :error "Failed to download bootstrap.sh - check internet/DNS on the router and try again." }

# ---------- گام ۴) شبکه veth + NAT (داخلی و دسترسی خارجی SSH) ----------
:put "[2/4] Creating veth, gateway address and NAT rules..."
:if ([:len [/interface veth find name=$VethName]] = 0) do={
    /interface veth add name=$VethName address=$UbuntuAddrCidr gateway=$GatewayAddr
}
:if ([:len [/ip address find interface=$VethName]] = 0) do={
    /ip address add address=$GatewayAddrCidr interface=$VethName comment="$GwComment"
}
:if ([:len [/ip firewall nat find comment="$OutComment"]] = 0) do={
    /ip firewall nat add chain=srcnat action=masquerade src-address=$Subnet24 comment="$OutComment"
}
:do { /ip firewall nat set [find comment="$OutComment"] src-address=$Subnet24 } on-error={}
:local WanInterface "ether1"
:do {
    :set WanInterface [/ip route get [find dst-address=0.0.0.0/0 active=yes] interface]
} on-error={ :set WanInterface "ether1" }
:put ("    WAN interface (default route): " . $WanInterface)
# ضد تداخل پورت خارجی: هر نمونه Ubuntu پورت آزاد خودش را می‌گیرد
# (نمونه اول 2222، نمونه بعدی 2223، ...؛ پورت‌های گرفته‌شده توسط NATهای دیگر هم رد می‌شوند):
:local portTries 0
:while (([:len [/ip firewall nat find chain=dstnat dst-port=$SshExternalPort]] > 0) and ($portTries < 50)) do={
    :put ("    external SSH port " . $SshExternalPort . " already used by another NAT rule -> trying the next free port")
    :set SshExternalPort ($SshExternalPort + 1)
    :set portTries ($portTries + 1)
}
:if ($portTries > 0) do={ :put ("    chosen free external SSH port: " . $SshExternalPort) }
:if ([:len [/ip firewall nat find comment="$SshComment"]] = 0) do={
    /ip firewall nat add chain=dstnat in-interface=$WanInterface dst-port=$SshExternalPort protocol=tcp action=dst-nat to-addresses=$UbuntuAddr to-ports=22 comment="$SshComment"
}
:do { /ip firewall nat set [find comment="$SshComment"] in-interface=$WanInterface dst-port=$SshExternalPort to-addresses=$UbuntuAddr } on-error={}
:if ([:len [/ip firewall filter find comment="$FwdComment"]] = 0) do={
    :do { /ip firewall filter add place-before=0 chain=forward action=accept protocol=tcp dst-address=$UbuntuAddr dst-port=22 comment="$FwdComment" } on-error={ /ip firewall filter add chain=forward action=accept protocol=tcp dst-address=$UbuntuAddr dst-port=22 comment="$FwdComment" }
}
:do { /ip firewall filter set [find comment="$FwdComment"] dst-address=$UbuntuAddr } on-error={}
:if ([:len [/ip firewall filter find comment="$FwdBackComment"]] = 0) do={
    :do { /ip firewall filter add place-before=0 chain=forward action=accept protocol=tcp src-address=$UbuntuAddr src-port=22 connection-state=established,related comment="$FwdBackComment" } on-error={ /ip firewall filter add chain=forward action=accept protocol=tcp src-address=$UbuntuAddr src-port=22 connection-state=established,related comment="$FwdBackComment" }
}
:do { /ip firewall filter set [find comment="$FwdBackComment"] src-address=$UbuntuAddr } on-error={}

# ---------- گام ۵) ساخت کانتینر Ubuntu ----------
:put "[3/4] Preparing container definition (image pull may take several minutes)..."
:do { /container config set registry-url=https://registry-1.docker.io tmpdir=$TmpDir } on-error={ :put "    /container config set failed (check tmpdir path)." }

# سینتکس envs/mounts در نسخه‌های مختلف RouterOS 7 فرق دارد:
#   /container/envs و mounts: در قدیمی‌ها name=، از 7.20 به بعد list=
#   /container/add: قدیمی‌ها envlist= و mounts=، جدیدها envlists= و mountlists=
# پس اول با :parse (فقط تست سینتکس، بدون اجرا) نسخهٔ خود روتر را تشخیص می‌دهیم
# و بعد دستورهای واقعی را با همان سینتکس می‌سازیم و اجرا می‌کنیم (:parse روی متن دستور):
:local RootPwEnv $UbuntuRootPassword
:if ($RootPwEnv = "") do={ :set RootPwEnv "AUTO" }
:global UhttpRootPw $RootPwEnv
:global UhttpBootstrapSrc $BootstrapDir
:global UhttpRootDir $RootDir
:global UhttpImage $UbuntuImage
:global UhttpContainerName $ContainerName
:global UhttpVethName $VethName
:global UhttpInstanceComment $InstanceComment
:global UhttpEnvListName ("ubuntu-panel-env" . $InstanceNum)

:local EnvsParam "list"
:do { :local probe1 [:parse "/container/envs/add list=ubuntu-panel-env key=UBUNTU_ROOT_PASSWORD value=probe"] } on-error={ :set EnvsParam "name" }
:local MountsParam "list"
:do { :local probe2 [:parse "/container/mounts/add list=ubuntu-bootstrap src=probe dst=/bootstrap mode=ro"] } on-error={ :set MountsParam "name" }
:put ("    container syntax probe: envs=" . $EnvsParam . " mounts=" . $MountsParam)

:local envAddCmd ("/container/envs/add " . $EnvsParam . "=" . $UhttpEnvListName . " key=UBUNTU_ROOT_PASSWORD value=\"$UhttpRootPw\"")
:do { [:parse $envAddCmd] } on-error={}
:local envSetCmd ("/container/envs/set [find " . $EnvsParam . "=" . $UhttpEnvListName . "] key=UBUNTU_ROOT_PASSWORD value=\"$UhttpRootPw\"")
:do { [:parse $envSetCmd] } on-error={}
:local envFindCmd ("/container/envs/find " . $EnvsParam . "=" . $UhttpEnvListName)
:if ([:len [:parse $envFindCmd]] = 0) do={ :error ("envs entry " . $UhttpEnvListName . " could not be created; check /container envs print and your RouterOS version syntax") }
:put ("    container envs entry " . $UhttpEnvListName . " ready")

:local mountAddCmd ("/container/mounts/add " . $MountsParam . "=ubuntu-bootstrap src=$UhttpBootstrapSrc dst=/bootstrap mode=ro")
:do { [:parse $mountAddCmd] } on-error={}
# اصلاح src/dst/mode ورودی موجود (ممکن است از اجرای قبلی با مسیر نسبی مانده باشد و داخل کانتینر resolve نشود):
:local mountSetCmd ("/container/mounts/set [find " . $MountsParam . "=ubuntu-bootstrap] src=" . $UhttpBootstrapSrc . " dst=/bootstrap mode=ro")
:do { [:parse $mountSetCmd] } on-error={}
:local mountFindCmd ("/container/mounts/find " . $MountsParam . "=ubuntu-bootstrap")
:if ([:len [:parse $mountFindCmd]] = 0) do={ :error "mounts entry ubuntu-bootstrap could not be created; check /container mounts print and your RouterOS version syntax" }
:put "    container mounts entry ubuntu-bootstrap ready"
:local ContEnvParam "envlists"
:do { :local probe3 [:parse "/container/add envlists=ubuntu-panel-env"] } on-error={ :set ContEnvParam "envlist" }
:local ContMountParam "mountlists"
:do { :local probe4 [:parse "/container/add mountlists=ubuntu-bootstrap"] } on-error={ :set ContMountParam "mounts" }
:put ("    container add params: " . $ContEnvParam . "=... " . $ContMountParam . "=...")

:if ([:len [/container find name=$ContainerName]] = 0) do={
    :local contCmd ("/container/add name=" . $UhttpContainerName . " remote-image=" . $UhttpImage . " interface=" . $UhttpVethName . " root-dir=\"$UhttpRootDir\" " . $ContEnvParam . "=" . $UhttpEnvListName . " " . $ContMountParam . "=ubuntu-bootstrap logging=yes start-on-boot=yes cmd=\"/bin/bash /bootstrap/bootstrap.sh\" comment=\"$UhttpInstanceComment\"")
    :do { [:parse $contCmd] } on-error={ :error "failed to add container; check /log print for details" }
    :local tries 0
    # نکته نسخه‌ها: از RouterOS 7.20 پراپرتی status حذف شده و get ... status خطای value-name می‌دهد؛
    # پس کل رکورد کانتینر خوانده می‌شود و وضعیت از فلگ‌ها ساخته می‌شود (در نسخه‌های قدیمی رشتهٔ status هست).
    :local cstate ""
    :local cfind [/container find name=$ContainerName]
    :local cid ""
    :foreach cx in=$cfind do={ :if ($cid = "") do={ :set cid $cx } }
    :if ($cid != "") do={
        :local cinfo [/container get $cid]
        :if (([:typeof ($cinfo->"status")] = "str") and ([:len ($cinfo->"status")] > 0)) do={
            :set cstate ($cinfo->"status")
        } else={
            :if (($cinfo->"stopped") = true) do={ :set cstate "stopped" }
            :if (($cinfo->"running") = true) do={ :set cstate "running" }
            :if (($cinfo->"extracting") = true) do={ :set cstate "extracting" }
            :if (($cinfo->"error") = true) do={ :set cstate "error" }
        }
    }
    :while (($tries < 180) and ($cstate = "extracting")) do={
        :set tries ($tries + 1)
        :delay 10s
        :set cfind [/container find name=$ContainerName]
        :set cid ""
        :foreach cx in=$cfind do={ :if ($cid = "") do={ :set cid $cx } }
        :if ($cid != "") do={
            :local cinfo [/container get $cid]
            :if (([:typeof ($cinfo->"status")] = "str") and ([:len ($cinfo->"status")] > 0)) do={
                :set cstate ($cinfo->"status")
            } else={
                :set cstate ""
                :if (($cinfo->"stopped") = true) do={ :set cstate "stopped" }
                :if (($cinfo->"running") = true) do={ :set cstate "running" }
                :if (($cinfo->"extracting") = true) do={ :set cstate "extracting" }
                :if (($cinfo->"error") = true) do={ :set cstate "error" }
            }
        }
        :if (($tries % 6) = 0) do={ :put ("    extracting image... (" . $tries . " x 10s)") }
    }
    :put ("    image state: " . $cstate)
} else={
    :put ("    container " . $ContainerName . " already exists; reusing it.")
    /container set $ContainerName start-on-boot=yes logging=yes
}

# ---------- گام ۶) استارت کانتینر ----------
:put "[4/4] Starting container (first boot: VPS tools + bot prerequisites + SSH; Ubuntu only, no bot panel)..."
    :local cstate2 ""
    :local cfind2 [/container find name=$ContainerName]
    :local cid2 ""
    :foreach cx2 in=$cfind2 do={ :if ($cid2 = "") do={ :set cid2 $cx2 } }
    :if ($cid2 != "") do={
        :local cinfo2 [/container get $cid2]
        :if (([:typeof ($cinfo2->"status")] = "str") and ([:len ($cinfo2->"status")] > 0)) do={
            :set cstate2 ($cinfo2->"status")
        } else={
            :if (($cinfo2->"stopped") = true) do={ :set cstate2 "stopped" }
            :if (($cinfo2->"running") = true) do={ :set cstate2 "running" }
            :if (($cinfo2->"extracting") = true) do={ :set cstate2 "extracting" }
            :if (($cinfo2->"error") = true) do={ :set cstate2 "error" }
        }
    }
    :if ($cstate2 = "error") do={ :error "container image download/extract FAILED - check /log print (search 'container'), eliminate the cause, remove this container, then re-run this script." }
    :if ($cstate2 != "running") do={
        /container start $ContainerName
    }
:put "================================================================"
:put "DONE. Container is starting; watch its bootstrap log:"
:put "    /log print where message~\"UBUNTU-BOOTSTRAP\""
:put "  (wait for 'sshd started'; for an AUTO password search UBUNTU-SSH in the same output)"
:put ("External SSH:  ssh -p " . $SshExternalPort . " root@<YOUR-ROUTER-PUBLIC-IP>")
:put ("Management:    /container print   |   /container stop|start " . $ContainerName)
:put "Ubuntu only: the VPN bot panel is NOT installed automatically."
:put ("Each run creates a NEW numbered Ubuntu (" . $ContainerName . ", ip " . $UbuntuAddr . ", ssh port " . $SshExternalPort . ");")
:put "previous containers are never reused or overwritten - run this script again"
:put "any time to add another Ubuntu with its own free subnet and SSH port."
:put "================================================================"

}

}

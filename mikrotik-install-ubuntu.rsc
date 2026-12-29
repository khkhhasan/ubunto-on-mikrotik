# =====================================================================
#  Ubuntu روی MikroTik (CHR یا هر دستگاه RouterOS 7.21+ دارای Container)
#  فقط Ubuntu بالا می‌آید (با پیش‌نیازها و SSH روت)؛ پنل ربات نصب نمی‌شود.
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
#
#  قبل از هر نصب، بررسی اولیه (preflight) انجام می‌شود:
#    - کانتینرها و vethهای موجود چاپ می‌شوند؛ اگر ubuntu-panel قبلی (همین
#      اسکریپت) باشد همان reuse می‌شود و دوباره ساخته نمی‌شود؛ کانتینرهای
#      دیگر دست‌نخورده می‌مانند.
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
#   "AUTO"  = رمز قوی تصادفی ساخته می‌شود و یک‌بار در لاگ روتر چاپ می‌شود
#             (لاگ: دستور /log/print — دنبال UBUNTU-SSH بگردید، همان اول کار ذخیره‌اش کنید)
#   یا یک رمز دلخواه خودتان بگذارید، مثلاً: "MyStrongPass123!"
:local UbuntuRootPassword "AUTO"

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

# ---------- گام ۰) بررسی اولیه: کانتینر/veth موجود + انتخاب ساب‌نت خالی (ضد تداخل IP) ----------
:put "================================================================"
:put "PREFLIGHT CHECK (before installing anything):"
:put ("    containers found: " . [:len [/container find]])
:foreach ci in=[/container find] do={
    :put ("    - container " . [/container print get $ci name] . " interface=" . [/container print get $ci interface] . " status=" . [/container print get $ci status])
}
:put ("    veth interfaces found: " . [:len [/interface veth find]])
:foreach vi in=[/interface veth find] do={
    :put ("    - veth " . [/interface veth get $vi name] . " address=" . [/interface veth get $vi address])
}
# اگر نصب قبلی همین اسکریپت هست (ubuntu-panel یا veth-ubuntu)، ساب‌نت خودش را reuse کن:
:local OwnVethName ""
:if ([:len [/container find name=ubuntu-panel]] > 0) do={
    :set OwnVethName [/container print get [find name=ubuntu-panel] interface]
}
:if (($OwnVethName = "") and ([:len [/interface veth find name=veth-ubuntu]] > 0)) do={
    :set OwnVethName "veth-ubuntu"
}
:local OwnSubnetFound 0
:if ($OwnVethName != "") do={
    :local OwnAddr [/interface veth get $OwnVethName address]
    :if ([:len $OwnAddr] > 5) do={
        :local SlashPos [:find $OwnAddr "/"]
        :local OwnIP $OwnAddr
        :if ($SlashPos > 0) do={ :set OwnIP [:pick $OwnAddr 0 $SlashPos] }
        :local i0 0
        :local lastDot 0
        :while ($i0 < [:len $OwnIP]) do={
            :if ([:pick $OwnIP $i0 ($i0 + 1)] = ".") do={ :set lastDot $i0 }
            :set i0 ($i0 + 1)
        }
        :if ($lastDot > 0) do={
            :local OwnNet [:pick $OwnIP 0 $lastDot]
            :set ContainerSubnet $OwnNet
            :set UbuntuAddr $OwnIP
            :set GatewayAddr ($OwnNet . ".1")
            :set OwnSubnetFound 1
            :put ("    existing ubuntu-panel/veth found (" . $OwnVethName . " -> " . $OwnIP . "); reusing its subnet " . $OwnNet . ".0/24, nothing duplicated")
        }
    }
    :if ($OwnSubnetFound = 0) do={
        :put ("    existing " . $OwnVethName . " found but without a static IPv4 address; keeping preferred subnet " . $ContainerSubnet . ".0/24")
    }
}
# اگر نصب قبلی خودمان نیست، اولین ساب‌نت آزاد را از 172.28.0.0/24 به بالا پیدا کن:
:if ($OwnSubnetFound = 0) do={
    :put "    scanning for a FREE 172.x.0.0/24 subnet (checking /ip address, veth, ip pool, routes)..."
    :local ChosenSubnet ""
    :local TryOctet 28
    :while (($ChosenSubnet = "") and ($TryOctet <= 80)) do={
        :local Cand ("172." . $TryOctet . ".0")
        :local Busy 0
        :if ([:len [/ip address find address~("^" . $Cand . ".")]] > 0) do={ :set Busy 1 }
        :if ([:len [/interface veth find address~("^" . $Cand . ".")]] > 0) do={ :set Busy 1 }
        :if ([:len [/ip pool find ranges~("^" . $Cand . ".")]] > 0) do={ :set Busy 1 }
        :if ([:len [/ip route find dst-address~("^" . $Cand . ".")]] > 0) do={ :set Busy 1 }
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
}
# چک دیسک: اگر دیسک خواسته‌شده پیدا نشد، به فایل‌سیستم ریشه روتر برمی‌گردیم (با هشدار):
:if ($DiskName != "") do={
    :if ([:len [/disk find name=$DiskName]] = 0) do={
        :put ("    WARNING: disk '" . $DiskName . "' not found in /disk/print; falling back to router root filesystem. Check /disk/print and DiskName in the script if you meant an external disk.")
        :set DiskName ""
        :set DiskPrefix ""
        :set RootDir "ubuntu-panel"
        :set TmpDir "ubuntu-pull-tmp"
        :set BootstrapDir "ubuntu-bootstrap"
    } else={
        :put ("    disk '" . $DiskName . "' found")
    }
}
:put ("    container files: root-dir=" . $RootDir . " tmpdir=" . $TmpDir)
:put "PREFLIGHT OK -> proceeding with installation..."
:put "================================================================"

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
# ضد تداخل پورت خارجی: اگر قانون ubuntu-ssh قبلی هست همان پورتش reuse می‌شود،
# وگرنه اگر پورت گرفته‌شده است، پورت آزاد بعدی انتخاب می‌شود:
:if ([:len [/ip firewall nat find comment="ubuntu-ssh"]] > 0) do={
    :set SshExternalPort [/ip firewall nat get [find comment="ubuntu-ssh"] dst-port]
    :put ("    existing ubuntu-ssh NAT rule found; reusing its external port " . $SshExternalPort)
} else={
    :local portTries 0
    :while (([:len [/ip firewall nat find chain=dstnat dst-port=$SshExternalPort]] > 0) and ($portTries < 50)) do={
        :put ("    external SSH port " . $SshExternalPort . " already used by another NAT rule -> trying the next free port")
        :set SshExternalPort ($SshExternalPort + 1)
        :set portTries ($portTries + 1)
    }
    :if ($portTries > 0) do={ :put ("    chosen free external SSH port: " . $SshExternalPort) }
}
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
:if ([:len [/container envs find list=ubuntu-panel-env]] = 0) do={
    /container envs add list=ubuntu-panel-env key=UBUNTU_ROOT_PASSWORD value="$RootPwEnv"
}
:if ([:len [/container mounts find list=ubuntu-bootstrap]] = 0) do={
    /container mounts add list=ubuntu-bootstrap src="$BootstrapDir" dst=/bootstrap mode=ro
}

:if ([:len [/container find name=ubuntu-panel]] = 0) do={
    /container add name=ubuntu-panel remote-image=$UbuntuImage interface=veth-ubuntu root-dir="$RootDir" envlists=ubuntu-panel-env mountlists=ubuntu-bootstrap logging=yes start-on-boot=yes cmd="/bin/bash /bootstrap/bootstrap.sh" comment="Ubuntu container"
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
:put "[6/6] Starting container (first boot: VPS tools + bot prerequisites + SSH; Ubuntu only, no bot panel)..."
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
:put "Ubuntu only: the VPN bot panel is NOT installed automatically."
:put "If ubuntu-panel already existed it was reused (not duplicated); to apply the"
:put "latest bootstrap.sh run: /container stop ubuntu-panel  then  /container start ubuntu-panel"
:put "================================================================"

}

}

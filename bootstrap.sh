#!/usr/bin/env bash
# =====================================================================
#  Bootstrap اوبونتو داخل کانتینر MikroTik
#  مثل یک VPS کامل (بدون نصب خود ربات): Ubuntu آماده کار با ابزارهای
#  استاندارد سرور + همه پیش‌نیازهای نصب پنل ربات.
#  این اسکریپت به‌عنوان دستور اصلی کانتینر (cmd) اجرا می‌شود:
#    /bin/bash /bootstrap/bootstrap.sh
#  کارها به‌صورت خودکار و idempotent (قابل تکرار در هر استارت کانتینر):
#    ۱) فیکس DNS در صورت خالی بودن resolv.conf
#    ۲) apt update (+ آپگرید و تلاش با IPv4 اجباری اگر لازم شد) و نصب:
#       - گروه حیاتیِ پیش‌نیازهای پنل: git, curl, tar, ca-certificates,
#         python3, python3-venv, python3-pip, supervisor, openssh-server و...
#       - گروه VPS: vim, tmux, htop, ابزار شبکه، build-essential, cron,
#         unattended-upgrades و...
#    ۳) منطقه زمانی Asia/Tehran، هاست‌نیم، لوکیل en_US.UTF-8، MOTD و aliasهای root
#    ۴) فعال‌سازی SSH با ورود root (رمز از UBUNTU_ROOT_PASSWORD؛ AUTO یعنی
#       رمز تصادفی یک‌باره که در لاگ روتر چاپ و در /root/.ubuntu-root-password ذخیره می‌شود)
#    ۵) استارت cron + زمان‌بندی آپدیت امنیتی خودکار روزانه
#    ۶) زنده نگه‌داشتن کانتینر با sleep infinity
#  نکته: پنل ربات در این اسکریپت نصب نمی‌شود؛ این ریپو فقط Ubuntu را بالا می‌آورد.
# =====================================================================
export DEBIAN_FRONTEND=noninteractive
export PYTHONUNBUFFERED=1
# در کانتینر MikroTik ممکن است umask به ارث رسیده 000 باشد و دایرکتوری‌ها 777 ساخته شوند
# (علت میدانی: sshd با خطای "/run/sshd must be owned by root and not group or world-writable" بالا نمی‌آمد)
umask 022

log() { echo "UBUNTU-BOOTSTRAP: $*"; }

log "start (hostname=$(hostname 2>/dev/null || echo ?), date=$(date '+%F %T %Z' 2>/dev/null || echo '?'))"

# ---------- ۱) DNS ----------
if ! grep -q '^nameserver' /etc/resolv.conf 2>/dev/null; then
    printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' >/etc/resolv.conf 2>/dev/null || true
    log "resolv.conf was empty -> set 1.1.1.1 / 8.8.8.8"
fi

# ---------- ۲) آپدیت apt و نصب پکیج‌ها (فقط وقتی چیزی کم است؛ fast boot در استارت‌های بعدی) ----------
need_apt=0
[ -x /usr/sbin/sshd ] || need_apt=1
dpkg -s python3-venv >/dev/null 2>&1 || need_apt=1
dpkg -s ca-certificates >/dev/null 2>&1 || need_apt=1
command -v git >/dev/null 2>&1 || need_apt=1
command -v curl >/dev/null 2>&1 || need_apt=1
command -v supervisord >/dev/null 2>&1 || need_apt=1
command -v htop >/dev/null 2>&1 || need_apt=1
command -v vim >/dev/null 2>&1 || need_apt=1
command -v tmux >/dev/null 2>&1 || need_apt=1
[ -x /usr/sbin/cron ] || need_apt=1

if [ "$need_apt" = 1 ]; then
    log "apt update + upgrade + installing VPS tools and bot prerequisites (first boot or missing pieces)..."
    : >/tmp/bootstrap-apt.log
    if ! apt-get update -qq >>/tmp/bootstrap-apt.log 2>&1; then
        log "apt update failed/timed out -> retrying with forced IPv4"
        printf 'Acquire::ForceIPv4 "true";\n' >/etc/apt/apt.conf.d/99bootstrap-force-ipv4 2>/dev/null || true
        apt-get update -qq >>/tmp/bootstrap-apt.log 2>&1 || log "WARNING: apt update still failing; see /tmp/bootstrap-apt.log"
    fi
    apt-get -y -qq upgrade >>/tmp/bootstrap-apt.log 2>&1 || log "WARNING: apt upgrade had issues; continuing to install"

    # گروه حیاتی: دقیقاً پیش‌نیازهای install.sh رسمی پنل + پایه‌های سرور
    apt-get install -y -qq --no-install-recommends \
        ca-certificates curl git tar python3 python3-venv python3-pip \
        supervisor openssh-server software-properties-common \
        sudo tzdata procps \
        >>/tmp/bootstrap-apt.log 2>&1 \
      || { log "WARNING: critical prerequisites install FAILED; last lines of /tmp/bootstrap-apt.log:"; tail -n 40 /tmp/bootstrap-apt.log; }

    # گروه VPS: ابزارهای استاندارد یک سرور VPS کامل (اگر یکی نصب نشد، Ubuntu باز هم بالا می‌آید)
    apt-get install -y -qq --no-install-recommends \
        wget vim nano tmux htop less unzip zip gnupg lsb-release apt-transport-https \
        build-essential python3-dev libffi-dev libssl-dev \
        cron locales unattended-upgrades \
        iproute2 iputils-ping bind9-dnsutils net-tools whois traceroute mtr-tiny tcpdump \
        lsof sysstat psmisc sqlite3 jq rsync ncdu \
        >>/tmp/bootstrap-apt.log 2>&1 \
      || log "WARNING: some VPS extra tools failed to install; Ubuntu is still up. See /tmp/bootstrap-apt.log"
else
    log "VPS tools and prerequisites already present; skipping apt (fast boot)"
fi

# ---------- ۳) حس‌وحال VPS: تایم‌زون تهران، هاست‌نیم، لوکیل، MOTD، alias ----------
if [ -e /usr/share/zoneinfo/Asia/Tehran ]; then
    ln -sf /usr/share/zoneinfo/Asia/Tehran /etc/localtime 2>/dev/null || true
    echo "Asia/Tehran" >/etc/timezone 2>/dev/null || true
fi
echo "ubuntu" >/etc/hostname 2>/dev/null || true
hostname ubuntu 2>/dev/null || true

if command -v locale-gen >/dev/null 2>&1 && ! locale -a 2>/dev/null | grep -qi '^en_US\.utf8$'; then
    locale-gen en_US.UTF-8 >>/tmp/bootstrap-apt.log 2>&1 || true
fi
command -v update-locale >/dev/null 2>&1 && update-locale LANG=en_US.UTF-8 >/dev/null 2>&1 || true

cat >/etc/motd <<'EOF'
Ubuntu on MikroTik — VPS-style container (panel prerequisites ready, bot NOT auto-installed)
SSH: root login on port 22 | Tools: tmux htop vim curl git python3 supervisor cron ...
EOF

if ! grep -q "ubunto-on-mikrotik aliases" /root/.bashrc 2>/dev/null; then
    cat >>/root/.bashrc <<'EOF'
# ubunto-on-mikrotik aliases
alias ll='ls -alF'
alias la='ls -A'
alias ports='ss -tulpn'
alias mem='free -h'
alias ..='cd ..'
EOF
fi

# ---------- ۴) SSH با root ----------
mkdir -p /run/sshd
chmod 755 /run/sshd 2>/dev/null || true
chown root:root /run/sshd 2>/dev/null || true
ssh-keygen -A >/dev/null 2>&1 || true
# drop-in مخصوص سرور (قبل از تنظیمات اصلی خوانده می‌شود و ورود root با رمز را باز می‌کند)
if [ -d /etc/ssh/sshd_config.d ]; then
    cat >/etc/ssh/sshd_config.d/99-panel.conf <<'EOF'
PermitRootLogin yes
PasswordAuthentication yes
PubkeyAuthentication yes
Port 22
UsePAM no
AddressFamily inet
ListenAddress 0.0.0.0
EOF
    # اگر Include در sshd_config نباشد، تنظیمات را مستقیم به فایل اصلی هم اضافه می‌کنیم
    grep -q '^Include /etc/ssh/sshd_config.d' /etc/ssh/sshd_config 2>/dev/null \
      || printf '\nInclude /etc/ssh/sshd_config.d/*.conf\nPermitRootLogin yes\nPasswordAuthentication yes\n' >>/etc/ssh/sshd_config
fi

# رمز root: مقدار صریح از env، یا AUTO (ساخت یک‌باره و ذخیره برای استارت‌های بعدی)
ROOTPW=""
case "${UBUNTU_ROOT_PASSWORD:-AUTO}" in
    AUTO|not-set|"")
        if [ -f /root/.ubuntu-root-password ]; then
            ROOTPW="$(cat /root/.ubuntu-root-password 2>/dev/null)"
        fi
        if [ -z "$ROOTPW" ]; then
            ROOTPW="$(head -c 18 /dev/urandom | base64 | tr -d '\n')"
            printf '%s' "$ROOTPW" >/root/.ubuntu-root-password
            chmod 600 /root/.ubuntu-root-password
            log "UBUNTU-SSH root password (AUTO-generated, save it now!): $ROOTPW"
            log "UBUNTU-SSH same password stored in /root/.ubuntu-root-password inside the container"
        fi
        ;;
    *)
        ROOTPW="$UBUNTU_ROOT_PASSWORD"
        ;;
esac
if [ -n "$ROOTPW" ]; then
    printf 'root:%s\n' "$ROOTPW" | chpasswd && log "root password set"
fi

# استارت سرویس‌های سروری بدون systemd: sshd و cron
mkdir -p /run/sshd
chmod 755 /run/sshd 2>/dev/null || true
chown root:root /run/sshd 2>/dev/null || true
if [ ! -x /usr/sbin/sshd ]; then
    log "sshd binary missing -> installing openssh-server..."
    apt-get install -y -qq --no-install-recommends openssh-server >>/tmp/bootstrap-apt.log 2>&1 || log "WARNING: openssh-server install failed; see /tmp/bootstrap-apt.log"
fi
ssh-keygen -A >/dev/null 2>&1 || true
id -u sshd >/dev/null 2>&1 || useradd -r -M -d /run/sshd -s /usr/sbin/nologin sshd 2>/dev/null || true
sshd_running() { pgrep -x sshd >/dev/null 2>&1 || pidof sshd >/dev/null 2>&1; }
: >/tmp/sshd-start.log
if sshd_running; then
    log "sshd already running"
else
    if /usr/sbin/sshd -t 2>>/tmp/sshd-start.log; then
        log "sshd config test OK"
    else
        log "WARNING: sshd config test failed (details below)"
    fi
    service ssh start >>/tmp/sshd-start.log 2>&1 || true
    sleep 1
    if ! sshd_running; then
        /etc/init.d/ssh start >>/tmp/sshd-start.log 2>&1 || true
        sleep 1
    fi
    if ! sshd_running; then
        /usr/sbin/sshd -E /tmp/sshd-start.log 2>>/tmp/sshd-start.log || true
        sleep 1
    fi
    if sshd_running; then
        log "sshd started (port 22, root login enabled)"
    else
        log "WARNING: sshd did not start; trying dropbear as SSH fallback..."
        if apt-get install -y -qq --no-install-recommends dropbear-bin >>/tmp/bootstrap-apt.log 2>&1 && [ -x /usr/sbin/dropbear ]; then
            /usr/sbin/dropbear -p 22 -R >>/tmp/sshd-start.log 2>&1 || true
            sleep 1
            if pgrep -x dropbear >/dev/null 2>&1 || pidof dropbear >/dev/null 2>&1; then
                log "dropbear SSH fallback started (port 22, root login enabled)"
            else
                log "WARNING: dropbear fallback also failed"
            fi
        else
            log "WARNING: dropbear-bin install failed; see /tmp/bootstrap-apt.log"
        fi
        [ -s /tmp/sshd-start.log ] && log "ssh start errors: $(tail -n 20 /tmp/sshd-start.log)"
    fi
fi
if [ -x /usr/sbin/cron ]; then
    if pgrep -x cron >/dev/null 2>&1; then
        log "cron already running"
    else
        service cron start >/dev/null 2>&1 || /usr/sbin/cron || true
        pgrep -x cron >/dev/null 2>&1 && log "cron started" || log "WARNING: cron did not start"
    fi
fi

# آپدیت امنیتی خودکار روزانه (مثل VPSها)
if [ -x /usr/bin/unattended-upgrade ]; then
    printf '17 4 * * * root /usr/bin/unattended-upgrade --quiet >>/var/log/unattended-upgrades.log 2>&1\n' \
      >/etc/cron.d/vps-unattended-upgrade 2>/dev/null || true
    chmod 644 /etc/cron.d/vps-unattended-upgrade 2>/dev/null || true
fi

# ---------- ۵) زنده نگه داشتن کانتینر ----------
log "bootstrap done. Ubuntu VPS-style system is UP: tools + bot prerequisites installed, SSH root on port 22. (VPN bot panel is NOT installed by this repo.)"
log "keeping container alive (exec sleep infinity). Stop it from MikroTik: /container stop <this-container-name>"
exec sleep infinity

#!/usr/bin/env bash
# =====================================================================
#  Bootstrap اوبونتو داخل کانتینر MikroTik
#  این اسکریپت به‌عنوان دستور اصلی کانتینر (cmd) اجرا می‌شود:
#    /bin/bash /bootstrap/bootstrap.sh
#  کارها به‌صورت خودکار و idempotent (قابل تکرار در هر استارت کانتینر):
#    ۱) فیکس DNS در صورت خالی بودن resolv.conf
#    ۲) نصب پیش‌نیازهای apt پنل ربات (فقط دفعه اول / وقتی چیزی کم است)
#    ۳) فعال‌سازی SSH با ورود root (رمز از متغیر UBUNTU_ROOT_PASSWORD؛
#       مقدار AUTO یعنی رمز تصادفی یک‌بار ساخته و در لاگ روتر چاپ می‌شود
#       و در /root/.ubuntu-root-password ذخیره می‌شود)
#    ۴) نصب خودکار پنل ربات با install.sh رسمی (اگر توکن و آیدی مدیر در
#       متغیرها داده شده باشد)؛ روی supervisor اجرا می‌شود (کانتینر systemd ندارد)
#    ۵) مطمئن‌شدن از اجرا بودن supervisord و زنده نگه‌داشتن کانتینر با sleep infinity
# =====================================================================
export DEBIAN_FRONTEND=noninteractive
export PYTHONUNBUFFERED=1

BOT_DIR="${VPN_BOT_DIR:-/root/OPENVPN-SALE-BOT-2}"
log() { echo "UBUNTU-BOOTSTRAP: $*"; }

log "start (hostname=$(hostname 2>/dev/null || echo ?), date=$(date '+%F %T %Z' 2>/dev/null || echo '?'))"

# ---------- ۱) DNS ----------
if ! grep -q '^nameserver' /etc/resolv.conf 2>/dev/null; then
    printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' >/etc/resolv.conf 2>/dev/null || true
    log "resolv.conf was empty -> set 1.1.1.1 / 8.8.8.8"
fi

# ---------- ۲) پیش‌نیازهای apt (فقط وقتی چیزی کم است) ----------
need_apt=0
[ -x /usr/sbin/sshd ] || need_apt=1
[ -x "$BOT_DIR/.venv/bin/python" ] || need_apt=1
command -v git >/dev/null 2>&1 || need_apt=1
command -v curl >/dev/null 2>&1 || need_apt=1
command -v supervisord >/dev/null 2>&1 || need_apt=1

if [ "$need_apt" = 1 ]; then
    log "installing apt prerequisites (first boot or missing pieces)..."
    apt-get update -qq >/tmp/bootstrap-apt.log 2>&1 || apt-get update >>/tmp/bootstrap-apt.log 2>&1 || true
    # پیش‌نیازهای کامل پنل ربات + SSH + ابزارهای پایه
    apt-get install -y -qq --no-install-recommends \
        ca-certificates curl git python3 python3-venv python3-pip \
        supervisor openssh-server software-properties-common \
        iproute2 iputils-ping dnsutils nano sudo tzdata \
        >>/tmp/bootstrap-apt.log 2>&1 \
      || { log "WARNING: apt install failed; last lines of /tmp/bootstrap-apt.log:"; tail -n 40 /tmp/bootstrap-apt.log; }
else
    log "prerequisites already present; skipping apt (fast boot)"
fi

# ---------- ۳) SSH با root ----------
mkdir -p /run/sshd
ssh-keygen -A >/dev/null 2>&1 || true
# drop-in مخصوص پنل (قبل از تنظیمات اصلی خوانده می‌شود و ورود root با رمز را باز می‌کند)
if [ -d /etc/ssh/sshd_config.d ]; then
    cat >/etc/ssh/sshd_config.d/99-panel.conf <<'EOF'
PermitRootLogin yes
PasswordAuthentication yes
PubkeyAuthentication yes
Port 22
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

# استارت sshd (در کانتینر systemd نیست؛ مستقیم اجرا می‌شود)
if pgrep -x sshd >/dev/null 2>&1; then
    log "sshd already running"
else
    service ssh start >/dev/null 2>&1 || /usr/sbin/sshd || true
    if pgrep -x sshd >/dev/null 2>&1; then
        log "sshd started (port 22, root login enabled)"
    else
        log "WARNING: sshd did not start; try manually: /usr/sbin/sshd"
    fi
fi

# ---------- ۴) نصب پنل ربات (اگر توکن/مدیر داده شده و کامل نصب نیست) ----------
bot_installed=0
[ -f "$BOT_DIR/.env" ] && [ -x "$BOT_DIR/.venv/bin/python" ] && bot_installed=1

TOKEN_OK=0
[ -n "${TELEGRAM_BOT_TOKEN:-}" ] && [ "$TELEGRAM_BOT_TOKEN" != "not-set" ] && TOKEN_OK=1
ADMIN_OK=0
[ -n "${SUPER_ADMIN_IDS:-}" ] && [ "$SUPER_ADMIN_IDS" != "not-set" ] && ADMIN_OK=1

if [ "$bot_installed" = 0 ]; then
    if [ "$TOKEN_OK" = 1 ] && [ "$ADMIN_OK" = 1 ]; then
        log "installing VPN bot panel with official install.sh (non-interactive)..."
        export TELEGRAM_BOT_TOKEN SUPER_ADMIN_IDS
        if curl -fsSL --connect-timeout 15 --retry 3 -o /tmp/vpn-install.sh \
               https://raw.githubusercontent.com/khkhhasan/OPENVPN-SALE-BOT-2/main/install.sh \
           && bash /tmp/vpn-install.sh >/tmp/vpn-install.log 2>&1; then
            log "VPN bot panel installed OK"
            bot_installed=1
        else
            log "WARNING: panel install FAILED. Last lines of /tmp/vpn-install.log:"
            tail -n 60 /tmp/vpn-install.log 2>/dev/null || true
            log "Fix via SSH later: export TELEGRAM_BOT_TOKEN=... SUPER_ADMIN_IDS=... && curl -fsSL https://raw.githubusercontent.com/khkhhasan/OPENVPN-SALE-BOT-2/main/install.sh | bash"
        fi
    else
        log "Telegram token/super-admin not provided in MikroTik variables -> panel NOT installed yet."
        log "Ubuntu prerequisites and SSH are ready anyway. Install the panel later via SSH:"
        log "  export TELEGRAM_BOT_TOKEN=... SUPER_ADMIN_IDS=123456"
        log "  curl -fsSL https://raw.githubusercontent.com/khkhhasan/OPENVPN-SALE-BOT-2/main/install.sh | bash"
    fi
else
    log "panel already installed at $BOT_DIR (fast boot)"
fi

# ---------- ۵) مطمئن‌شدن از اجرا بودن supervisord + زنده نگه داشتن کانتینر ----------
if [ -f "$BOT_DIR/supervisord.conf" ]; then
    if supervisorctl -c "$BOT_DIR/supervisord.conf" status vpn-bot >/dev/null 2>&1; then
        log "supervisord: vpn-bot is running"
    else
        log "supervisord: not running -> starting it"
        rm -f "$BOT_DIR/supervisord.pid"
        supervisord -c "$BOT_DIR/supervisord.conf" || true
        sleep 2
        supervisorctl -c "$BOT_DIR/supervisord.conf" status vpn-bot 2>/dev/null || true
    fi
else
    log "supervisord.conf not found (panel not installed yet) - container stays up for SSH setup"
fi

log "bootstrap done. SSH: root login on port 22. Bot dir: $BOT_DIR"
log "keeping container alive (exec sleep infinity). Stop it from MikroTik: /container stop ubuntu-panel"
exec sleep infinity

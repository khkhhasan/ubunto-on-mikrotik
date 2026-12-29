#!/usr/bin/env bash
# =====================================================================
#  Bootstrap اوبونتو داخل کانتینر MikroTik (فقط Ubuntu — بدون نصب ربات)
#  این اسکریپت به‌عنوان دستور اصلی کانتینر (cmd) اجرا می‌شود:
#    /bin/bash /bootstrap/bootstrap.sh
#  کارها به‌صورت خودکار و idempotent (قابل تکرار در هر استارت کانتینر):
#    ۱) فیکس DNS در صورت خالی بودن resolv.conf
#    ۲) آپدیت apt و نصب ابزارهای پایه + پیش‌نیازهای پنل (فقط دفعه اول / وقتی چیزی کم است)
#    ۳) فعال‌سازی SSH با ورود root (رمز از متغیر UBUNTU_ROOT_PASSWORD؛
#       مقدار AUTO یعنی رمز تصادفی یک‌بار ساخته و در لاگ روتر چاپ می‌شود
#       و در /root/.ubuntu-root-password ذخیره می‌شود)
#    ۴) زنده نگه‌داشتن کانتینر با sleep infinity
#  نکته: پنل ربات در این اسکریپت نصب نمی‌شود؛ این ریپو فقط Ubuntu را بالا می‌آورد.
# =====================================================================
export DEBIAN_FRONTEND=noninteractive
export PYTHONUNBUFFERED=1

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
dpkg -s python3-venv >/dev/null 2>&1 || need_apt=1
command -v git >/dev/null 2>&1 || need_apt=1
command -v curl >/dev/null 2>&1 || need_apt=1
command -v supervisord >/dev/null 2>&1 || need_apt=1

if [ "$need_apt" = 1 ]; then
    log "apt update + installing base tools and panel prerequisites (first boot or missing pieces)..."
    apt-get update -qq >/tmp/bootstrap-apt.log 2>&1 || apt-get update >>/tmp/bootstrap-apt.log 2>&1 || true
    # ابزارهای پایه Ubuntu + پیش‌نیازهای نصب پنل ربات (خود پنل نصب نمی‌شود)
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
# drop-in مخصوص سرور (قبل از تنظیمات اصلی خوانده می‌شود و ورود root با رمز را باز می‌کند)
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

# ---------- ۴) زنده نگه داشتن کانتینر ----------
log "bootstrap done. Ubuntu is up. SSH: root login on port 22. (VPN bot panel is NOT installed by this repo.)"
log "keeping container alive (exec sleep infinity). Stop it from MikroTik: /container stop ubuntu-panel"
exec sleep infinity

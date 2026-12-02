#!/usr/bin/env bash
# Isi pengaturan email (email domain Hostinger, atau Gmail) ke env server, kirim email uji, lalu restart aplikasi.
# Jalankan sebagai user situs:  bash ~/app/deploy/set-smtp.sh
# Password diketik tersembunyi dan TIDAK ditampilkan atau dikirim ke mana pun selain file env.
set -euo pipefail
# Terminal web/sudo sering tidak memuat nvm, sehingga node dan pm2 tidak ditemukan.
if ! command -v pm2 >/dev/null 2>&1; then
  export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
  [ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh" || true
fi
command -v node >/dev/null 2>&1 && command -v pm2 >/dev/null 2>&1 || { echo "node/pm2 tidak ditemukan. Jalankan sebagai user situs (mis. sudo -iu articprod)."; exit 1; }
APP_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ENV_FILE="${ENV_FILE:-$HOME/artic-data/.env.production}"
[ -f "$ENV_FILE" ] || { echo "Env tidak ditemukan: $ENV_FILE"; exit 1; }

read -rp "Alamat email pengirim (mis. info@artic.co.id): " SMTP_USER
SMTP_USER="${SMTP_USER// /}"
# Server SMTP dipilih dari alamat pengirim: Gmail memakai App Password, selain itu dianggap email domain di Hostinger.
case "$SMTP_USER" in
  *@gmail.com) SMTP_HOST=smtp.gmail.com; PASS_LABEL="App Password Google 16 karakter" ;;
  *) SMTP_HOST=smtp.hostinger.com; PASS_LABEL="Password mailbox" ;;
esac
echo "Server email: $SMTP_HOST (port 465, SSL)"
read -rsp "$PASS_LABEL (tidak tampil saat diketik): " SMTP_PASS; echo
read -rp "Email penerima notifikasi (pisahkan koma bila lebih dari satu): " NOTIFY

NOTIFY="${NOTIFY// /}"
# App Password Gmail boleh disalin berspasi; password mailbox dipakai apa adanya.
if [ "$SMTP_HOST" = "smtp.gmail.com" ]; then
  SMTP_PASS="${SMTP_PASS// /}"
  if [ "${#SMTP_PASS}" -ne 16 ]; then
    echo "PERINGATAN: App Password Google selalu 16 karakter. Kemungkinan salah salin atau memakai password Gmail biasa."
  fi
fi
[ -n "$SMTP_USER" ] && [ -n "$SMTP_PASS" ] && [ -n "$NOTIFY" ] || { echo "Ada isian yang kosong, dibatalkan."; exit 1; }
# File env dimuat oleh bash, jadi password disimpan dalam kutip tunggal supaya karakter khusus tetap utuh.
case "$SMTP_PASS" in
  *"'"*) echo "Password mengandung tanda kutip tunggal. Ganti password mailbox tanpa karakter itu, lalu ulangi."; exit 1 ;;
esac

cp "$ENV_FILE" "$ENV_FILE.bak" && chmod 600 "$ENV_FILE.bak"
TMP="$(mktemp)"
grep -vE '^(SMTP_HOST|SMTP_PORT|SMTP_SECURE|SMTP_USER|SMTP_PASS|EMAIL_FROM|NOTIFY_EMAIL)=' "$ENV_FILE" > "$TMP" || true
{
  echo "NOTIFY_EMAIL=$NOTIFY"
  echo "SMTP_HOST=$SMTP_HOST"
  echo "SMTP_PORT=465"
  echo "SMTP_SECURE=true"
  echo "SMTP_USER=$SMTP_USER"
  printf "SMTP_PASS='%s'\n" "$SMTP_PASS"
  echo "EMAIL_FROM=$SMTP_USER"
} >> "$TMP"
cat "$TMP" > "$ENV_FILE"; rm -f "$TMP"; chmod 600 "$ENV_FILE"
unset SMTP_PASS
echo "Pengaturan tersimpan. Mengirim email uji..."

set -a; . "$ENV_FILE"; set +a
cd "$APP_DIR"
if node scripts/test-email.mjs; then
  pm2 restart artic --update-env >/dev/null
  echo "Aplikasi di-restart. Notifikasi email form penawaran aktif."
else
  echo "Email uji GAGAL. Pengaturan lama dipulihkan; aplikasi tidak diubah."
  cat "$ENV_FILE.bak" > "$ENV_FILE"; chmod 600 "$ENV_FILE"
  exit 1
fi

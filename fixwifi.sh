#!/bin/bash
# wificheck.sh — fixwifi.sh 가 멈추는 원인 찾기 (한 화면 요약, 각 항목 최대 10초)
# 시스템을 바꾸지 않음. sudo 암호도 묻지 않음.

T=10
ok()   { printf '  \e[32mOK\e[0m   %-28s %s\n' "$1" "$2"; }
bad()  { printf '  \e[31mFAIL\e[0m %-28s %s\n' "$1" "$2"; }
warn() { printf '  \e[33m!!\e[0m   %-28s %s\n' "$1" "$2"; }
secs() {   # 실행 시간(초, 소수 1자리)과 종료코드 출력 — bc 없이 bash 만 사용
    local s=${EPOCHREALTIME/[.,]/}; "$@" >/dev/null 2>&1; local r=$?
    local ms=$(( (${EPOCHREALTIME/[.,]/} - s) / 1000 ))
    printf '%d.%d %s' $((ms/1000)) $((ms%1000/100)) "$r"; }

HOST="$(cat /etc/hostname 2>/dev/null || hostname)"
URL="https://raw.githubusercontent.com/mstreet97/Qualcomm-Atheros-QCA6174-Linux-Firmware-fixer/master/ath10k-firmware/QCA6174/hw3.0/board-2.bin"

echo "== 1. 호스트 이름 / sudo =="
grep -qw "$HOST" /etc/hosts && ok "/etc/hosts 에 '$HOST'" "" || warn "/etc/hosts 에 '$HOST' 없음" "sudo 가 느려질 수 있음"
read t r <<<"$(secs timeout $T getent hosts "$HOST")"
[ "$r" = 0 ] && ok "호스트이름 조회" "${t}s" || bad "호스트이름 조회" "${t}s (rc=$r)"
read t r <<<"$(secs timeout $T sudo -n true)"
if [ "$r" = 124 ]; then bad "sudo 응답" "${t}s 초과 — 여기서 멈춤!"
elif [ "${t%.*}" -ge 3 ]; then warn "sudo 응답 느림" "${t}s"
else ok "sudo 응답" "${t}s (rc=$r, 1=암호 필요·정상)"; fi

echo "== 2. 네트워크 =="
IF="$(iw dev 2>/dev/null | awk '/Interface/{print $2; exit}')"
SSID="$(nmcli -t -f ACTIVE,SSID dev wifi 2>/dev/null | awk -F: '$1=="yes"{print $2; exit}')"
[ -n "$SSID" ] && ok "Wi-Fi ($IF)" "$SSID" || bad "Wi-Fi ($IF)" "연결 안 됨"
ok "IP" "$(ip -4 -br addr show "$IF" 2>/dev/null | awk '{print $3}')"
ok "DNS 서버" "$(resolvectl dns "$IF" 2>/dev/null | cut -d: -f2- | xargs || grep nameserver /etc/resolv.conf | awk '{print $2}' | xargs)"
read t r <<<"$(secs timeout $T ping -4 -c1 -W3 1.1.1.1)"
[ "$r" = 0 ] && ok "ping 1.1.1.1" "${t}s" || bad "ping 1.1.1.1" "rc=$r"
read t r <<<"$(secs timeout $T getent ahostsv4 raw.githubusercontent.com)"
[ "$r" = 0 ] && ok "DNS raw.githubusercontent" "${t}s" || bad "DNS raw.githubusercontent" "${t}s rc=$r"
R="$(timeout 30 curl -4 -s -o /dev/null --connect-timeout 10 -w '%{http_code} %{time_total} %{speed_download}' "$URL")"
set -- $R
[ "$1" = 200 ] && ok "다운로드 board-2.bin" "${2}s, $(( ${3%.*} / 1024 )) KB/s" || bad "다운로드 board-2.bin" "http=$1 ${2}s"

echo "== 3. 펌웨어 상태 =="
S=/usr/local/share/ath10k-fix
for f in board-2.bin firmware-4.bin_WLAN.RM.2.0-00180-QCARMSWPZ-1; do
    [ -s "$S/$f" ] && ok "보관본 ${f:0:14}" "$(stat -c %s "$S/$f") B" || warn "보관본 ${f:0:14}" "없음"
done
ok "hw3.0 파일" "$(ls /usr/lib/firmware/ath10k/QCA6174/hw3.0/ 2>/dev/null | xargs)"
[ -f /etc/modprobe.d/ath10k.conf ] && warn "modprobe 옵션" "$(grep -v '^#' /etc/modprobe.d/ath10k.conf | xargs)" || ok "modprobe 옵션" "없음"
[ -f /etc/pacman.d/hooks/ath10k-fix.hook ] && ok "pacman 훅" "설치됨" || warn "pacman 훅" "없음"
FW="$(journalctl -k -b --no-pager 2>/dev/null | grep -o 'firmware ver [^ ]*' | tail -1)"
ok "로드된 펌웨어" "${FW:-확인불가 (sudo dmesg 필요)}"

echo "== 4. fixwifi.sh =="
if [ -f ~/fixwifi.sh ]; then
    ok "~/fixwifi.sh" "$(stat -c %s ~/fixwifi.sh) B, sudo -v $(grep -c 'sudo -v' ~/fixwifi.sh)개"
else warn "~/fixwifi.sh" "없음"; fi
echo "이 화면을 찍어서 보내 주세요."

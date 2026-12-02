#!/bin/bash
# fixwifi.sh — RedmiBook (QCA6174 / ath10k) Wi-Fi 정리 + #Telia-5925E8 연결
# 실행:  curl -fsSL https://raw.githubusercontent.com/JaewooJoung/blnx/main/fixwifi.sh | bash
# 다른 네트워크:  ... | SSID="이름" bash

SSID="${SSID:-#Telia-5925E8}"
BSSID="${BSSID:-2C:79:D7:59:25:EF}"   # #Telia-5925E8 (5 GHz)
IFACE="$(iw dev 2>/dev/null | awk '/Interface/{print $2; exit}')"
IFACE="${IFACE:-wlp1s0}"

echo "== [1/5] 예전 설정 정리 =="
# skip_otp 등 문제를 일으킨 ath10k 옵션 파일 제거 (Surface board-2.bin 은 그대로 유지)
if [ -f /etc/modprobe.d/ath10k.conf ]; then
    sudo rm -f /etc/modprobe.d/ath10k.conf
    echo "/etc/modprobe.d/ath10k.conf 삭제"
    sudo modprobe -r ath10k_pci ath10k_core 2>/dev/null
    sudo modprobe ath10k_pci
    sleep 5
else
    echo "정리할 설정 없음"
fi

echo "== [2/5] Wi-Fi 켜기 =="
sudo rfkill unblock wifi
sudo systemctl enable --now NetworkManager >/dev/null 2>&1
nmcli radio wifi on
sleep 2

echo "== [3/5] '$SSID' 찾는 중 =="
nmcli dev wifi rescan ifname "$IFACE" 2>/dev/null
sleep 4
if nmcli -t -f SSID dev wifi list ifname "$IFACE" | grep -Fxq "$SSID"; then
    nmcli -f IN-USE,BSSID,SSID,BAND,CHAN,SIGNAL dev wifi list ifname "$IFACE" | grep -F -- "$SSID"
else
    echo "⚠ '$SSID' 가 스캔에 안 보임 — BSSID($BSSID)로 시도합니다"
fi

echo "== [4/5] 연결 =="
# curl | bash 로 실행하면 표준입력이 스크립트이므로 터미널(/dev/tty)에서 비밀번호를 읽음
if [ -z "$PASS" ]; then
    read -r -s -p "'$SSID' 비밀번호: " PASS < /dev/tty
    echo
fi

nmcli connection delete "$SSID" >/dev/null 2>&1   # 예전 저장 설정 삭제

if nmcli dev wifi connect "$SSID" password "$PASS" ifname "$IFACE"; then
    echo "SSID로 연결 성공"
elif nmcli dev wifi connect "$BSSID" password "$PASS" ifname "$IFACE"; then
    echo "BSSID로 연결 성공"
else
    echo "✖ 연결 실패. 최근 로그:"
    sudo journalctl -u NetworkManager -b --no-pager | tail -20
    exit 1
fi

echo "== [5/5] 인터넷 확인 =="
sleep 3
nmcli device status | grep -E "DEVICE|$IFACE"
if ping -c 2 -W 3 1.1.1.1 >/dev/null 2>&1 && ping -c 1 -W 3 github.com >/dev/null 2>&1; then
    echo "✔ 인터넷 연결 OK"
else
    echo "⚠ Wi-Fi는 붙었지만 인터넷/DNS 응답 없음"
    ip -br addr show "$IFACE"
fi

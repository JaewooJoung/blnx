#!/bin/bash
# fixwifi.sh — RedmiBook QCA6174 (ath10k) Wi-Fi 고정 + #Telia-5925E8 연결 (Arch / Blunux)
#
# 원리 (mstreet97/Qualcomm-Atheros-QCA6174-Linux-Firmware-fixer 를 안전하게 재구성):
#   hw3.0 의 최신 펌웨어/보드 파일을 치우고 구버전 firmware-4.bin(WLAN.RM.2.0-00180)
#   과 RedmiBook 용 board.bin 만 남김.
#   - 원본과 달리: rm -rf 대신 백업으로 이동, 자동 재부팅 없음, 되돌리기 지원
#   - 펌웨어는 /usr/local/share/ath10k-fix 에 보관 → 이후 인터넷 없이 재적용 가능
#   - pacman 훅 설치 → linux-firmware 업데이트 후 자동 재적용
#
# 실행:      curl -fsSL https://raw.githubusercontent.com/JaewooJoung/blnx/main/fixwifi.sh | bash
# 되돌리기:  curl -fsSL .../fixwifi.sh | bash -s -- --revert
# 연결만:    curl -fsSL .../fixwifi.sh | bash -s -- --connect

SSID="${SSID:-#Telia-5925E8}"
BSSID="${BSSID:-2C:79:D7:59:25:EF}"

SRC="https://raw.githubusercontent.com/mstreet97/Qualcomm-Atheros-QCA6174-Linux-Firmware-fixer/master/ath10k-firmware/QCA6174/hw3.0"
STORE="/usr/local/share/ath10k-fix"
APPLY="/usr/local/bin/ath10k-fix-apply"
HOOK="/etc/pacman.d/hooks/ath10k-fix.hook"
FWDIR="/usr/lib/firmware/ath10k/QCA6174/hw3.0"
BAKROOT="/var/lib/ath10k-fix"

MODE="${1:-all}"

# ---------------------------------------------------------------- 되돌리기
if [ "$MODE" = "--revert" ]; then
    echo "== 되돌리기 =="
    LAST="$(ls -1d "$BAKROOT"/backup-* 2>/dev/null | head -1)"   # 가장 처음(원본) 백업
    sudo rm -f "$HOOK"
    if [ -n "$LAST" ]; then
        sudo rm -f "$FWDIR"/*
        sudo cp -a "$LAST"/. "$FWDIR"/
        echo "복원: $LAST"
    else
        echo "백업이 없음 → linux-firmware 재설치로 복원"
        sudo pacman -S --noconfirm linux-firmware $(pacman -Qq linux-firmware-atheros 2>/dev/null)
    fi
    sudo modprobe -r ath10k_pci ath10k_core 2>/dev/null; sudo modprobe ath10k_pci
    sleep 5; sudo dmesg | grep -i 'ath10k.*firmware ver' | tail -1
    exit 0
fi

# ---------------------------------------------------------------- 1. 펌웨어 받기
if [ "$MODE" != "--connect" ]; then
echo "== [1/5] 구버전 펌웨어 확보 =="
sudo mkdir -p "$STORE"
for f in board-2.bin firmware-4.bin_WLAN.RM.2.0-00180-QCARMSWPZ-1; do
    if [ -s "$STORE/$f" ]; then
        echo "있음: $f"
    elif sudo curl -fsSL "$SRC/$f" -o "$STORE/$f"; then
        echo "받음: $f"
    else
        echo "✖ $f 다운로드 실패 — 인터넷 연결 후 다시 실행하세요"; exit 1
    fi
done
[ "$(stat -c %s "$STORE/board-2.bin")" -eq 8124 ] || { echo "✖ board 파일 크기 이상"; exit 1; }

# ---------------------------------------------------------------- 2. 적용 스크립트 + pacman 훅
echo "== [2/5] 적용 스크립트·pacman 훅 설치 =="
sudo tee "$APPLY" > /dev/null <<EOF
#!/bin/bash
# ath10k-fix-apply — QCA6174 hw3.0 펌웨어를 구버전으로 고정 (fixwifi.sh 가 설치)
STORE="$STORE"; FWDIR="$FWDIR"; BAKROOT="$BAKROOT"
[ -s "\$STORE/board-2.bin" ] || { echo "ath10k-fix: 펌웨어 보관본 없음"; exit 0; }
mkdir -p "\$FWDIR" "\$BAKROOT"
# 현재 상태가 이미 적용된 상태면 건너뜀
if [ "\$(ls -1 "\$FWDIR" | sort | tr '\n' ' ')" = "board.bin firmware-4.bin " ] && \
   cmp -s "\$FWDIR/firmware-4.bin" "\$STORE/firmware-4.bin_WLAN.RM.2.0-00180-QCARMSWPZ-1"; then
    echo "ath10k-fix: 이미 적용됨"; exit 0
fi
BAK="\$BAKROOT/backup-\$(date +%Y%m%d-%H%M%S)"
mkdir -p "\$BAK"
mv "\$FWDIR"/* "\$BAK"/ 2>/dev/null
install -m644 "\$STORE/board-2.bin" "\$FWDIR/board.bin"
install -m644 "\$STORE/firmware-4.bin_WLAN.RM.2.0-00180-QCARMSWPZ-1" "\$FWDIR/firmware-4.bin"
rm -f /etc/modprobe.d/ath10k.conf
echo "ath10k-fix: 적용 완료 (기존 파일 → \$BAK)"
EOF
sudo chmod 755 "$APPLY"

sudo mkdir -p "$(dirname "$HOOK")"
sudo tee "$HOOK" > /dev/null <<EOF
[Trigger]
Operation = Install
Operation = Upgrade
Type = Package
Target = linux-firmware
Target = linux-firmware-*

[Action]
Description = QCA6174 (RedmiBook) 펌웨어 고정 재적용...
When = PostTransaction
Exec = $APPLY
EOF
echo "훅: $HOOK"

# ---------------------------------------------------------------- 3. 적용 + 드라이버 재로드
echo "== [3/5] 펌웨어 적용 =="
sudo "$APPLY"
ls -la "$FWDIR"
sudo modprobe -r ath10k_pci ath10k_core 2>/dev/null
sleep 1
sudo modprobe ath10k_pci
sleep 6
sudo dmesg | grep -i ath10k | tail -6
fi

# ---------------------------------------------------------------- 4. Telia 연결
echo "== [4/5] '$SSID' 연결 =="
IFACE="$(iw dev 2>/dev/null | awk '/Interface/{print $2; exit}')"
IFACE="${IFACE:-wlp1s0}"
sudo rfkill unblock wifi
sudo systemctl enable --now NetworkManager >/dev/null 2>&1
nmcli radio wifi on
sleep 2
nmcli dev wifi rescan ifname "$IFACE" 2>/dev/null
sleep 5
nmcli -f IN-USE,BSSID,SSID,BAND,CHAN,SIGNAL dev wifi list ifname "$IFACE" | grep -F -- "$SSID" \
    || echo "⚠ 스캔에 '$SSID' 안 보임 — BSSID 로 시도"

if [ -z "$PASS" ]; then
    read -r -s -p "'$SSID' 비밀번호: " PASS < /dev/tty
    echo
fi
nmcli connection delete "$SSID" >/dev/null 2>&1
nmcli connection delete "JJgal26u" >/dev/null 2>&1      # 임시 핫스팟 프로필 정리

if nmcli dev wifi connect "$SSID" password "$PASS" ifname "$IFACE"; then
    echo "SSID 로 연결 성공"
elif nmcli dev wifi connect "$BSSID" password "$PASS" ifname "$IFACE"; then
    echo "BSSID 로 연결 성공"
else
    echo "✖ 연결 실패. 최근 로그:"
    sudo journalctl -u NetworkManager -b --no-pager | tail -20
    sudo dmesg | grep -i ath10k | tail -10
    exit 1
fi
nmcli connection modify "$SSID" connection.autoconnect yes connection.autoconnect-priority 100 2>/dev/null

# ---------------------------------------------------------------- 5. 확인
echo "== [5/5] 인터넷 확인 =="
sleep 3
nmcli device status | grep -E "DEVICE|$IFACE"
if ping -c 2 -W 3 1.1.1.1 >/dev/null 2>&1 && ping -c 1 -W 3 github.com >/dev/null 2>&1; then
    echo "✔ 인터넷 OK"
else
    echo "⚠ Wi-Fi 는 연결됐지만 인터넷/DNS 응답 없음"
    ip -br addr show "$IFACE"
fi

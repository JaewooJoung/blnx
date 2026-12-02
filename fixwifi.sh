#!/bin/bash
# fixwifi.sh — RedmiBook QCA6174 (ath10k) 펌웨어 교체 (Arch / Blunux)
#
# 원리 (mstreet97/Qualcomm-Atheros-QCA6174-Linux-Firmware-fixer 를 안전하게 재구성):
#   hw3.0 의 최신 펌웨어/보드 파일을 치우고 구버전 firmware-4.bin(WLAN.RM.2.0-00180)
#   과 RedmiBook 용 board.bin 만 남김.
#   - 원본과 달리: rm -rf 대신 백업으로 이동, 자동 재부팅 없음, 되돌리기 지원
#   - 펌웨어는 /usr/local/share/ath10k-fix 에 보관 → 이후 인터넷 없이 재적용 가능
#   - pacman 훅 설치 → linux-firmware 업데이트 후 자동 재적용
#
# 실행:      curl -fsSL https://raw.githubusercontent.com/JaewooJoung/blnx/main/fixwifi.sh | bash
# 되돌리기:  curl -fsSL https://raw.githubusercontent.com/JaewooJoung/blnx/main/fixwifi.sh | bash -s -- --revert

SRC="https://raw.githubusercontent.com/mstreet97/Qualcomm-Atheros-QCA6174-Linux-Firmware-fixer/master/ath10k-firmware/QCA6174/hw3.0"
STORE="/usr/local/share/ath10k-fix"
APPLY="/usr/local/bin/ath10k-fix-apply"
HOOK="/etc/pacman.d/hooks/ath10k-fix.hook"
FWDIR="/usr/lib/firmware/ath10k/QCA6174/hw3.0"
BAKROOT="/var/lib/ath10k-fix"

reload() {
    echo "== 드라이버 다시 불러오기 =="
    sudo modprobe -r ath10k_pci ath10k_core 2>/dev/null
    sleep 1
    sudo modprobe ath10k_pci
    sleep 6
    sudo dmesg | grep -i ath10k | tail -6
    echo
    nmcli device 2>/dev/null | grep -E 'DEVICE|wifi' || ip -br link
}

# ---------------------------------------------------------------- 되돌리기
if [ "$1" = "--revert" ]; then
    echo "== 되돌리기 =="
    FIRST="$(ls -1d "$BAKROOT"/backup-* 2>/dev/null | head -1)"   # 가장 처음(원본) 백업
    sudo rm -f "$HOOK"
    if [ -n "$FIRST" ]; then
        sudo rm -f "$FWDIR"/*
        sudo cp -a "$FIRST"/. "$FWDIR"/
        # 예전 ath10k-override.sh 가 넣은 Surface board-2.bin 제거 → 순수 패키지 상태
        sudo rm -f "$FWDIR/board-2.bin" "$FWDIR/board-2.bin.orig-backup"
        echo "복원: $FIRST"
    else
        echo "백업 없음 → linux-firmware 재설치로 복원"
        sudo pacman -S --noconfirm linux-firmware $(pacman -Qq linux-firmware-atheros 2>/dev/null)
    fi
    reload
    exit 0
fi

# ---------------------------------------------------------------- 1. 펌웨어 확보
echo "== [1/3] 구버전 펌웨어 확보 =="
sudo -v || exit 1                      # sudo 암호를 먼저 받아 둠
sudo mkdir -p "$STORE"
for f in board-2.bin firmware-4.bin_WLAN.RM.2.0-00180-QCARMSWPZ-1; do
    [ -s "$STORE/$f" ] || echo "받는 중: $f  (최대 15초 연결 대기, 3회 재시도)"
done
for f in board-2.bin firmware-4.bin_WLAN.RM.2.0-00180-QCARMSWPZ-1; do
    if [ -s "$STORE/$f" ]; then
        echo "있음: $f"
    elif sudo curl -4 -fL --progress-bar --connect-timeout 15 --max-time 180 --retry 3 \
            "$SRC/$f" -o "$STORE/$f.part" && sudo mv "$STORE/$f.part" "$STORE/$f"; then
        echo "받음: $f"
    else
        echo "✖ $f 다운로드 실패 — 인터넷 연결 후 다시 실행하세요"; exit 1
    fi
done
[ "$(stat -c %s "$STORE/board-2.bin")" -eq 8124 ] || { echo "✖ board 파일 크기 이상"; exit 1; }

# ---------------------------------------------------------------- 2. 적용 스크립트 + pacman 훅
echo "== [2/3] 적용 스크립트·pacman 훅 설치 =="
sudo tee "$APPLY" > /dev/null <<EOF
#!/bin/bash
# ath10k-fix-apply — QCA6174 hw3.0 펌웨어를 구버전으로 고정 (fixwifi.sh 가 설치)
STORE="$STORE"; FWDIR="$FWDIR"; BAKROOT="$BAKROOT"
[ -s "\$STORE/board-2.bin" ] || { echo "ath10k-fix: 펌웨어 보관본 없음"; exit 0; }
mkdir -p "\$FWDIR" "\$BAKROOT"
if [ "\$(ls -1 "\$FWDIR" | sort | tr '\n' ' ')" = "board.bin firmware-4.bin " ] && \\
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

# ---------------------------------------------------------------- 3. 적용
echo "== [3/3] 펌웨어 적용 =="
sudo "$APPLY"
ls -la "$FWDIR"
reload
echo
echo "dmesg 에 'firmware ver WLAN.RM.2.0-00180' 이 보이면 교체 성공."
echo "되돌리기:  ... | bash -s -- --revert"

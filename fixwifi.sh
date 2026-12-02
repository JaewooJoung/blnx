#!/bin/bash
# ath10k-override.sh — linux-surface/ath10k-firmware-override 의 board-2.bin 을
# 일반 Arch 커널에서 쓰도록 설치 (QCA6174 hw3.0)
#
# 사용법:
#   ./ath10k-override.sh            설치
#   ./ath10k-override.sh --revert   원래대로 되돌리기
#
# 인터넷이 없으면: 다른 PC에서 아래 URL의 board-2.bin 을 받아
# 이 스크립트와 같은 폴더에 두고 실행하세요.
set -e

URL="https://raw.githubusercontent.com/linux-surface/ath10k-firmware-override/master/board-2.bin"
FWDIR="/usr/lib/firmware/ath10k/QCA6174/hw3.0"
TARGET="$FWDIR/board-2.bin"          # 압축 안 된 파일이 .zst 보다 먼저 로드됨
BACKUP="$FWDIR/board-2.bin.orig-backup"
HERE="$(cd "$(dirname "$0")" && pwd)"

reload() {
    echo "드라이버 다시 불러오는 중..."
    sudo modprobe -r ath10k_pci ath10k_core 2>/dev/null || true
    sleep 1
    sudo modprobe ath10k_pci
    sleep 5
    echo "---- dmesg (ath10k) ----"
    sudo dmesg | grep -i ath10k | tail -12
    echo "---- 인터페이스 ----"
    nmcli device 2>/dev/null || ip -br link
}

if [ "$1" = "--revert" ]; then
    echo "[되돌리기]"
    if [ -f "$BACKUP" ]; then
        sudo mv -f "$BACKUP" "$TARGET"
        echo "이전 board-2.bin 복원"
    else
        sudo rm -f "$TARGET"
        echo "덮어쓴 board-2.bin 삭제 → 패키지 기본 board-2.bin.zst 사용"
    fi
    reload
    exit 0
fi

echo "[1/4] 카드 확인"
if ! lspci -nn | grep -q '168c:003e'; then
    echo "QCA6174 (168c:003e) 를 찾지 못했습니다. 중단." ; exit 1
fi
lspci -vnn -d 168c:003e | grep -i 'subsystem' || true

echo "[2/4] board-2.bin 준비"
TMP="$(mktemp)"
if [ -f "$HERE/board-2.bin" ]; then
    cp "$HERE/board-2.bin" "$TMP"
    echo "로컬 파일 사용: $HERE/board-2.bin"
else
    curl -fsSL "$URL" -o "$TMP" || {
        echo "다운로드 실패 (인터넷 없음?). board-2.bin 을 이 폴더에 두고 다시 실행하세요."
        rm -f "$TMP"; exit 1; }
fi
[ -s "$TMP" ] || { echo "파일이 비어 있음. 중단."; exit 1; }

echo "[3/4] 설치 (기존 파일 백업)"
if [ -f "$TARGET" ] && [ ! -f "$BACKUP" ]; then
    sudo cp "$TARGET" "$BACKUP"
fi
sudo install -Dm644 "$TMP" "$TARGET"
rm -f "$TMP"
ls -la "$FWDIR"

# 예전 스크립트가 남긴 skip_otp 옵션 정리
if [ -f /etc/modprobe.d/ath10k.conf ]; then
    sudo mv /etc/modprobe.d/ath10k.conf /etc/modprobe.d/ath10k.conf.disabled
    echo "/etc/modprobe.d/ath10k.conf → .disabled 로 비활성화"
fi

echo "[4/4] 적용"
reload
echo
echo "완료. dmesg 에 'failed to fetch board data' 가 보이면 맞지 않는 보드 파일이므로"
echo "  ./ath10k-override.sh --revert  로 되돌리세요."

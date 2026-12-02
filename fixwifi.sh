#!/bin/bash
# fix-qca6174.sh — Qualcomm QCA6174A (WCBN807A / QCNFA344A) 설정 (Arch / Blunux)
set -e

echo "[1/5] 펌웨어·드라이버 패키지 설치"
sudo pacman -S --needed --noconfirm linux-firmware networkmanager bluez bluez-utils iw
# 최신 Arch는 linux-firmware가 분할되어 있음 — 있으면 qcom/atheros 패키지도 설치
for pkg in linux-firmware-atheros linux-firmware-qcom; do
    if pacman -Si "$pkg" &>/dev/null; then
        sudo pacman -S --needed --noconfirm "$pkg"
    fi
done

echo "[2/5] ath10k 모듈 옵션 설정 (끊김 방지)"
sudo tee /etc/modprobe.d/ath10k.conf > /dev/null <<'EOF'
options ath10k_core skip_otp=y
options ath10k_pci irq_mode=1
EOF

echo "[3/5] NetworkManager Wi-Fi 절전 끄기"
sudo mkdir -p /etc/NetworkManager/conf.d
sudo tee /etc/NetworkManager/conf.d/wifi-powersave.conf > /dev/null <<'EOF'
[connection]
wifi.powersave = 2
EOF

echo "[4/5] 서비스 활성화"
sudo systemctl enable --now NetworkManager bluetooth

echo "[5/5] 드라이버 다시 불러오기"
sudo modprobe -r ath10k_pci ath10k_core 2>/dev/null || true
sudo modprobe ath10k_pci
sudo systemctl restart NetworkManager

echo "=== 상태 확인 ==="
lspci -k | grep -A3 -i "QCA6174\|Atheros" || echo "PCI 장치를 찾지 못함 — 카드 장착 상태 확인"
sudo dmesg | grep -i ath10k | tail -5 || true
nmcli radio wifi
echo "완료. 문제가 계속되면 재부팅하세요."

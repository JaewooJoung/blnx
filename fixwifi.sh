#!/bin/bash
# wifidiag.sh — Qualcomm Atheros (QCA6174 / ath10k) Wi-Fi 진단 스크립트
# 시스템을 변경하지 않고 정보만 수집합니다.
# 결과: ~/wifi-diag-YYYYmmdd-HHMMSS.txt

OUT="$HOME/wifi-diag-$(date +%Y%m%d-%H%M%S).txt"

sec() { printf '\n===== %s =====\n' "$1"; }
run() { printf '\n$ %s\n' "$*"; eval "$@" 2>&1; }

{
sec "1. 시스템 / 커널"
run "uname -a"
run "cat /etc/os-release | head -3"
run "cat /sys/class/dmi/id/sys_vendor /sys/class/dmi/id/product_name 2>/dev/null"

sec "2. PCI 장치 (QCA6174 = 168c:003e)"
run "lspci -nnk | grep -A4 -i 'network\|atheros\|qualcomm'"

sec "3. 로드된 모듈"
run "lsmod | grep -i 'ath\|cfg80211\|mac80211'"
run "modinfo ath10k_pci 2>/dev/null | grep -i '^filename\|^version\|^firmware' | head"

sec "4. 모듈 옵션 (fixwifi.sh 등이 남긴 설정)"
run "ls -la /etc/modprobe.d/"
run "grep -rH . /etc/modprobe.d/ 2>/dev/null | grep -i 'ath\|blacklist'"
run "cat /sys/module/ath10k_core/parameters/* 2>/dev/null | head -20"
run "grep -H . /sys/module/ath10k_core/parameters/* 2>/dev/null"
run "grep -H . /sys/module/ath10k_pci/parameters/* 2>/dev/null"

sec "5. 펌웨어 파일"
run "ls -la /usr/lib/firmware/ath10k/QCA6174/ 2>/dev/null"
run "ls -la /usr/lib/firmware/ath10k/QCA6174/hw3.0/ 2>/dev/null"
run "pacman -Q 2>/dev/null | grep -i 'linux-firmware\|^linux \|linux-lts\|linux-zen'"

sec "6. 커널 로그 (ath10k / 펌웨어 오류)"
run "sudo dmesg | grep -i 'ath10k\|firmware\|wlan\|wlp\|cfg80211\|board' | tail -60"

sec "7. rfkill (차단 여부)"
run "rfkill list"

sec "8. 네트워크 인터페이스"
run "ip -br link"
run "iw dev"
run "iw reg get | head -15"

sec "9. NetworkManager / 다른 네트워크 데몬"
run "systemctl is-active NetworkManager iwd wpa_supplicant systemd-networkd 2>/dev/null"
run "nmcli general status"
run "nmcli radio"
run "nmcli device status"
run "ls /etc/NetworkManager/conf.d/ && cat /etc/NetworkManager/conf.d/*.conf 2>/dev/null"

sec "10. 주변 AP 스캔"
run "nmcli -f SSID,CHAN,SIGNAL,SECURITY device wifi list --rescan yes | head -15"

sec "11. NetworkManager 최근 로그"
run "sudo journalctl -u NetworkManager -b --no-pager | grep -i 'wifi\|wlan\|wlp\|supplicant\|fail\|error' | tail -40"

sec "12. 전원 관리 / ASPM"
run "cat /sys/module/pcie_aspm/parameters/policy 2>/dev/null"
run "for i in \$(iw dev | awk '/Interface/{print \$2}'); do iw dev \$i get power_save; done"
} > "$OUT"

echo "진단 완료: $OUT"
echo
echo "---- 핵심 요약 ----"
grep -i 'ath10k' "$OUT" | grep -i 'fail\|error\|unable\|timeout\|crash\|could not\|board' | sort -u | head -15
echo
grep -i 'blocked: yes' "$OUT" && echo "⚠ rfkill 차단 있음"
grep -q 'skip_otp' "$OUT" && echo "⚠ /etc/modprobe.d 에 skip_otp 옵션 있음 — 보드 데이터 로딩을 방해할 수 있음"
lspci -nn | grep -q '168c:003e' || echo "⚠ QCA6174(168c:003e) PCI 장치가 안 보임 — 카드 장착/BIOS 확인"
echo
echo "전체 내용은 위 파일을 열어 확인하거나 Claude에게 붙여넣으세요."

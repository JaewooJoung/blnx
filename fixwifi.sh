#!/bin/bash
# fixwifi.sh — QCA6174 (ath10k) key-install 타임아웃 패치 드라이버 빌드·설치 (Arch / Blunux)
#
# 출처: github.com/VimukthiHerath/ath10k-qca6174-key-install-fix
#   ath10k_install_key() 가 펌웨어 응답을 3초 한 번만 기다리고 실패하면 연결을 끊음
#   → 3초씩 최대 3번 시도(40/80ms 간격)하도록 mac.c 를 패치한 모듈을 빌드
#
# 원본과 다른 점 (Arch 용):
#   - 커널 소스: 현재 커널과 같은 버전의 ath 드라이버 폴더만 sparse clone (~20MB)
#   - 설치: 기본 모듈을 지우지 않고 /usr/lib/modules/<커널>/updates/ 에 넣음
#     → 되돌리기는 파일 삭제만 하면 됨. 커널 업데이트 후엔 자동으로 기본 드라이버로 복귀
#   - 로드 실패 시 자동으로 원래 드라이버로 되돌림
#
# 실행:      curl -fsSL https://raw.githubusercontent.com/JaewooJoung/blnx/main/fixwifi.sh | bash
# 상태 확인: ... | bash -s -- --status
# 되돌리기:  ... | bash -s -- --revert

set -o pipefail
KREL="$(uname -r)"
UPD="/usr/lib/modules/$KREL/updates/ath10k-keyfix"
WORK="$HOME/.cache/ath10k-keyfix"
MIRROR="https://github.com/gregkh/linux.git"     # 커널 stable 태그가 있는 GitHub 미러
HOOK="/etc/pacman.d/hooks/ath10k-keyfix.hook"

say()  { printf '\n\e[1;36m== %s ==\e[0m\n' "$*"; }
die()  { printf '\e[31m✖ %s\e[0m\n' "$*"; exit 1; }

reload() {
    sudo modprobe -r ath10k_pci ath10k_core 2>/dev/null
    sleep 1
    sudo modprobe ath10k_pci
    for i in $(seq 1 15); do
        iw dev 2>/dev/null | grep -q Interface && break
        sleep 1
    done
}

status() {
    say "상태"
    echo "커널: $KREL"
    echo "ath10k_core 모듈 위치: $(modinfo -n ath10k_core 2>/dev/null)"
    if modinfo -n ath10k_core 2>/dev/null | grep -q updates/ath10k-keyfix; then
        echo -e "\e[32m패치 드라이버 사용 중\e[0m"
    else
        echo "기본 드라이버 사용 중"
    fi
    sudo dmesg | grep -i 'firmware ver' | tail -1
    echo "--- key install 관련 로그 ---"
    sudo dmesg | grep -iE 'install key|key install|remove key' | tail -8 || echo "(없음)"
    echo "--- 장치 ---"
    nmcli device 2>/dev/null | grep -E 'DEVICE|wifi' || iw dev
}

# ------------------------------------------------------------------ 옵션
case "$1" in
    --status) status; exit 0 ;;
    --revert)
        say "되돌리기"
        sudo rm -rf /usr/lib/modules/*/updates/ath10k-keyfix
        sudo rm -f "$HOOK" /etc/NetworkManager/conf.d/ath10k-powersave.conf
        sudo depmod -a "$KREL"
        reload
        status
        exit 0 ;;
esac

# ------------------------------------------------------------------ 0. 확인
say "[0/6] 확인"
lspci -nn | grep -q '168c:003e' || die "QCA6174 (168c:003e) 가 없습니다"
sudo -v || die "sudo 필요"
echo "커널: $KREL"
if sudo dmesg | grep -qiE 'failed to install key|key install timed out'; then
    echo -e "\e[33m이 버그의 증상(key install 실패)이 로그에 있습니다:\e[0m"
    sudo dmesg | grep -iE 'failed to install key|remove key' | tail -3
else
    echo "현재 부팅 로그에는 key install 실패 기록이 없음 (그래도 설치는 진행)"
fi

# 커널 버전 → 업스트림 태그 (7.3.7-arch1-1 → v7.3.7, 7.3.0-arch1-1 → v7.3)
KVER="${KREL%%-*}"
[[ "$KVER" =~ ^([0-9]+)\.([0-9]+)\.0$ ]] && KVER="${BASH_REMATCH[1]}.${BASH_REMATCH[2]}"
TAG="v$KVER"
echo "소스 태그: $TAG"

# ------------------------------------------------------------------ 1. 빌드 도구
say "[1/6] 빌드 도구·커널 헤더"
KPKG="$(pacman -Qqo "/usr/lib/modules/$KREL" 2>/dev/null | head -1)"
KPKG="${KPKG:-linux}"
sudo pacman -S --needed --noconfirm base-devel git perl "${KPKG}-headers" || die "패키지 설치 실패"
[ -d "/usr/lib/modules/$KREL/build" ] || die "헤더가 실행 중인 커널($KREL)과 다름 — 'sudo pacman -Syu' 후 재부팅하고 다시 실행하세요"

# ------------------------------------------------------------------ 2. 소스
say "[2/6] ath 드라이버 소스 받기 ($TAG, 약 20MB)"
SRC="$WORK/src-$KVER"
if [ ! -f "$SRC/drivers/net/wireless/ath/ath10k/mac.c" ]; then
    rm -rf "$SRC"; mkdir -p "$WORK"
    git clone --depth 1 --filter=blob:none --sparse --branch "$TAG" "$MIRROR" "$SRC" \
        || die "소스 받기 실패 (태그 $TAG 가 없거나 인터넷 문제)"
    git -C "$SRC" sparse-checkout set drivers/net/wireless/ath || die "sparse-checkout 실패"
else
    echo "이미 있음: $SRC"
fi
A10K="$SRC/drivers/net/wireless/ath/ath10k"

# ------------------------------------------------------------------ 3. 패치
say "[3/6] mac.c 패치"
if grep -q ATH10K_INSTALL_KEY_RETRIES "$A10K/mac.c"; then
    echo "이미 패치됨"
else
    perl -0pi -e '
        s~(#include "mac.h"\n)~$1#include <linux/delay.h>\n\n#define ATH10K_INSTALL_KEY_TIMEOUT_HZ\t(3 * HZ)\n#define ATH10K_INSTALL_KEY_RETRIES\t2\n#define ATH10K_INSTALL_KEY_RETRY_MSECS\t40\n~;
        s~(static int ath10k_install_key\(.*?\{\n\tstruct ath10k \*ar = arvif->ar;\n\tint ret;\n)(\tunsigned long time_left;\n\n\tlockdep_assert_held\(&ar->conf_mutex\);\n)\n\treinit_completion\(&ar->install_key_done\);\n\n(\tif \(arvif->nohwcrypt\)\n\t\treturn 1;\n)\n\tret = ath10k_send_key\(arvif, key, cmd, macaddr, flags\);\n\tif \(ret\)\n\t\treturn ret;\n\n\ttime_left = wait_for_completion_timeout\(&ar->install_key_done, 3 \* HZ\);\n\tif \(time_left == 0\)\n\t\treturn -ETIMEDOUT;\n\n\treturn 0;\n\}~$1\tint attempt;\n$2\n$3\n\tfor (attempt = 0; attempt <= ATH10K_INSTALL_KEY_RETRIES; attempt++) {\n\t\treinit_completion(&ar->install_key_done);\n\n\t\tret = ath10k_send_key(arvif, key, cmd, macaddr, flags);\n\t\tif (ret)\n\t\t\treturn ret;\n\n\t\ttime_left = wait_for_completion_timeout(&ar->install_key_done,\n\t\t\t\t\t\t\tATH10K_INSTALL_KEY_TIMEOUT_HZ);\n\t\tif (time_left)\n\t\t\treturn 0;\n\n\t\tif (attempt == ATH10K_INSTALL_KEY_RETRIES)\n\t\t\tbreak;\n\n\t\tath10k_warn(ar, "vdev %i peer %pM key install timed out, retrying (%d/%d)\\n",\n\t\t\t    arvif->vdev_id, macaddr, attempt + 1,\n\t\t\t    ATH10K_INSTALL_KEY_RETRIES);\n\n\t\tmsleep(ATH10K_INSTALL_KEY_RETRY_MSECS << attempt);\n\t}\n\n\treturn -ETIMEDOUT;\n}~s;
    ' "$A10K/mac.c"
    grep -q 'for (attempt = 0; attempt <= ATH10K_INSTALL_KEY_RETRIES' "$A10K/mac.c" \
        || die "패치 실패: 이 커널($TAG)의 ath10k_install_key() 코드가 예상과 다름"
    echo "패치 적용 완료"
fi
grep -n -A12 'for (attempt = 0' "$A10K/mac.c" | head -6

# ------------------------------------------------------------------ 4. 빌드
say "[4/6] 모듈 빌드 (몇 분 걸릴 수 있음)"
make -C "/usr/lib/modules/$KREL/build" M="$A10K" -j"$(nproc)" modules 2>&1 | tail -5
[ -f "$A10K/ath10k_core.ko" ] && [ -f "$A10K/ath10k_pci.ko" ] || die "빌드 실패"
VM_NEW="$(modinfo -F vermagic "$A10K/ath10k_core.ko")"
VM_OLD="$(modinfo -F vermagic ath10k_core)"
echo "새 모듈 vermagic: $VM_NEW"
echo "기존 vermagic   : $VM_OLD"
[ "$VM_NEW" = "$VM_OLD" ] || die "vermagic 불일치 — 설치 중단"

# ------------------------------------------------------------------ 5. 설치 + 로드
say "[5/6] 설치 (updates/ 우선 로드, 기본 모듈은 그대로 둠)"
sudo mkdir -p "$UPD"
sudo install -m644 "$A10K/ath10k_core.ko" "$A10K/ath10k_pci.ko" "$UPD/"
sudo depmod -a "$KREL"
modinfo -n ath10k_core
reload
if ! iw dev 2>/dev/null | grep -q Interface; then
    echo -e "\e[31m패치 드라이버로 Wi-Fi 장치가 안 올라옴 → 자동 되돌리기\e[0m"
    sudo dmesg | grep -i ath10k | tail -8
    sudo rm -rf "$UPD"; sudo depmod -a "$KREL"; reload
    die "원래 드라이버로 복구했습니다. 위 로그를 보내주세요"
fi

# ------------------------------------------------------------------ 6. 부가 설정
say "[6/6] 절전 끄기 + 커널 업데이트 알림 훅"
sudo mkdir -p /etc/NetworkManager/conf.d
printf '[connection]\nwifi.powersave = 2\n' | sudo tee /etc/NetworkManager/conf.d/ath10k-powersave.conf >/dev/null
sudo mkdir -p "$(dirname "$HOOK")"
sudo tee "$HOOK" >/dev/null <<EOF
[Trigger]
Operation = Upgrade
Type = Package
Target = linux
Target = linux-lts
Target = linux-zen

[Action]
Description = [ath10k-keyfix] 커널이 바뀌었습니다. 재부팅 후 fixwifi.sh 를 다시 실행해야 패치가 적용됩니다
When = PostTransaction
Exec = /usr/bin/true
EOF
sudo systemctl reload NetworkManager 2>/dev/null

status
echo
echo -e "\e[32m완료.\e[0m 끊김이 생기면 dmesg 에 'key install timed out, retrying (1/2)' 가 보이고 몇 초 안에 재연결됩니다."
echo "되돌리기: ... | bash -s -- --revert"

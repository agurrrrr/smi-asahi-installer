#!/bin/bash
# Silicon Motion SM768 USB Display Driver Uninstaller
# for Fedora Asahi Remix

set -e

RED='\033[0;31m'; GREEN='\033[0;32m'; NC='\033[0m'
info()  { echo -e "${GREEN}[INFO]${NC} $*"; }
error() { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

[[ "$(id -u)" == "0" ]] || error "root 권한이 필요합니다. sudo $0 로 실행하세요."

info "smiusbdisplay 서비스 중지 및 비활성화..."
systemctl stop smiusbdisplay 2>/dev/null || true
systemctl disable smiusbdisplay 2>/dev/null || true
rm -f /lib/systemd/system/smiusbdisplay.service
systemctl daemon-reload

info "udev 규칙 제거..."
rm -f /etc/udev/rules.d/99-smiusbdisplay.rules
udevadm control -R

info "모듈 설정 제거..."
rm -f /etc/modules-load.d/evdi.conf
rm -f /etc/modprobe.d/evdi.conf

info "드라이버 파일 제거..."
rm -rf /opt/siliconmotion
rm -rf /var/log/SMIUSBDisplay

info "EVDI DKMS 모듈 제거..."
EVDI_VER=$(dkms status 2>/dev/null | grep evdi | awk -F'[/,]' '{print $2}' | head -1 | tr -d ' ')
if [[ -n "$EVDI_VER" ]]; then
  dkms remove "evdi/$EVDI_VER" --all 2>/dev/null || true
  rm -rf "/usr/src/evdi-$EVDI_VER"
  info "EVDI $EVDI_VER 제거 완료"
else
  info "설치된 EVDI DKMS 모듈 없음"
fi

modprobe -r evdi 2>/dev/null || true

info "✅ 제거 완료. 재부팅을 권장합니다."

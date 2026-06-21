#!/bin/bash
# Silicon Motion SM768 USB Display Driver Installer
# for Fedora Asahi Remix (Apple Silicon / aarch64+16k)
#
# Fixes the jemalloc 16KB page size crash specific to Asahi Linux.
# Tested on: Fedora Asahi Remix 44, kernel 6.19.x aarch64+16k

set -e

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
info()    { echo -e "${GREEN}[INFO]${NC} $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC} $*"; }
error()   { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

SMI_DRIVER_URL="https://www.siliconmotion.com/downloads/SMI-USB-Display-for-Linux-v2.24.8.0.zip"
INSTALL_DIR="/opt/siliconmotion"
SERVICE_FILE="/lib/systemd/system/smiusbdisplay.service"
UDEV_RULES="/etc/udev/rules.d/99-smiusbdisplay.rules"

# ── 권한 확인 ──────────────────────────────────────────────
[[ "$(id -u)" == "0" ]] || error "root 권한이 필요합니다. sudo $0 로 실행하세요."

# ── 아키텍처 확인 ──────────────────────────────────────────
[[ "$(uname -m)" == "aarch64" ]] || error "이 스크립트는 aarch64 전용입니다."

# ── 의존성 설치 ────────────────────────────────────────────
info "의존성 패키지 설치 중..."
dnf install -y gcc dkms kernel-devel libdrm-devel jemalloc 2>&1 | grep -E "설치|완료|already|Installed|Complete" || true

# kernel-devel이 현재 커널과 맞는지 확인
KVER=$(uname -r)
[[ -d "/lib/modules/$KVER/build" ]] || error "커널 헤더가 없습니다: kernel-devel-${KVER} 를 설치하세요."

# jemalloc 라이브러리 경로 확인
JEMALLOC_SO=$(find /usr/lib64 /usr/lib -name "libjemalloc.so.2" 2>/dev/null | head -1)
[[ -n "$JEMALLOC_SO" ]] || error "libjemalloc.so.2 를 찾을 수 없습니다. 'dnf install jemalloc' 를 실행하세요."
info "jemalloc 확인: $JEMALLOC_SO"

# ── 드라이버 다운로드 및 추출 ─────────────────────────────
TMPDIR=$(mktemp -d)
trap 'rm -rf "$TMPDIR"' EXIT

info "Silicon Motion 드라이버 다운로드 중..."
info "URL: $SMI_DRIVER_URL"
curl -L --progress-bar -o "$TMPDIR/smi.zip" "$SMI_DRIVER_URL" \
  || error "다운로드 실패. 네트워크 연결 및 URL을 확인하세요."

info "압축 해제 중..."
unzip -q "$TMPDIR/smi.zip" -d "$TMPDIR"

RUN_FILE=$(find "$TMPDIR" -name "*.run" | head -1)
[[ -n "$RUN_FILE" ]] || error ".run 파일을 찾을 수 없습니다."

bash "$RUN_FILE" --noexec --target "$TMPDIR/extracted"

# aarch64 바이너리 확인
[[ -f "$TMPDIR/extracted/aarch64/SMIUSBDisplayManager" ]] \
  || error "aarch64 바이너리가 패키지에 없습니다. 드라이버 버전을 확인하세요."

# ── EVDI 커널 모듈 설치 ────────────────────────────────────
info "EVDI 커널 모듈 확인 중..."

EVDI_TAR="$TMPDIR/extracted/evdi.tar.gz"
EVDI_DIR="$TMPDIR/evdi"
mkdir "$EVDI_DIR"
tar xzf "$EVDI_TAR" -C "$EVDI_DIR"

EVDI_VERSION=$(grep PACKAGE_VERSION "$EVDI_DIR/module/dkms.conf" | cut -d= -f2)
info "EVDI 버전: $EVDI_VERSION"

if dkms status | grep -q "evdi/$EVDI_VERSION.*installed"; then
  info "EVDI $EVDI_VERSION 이미 설치되어 있습니다."
else
  info "EVDI DKMS 모듈 설치 중 (커널 컴파일 포함, 시간이 걸릴 수 있습니다)..."
  if [[ ! -d "/usr/src/evdi-$EVDI_VERSION" ]]; then
    cp -r "$EVDI_DIR/module" "/usr/src/evdi-$EVDI_VERSION"
  fi

  # ── 패치: EVDI 모드 area 캡 비활성화 ──────────────────────
  # SMI 매니저는 모니터 EDID 확장블록의 고해상도(2560x1440, 3240x2160 등)를
  # 인식하지 못해 pixel_area_limit 을 1920x1080(2073600)으로 낮게 잡는다.
  # 그 결과 EVDI evdi_mode_valid() 가 더 큰 모드를 "area too big" 으로 거부한다.
  # area 캡 검사를 끄고, 실제 USB 대역폭 한계(pixel_per_second_limit)만으로
  # 모드를 검증하게 하여 2560x1440@60 등을 사용 가능하게 한다.
  EVDI_SRC="/usr/src/evdi-$EVDI_VERSION/evdi_connector.c"
  if [[ -f "$EVDI_SRC" ]] && ! grep -q 'asahi patch' "$EVDI_SRC"; then
    info "EVDI area 캡 패치 적용 (2560x1440 등 고해상도 허용)..."
    sed -i 's|if (area_limit > evdi->pixel_area_limit) {|if (0 \&\& area_limit > evdi->pixel_area_limit) { /* asahi patch: area cap 비활성화, pixel_per_second 대역폭만 적용 */|' "$EVDI_SRC"
  fi

  dkms install "evdi/$EVDI_VERSION" || error "EVDI DKMS 빌드 실패"
fi

# 모듈 자동 로드 설정
echo 'evdi' > /etc/modules-load.d/evdi.conf
echo 'options evdi initial_device_count=4' > /etc/modprobe.d/evdi.conf

# ── EVDI 라이브러리 빌드 ───────────────────────────────────
info "EVDI 유저스페이스 라이브러리 빌드 중..."
(cd "$EVDI_DIR/library" && make -s) || error "EVDI 라이브러리 빌드 실패"

# ── 드라이버 파일 설치 ─────────────────────────────────────
info "드라이버 파일 설치 중: $INSTALL_DIR"
mkdir -p "$INSTALL_DIR" /var/log/SMIUSBDisplay

install -m 0755 "$TMPDIR/extracted/aarch64/SMIUSBDisplayManager" "$INSTALL_DIR/"
install -m 0755 "$TMPDIR/extracted/aarch64/libusb-1.0.so.0.2.0"  "$INSTALL_DIR/"
ln -sf libusb-1.0.so.0.2.0 "$INSTALL_DIR/libusb-1.0.so.0"
ln -sf libusb-1.0.so.0.2.0 "$INSTALL_DIR/libusb-1.0.so"
install -m 0644 "$TMPDIR/extracted/"*.bin "$INSTALL_DIR/"

cp "$EVDI_DIR/library/libevdi.so.${EVDI_VERSION}" "$INSTALL_DIR/"
ln -sf "libevdi.so.${EVDI_VERSION}" "$INSTALL_DIR/libevdi.so"
ln -sf "libevdi.so.${EVDI_VERSION}" "$INSTALL_DIR/libevdi.so.0"
ln -sf "libevdi.so.${EVDI_VERSION}" "$INSTALL_DIR/libevdi.so.1"

# ── udev 규칙 ─────────────────────────────────────────────
info "udev 규칙 설치 중..."
cat > "$UDEV_RULES" << 'EOF'
ACTION=="add", SUBSYSTEM=="usb", DRIVERS=="usb", \
 ATTR{idVendor}=="090c", IMPORT{builtin}="usb_id",\
 ATTR{bDeviceClass}=="ef",\
 ENV{SMIUSBDISPLAY_DEVNAME}="$env{DEVNAME}",\
 ENV{SMIUSBDISPLAY_DEVICE_ID}="$env{ID_BUS}-$env{BUSNUM}-$env{DEVNUM}-$env{ID_SERIAL}",\
 RUN+="/opt/siliconmotion/smi-udev.sh add $root $env{SMIUSBDISPLAY_DEVICE_ID} $env{SMIUSBDISPLAY_DEVNAME}"

ACTION=="remove",ENV{DEVNAME}!="",\
 ENV{PRODUCT}=="90c/*", RUN+="/opt/siliconmotion/smi-udev.sh remove $root $env{DEVNAME}"
EOF

# ── smi-udev.sh ────────────────────────────────────────────
cat > "$INSTALL_DIR/smi-udev.sh" << 'EOF'
#!/bin/sh
start_service() { systemctl start smiusbdisplay; }
stop_service()  { systemctl stop smiusbdisplay; }

create_siliconmotion_symlink() {
  mkdir -p $1/siliconmotion/by-id
  ln -sf $3 $1/siliconmotion/by-id/$2
}

unlink_siliconmotion_symlink() {
  for f in $1/siliconmotion/by-id/*; do
    [ ! -e "$f" ] || ([ -L "$f" ] && [ "$f" -ef "$2" ]) && unlink "$f"
  done
  (cd $1; rmdir -p --ignore-fail-on-non-empty siliconmotion/by-id)
}

main() {
  action=$1; root=$2; devnode=$4
  if   [ "$action" = "add" ];    then create_siliconmotion_symlink $root $3 $devnode; start_service
  elif [ "$action" = "remove" ]; then unlink_siliconmotion_symlink "$root" "$3"
  elif [ "$action" = "START" ];  then start_service
  fi
}

main "$@"
EOF
chmod 0755 "$INSTALL_DIR/smi-udev.sh"

# ── systemd 서비스 ─────────────────────────────────────────
info "systemd 서비스 등록 중..."
cat > "$SERVICE_FILE" << EOF
[Unit]
Description=SiliconMotion USB Display Driver Service
After=display-manager.service
Wants=display-manager.service

[Service]
ExecStartPre=/sbin/modprobe evdi
ExecStart=$INSTALL_DIR/SMIUSBDisplayManager
Restart=on-failure
RestartSec=5
WorkingDirectory=$INSTALL_DIR
Environment=LD_LIBRARY_PATH=$INSTALL_DIR
Environment=LD_PRELOAD=$JEMALLOC_SO

[Install]
WantedBy=multi-user.target
EOF

# ── 서비스 시작 ────────────────────────────────────────────
modprobe evdi
systemctl daemon-reload
systemctl enable smiusbdisplay
systemctl restart smiusbdisplay

sleep 3

if systemctl is-active --quiet smiusbdisplay; then
  info "✅ 설치 완료! smiusbdisplay 서비스가 실행 중입니다."
  echo ""
  info "USB 디스플레이(DVI-I-2)가 인식되면 아래 명령어로 확장 모드를 설정하세요:"
  echo "  kscreen-doctor output.DVI-I-2.position.1920,0"
else
  warn "서비스가 시작되지 않았습니다. 로그를 확인하세요:"
  echo "  journalctl -u smiusbdisplay -n 20"
fi

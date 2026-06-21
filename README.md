# SM768 USB Display Driver for Asahi Linux (Fedora)

Silicon Motion SM768 칩셋 기반 USB 디스플레이 어댑터를 **Fedora Asahi Remix** (Apple Silicon)에서 사용하기 위한 설치 스크립트입니다.

## 지원 환경

| 항목 | 내용 |
|---|---|
| OS | Fedora Asahi Remix 41+ |
| 커널 | 6.x aarch64+16k (Apple Silicon) |
| 아키텍처 | aarch64 (ARM64) |
| 세션 | Wayland (KDE Plasma) |

## 지원 장치

SM768 칩셋을 사용하는 USB 디스플레이 어댑터 (`090c:0768`):

- WAVLINK WL-UG7602HC
- WAVLINK WL-UG6902H 계열
- SM768 기반 기타 USB-C/USB-A 듀얼 HDMI 독

## 문제 원인

공식 Silicon Motion Linux 드라이버(`SMIUSBDisplayManager`)는 aarch64 바이너리를 포함하지만,  
내부에 정적 링크된 jemalloc이 Asahi Linux의 **16KB 페이지 크기**를 지원하지 않아 즉시 크래시됩니다.

**해결책**: Fedora의 `jemalloc` 패키지(16KB 지원)를 `LD_PRELOAD`로 선행 로드합니다.

## 설치

```bash
git clone https://github.com/YOUR_USERNAME/smi-asahi-installer
cd smi-asahi-installer
sudo bash install.sh
```

스크립트가 자동으로 처리하는 항목:
1. 의존성 설치 (`gcc`, `dkms`, `kernel-devel`, `libdrm-devel`, `jemalloc`)
2. Silicon Motion 공식 사이트에서 드라이버 다운로드
3. EVDI 커널 모듈 DKMS 빌드 및 설치
4. aarch64 바이너리 설치 (`/opt/siliconmotion/`)
5. `LD_PRELOAD=libjemalloc.so.2` 포함한 systemd 서비스 등록
6. udev 규칙 설정

## 설치 후 — 확장 모드 설정

> ⚠️ Wayland 세션에서는 `xrandr` 대신 `kscreen-doctor`를 사용해야 합니다.

```bash
# 현재 디스플레이 상태 확인
kscreen-doctor -o

# DVI-I-2를 오른쪽에 확장
kscreen-doctor output.DVI-I-2.position.1920,0

# 확인 (current가 3840x1080이면 성공)
xrandr | grep "Screen 0"
```

설정은 `~/.config/kwinoutputconfig.json`에 저장되어 재부팅 후에도 유지됩니다.

## 제거

```bash
sudo bash uninstall.sh
```

## 커널 업데이트 후

DKMS가 자동으로 재빌드합니다. 실패 시 수동으로:

```bash
sudo dkms install evdi/$(dkms status | grep evdi | cut -d/ -f2 | cut -d, -f1) -k $(uname -r)
sudo systemctl restart smiusbdisplay
```

## 문제 해결

```bash
# 서비스 상태 확인
systemctl status smiusbdisplay

# 상세 로그
journalctl -u smiusbdisplay -n 30

# USB 장치 인식 확인
lsusb | grep "090c:0768"

# EVDI 모듈 로드 확인
lsmod | grep evdi
```

### 자주 발생하는 오류

| 오류 | 원인 | 해결 |
|---|---|---|
| `jemalloc: Unsupported system page size` | LD_PRELOAD 미설정 | 서비스 파일 확인 |
| DVI-I-2 미인식 | EVDI 모듈 미로드 | `sudo modprobe evdi` |
| 확장 안되고 복제만 됨 | xrandr 사용 | `kscreen-doctor` 사용 |
| 커널 업데이트 후 동작 안함 | EVDI 재빌드 필요 | 위 커널 업데이트 섹션 참고 |
| 해상도가 1920x1080 까지만 잡힘 | SMI가 모니터 EDID 확장블록의 고해상도를 인식 못해 EVDI area 캡(2073600=1920x1080)에 걸림 | install.sh가 EVDI `evdi_mode_valid()` 의 area 캡을 자동 비활성화하여 2560x1440·3240x2160 등을 USB 대역폭 한계 내에서 허용함 |

## 라이선스

- 이 저장소의 스크립트: MIT License
- Silicon Motion 드라이버 바이너리: Silicon Motion BSD 3-Clause (별도 다운로드)
- EVDI 커널 모듈: GPL v2
- libevdi / libusb: LGPL v2.1

> 이 스크립트는 Silicon Motion 공식 드라이버를 **직접 포함하지 않습니다**.  
> 설치 시 [공식 사이트](https://www.siliconmotion.com/downloads/)에서 자동으로 다운로드합니다.

## 기여

PR 환영합니다. 특히:
- 다른 SM768 기반 장치 호환성 테스트 결과
- Fedora 버전별 테스트 결과
- Ubuntu on ARM / Debian on ARM 지원 추가

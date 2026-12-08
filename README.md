# HopBar

한국어 | [English](#english)

macOS 상단바에 CPU · 메모리 · 디스크 사용률을 보여주는 가벼운 앱입니다. 수치 옆에서 토끼가 달리고, CPU 부하가 높을수록 빨리 달립니다(최대 4배).

![HopBar 상단바 화면](docs/screenshot.png)

## 설치

**[HopBar.dmg 내려받기 (최신 릴리스)](https://github.com/xnculture/HopBar/releases/latest/download/HopBar.dmg)**

DMG를 열고 HopBar를 응용 프로그램 폴더로 끌어다 놓은 뒤 실행합니다. 처음 열 때 경고가 뜨면 아래 [배포한 앱을 처음 열 때](#배포한-앱을-처음-열-때)를 참고하세요. 이전 버전과 릴리스 노트는 [릴리스 페이지](https://github.com/xnculture/HopBar/releases)에 있습니다.

## 기능

- **CPU / MEM / SSD 사용률**: 작은 라벨 아래 굵은 숫자로 표시하고 항목 사이를 구분선으로 나눕니다. 표시할 항목은 메뉴에서 켜고 끌 수 있습니다.
- **달리는 토끼**: 웅크림 → 뒷다리로 차기 → 공중에서 뻗기 → 앞발 착지 → 뒷발 당겨오기 순서의 24프레임 도약 동작입니다. 이미지 파일 없이 코드로 그립니다.
- **상세 메뉴**: CPU(사용자/시스템), 메모리(GB), 디스크(여유/전체). 항목을 누르면 활성 상태 보기가 열립니다.
- **로그인 시 자동 실행**: 메뉴에서 켜고 끕니다.

CPU와 메모리는 2초마다, 디스크는 30초마다 갱신합니다. 메모리 수치는 활성 상태 보기의 "사용된 메모리"(앱 + 와이어드 + 압축)와 같은 기준입니다.

## 가벼움

- 애니메이션 재생을 Core Animation에 맡겨서 앱은 프레임마다 일을 하지 않습니다. 개발 Mac(Apple Silicon)에서 CPU 약 1%, 메모리 약 17MB였습니다.
- 로그 파일을 쓰지 않습니다.
- 네트워크를 사용하지 않고, 외부 라이브러리 의존성이 없습니다.

## 요구 사항

- macOS 13 이상
- Apple Silicon 또는 Intel Mac
- 빌드하려면 Xcode Command Line Tools (`xcode-select --install`)

## 소스에서 빌드

```sh
./build.sh        # 빌드해서 ~/Applications/HopBar.app 에 설치하고 실행
./build.sh dmg    # 추가로 배포용 HopBar.dmg 생성
```

소스는 `main.swift` 한 파일입니다.

## 배포한 앱을 처음 열 때

Apple 개발자 인증서로 서명·공증하지 않은 앱이라, 다른 Mac에서 내려받아 열면 "확인되지 않은 개발자" 경고가 뜹니다. 둘 중 하나로 열 수 있습니다.

- 한 번 열기를 시도한 뒤 시스템 설정 > 개인정보 보호 및 보안 맨 아래의 **그래도 열기**를 누릅니다.
- 또는 터미널에서 `xattr -dr com.apple.quarantine /Applications/HopBar.app` 을 실행합니다.

## 라이선스

[Apache License 2.0](LICENSE)

---

## English

HopBar is a lightweight macOS menu bar app that shows CPU, memory and disk usage. A rabbit runs next to the numbers, and it runs faster as CPU load rises (up to 4x).

### Install

**[Download HopBar.dmg (latest release)](https://github.com/xnculture/HopBar/releases/latest/download/HopBar.dmg)**

Open the DMG, drag HopBar into the Applications folder, and launch it. If macOS shows a warning the first time, see [Opening the app for the first time](#opening-the-app-for-the-first-time). Older versions and release notes are on the [releases page](https://github.com/xnculture/HopBar/releases).

The menus inside the app are in Korean.

### Features

- **CPU / MEM / SSD usage**: each value is shown in bold under a small label, with dividers between the items. You can turn each item on or off from the menu.
- **Running rabbit**: a 24-frame bounding stride (crouch, push off with the hind legs, stretch in the air, land on the front paws, swing the hind feet forward). It is drawn in code, with no image files.
- **Detail menu**: CPU (user/system), memory (GB) and disk (free/total). Clicking an item opens Activity Monitor.
- **Launch at login**: turn it on or off from the menu.

CPU and memory refresh every 2 seconds, and disk every 30 seconds. The memory figure uses the same definition as "Memory Used" in Activity Monitor (app + wired + compressed).

### Lightweight

- Core Animation plays the animation, so the app does no work per frame. On the development Mac (Apple Silicon) it used about 1% CPU and about 17 MB of memory.
- It writes no log files.
- It uses no network and has no third-party dependencies.

### Requirements

- macOS 13 or later
- Apple Silicon or Intel Mac
- Xcode Command Line Tools to build from source (`xcode-select --install`)

### Build from source

```sh
./build.sh        # build, install to ~/Applications/HopBar.app, and launch
./build.sh dmg    # also create HopBar.dmg for distribution
```

The source is a single file, `main.swift`.

### Opening the app for the first time

The app is not signed and notarized with an Apple Developer certificate, so macOS warns about an unverified developer when you open a downloaded copy. Either of these gets past it:

- Try to open the app once, then click **Open Anyway** at the bottom of System Settings > Privacy & Security.
- Or run `xattr -dr com.apple.quarantine /Applications/HopBar.app` in Terminal.

### License

[Apache License 2.0](LICENSE)
